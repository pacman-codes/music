"""Private, operator-published Android releases; never fetch remote APKs."""
import json
import re
from pathlib import Path
from fastapi import HTTPException
from fastapi.responses import FileResponse

PACKAGE = "ink.soodoo.lain"
MAX_APK = 200 * 1024**2
SHA = re.compile(r"[a-f0-9]{64}\Z")
VERSION = re.compile(r"[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}\Z")


def release(root):
    folder = Path(root) / "updates"
    manifest = folder / "android.json"
    try:
        if folder.is_symlink() or manifest.is_symlink() or manifest.stat().st_size > 8192:
            return None
        data = json.loads(manifest.read_text())
        if not isinstance(data, dict):
            return None
        code, size = data.get("version_code"), data.get("size")
        digest, version = data.get("sha256"), data.get("version")
        notes = data.get("notes", "")
        signer = data.get("signer_sha256")
        if (data.get("package") != PACKAGE or type(code) is not int or not 1 <= code <= 2100000000
                or type(size) is not int or not 1 <= size <= MAX_APK
                or not isinstance(digest,str) or not SHA.fullmatch(digest)
                or not isinstance(signer,str) or not SHA.fullmatch(signer)
                or not isinstance(version,str) or not VERSION.fullmatch(version)
                or not isinstance(notes,str) or len(notes)>2000):
            return None
        apk = folder / (digest + ".apk")
        if apk.is_symlink() or not apk.is_file() or apk.stat().st_size != size:
            return None
        return {"package":PACKAGE,"version":version,"version_code":code,
                "size":size,"sha256":digest,"signer_sha256":signer,"notes":notes},apk
    except (OSError,ValueError,TypeError):
        return None


def install_updates(app,root,auth):
    @app.get("/v1/app/android/update",dependencies=[auth])
    def check():
        item=release(root)
        return {"release":item[0] if item else None}

    @app.get("/v1/app/android/apk/{digest}",dependencies=[auth])
    def download(digest:str):
        item=release(root)
        if not item or not SHA.fullmatch(digest) or item[0]["sha256"]!=digest:
            raise HTTPException(404,"Release unavailable")
        return FileResponse(item[1],media_type="application/vnd.android.package-archive",filename="LAIN.apk")
