import importlib.util
import json
from pathlib import Path
import subprocess

spec=importlib.util.spec_from_file_location("migration_inventory",Path(__file__).resolve().parents[1]/"mobile/tool/android_migration_inventory.py")
mod=importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)


def test_inventory_omits_credentials_and_raw_reports():
    directory="lain-"+"a"*32
    def run(*args):
        if args[:2]==("shell","dumpsys"):
            return "versionCode=1\n versionName=0.1.0\n"
        if args[:2]==("shell","run-as"):
            return directory+"\n../unsafe\n"
        assert args[-1].startswith("files/"+directory+"/")
        data={"downloads.json":{"downloads":[{"id":1,"title":"Track","artist":"Artist","token":"secret"},{"id":1}],"quality":"original","token":"secret"},
              "queue.json":{"version":1,"tracks":[{}],"index":0,"position_ms":42,"token":"secret"},
              "playback-outbox.json":[{"token":"secret"}]}
        return json.dumps(data[args[-1].split("/")[-1]])
    result=mod.inventory(run)
    assert result["private_data_readable"]
    p=result["profiles"][0]
    assert p["downloads"]==[{"id":1,"title":"Track","artist":"Artist"}]
    assert p["pending_report_count"]==1 and p["queue"]["count"]==1
    assert "secret" not in json.dumps(result)


def test_inventory_non_debuggable():
    def run(*args):
        if args[:2]==("shell","dumpsys"):return "versionCode=2\n versionName=0.2.0"
        raise subprocess.CalledProcessError(1,args)
    result=mod.inventory(run)
    assert not result["private_data_readable"] and result["warnings"]
