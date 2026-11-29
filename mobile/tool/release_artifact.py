"""Verify a signed APK with Android SDK tools and produce release metadata."""
import argparse
import hashlib
import json
import re
import subprocess
from pathlib import Path


def build_manifest(apk, signer_tool, version, code, expected, notes):
    apk, signer_tool = Path(apk), Path(signer_tool)
    expected=expected.replace(":","").lower()
    if not re.fullmatch(r"[a-f0-9]{64}",expected):
        raise ValueError("Invalid trusted certificate fingerprint")
    if not re.fullmatch(r"[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}",version) or not 1<=code<=2100000000 or len(notes)>2000:
        raise ValueError("Invalid release metadata")
    size=apk.stat().st_size
    if not 0<size<=200*1024**2:
        raise ValueError("Invalid APK size")
    output=subprocess.run([str(signer_tool),"verify","--verbose","--print-certs",str(apk)],
        check=True,capture_output=True,text=True,timeout=60).stdout
    certs=re.findall(r"^Signer #[0-9]+ certificate SHA-256 digest: ([a-fA-F0-9]{64})\s*$",output,re.M)
    if [c.lower() for c in certs]!=[expected]:
        raise ValueError("APK signing certificate differs from trusted fingerprint")
    aapt=signer_tool.with_name("aapt.exe" if signer_tool.suffix==".bat" else "aapt")
    badging=subprocess.run([str(aapt),"dump","badging",str(apk)],check=True,capture_output=True,text=True,timeout=30).stdout
    identity=re.search(r"^package: name='([^']+)' versionCode='([^']+)' versionName='([^']+)'",badging,re.M)
    if not identity or identity.groups()!=("ink.soodoo.lain",str(code),version):
        raise ValueError("APK identity/version mismatch")
    with apk.open("rb") as f:digest=hashlib.file_digest(f,"sha256").hexdigest()
    return dict(package="ink.soodoo.lain",version=version,version_code=code,size=size,
                sha256=digest,signer_sha256=expected,notes=notes)


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--apk",required=True,type=Path)
    p.add_argument("--apksigner",required=True,type=Path)
    p.add_argument("--version",required=True)
    p.add_argument("--version-code",required=True,type=int)
    p.add_argument("--certificate",required=True)
    p.add_argument("--notes",default="")
    p.add_argument("--output",required=True,type=Path)
    a=p.parse_args()
    data=build_manifest(a.apk,a.apksigner,a.version,a.version_code,a.certificate,a.notes)
    a.output.write_text(json.dumps(data,ensure_ascii=False)+"\n",encoding="utf-8")
    print("APK_RELEASE_VERIFIED",data["version_code"],data["signer_sha256"])


if __name__=="__main__":
    main()
