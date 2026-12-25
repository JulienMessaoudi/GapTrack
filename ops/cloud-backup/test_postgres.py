"""Disposable PostgreSQL round trip in the CI container. No production credentials."""
import os
import subprocess
from pathlib import Path
import tempfile
from unittest.mock import patch
import psycopg
import backup as b


def check():
    with tempfile.TemporaryDirectory() as work:
        root = Path(work)
        pg = root/"pg"
        b.command(["initdb", "-D", str(pg), "--auth-local=trust", "--auth-host=reject"])
        b.command(["pg_ctl", "-D", str(pg), "-o", f"-k {root} -c listen_addresses=''",
                   "-l", str(root/"server.log"), "-w", "start"])
        try:
            connect = psycopg.connect
            with connect(host=work, dbname="postgres", autocommit=True) as db:
                db.execute("create schema private; create schema storage")
                db.execute("create database restored")
                db.execute("create table private.gaptrack_bin(id int); insert into private.gaptrack_bin values(42)")
                db.execute("create table storage.objects(bucket_id text,name text,metadata jsonb,id uuid default gen_random_uuid())")
                db.execute("insert into storage.objects values ('gaptrack-evidence','test/a/b/x.txt','{\"size\":5,\"mimetype\":\"text/plain\"}')")
                db.execute("create table public.gaptrack_evidence_files(storage_path text,storage_bucket text,size_bytes bigint)")
                db.execute("insert into public.gaptrack_evidence_files values ('test/a/b/x.txt','gaptrack-evidence',5)")
            command = b.command
            def local_command(args, env):
                command(args, env=dict(env, PGHOST=work, PGUSER="postgres", PGSSLMODE="disable"))
            with patch.dict(os.environ, SOURCE_POOLER_HOST="aws-0-eu-west-2.pooler.supabase.com", SOURCE_DB_PASSWORD="fixture"), \
                 patch.object(psycopg, "connect", lambda **kw: connect(host=work, dbname="postgres")), \
                 patch.object(b, "command", local_command), patch.object(b, "source_file", lambda name:b"hello"):
                assert b.snapshot(root) == 1
            cert = root/"test.pem"
            key = root/"test.key"
            command(["openssl","req","-x509","-newkey","rsa:3072","-nodes","-days","1",
                     "-subj","/CN=Fake backup", "-keyout",str(key),"-out",str(cert)])
            b.encrypt(root,cert)
            b.restore(root/"backup.cms",key,root/"verified")
            # The schema-filtered dump includes CREATE SCHEMA public.
            with connect(host=work, dbname="restored", autocommit=True) as empty:
                empty.execute("drop schema public")
            subprocess.run(["pg_restore","-h",work,"-d","restored","--exit-on-error","--no-owner","--no-acl",
                     str(root/"verified/database.dump")], check=True)
            with connect(host=work, dbname="restored") as restored:
                assert restored.execute("select id from private.gaptrack_bin").fetchone()[0] == 42
                assert restored.execute("select size_bytes from public.gaptrack_evidence_files").fetchone()[0] == 5
            print("PostgreSQL 17 restore passed")
        finally:
            b.command(["pg_ctl","-D",str(pg),"-m","immediate","-w","stop"])


if __name__ == "__main__":
    check()
