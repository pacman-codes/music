import hashlib
import math

import pytest
from fastapi.testclient import TestClient

from music_bot.native_api import create_app
from music_bot.native_embeddings import Embeddings, normalized, cosine, verify_model
from music_bot.native_embedding_worker import run
from music_bot.native_storage import NativeStorage
from music_bot.storage import Library


def vec(x,y=0):
    return [x,y]+[0]*198


def assets(tmp_path):
    store=NativeStorage(Library(tmp_path/"music.db"),tmp_path/"audio")
    tracks=[]
    for i in range(4):
        path=tmp_path/f"{i}.mp3"
        path.write_bytes(b"ID3"+bytes([i])*100)
        tid=store.import_file(path,title=f"Track {i}",artist=f"Artist {i}")
        tracks.append((tid,store.audio(tid)[0].name))
    return store,tracks


def test_vectors_and_model_identity(tmp_path):
    store,tracks=assets(tmp_path)
    a,b,c,d=tracks
    e=Embeddings(store)
    assert e.status(a[0])["state"]=="disabled"
    assert e.affinity()=={}
    model="a"*64
    e.activate(model)
    for (tid,sha),v in zip(tracks,[vec(1),vec(1,.1),vec(0,1),vec(-1)]):
        e.put(sha,model,v)
    assert e.status(a[0])["state"]=="ready"
    assert [tid for tid,_ in e.similar(a[0])]==[b[0],c[0],d[0]]
    store.library.set_rating(a[0],9)
    assert e.affinity()[b[0]]>.95
    assert e.affinity()[d[0]]==0
    store.library.set_track_verdict(b[0],"never")
    assert b[0] not in e.affinity()
    assert b[0] not in dict(e.similar(a[0]))
    with pytest.raises(ValueError):e.put(a[1],model,vec(float("nan")))
    with pytest.raises(ValueError):normalized(vec(0))
    with pytest.raises(ValueError):normalized([1]*199)
    assert cosine(normalized(vec(1)),normalized(vec(-1)))==-1
    e.activate("b"*64)
    assert e.status(a[0])["state"]=="pending"
    assert e.similar(a[0])==[]
    e.activate(model)
    assert e.status(a[0])["state"]=="ready"
    e.deactivate()
    assert e.rows()=={}


def test_worker_verified_model_and_priority(tmp_path):
    store,tracks=assets(tmp_path)
    a,b,c,d=tracks
    model=tmp_path/"model.pb"
    model.write_bytes(b"fixture, not real model")
    digest=hashlib.sha256(model.read_bytes()).hexdigest()
    e=Embeddings(store)
    with pytest.raises(ValueError):verify_model(model,"0"*64)
    e.activate(digest)
    e.request([a[0]])
    seen=[]
    def extractor(path,model):
        seen.append(path.name)
        return vec(1)
    run(tmp_path,model,digest,once=True,extractor=extractor)
    assert seen==[a[1]]
    assert e.status(a[0])["state"]=="ready"
    run(tmp_path,model,digest,once=True,extractor=extractor)
    assert len(seen)==2 and seen[0]!=seen[1]


def test_neural_api_fallback_and_auth(tmp_path):
    store,tracks=assets(tmp_path)
    a,b,c,d=tracks
    e=Embeddings(store)
    e.activate("c"*64)
    e.put(a[1],"c"*64,vec(1))
    e.put(b[1],"c"*64,vec(1,.1))
    with TestClient(create_app(tmp_path)) as client:
        path=f"/v1/tracks/{a[0]}"
        assert client.get(path+"/similar").status_code==401
        code=store.issue_pairing()
        token=client.post("/v1/pair",json={"code":code,"label":"Phone"}).json()["token"]
        h={"Authorization":"Bearer "+token}
        assert client.get(path+"/analysis",headers=h).json()["neural"]["state"]=="ready"
        result=client.get(path+"/similar",headers=h).json()
        assert result["method"]=="musicnn_cosine_v1"
        assert [x["id"] for x in result["results"]]==[b[0]]
        e.deactivate()
        assert client.get(path+"/similar",headers=h).json()["method"]=="acoustic_descriptors_v1"


def test_personal_neural_shelf_negative_seeds_and_explicit_rejections(tmp_path):
    store,tracks=assets(tmp_path)
    a,b,c,d=tracks
    e=Embeddings(store)
    assert e.personal()["state"]=="disabled"
    model="d"*64
    e.activate(model)
    assert e.personal()["state"]=="needs_analysis"
    for (_,sha),v in zip(tracks,[vec(1),vec(1,.1),vec(1,.4),vec(0,1)]):
        e.put(sha,model,v)
    assert e.personal()["state"]=="needs_feedback"
    store.library.set_track_verdict(a[0],"add")
    base=e.affinity()[c[0]]
    store.library.set_track_verdict(b[0],"never")
    profile=e.personal()
    assert profile["state"]=="ready"
    assert profile["positive_seeds"]==1
    assert profile["negative_seeds"]==1
    assert e.affinity()[c[0]]<base
    assert [r["id"] for r in profile["results"]]==[c[0]]
    assert profile["results"][0]["seed_id"]==a[0]
    with TestClient(create_app(tmp_path)) as client:
        path="/v1/neural/for-you"
        assert client.get(path).status_code==401
        code=store.issue_pairing()
        token=client.post("/v1/pair",json={"code":code,"label":"Phone"}).json()["token"]
        h={"Authorization":"Bearer "+token}
        result=client.get(path,headers=h).json()
        assert result["method"]=="musicnn_taste_v1"
        assert result["results"][0]["seed_title"]=="Track 0"
        assert result["results"][0]["id"]==c[0]
