import datetime as dt
import io
import unittest
import zipfile
from unittest.mock import patch
import scanner


class Tests(unittest.TestCase):
    def test_formats(self):
        for ext, data in [("txt", b""), ("pdf", b"not PDF"), ("png", b"abc"), ("txt", b"\x00"),
                          ("csv", b"<script>"), ("docx", b"PK\x03\x04bad"), ("exe", b"x"),
                          ("txt", b"x" * (scanner.MAX + 1))]:
            self.assertFalse(scanner.valid(data, ext))
        self.assertTrue(scanner.valid(b"hello", "txt"))
        self.assertTrue(scanner.valid(b"%PDF-1.6\n%%EOF", "pdf"))
        buf = io.BytesIO()
        with zipfile.ZipFile(buf, "w") as z:
            z.writestr("[Content_Types].xml", "test")
            z.writestr("word/document.xml", "test")
        self.assertTrue(scanner.valid(buf.getvalue(), "docx"))
        self.assertFalse(scanner.valid(buf.getvalue(), "xlsx"))

    def test_results(self):
        stamp = dt.datetime.now(dt.timezone.utc).strftime("%a %b %d %H:%M:%S %Y").encode()
        for raw, expected in [(b"stream: OK", "clean"), (b"stream: Test FOUND", "blocked"),
                              (b"ERROR", "pending"), (b"", "pending"), (b"unexpected OK", "pending")]:
            with patch("scanner.clamd", side_effect=[b"ClamAV/1/"+stamp, raw]):
                self.assertEqual(scanner.scan(b"file", "txt"), expected)
        with patch("scanner.clamd", return_value=b"ClamAV/1/Thu Jan 01 00:00:00 1970"):
            self.assertEqual(scanner.scan(b"file", "txt"), "pending")

    def test_stream(self):
        with patch("socket.create_connection") as connect:
            sock = connect.return_value.__enter__.return_value
            sock.recv.side_effect = [b"stream:", b" OK\x00"]
            self.assertEqual(scanner.clamd(b"INSTREAM", b"abc"), b"stream: OK")
            self.assertEqual(b"".join(x.args[0] for x in sock.sendall.call_args_list),
                             b"zINSTREAM\0\0\0\0\3abc\0\0\0\0")
        with patch("socket.create_connection") as connect:
            connect.return_value.__enter__.return_value.recv.side_effect = [b"stream: OK", b""]
            with self.assertRaises(OSError):
                scanner.clamd(b"INSTREAM", b"abc")
