from fastapi.testclient import TestClient

from music_bot.native_api import create_app
from music_bot.native_doctor import inspect
from music_bot.native_storage import NativeStorage
from music_bot.storage import Library


def test_doctor_is_read_only_and_distinguishes_unmigrated_audio(tmp_path):
    root=tmp_path/"lain"
    assert not inspect(root)["ok"]
    assert not root.exists()
    db=Library(root/"music.db")
    assert inspect(root)["error"]=="native_schema_missing"
    store=NativeStorage(db,root/"audio")
    db.add_track("telegram-file","legacy","Legacy","Band")
    f=tmp_path/"test.mp3"
    f.write_bytes(b"ID3"+b"x"*100)
    tid=store.import_file(f,title="Song",artist="Band")
    result=inspect(root,integrity=True)
    assert result["ok"] and result["tracks"]==2
    assert result["playable"]==1 and result["unavailable"]==1
    assert "telegram-file" not in str(result)
    store.audio(tid)[0].unlink()
    result=inspect(root)
    assert not result["ok"] and result["missing_or_invalid_assets"]==1


def test_health_checks_database_without_recreating_it(tmp_path):
    with TestClient(create_app(tmp_path)) as client:
        assert client.get("/healthz").json()=={"ok":True}
        (tmp_path/"music.db").unlink()
        assert client.get("/healthz").status_code==503
        assert not (tmp_path/"music.db").exists()
