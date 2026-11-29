"""Read-only inventory of LAIN debug-app data, using ADB platform-tools alone.

This is not a full backup. No credentials, APK private keys, raw playback
outbox, or audio files are exported. No commands install or remove anything.
"""
import argparse
import json
import re
import subprocess
from pathlib import Path

PACKAGE = "ink.soodoo.lain"
MAX_JSON = 2 * 1024 * 1024
SAFE_DIR = re.compile(r"lain-[a-f0-9]{32}\Z")


def inventory(run):
    info=run("shell","dumpsys","package",PACKAGE)
    code=re.search(r"\bversionCode=(\d+)",info)
    name=re.search(r"^\s*versionName=(.+)$",info,re.M)
    if not code:
        raise ValueError("LAIN is not installed or device is not authorized")
    result={"version_code":int(code[1]),"version_name":name[1].strip() if name else None,
            "private_data_readable":False,"profiles":[],"warnings":[]}
    try:
        directories=run("shell","run-as",PACKAGE,"ls","files").splitlines()
    except (OSError,ValueError,subprocess.SubprocessError):
        result["warnings"].append("Private data is inaccessible (run-as requires a debuggable app).")
        return result
    result["private_data_readable"]=True

    def read_json(directory,filename):
        path=f"files/{directory}/{filename}"
        try:
            raw=run("exec-out","run-as",PACKAGE,"head","-c",str(MAX_JSON+1),path)
            if len(raw.encode("utf-8"))>MAX_JSON:
                raise ValueError("File too large")
            return json.loads(raw)
        except (OSError,ValueError,subprocess.SubprocessError):
            return None

    for directory in sorted(set(d.strip() for d in directories if SAFE_DIR.fullmatch(d.strip())))[:20]:
        raw=read_json(directory,"downloads.json")
        queue=read_json(directory,"queue.json")
        outbox=read_json(directory,"playback-outbox.json")
        profile={"downloads_index_readable":isinstance(raw,dict),"downloads":[],
                 "storage_settings":{},"queue":None,"pending_report_count":None}
        if isinstance(raw,dict):
            for key,allowed in (("cache_mib",[256,512,1024,2048,4096]),
                                ("offline_gib",[1,5,10,20]),("warm_count",[0,1,3,5]),
                                ("quality",["original","economy"])):
                if raw.get(key) in allowed:
                    profile["storage_settings"][key]=raw[key]
            tracks=raw.get("downloads")
            if isinstance(tracks,list):
                seen=set()
                for row in tracks[:2000]:
                    if not isinstance(row,dict):continue
                    ident=row.get("id")
                    if type(ident) is not int or ident<=0 or ident in seen:continue
                    seen.add(ident)
                    profile["downloads"].append({"id":ident,
                        "title":str(row.get("title",""))[:250],"artist":str(row.get("artist",""))[:250]})
        if isinstance(queue,dict) and queue.get("version") in (1,2):
            rows=queue.get("tracks",queue.get("entries"))
            profile["queue"]={"version":queue["version"],
                "count":len(rows) if isinstance(rows,list) else None,
                "position_ms":queue.get("position_ms") if type(queue.get("position_ms")) is int else None,
                "index":queue.get("index") if type(queue.get("index")) is int else None}
        if isinstance(outbox,list):
            profile["pending_report_count"]=len(outbox)
        result["profiles"].append(profile)
    if not result["profiles"]:
        result["warnings"].append("No recognized durable LAIN directories found.")
    return result


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--adb",default="adb")
    parser.add_argument("--serial")
    parser.add_argument("--output",type=Path,required=True)
    a=parser.parse_args()
    if a.output.exists():raise SystemExit("Output already exists; choose a new path.")
    prefix=[a.adb]+(["-s",a.serial] if a.serial else [])
    def run(*args):
        process=subprocess.run([*prefix,*args],capture_output=True,check=True,timeout=20)
        if len(process.stdout)>MAX_JSON+4096:raise ValueError("ADB output exceeds limit")
        return process.stdout.decode("utf-8",errors="strict")
    result=inventory(run)
    with a.output.open("x",encoding="utf-8") as f:
        json.dump(result,f,ensure_ascii=False,indent=2)
    print("LAIN_INVENTORY_SAVED",a.output)
    print("PRIVATE_DATA_READABLE",result["private_data_readable"])
    print("DOWNLOADS_INDEXED",sum(len(p["downloads"]) for p in result["profiles"]))
    print("This inventory is not a full backup. Do not uninstall based on it alone.")


if __name__=="__main__":
    main()
