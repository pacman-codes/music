import hashlib
import json

import pytest
from fastapi.testclient import TestClient
from music_bot.native_api import create_app
from music_bot.native_storage import NativeStorage
from music_bot.storage import Library
from music_bot.native_update_publish import publish
from music_bot.native_updates import release


def artifact(tmp_path,code,content):
    apk=tmp_path/"LAIN.apk"
    apk.write_bytes(content)
    manifest=tmp_path/"android.json"
    manifest.write_text(json.dumps(dict(package="ink.soodoo.lain",version="0.2.0",
      version_code=code,size=len(content),sha256=hashlib.sha256(content).hexdigest(),signer_sha256="a"*64,notes="Test")))
    return manifest,apk


def test_publish_authentication_and_monotonic_version(tmp_path):
    root=tmp_path/"data"
    root.mkdir()
    store=NativeStorage(Library(root/"music.db"),root/"audio")
    m,a=artifact(tmp_path,2,b"fixture APK")
    result=publish(root,m,a)
    digest=result["sha256"]
    with TestClient(create_app(root)) as client:
        endpoint="/v1/app/android/update"
        download="/v1/app/android/apk/"+digest
        assert client.get(endpoint).status_code==401
        assert client.get(download).status_code==401
        token=client.post("/v1/pair",json={"code":store.issue_pairing(),"label":"Phone"}).json()["token"]
        h={"Authorization":"Bearer "+token}
        assert client.get(endpoint,headers=h).json()["release"]["version_code"]==2
        response=client.get(download,headers=h)
        assert response.content==b"fixture APK"
        assert response.headers["content-type"]=="application/vnd.android.package-archive"
        assert client.get("/v1/app/android/apk/"+"f"*64,headers=h).status_code==404
        with pytest.raises(ValueError):publish(root,m,a)
        m,a=artifact(tmp_path,3,b"new fixture")
        a.write_bytes(b"bad fixture")
        with pytest.raises(ValueError):publish(root,m,a)
        assert release(root)[0]["version_code"]==2
        m,a=artifact(tmp_path,3,b"new fixture")
        changed=json.loads(m.read_text())
        m.write_text(json.dumps({**changed,"signer_sha256":"b"*64}))
        with pytest.raises(ValueError,match="Signing certificate changed"):publish(root,m,a)
        m.write_text(json.dumps(changed))
        publish(root,m,a)
        assert client.get(download,headers=h).status_code==404
        assert client.get(endpoint,headers=h).json()["release"]["version_code"]==3
        assert not (root/"updates"/(digest+".apk")).exists()
