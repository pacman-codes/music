import asyncio
from contextlib import asynccontextmanager

import httpx
import pytest
from fastapi.testclient import TestClient

from music_bot import native_jamendo as jamendo
from music_bot.importer import MediaImportError
from music_bot.native_api import create_app
from music_bot.native_prefetch import Prefetch
from music_bot.native_storage import NativeStorage
from music_bot.storage import Library


def raw(ident="123", allowed=True):
    return {"id":ident,"name":"Song","artist_name":"Artist","duration":180,
            "license_ccurl":"http://creativecommons.org/licenses/by-nc/3.0/",
            "audiodownload_allowed":allowed,
            "audiodownload":f"https://prod-1.storage.jamendo.com/download/track/{ident}/mp32/"}


def response(rows):
    return httpx.Response(200,json={"headers":{"status":"success"},"results":rows})


def test_download_validation():
    assert jamendo.parse_track(raw())["license"]=="https://creativecommons.org/licenses/by-nc/3.0/"
    assert jamendo.parse_track(raw(allowed=False)) is None
    for changes in (
        {"audiodownload_allowed":"true"},
        {"audiodownload":"https://evil.example/download/track/123/mp32/"},
        {"audiodownload":"https://prod-1.storage.jamendo.com/download/track/999/mp32/"},
        {"audiodownload":"https://prod-1.storage.jamendo.com@evil.example/download/track/123/mp32/"},
        {"license_ccurl":"https://evil.example/license"},
    ):
        assert jamendo.parse_track({**raw(),**changes}) is None


def test_provider_filters_results_and_checks_permission_at_transfer(monkeypatch):
    monkeypatch.setenv("LAIN_JAMENDO_CLIENT_ID","fixture-key")
    seen=[]
    audio=b"ID3"+b"x"*100
    def handler(req):
        seen.append(str(req.url))
        if req.url.host=="api.jamendo.com":
            assert req.url.params["client_id"]=="fixture-key"
            if req.url.params.get("id"):
                return response([raw()])
            return response([raw(),raw("234",False)])
        assert "client_id" not in req.url.params
        assert "authorization" not in req.headers
        if req.url.path.startswith("/download/"):
            return httpx.Response(302,headers={"location":"https://storage.jamendo.com/asset"})
        return httpx.Response(200,headers={"content-type":"audio/mpeg"},content=audio)
    async def work():
        async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
            rows=await jamendo.search("Artist","electronic",client=client)
            assert [r["id"] for r in rows]==["123"]
            async with jamendo.download("123",client=client) as (p,row):
                assert p.read_bytes()==audio and row["id"]=="123"
            assert not p.exists()
    asyncio.run(work())
    assert len(seen)==4


def test_no_download_after_revocation_or_untrusted_redirect(monkeypatch):
    monkeypatch.setenv("LAIN_JAMENDO_CLIENT_ID","fixture-key")
    async def work():
        for denied in (True,False):
            visited=[]
            def handler(req):
                visited.append(req.url.host)
                if req.url.host=="api.jamendo.com":return response([raw(allowed=not denied)])
                return httpx.Response(302,headers={"location":"https://127.0.0.1/secret"})
            async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
                with pytest.raises(MediaImportError):
                    async with jamendo.download("123",client=client):pytest.fail("Unexpected file")
            assert visited==(["api.jamendo.com"] if denied else ["api.jamendo.com","prod-1.storage.jamendo.com"])
    asyncio.run(work())


def test_native_provider_queue_and_auth(tmp_path,monkeypatch):
    monkeypatch.delenv("LAIN_JAMENDO_CLIENT_ID",raising=False)
    store=NativeStorage(Library(tmp_path/"music.db"),tmp_path/"audio")
    provider_row=jamendo.parse_track(raw())
    async def lookup(ident):
        assert ident=="123"
        return provider_row
    async def search(q,tag):
        return [provider_row]
    monkeypatch.setattr(jamendo,"lookup",lookup)
    monkeypatch.setattr(jamendo,"search",search)
    @asynccontextmanager
    async def download(ident):
        assert ident=="123"
        path=tmp_path/"fixture.mp3"
        path.write_bytes(b"ID3"+b"x"*100)
        yield path,provider_row
    monkeypatch.setattr(jamendo,"download",download)
    with TestClient(create_app(tmp_path)) as client:
        assert client.get("/v1/providers/jamendo").status_code==401
        code=store.issue_pairing()
        token=client.post("/v1/pair",json={"code":code,"label":"Phone"}).json()["token"]
        h={"Authorization":"Bearer "+token}
        assert not client.get("/v1/providers/jamendo",headers=h).json()["enabled"]
        assert client.get("/v1/providers/jamendo/search",headers=h).status_code==503
        monkeypatch.setenv("LAIN_JAMENDO_CLIENT_ID","fixture-key")
        result=client.get("/v1/providers/jamendo/search",headers=h).json()["results"][0]
        assert result["state"]=="new" and "url" not in result
        assert store.library.all_tracks()==[]
        url="/v1/providers/jamendo/123/prepare"
        assert client.post(url).status_code==401
        first=client.post(url,headers=h).json()
        tid=first["track_id"]
        assert first["state"]=="queued"
        assert client.post(url,headers=h).json()["track_id"]==tid
        assert len(store.library.all_tracks())==1
        assert not store.audio(tid)
        prefetch=Prefetch(store)
        assert tid in prefetch.approved_ids()
        assert asyncio.run(prefetch.run_one())
        assert store.audio(tid)
        result=client.get("/v1/providers/jamendo",headers=h).json()["results"][0]
        assert result["state"]=="ready" and result["track_id"]==tid
        assert result["license"]==provider_row["license"]
        assert client.get(f"/v1/tracks/{tid}/audio",headers=h).status_code==200
        assert client.get("/v1/wave",headers=h).json()["results"][0]["id"]==tid
        assert client.post(url,headers=h).json()["state"]=="ready"
        assert not asyncio.run(prefetch.run_one())
