import datetime as dt
import json
from pathlib import Path
import tempfile
import unittest
import subprocess

import backup as b


class Recovery(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.key = self.root / "private.pem"
        self.cert = self.root / "cert.pem"
        b.command(["openssl","req","-x509","-newkey","rsa:3072","-nodes","-days","1",
                   "-subj","/CN=Fake backup", "-keyout",str(self.key),"-out",str(self.cert)])
        (self.root/"database.dump").write_bytes(b"fixture database")
        self.rows = [("org/audit/controle/test.txt", 5, "text/plain", "fixture")]

    def test_roundtrip(self):
        b.archive(self.root, self.rows, lambda key:b"hello")
        encrypted = b.encrypt(self.root,self.cert)
        self.assertNotIn(b"test.txt", encrypted)
        target = self.root/"verified"
        b.restore(self.root/"backup.cms", self.key, target)
        self.assertEqual((target/"objects/000000.bin").read_bytes(), b"hello")
        self.assertEqual((target/"database.dump").read_bytes(), b"fixture database")
        self.assertEqual(json.loads((target/"manifest.json").read_bytes())["entries"][1]["key"],self.rows[0][0])
        with self.assertRaises(ValueError):
            b.restore(self.root/"backup.cms", self.key, target)

    def test_broken_ciphertext(self):
        b.archive(self.root, self.rows, lambda key:b"hello")
        blob = bytearray(b.encrypt(self.root, self.cert))
        blob[-1] ^= 1
        (self.root/"damaged").write_bytes(blob)
        with self.assertRaises(subprocess.CalledProcessError):
            b.restore(self.root/"damaged",self.key,self.root/"fail")
        self.assertFalse((self.root/"fail").exists())

    def test_invalid_length(self):
        with self.assertRaises(ValueError):
            b.archive(self.root,self.rows,lambda key:b"no")

    def test_incomplete_upload_never_prunes(self):
        calls = []
        def api(path, **kw):
            calls.append(kw.get("method"))
            if "list/" in path:
                return [{"name":"2024-01-01.cms","created_at":"2024-01-01T12:00:00Z","metadata":{"size":1}}]*34
            return b"bad"
        with self.assertRaises(ValueError):
            b.publish(b"expected",dt.date(2026,1,1),api)
        self.assertNotIn("DELETE", calls)

    def test_retention_and_duplicate(self):
        rows = [{"name":f"2024-01-{i:02}.cms","created_at":f"2024-01-{i:02}T00:00:00Z","metadata":{"size":2}} for i in range(1,32)]
        rows.append({"name":"2023-12-31.cms","created_at":"2023-12-31T12:00:00Z","metadata":{"size":3}})
        def api(path, **kw):
            if "list/" in path: return rows.copy()
            if kw.get("method") == "DELETE":
                self.assertEqual(kw["body"]["prefixes"],["v1/2023-12-31.cms"])
                rows.pop()
            return b"ok"
        b.publish(b"ok",dt.date(2026,1,1),api)
        self.assertEqual(len(rows),31)
        with self.assertRaises(ValueError):
            b.publish(b"ok",dt.date(2024,1,1),api)

    def test_staging_roundtrip_and_guards(self):
        from recover import restore_files
        b.archive(self.root, self.rows, lambda key:b"hello")
        b.encrypt(self.root,self.cert)
        target = self.root/"verified"
        b.restore(self.root/"backup.cms", self.key, target)
        stored = {}
        def request(project, path, *args, **kw):
            if "/bucket/" in path: return {"public": False}
            if "/list/" in path: return list(stored)
            if kw.get("method") == "POST":
                stored[path] = kw["body"]
                return {}
            return stored[path.replace("/authenticated/", "/")]
        for project in (b.SOURCE, b.VAULT):
            with self.assertRaises(ValueError):
                restore_files(target, project, "fake", request)
        self.assertEqual(restore_files(target,"z"*20,"fake",request), 1)
        with self.assertRaises(ValueError):
            restore_files(target,"z"*20,"fake",request)
