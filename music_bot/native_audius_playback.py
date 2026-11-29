"""Provider-specific listening sessions, idempotent and isolated from local IDs."""
from typing import Literal
from fastapi import HTTPException
from pydantic import BaseModel, Field
from music_bot.recommend import artist_key

MAX_SESSIONS = 50000


class AudiusPlayback(BaseModel):
    play_id: str = Field(pattern=r"^[a-f0-9]{32}$")
    provider_id: str = Field(pattern=r"^[A-Za-z0-9]{1,32}$")
    title: str = Field(min_length=1,max_length=250)
    artist: str = Field(min_length=1,max_length=250)
    genre: Literal["Drum & Bass","Jungle","Dubstep","Experimental"]
    event: Literal["start","progress","skip","complete","stop"]
    listened_ms: int = Field(ge=2000,le=86400000,strict=True)
    duration_ms: int | None = Field(default=None,gt=0,le=86400000,strict=True)


def init_playback(db):
    with db.con() as con:
        con.execute("""CREATE TABLE IF NOT EXISTS native_audius_playback(
            play_id TEXT PRIMARY KEY,provider_id TEXT NOT NULL,title TEXT NOT NULL,
            artist TEXT NOT NULL,genre TEXT NOT NULL,listened_ms INTEGER NOT NULL,
            duration_ms INTEGER,outcome TEXT,created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)""")
        con.execute("CREATE INDEX IF NOT EXISTS native_audius_playback_date ON native_audius_playback(created_at)")


def record(db, p):
    if not p.title.strip() or not p.artist.strip():
        raise HTTPException(422,"Invalid track metadata")
    terminal=p.event if p.event in ("skip","complete","stop") else None
    with db.con() as con:
        con.execute("BEGIN IMMEDIATE")
        old=con.execute("SELECT provider_id FROM native_audius_playback WHERE play_id=?",(p.play_id,)).fetchone()
        if old is not None and old[0]!=p.provider_id:
            raise HTTPException(409,"Playback ID collision")
        if old is None and con.execute("SELECT COUNT(*) FROM native_audius_playback").fetchone()[0]>=MAX_SESSIONS:
            raise HTTPException(507,"Playback history limit reached")
        con.execute("""INSERT INTO native_audius_playback
          (play_id,provider_id,title,artist,genre,listened_ms,duration_ms,outcome)
          VALUES(?,?,?,?,?,?,?,?) ON CONFLICT(play_id) DO UPDATE SET
          listened_ms=MAX(listened_ms,excluded.listened_ms),
          duration_ms=COALESCE(duration_ms,excluded.duration_ms),
          outcome=COALESCE(outcome,excluded.outcome)""",
          (p.play_id,p.provider_id,p.title.strip(),p.artist.strip(),p.genre,
           p.listened_ms,p.duration_ms,terminal))
    return {"ok":True}


def summary(db, days):
    with db.con() as con:
        rows=[dict(r) for r in con.execute("""SELECT * FROM native_audius_playback
            WHERE (? IS NULL OR created_at>=datetime('now',?))""",
            (days,None if days is None else f"-{days} days"))]
    def substantial(r):
        return r["outcome"]=="complete" and r["duration_ms"] is not None and r["listened_ms"]*5>=r["duration_ms"]*4
    def early(r):
        return r["outcome"]=="skip" and r["listened_ms"]<15000
    return {"listened_ms":sum(r["listened_ms"] for r in rows),"sessions":len(rows),
            "unique_tracks":len({r["provider_id"] for r in rows}),
            "unique_artists":len({artist_key(r["artist"]) for r in rows}),
            "substantial_completions":sum(map(substantial,rows)),"early_skips":sum(map(early,rows))}


def recent_signals(db):
    with db.con() as con:
        return [dict(r) for r in con.execute("""SELECT provider_id AS id,artist,genre,listened_ms,duration_ms,outcome
            FROM native_audius_playback WHERE created_at>=datetime('now','-30 days')
            ORDER BY created_at DESC,play_id LIMIT 2000""")]


def install_playback(app,db,auth):
    init_playback(db)

    @app.post("/v1/audius/playback",dependencies=[auth])
    def playback(payload: AudiusPlayback):
        return record(db,payload)

    @app.get("/v1/audius/listening-summary",dependencies=[auth])
    def listening_summary(period: Literal["7","30","365","all"]="30"):
        return summary(db,None if period=="all" else int(period))
