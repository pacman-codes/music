"""Operator-only atomic publication of an already signed Android APK."""
import argparse
import fcntl
import hashlib
import json
import os
import shutil
import tempfile
from pathlib import Path
from music_bot.native_updates import PACKAGE, MAX_APK, SHA, VERSION, release


def publish(root, manifest_path, apk_path):
    root, manifest_path, apk_path = map(Path,(root,manifest_path,apk_path))
    if manifest_path.stat().st_size>8192:
        raise ValueError("Manifest too large")
    data=json.loads(manifest_path.read_text())
    if not isinstance(data,dict):
        raise ValueError("Invalid manifest")
    code,size,digest,version,notes,signer=(data.get(k) for k in ("version_code","size","sha256","version","notes","signer_sha256"))
    if (data.get("package")!=PACKAGE or type(code) is not int or not 1<=code<=2100000000
        or type(size) is not int or not 1<=size<=MAX_APK or not isinstance(digest,str) or not SHA.fullmatch(digest)
        or not isinstance(signer,str) or not SHA.fullmatch(signer)
        or not isinstance(version,str) or not VERSION.fullmatch(version) or not isinstance(notes,str) or len(notes)>2000):
        raise ValueError("Invalid release metadata")
    if not apk_path.is_file() or apk_path.stat().st_size!=size:
        raise ValueError("Invalid APK size")
    folder=root/"updates"
    folder.mkdir(exist_ok=True)
    if folder.is_symlink():raise ValueError("Invalid update folder")
    with (folder/".publish.lock").open("a") as lock:
        fcntl.flock(lock,fcntl.LOCK_EX)
        current=release(root)
        if current:
            if current[0]["signer_sha256"]!=signer:
                raise ValueError("Signing certificate changed; refusing publication")
            if current[0]["version_code"]>=code:
                raise ValueError("Version code must increase")
        elif (folder/"android.json").exists():
            raise ValueError("Current release invalid; operator repair required")
        if shutil.disk_usage(folder).free<size+32*1024**2:
            raise ValueError("Insufficient disk space")
        staged=None
        metadata=None
        try:
            with tempfile.NamedTemporaryFile(dir=folder,prefix=".apk-",delete=False) as out:
                staged=Path(out.name)
                h=hashlib.sha256()
                count=0
                with apk_path.open("rb") as src:
                    while chunk:=src.read(1024*1024):
                        count+=len(chunk)
                        if count>size:raise ValueError("APK exceeds manifest size")
                        h.update(chunk);out.write(chunk)
                if count!=size or h.hexdigest()!=digest:raise ValueError("APK digest mismatch")
                out.flush();os.fsync(out.fileno())
            with tempfile.NamedTemporaryFile(dir=folder,prefix=".manifest-",delete=False,mode="w",encoding="utf-8") as out:
                metadata=Path(out.name)
                json.dump({"package":PACKAGE,"version":version,"version_code":code,"size":size,"sha256":digest,"signer_sha256":signer,"notes":notes},out,ensure_ascii=False)
                out.flush();os.fsync(out.fileno())
            os.replace(staged,folder/(digest+".apk"))
            os.replace(metadata,folder/"android.json")
            # Remove only the previous published artifact, not other user files.
            if current and current[1].name!=digest+".apk":
                current[1].unlink(missing_ok=True)
        finally:
            if staged:staged.unlink(missing_ok=True)
            if metadata:metadata.unlink(missing_ok=True)
    return {"version":version,"version_code":code,"sha256":digest,"signer_sha256":signer}


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root",type=Path,required=True)
    parser.add_argument("--manifest",type=Path,required=True)
    parser.add_argument("--apk",type=Path,required=True)
    args=parser.parse_args()
    print(json.dumps(publish(args.root,args.manifest,args.apk),sort_keys=True))


if __name__=="__main__":
    main()
