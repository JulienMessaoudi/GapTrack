"""GapTrack cloud backup. Never write customer content, paths or exceptions to CI logs."""
import argparse
import datetime as dt
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import urllib.parse
import urllib.request
import zipfile

SOURCE = "uezjmzkjrrqzxbkcjzwu"
VAULT = "iocwiazokgbvthjvxgfb"
BUCKET = "gaptrack-backups"
EVIDENCE = "gaptrack-evidence"
MIB = 1024 * 1024
LIMIT = 16 * MIB
PLAIN_LIMIT = 128 * MIB


def require(condition):
    if not condition:
        raise ValueError("Check failed")


def sha(blob):
    return hashlib.sha256(blob).hexdigest()


def command(args, env=None, timeout=300):
    subprocess.run(args, check=True, timeout=timeout, env=env,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def archive(root, objects, download):
    entries = []
    total = 0
    with zipfile.ZipFile(root / "payload.zip", "x", zipfile.ZIP_DEFLATED) as z:
        def add(name, data, **metadata):
            nonlocal total
            total += len(data)
            require(data and total <= PLAIN_LIMIT)
            entries.append(dict(name=name, length=len(data), sha256=sha(data), **metadata))
            z.writestr(name, data)
        add("database.dump", (root / "database.dump").read_bytes())
        for n, (path, size, mime, etag) in enumerate(objects):
            require(size > 0 and size <= LIMIT and total + size <= PLAIN_LIMIT)
            data = download(path)
            require(len(data) == size)
            add(f"objects/{n:06d}.bin", data, key=path, mime=mime, etag=etag)
        z.writestr("manifest.json", json.dumps(dict(
            version=1, project=SOURCE, bucket=EVIDENCE, entries=entries,
            utc=dt.datetime.now(dt.timezone.utc).isoformat()
        ), ensure_ascii=False).encode())
    require((root / "payload.zip").stat().st_size < LIMIT)


def encrypt(root, certificate):
    command(["openssl", "cms", "-encrypt", "-binary", "-aes-256-gcm", "-outform", "DER",
             "-in", str(root / "payload.zip"), "-out", str(root / "backup.cms"),
             "-recip", str(certificate), "-keyopt", "rsa_padding_mode:oaep",
             "-keyopt", "rsa_oaep_md:sha256"])
    data = (root / "backup.cms").read_bytes()
    require(0 < len(data) <= LIMIT)
    return data


def restore(source, key, output):
    # No automatic database writes. Never extract a name supplied by an object.
    require(not output.exists() and source.stat().st_size <= LIMIT)
    with tempfile.TemporaryDirectory(dir=output.parent) as tmp:
        tmp = Path(tmp)
        payload = tmp / "payload.zip"
        subprocess.run(["openssl", "cms", "-decrypt", "-binary", "-inform", "DER",
                        "-in", str(source), "-inkey", str(key), "-out", str(payload)],
                       check=True, timeout=300)
        clean = tmp / "verified"
        clean.mkdir()
        (clean / "objects").mkdir()
        with zipfile.ZipFile(payload) as z:
            require(sum(x.file_size for x in z.infolist()) <= PLAIN_LIMIT + 4*MIB)
            manifest = z.read("manifest.json")
            meta = json.loads(manifest)
            require(meta["version"] == 1 and meta["project"] == SOURCE and meta["bucket"] == EVIDENCE)
            rows = meta["entries"]
            require(rows and len(rows) + 1 == len(z.namelist()))
            require(len(set(z.namelist())) == len(z.namelist()))
            for i, row in enumerate(rows):
                name = "database.dump" if i == 0 else f"objects/{i-1:06d}.bin"
                require(row["name"] == name)
                blob = z.read(name)
                require(len(blob) == row["length"] and sha(blob) == row["sha256"])
                (clean / name).write_bytes(blob)
            (clean / "manifest.json").write_bytes(manifest)
        clean.rename(output)
    print("Archive verified. Restored files:", len(rows)-1)


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def api(project, path, key, token=None, method="GET", body=None, raw=False, mime="application/octet-stream"):
    require(project in (SOURCE, VAULT))
    headers = {"apikey": key, "Cache-Control": "no-store"}
    if token:
        headers["Authorization"] = "Bearer " + token
    if isinstance(body, bytes):
        headers["Content-Type"] = mime
        headers["x-upsert"] = "false"
    elif body is not None:
        headers["Content-Type"] = "application/json"
        body = json.dumps(body).encode()
    request = urllib.request.Request("https://" + project + ".supabase.co" + path,
                                     data=body, headers=headers, method=method)
    with urllib.request.build_opener(NoRedirect).open(request, timeout=90) as response:
        result = response.read(LIMIT+1)
        require(len(result) <= LIMIT)
        return result if raw else json.loads(result)


def source_file(name):
    key = os.environ["SOURCE_STORAGE_KEY"]
    require(all(p not in ("", ".", "..") for p in name.split("/")))
    return api(SOURCE, "/storage/v1/object/authenticated/" + EVIDENCE + "/" +
               urllib.parse.quote(name, safe="/"), key, key if key.startswith("eyJ") else None, raw=True)


def snapshot(root):
    import psycopg
    host = os.environ["SOURCE_POOLER_HOST"]
    require(re.fullmatch(r"aws-\d+-eu-west-2\.pooler\.supabase\.com", host))
    trust = root / "trusted.pem"
    trust.write_bytes(Path("/etc/ssl/certs/ca-certificates.crt").read_bytes() + b"\n" +
                      os.getenv("SOURCE_CA_PEM", "").encode("ascii"))
    pg = dict(PGHOST=host, PGPORT="5432", PGDATABASE="postgres", PGUSER="postgres."+SOURCE,
              PGPASSWORD=os.environ["SOURCE_DB_PASSWORD"], PGSSLMODE="verify-full",
              PGSSLROOTCERT=str(trust), PGCONNECT_TIMEOUT="20")
    env = {"PATH": os.environ["PATH"], "HOME": str(root), **pg}
    q = """select name,(metadata->>'size')::bigint,metadata->>'mimetype',metadata->>'eTag'
            from storage.objects where bucket_id='gaptrack-evidence' order by name"""
    with psycopg.connect(host=host, port=5432, user=pg["PGUSER"], password=pg["PGPASSWORD"],
                         dbname="postgres", sslmode="verify-full", sslrootcert=pg["PGSSLROOTCERT"],
                         connect_timeout=20) as conn:
        conn.execute("set transaction isolation level repeatable read, read only")
        snapshot_id = conn.execute("select pg_export_snapshot()").fetchone()[0]
        rows = conn.execute(q).fetchall()
        missing = conn.execute("""select count(*) from public.gaptrack_evidence_files f
            left join storage.objects o on o.bucket_id='gaptrack-evidence' and o.name=f.storage_path
            where o.id is null or f.storage_bucket is distinct from o.bucket_id
            or f.size_bytes is distinct from (o.metadata->>'size')::bigint""").fetchone()[0]
        require(not missing and sum(r[1] for r in rows) <= PLAIN_LIMIT)
        command(["pg_dump", "--no-password", "--format=custom", "--no-owner",
                 "--schema=public", "--schema=private", "--snapshot="+snapshot_id,
                 "--file="+str(root / "database.dump")], env=env)
        command(["pg_restore", "--list", str(root / "database.dump")], env=env)
        conn.commit()
        archive(root, rows, source_file)
        require(conn.execute(q).fetchall() == rows)
    return len(rows)


def publish(blob, today, call):
    key = "v1/" + today.isoformat() + ".cms"
    base = "/storage/v1/object/"
    def inventory():
        files = call(base+"list/"+BUCKET, method="POST",
                     body={"prefix":"v1/", "limit":1000, "offset":0})
        require(len(files) < 1000)
        return [r for r in files if re.fullmatch(r"\d{4}-\d\d-\d\d\.cms", r["name"])]
    old = inventory()
    require(not any("v1/"+r["name"] == key for r in old))
    require(sum(int(r["metadata"]["size"]) for r in old) + len(blob) <= 560*MIB)
    call(base+BUCKET+"/"+key, method="POST", body=blob)
    check = call(base+"authenticated/"+BUCKET+"/"+key, raw=True)
    require(sha(check) == sha(blob))
    # Never prune after a failed transfer. Keep at least 31 prior successful copies.
    old.sort(key=lambda r:r["created_at"], reverse=True)
    cutoff = dt.datetime.now(dt.timezone.utc)-dt.timedelta(days=31)
    expired = ["v1/"+r["name"] for r in old[31:]
               if dt.datetime.fromisoformat(r["created_at"].replace("Z","+00:00")) < cutoff]
    if expired:
        call(base+BUCKET, method="DELETE", body={"prefixes":expired})
        require(not any("v1/"+r["name"] in expired for r in inventory()))
    print("Encrypted copy verified:", today, len(blob), sha(blob))


def backup():
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        cert = root/"recipient.pem"
        cert.write_text(os.environ["BACKUP_CERT_PEM"], encoding="ascii")
        command(["openssl","x509","-in",str(cert),"-checkend","0","-noout"])
        count = snapshot(root)
        blob = encrypt(root, cert)
    key = os.environ["VAULT_PUBLISHABLE_KEY"]
    login = api(VAULT, "/auth/v1/token?grant_type=password", key, method="POST",
                body={"email":os.environ["VAULT_EMAIL"],"password":os.environ["VAULT_PASSWORD"]})
    def call(path, **kw):
        return api(VAULT,path,key,login["access_token"],**kw)
    publish(blob, dt.datetime.now(dt.timezone.utc).date(), call)
    print("Cloud evidence files:",count)


if __name__ == "__main__":
    os.umask(0o077)
    parser = argparse.ArgumentParser()
    parser.add_argument("--restore", nargs=3, type=Path, metavar=("ARCHIVE","KEY","NEW_FOLDER"))
    args = parser.parse_args()
    if args.restore:
        restore(*args.restore)
    else:
        try:
            backup()
        except Exception as exc:
            print("Backup failed:", type(exc).__name__, getattr(exc, "code", ""), file=sys.stderr)
            sys.exit(1)
