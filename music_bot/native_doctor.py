"""Read-only local operational check. No credentials, network or migrations."""
from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import sqlite3
from contextlib import closing
from pathlib import Path


def inspect(root: Path, *, integrity=False):
    root=root.resolve()
    result={"ok":False,"database_present":False}
    path=root/"music.db"
    if not path.is_file():
        result["error"]="database_missing"
        return result
    result["database_present"]=True
    try:
        with closing(sqlite3.connect(path.as_uri()+"?mode=ro",uri=True,timeout=5)) as con:
            tables={r[0] for r in con.execute("SELECT name FROM sqlite_master WHERE type='table'")}
            if not {"tracks","native_audio","native_sessions"}.issubset(tables):
                result["error"]="native_schema_missing"
                return result
            total=con.execute("SELECT COUNT(*) FROM tracks").fetchone()[0]
            valid=0
            linked=0
            unique=set()
            for tid,sha,size in con.execute("SELECT track_id,sha256,size FROM native_audio"):
                linked+=1
                if not re.fullmatch(r"[a-f0-9]{64}",sha):
                    continue
                audio=root/"audio"/sha
                try:
                    if audio.is_file() and not audio.is_symlink() and audio.stat().st_size==size:
                        valid+=1
                        unique.add(sha)
                except OSError:
                    pass
            result.update(tracks=total,playable=valid,unavailable=total-valid,
                          missing_or_invalid_assets=linked-valid,unique_audio=len(unique),
                          free_mib=shutil.disk_usage(root).free//(1024**2))
            if "native_prefetch_jobs" in tables:
                result["prefetch_jobs"]={state:count for state,count in con.execute(
                    "SELECT state,COUNT(*) FROM native_prefetch_jobs GROUP BY state")}
            if "native_embedding_model" in tables:
                result["neural_active"]=bool(con.execute(
                    "SELECT 1 FROM native_embedding_model LIMIT 1").fetchone())
            if integrity:
                result["sqlite_integrity_ok"]=con.execute("PRAGMA quick_check").fetchone()[0]=="ok"
            result["ok"]=(linked==valid and (root/"audio").is_dir()
                          and result.get("sqlite_integrity_ok",True))
        return result
    except (OSError,sqlite3.Error,ValueError,TypeError):
        result["error"]="storage_unavailable"
        return result


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root",type=Path,default=Path(os.environ.get("LAIN_DATA_DIR","data/standalone")))
    parser.add_argument("--integrity",action="store_true")
    parser.add_argument("--require-audio",action="store_true")
    args=parser.parse_args()
    result=inspect(args.root,integrity=args.integrity)
    if args.require_audio and not result.get("playable"):
        result["ok"]=False
        result["error"]="no_playable_audio"
    print(json.dumps(result,ensure_ascii=False))
    raise SystemExit(0 if result["ok"] else 1)


if __name__=="__main__":
    main()
