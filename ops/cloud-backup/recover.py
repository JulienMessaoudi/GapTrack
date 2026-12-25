"""Restore verified evidence to a separate, empty, private staging bucket only."""
import argparse
import json
import os
from pathlib import Path
import re
from urllib.parse import quote

from backup import api, require, sha, SOURCE, VAULT, EVIDENCE


def restore_files(folder, project, secret, request=api):
    require(bool(re.fullmatch("[a-z0-9]{20}", project)) and project not in {SOURCE, VAULT})
    def call(path, **kw):
        return request(project, "/storage/v1/" + path, secret, secret if secret.startswith("eyJ") else None, **kw)
    bucket = call("bucket/" + EVIDENCE)
    require(bucket["public"] is False)
    require(call("object/list/"+EVIDENCE, method="POST", body={"prefix":"","limit":1}) == [])
    meta = json.loads((folder/"manifest.json").read_bytes())
    require(meta["project"] == SOURCE and meta["bucket"] == EVIDENCE and meta["version"] == 1)
    jobs = []
    for i, row in enumerate(meta["entries"][1:]):
        name = f"objects/{i:06d}.bin"
        path = row["key"]
        require(row["name"] == name and all(p not in ("", ".", "..") for p in path.split("/")))
        require(re.fullmatch(r"[a-zA-Z0-9._+/-]+", path) is not None)
        mime = row["mime"] or "application/octet-stream"
        require(bool(re.fullmatch("[a-zA-Z0-9.+-]+/[a-zA-Z0-9.+-]+", mime)))
        data = (folder/name).read_bytes()
        require(sha(data) == row["sha256"] and len(data) == row["length"])
        jobs.append((quote(path, safe="/"), mime, data))
    for path, mime, data in jobs:
        call("object/"+EVIDENCE+"/"+path, method="POST", body=data, mime=mime)
        require(sha(call("object/authenticated/"+EVIDENCE+"/"+path, raw=True)) == sha(data))
    return len(jobs)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("folder", type=Path)
    parser.add_argument("staging_ref")
    args = parser.parse_args()
    print("Verified staging objects:", restore_files(args.folder, args.staging_ref, os.environ["STAGING_STORAGE_KEY"]))
