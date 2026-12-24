"""GapTrack internal scanner. No file names, customer IDs or Supabase credentials."""
import datetime as dt
import hashlib
import hmac
import io
import json
import os
import socket
import struct
import threading
import zipfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

MAX = 10 * 1024 * 1024
SLOTS = threading.BoundedSemaphore(2)
OFFICE = {"docx": "word/document.xml", "xlsx": "xl/workbook.xml", "pptx": "ppt/presentation.xml"}


def valid(data, ext):
    if not 0 < len(data) <= MAX:
        return False
    if ext == "pdf":
        return data.startswith(b"%PDF-") and b"%%EOF" in data[-1024:]
    if ext == "png":
        return data.startswith(b"\x89PNG\r\n\x1a\n") and b"IEND" in data[-16:]
    if ext in ("jpg", "jpeg"):
        return data.startswith(b"\xff\xd8\xff") and data.endswith(b"\xff\xd9")
    if ext in ("txt", "csv"):
        try:
            text = data.decode("utf-8-sig")
        except UnicodeDecodeError:
            return False
        return bool(text.strip()) and "\x00" not in text and not text.lstrip().lower().startswith(("<html", "<svg", "<script", "<!doctype", "%pdf-"))
    if ext not in OFFICE or not data.startswith(b"PK\x03\x04"):
        return False
    try:
        with zipfile.ZipFile(io.BytesIO(data)) as archive:
            parts = archive.infolist()
            if len(parts) > 2048 or sum(p.file_size for p in parts) > 50 * 1024 * 1024:
                return False
            if any(p.flag_bits & 1 or p.filename.lower().endswith("vbaproject.bin") for p in parts):
                return False
            return all(name in archive.namelist() for name in ("[Content_Types].xml", OFFICE[ext]))
    except (ValueError, zipfile.BadZipFile):
        return False


def clamd(command, data=None):
    with socket.create_connection(("clamav", 3310), timeout=4) as sock:
        sock.settimeout(35)
        sock.sendall(b"z" + command + b"\0")
        if data is not None:
            for start in range(0, len(data), 65536):
                chunk = data[start:start + 65536]
                sock.sendall(struct.pack("!I", len(chunk)) + chunk)
            sock.sendall(b"\0" * 4)
        response = b""
        while len(response) < 4096:
            part = sock.recv(4096)
            if not part:
                break
            response += part
            if response.endswith(b"\0"):
                return response[:-1]
        raise OSError("Incomplete scanner response")


def scan(data, ext):
    if not valid(data, ext):
        return "invalid"
    version = clamd(b"VERSION").decode("ascii").split("/")[-1]
    updated = dt.datetime.strptime(version, "%a %b %d %H:%M:%S %Y").replace(tzinfo=dt.timezone.utc)
    age = (dt.datetime.now(dt.timezone.utc) - updated).total_seconds()
    if not -3600 <= age <= 48 * 3600:
        return "pending"
    reply = clamd(b"INSTREAM", data)
    if reply == b"stream: OK":
        return "clean"
    if reply.startswith(b"stream: ") and reply.endswith(b" FOUND"):
        return "blocked"
    return "pending"


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        self.connection.settimeout(45)
        if self.path != "/scan" or not hmac.compare_digest(self.headers.get("Authorization", ""), "Bearer " + TOKEN):
            return self.send_error(403)
        length = self.headers.get("Content-Length", "")
        if self.headers.get("Transfer-Encoding") or not length.isdecimal() or len(length) > 8 or not 0 < int(length) <= MAX:
            return self.send_error(413)
        if not SLOTS.acquire(False):
            return self.send_error(503)
        try:
            data = self.rfile.read(int(length))
            if len(data) != int(length):
                return self.send_error(400)
            verdict = scan(data, self.headers.get("X-Format", ""))
            body = json.dumps({"verdict": verdict, "sha256": hashlib.sha256(data).hexdigest()}).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        except Exception:
            self.send_error(503)
        finally:
            SLOTS.release()


if __name__ == "__main__":
    TOKEN = os.environ["SCAN_TOKEN"]
    if len(TOKEN) < 43:
        raise SystemExit("Set a random SCAN_TOKEN with at least 256 bits")
    ThreadingHTTPServer(("0.0.0.0", 8080), Handler).serve_forever()
