from fastapi.testclient import TestClient
from music_bot.native_api import create_app
from music_bot.native_storage import NativeStorage
from music_bot.storage import Library


def test_unified_reactions_sources_and_editing(tmp_path):
    db=Library(tmp_path/"music.db")
    store=NativeStorage(db,tmp_path/"audio")
    path=tmp_path/"test.mp3"
    path.write_bytes(b"ID3"+b"x"*100)
    tid=store.import_file(path,title="Local",artist="Artist")
    db.set_track_verdict(tid,"add")
    with TestClient(create_app(tmp_path)) as client:
        endpoint="/v1/collections/reactions"
        assert client.get(endpoint).status_code==401
        token=client.post("/v1/pair",json={"code":store.issue_pairing(),"label":"Phone"}).json()["token"]
        h={"Authorization":"Bearer "+token}
        assert client.put("/v1/audius/reactions/"+str(tid),headers=h,json={
            "title":"Online","artist":"Artist","genre":"Jungle","status":"add"}).status_code==200
        totals=client.get(endpoint,headers=h).json()["results"]
        assert totals[0]=={"status":"add","count":2,"sources":{"audius":1,"local":1}}
        rows=client.get(endpoint+"/add",headers=h).json()["results"]
        assert len(rows)==2
        local=next(r for r in rows if r["source"]=="local")
        online=next(r for r in rows if r["source"]=="audius")
        assert local["track"]["id"]==tid and local["track"]["playable"]
        assert online["provider_id"]==str(tid) and online["track"] is None
        assert client.get(endpoint+"/add",headers=h,params={"source":"audius"}).json()["results"]==[online]
        assert client.get(endpoint+"/add",headers=h,params={"source":"unknown"}).status_code==422
        assert client.put(f"/v1/tracks/{tid}/reaction",headers=h,json={"status":"later"}).status_code==200
        assert client.get(endpoint+"/add",headers=h).json()["results"]==[online]
        assert client.get(endpoint+"/later",headers=h).json()["results"][0]["track"]["id"]==tid
