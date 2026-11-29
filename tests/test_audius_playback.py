from music_bot.storage import Library
from music_bot.native_playback import NativePlayback
from music_bot.native_audius_playback import AudiusPlayback,init_playback,record,combined_summary,recent_signals
from music_bot.audius_recommend import rank_candidates
from fastapi import HTTPException
import pytest


def test_audius_reports_idempotency_and_combined_summary(tmp_path):
    db=Library(tmp_path/"music.db")
    NativePlayback(db)
    init_playback(db)
    payload=dict(play_id="a"*32,provider_id="abc",title="Track",artist="Artist",
                 genre="Jungle",event="progress",listened_ms=10000,duration_ms=100000)
    def send(device="device",**updates):
        return record(db,device,AudiusPlayback(**{**payload,**updates}))
    send()
    send()
    send(listened_ms=90000,event="complete")
    send(listened_ms=100000,event="progress")
    send(device="other",listened_ms=5000,event="skip")
    with pytest.raises(HTTPException) as e:
        send(provider_id="xyz")
    assert e.value.status_code==409
    summary=combined_summary(db,30)
    assert summary["sessions"]==2
    assert summary["listened_ms"]==95000
    assert summary["unique_tracks"]==1
    assert summary["substantial_completions"]==1
    assert summary["early_skips"]==1
    assert summary["sources"]["audius"]["sessions"]==2
    assert summary["top_tracks"][0]["id"]=="audius:abc"
    assert len(recent_signals(db))==2


def test_recent_listening_influences_unrated_candidates():
    rows=[dict(id="other",title="Other",artist="Other",genre="Jungle"),
          dict(id="new",title="New",artist="Preferred",genre="Jungle")]
    played=[dict(id="old",artist="Preferred",genre="Jungle",listened_ms=90000,
                 duration_ms=100000,outcome="complete")]
    ranked=rank_candidates(rows,[],{},played)
    assert ranked["results"][0]["id"]=="new"
    assert "positive_listening" in ranked["results"][0]["reasons"]
    assert rank_candidates(rows,[{**rows[1],"status":"never"}],{},played)["results"][0]["id"]=="other"
