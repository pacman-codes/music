from fastapi.testclient import TestClient

from music_bot.native_api import create_app
from music_bot.native_storage import NativeStorage
from music_bot.storage import Library


def test_audius_reactions_are_private_durable_and_not_local_audio(tmp_path):
    store=NativeStorage(Library(tmp_path/"music.db"),tmp_path/"audio")
    payload={"title":"Track","artist":"Artist","genre":"Jungle","status":"add"}
    url="/v1/audius/reactions"
    with TestClient(create_app(tmp_path)) as client:
        assert client.get(url).status_code==401
        assert client.post("/v1/audius/recommend",json={"candidates":[]}).status_code==401
        assert client.put(url+"/abc",json=payload).status_code==401
        first=client.post("/v1/pair",json={"code":store.issue_pairing(),"label":"Android"}).json()
        second=client.post("/v1/pair",json={"code":store.issue_pairing(),"label":"Other device"}).json()
        h={"Authorization":"Bearer "+first["token"]}
        h2={"Authorization":"Bearer "+second["token"]}
        assert client.put(url+"/abc",headers=h,json=payload).status_code==200
        assert client.get(url,headers=h2).json()["results"][0]["status"]=="add"
        candidates=[{"id":"new","title":"New","artist":"Artist","genre":"Jungle"}]
        ranked=client.post("/v1/audius/recommend",headers=h2,json={"candidates":candidates})
        assert ranked.status_code==200
        assert ranked.json()["results"][0]["id"]=="new"
        assert "positive_artist_reactions" in ranked.json()["results"][0]["reasons"]
        assert client.post("/v1/audius/recommend",headers=h,json={"candidates":candidates*81}).status_code==422
        assert client.get(url,params={"genre":"Dubstep"},headers=h).json()["results"]==[]
        assert len(client.get(url,params={"ids":"abc,xyz,abc"},headers=h).json()["results"])==1
        assert client.get(url,params={"ids":"xyz"},headers=h).json()["results"]==[]
        assert client.get(url,params={"ids":"abc,bad-id"},headers=h).status_code==422
        assert client.put(url+"/abc",headers=h,json={**payload,"status":"never"}).status_code==200
        assert client.put(url+"/bad-id",headers=h,json=payload).status_code==422
        assert client.put(url+"/abc",headers=h,json={**payload,"status":"bad"}).status_code==422
        assert client.put(url+"/def",headers=h,json={**payload,"artist":" "}).status_code==422
        report={"play_id":"a"*32,"provider_id":"abc","title":"Track","artist":"Artist",
                "genre":"Jungle","event":"complete","listened_ms":90000,"duration_ms":100000}
        assert client.post("/v1/audius/playback",json=report).status_code==401
        assert client.get("/v1/listening-summary/all-sources").status_code==401
        assert client.post("/v1/audius/playback",headers=h,json=report).status_code==200
        assert client.post("/v1/audius/playback",headers=h,json=report).status_code==200
        assert client.get("/v1/listening-summary/all-sources",headers=h2).json()["listened_ms"]==90000
        assert client.get("/v1/listening-summary",headers=h2).json()["listened_ms"]==0
        assert store.library.all_tracks()==[]
        assert store.available_ids()==set()
    with TestClient(create_app(tmp_path)) as client:
        rows=client.get(url,headers=h2).json()["results"]
        assert len(rows)==1 and rows[0]["status"]=="never"
        assert client.delete(url+"/abc",headers=h2).status_code==200
        assert client.get(url,headers=h).json()["results"]==[]
        assert store.library.all_tracks()==[]


def test_additional_music_genres_in_search_reactions_and_playback(tmp_path):
    store=NativeStorage(Library(tmp_path/"music.db"),tmp_path/"audio")
    with TestClient(create_app(tmp_path)) as client:
        token=client.post("/v1/pair",json={"code":store.issue_pairing(),"label":"Phone"}).json()["token"]
        h={"Authorization":"Bearer "+token}
        row={"id":"abc","title":"Track","artist":"Artist","genre":"Hip-Hop/Rap"}
        assert client.put("/v1/audius/reactions/abc",headers=h,json={**row,"status":"add"}).status_code==200
        assert client.get("/v1/audius/reactions",headers=h,params={"genre":"Hip-Hop/Rap"}).json()["results"][0]["id"]=="abc"
        assert client.post("/v1/audius/recommend",headers=h,json={"candidates":[row]}).status_code==200
        report={**row,"provider_id":"abc","play_id":"b"*32,"event":"complete","listened_ms":90000,"duration_ms":100000}
        assert client.post("/v1/audius/playback",headers=h,json=report).status_code==200
        assert client.put("/v1/audius/reactions/def",headers=h,json={**row,"genre":"Podcasts","status":"add"}).status_code==422
