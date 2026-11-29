"""Provider-specific listening sessions, idempotent and isolated from local IDs."""
from typing import Literal
from music_bot.audius_genres import AudiusGenre
from fastapi import HTTPException
from pydantic import BaseModel, Field
from music_bot.recommend import artist_key

MAX_SESSIONS = 50000


class AudiusPlayback(BaseModel):
    play_id: str = Field(pattern=r"^[a-f0-9]{32}$")
    provider_id: str = Field(pattern=r"^[A-Za-z0-9]{1,32}$")
    title: str = Field(min_length=1,max_length=250)
    artist: str = Field(min_length=1,max_length=250)
    genre: AudiusGenre
    event: Literal["start","progress","skip","complete","stop"]
    listened_ms: int = Field(ge=2000,le=86400000,strict=True)
    duration_ms: int | None = Field(default=None,gt=0,le=86400000,strict=True)


def init_playback(db):
    with db.con() as con:
        con.execute("""CREATE TABLE IF NOT EXISTS native_audius_playback(
            device_id TEXT NOT NULL,play_id TEXT NOT NULL,provider_id TEXT NOT NULL,title TEXT NOT NULL,
            artist TEXT NOT NULL,genre TEXT NOT NULL,listened_ms INTEGER NOT NULL,
            duration_ms INTEGER,outcome TEXT,created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,PRIMARY KEY(device_id,play_id))""")
        con.execute("CREATE INDEX IF NOT EXISTS native_audius_playback_date ON native_audius_playback(created_at)")


def record(db, device, p):
    if not p.title.strip() or not p.artist.strip():
        raise HTTPException(422,"Invalid track metadata")
    terminal=p.event if p.event in ("skip","complete","stop") else None
    with db.con() as con:
        con.execute("BEGIN IMMEDIATE")
        old=con.execute("SELECT provider_id,outcome FROM native_audius_playback WHERE device_id=? AND play_id=?",(device,p.play_id)).fetchone()
        if old is not None and old[0]!=p.provider_id:
            raise HTTPException(409,"Playback ID collision")
        if old is not None and old[1] is not None:
            return {"ok":True}
        if old is None and con.execute("SELECT COUNT(*) FROM native_audius_playback").fetchone()[0]>=MAX_SESSIONS:
            raise HTTPException(507,"Playback history limit reached")
        con.execute("""INSERT INTO native_audius_playback
          (device_id,play_id,provider_id,title,artist,genre,listened_ms,duration_ms,outcome)
          VALUES(?,?,?,?,?,?,?,?,?) ON CONFLICT(device_id,play_id) DO UPDATE SET
          listened_ms=MAX(listened_ms,excluded.listened_ms),
          duration_ms=COALESCE(duration_ms,excluded.duration_ms),
          outcome=COALESCE(outcome,excluded.outcome)""",
          (device,p.play_id,p.provider_id,p.title.strip(),p.artist.strip(),p.genre,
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
        return r["outcome"]=="skip" and r["duration_ms"] is not None and r["listened_ms"]<min(30000,r["duration_ms"]*.25)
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

    @app.post("/v1/audius/playback")
    def playback(payload: AudiusPlayback, device: str=auth):
        return record(db,device,payload)

    @app.get("/v1/audius/listening-summary",dependencies=[auth])
    def listening_summary(period: Literal["7","30","365","all"]="30"):
        return summary(db,None if period=="all" else int(period))

    @app.get("/v1/listening-summary/all-sources",dependencies=[auth])
    def all_sources(period: Literal["7","30","365","all"]="30"):
        return combined_summary(db,None if period=="all" else int(period))


def combined_summary(db, days):
    """Aggregate before limiting rankings, keeping source-native identities."""
    where=" WHERE started_at>=datetime('now',?)" if days else ""
    args=(f"-{days} days",) if days else ()
    cte="""WITH combined AS (
      SELECT 'local:'||p.track_id AS id,'local' AS source,t.title,t.artist,
        p.listened_ms,p.duration_ms,p.outcome,p.started_at
      FROM native_plays p JOIN tracks t ON t.id=p.track_id
      UNION ALL
      SELECT 'audius:'||provider_id,'audius',title,artist,listened_ms,duration_ms,outcome,created_at
      FROM native_audius_playback
    ), selected AS (SELECT * FROM combined"""+where+") "
    with db.con() as con:
        totals=dict(con.execute(cte+"""SELECT COUNT(*) AS sessions,COALESCE(SUM(listened_ms),0) AS listened_ms,
          COUNT(DISTINCT id) AS unique_tracks,COUNT(DISTINCT lower(trim(artist))) AS unique_artists,
          COALESCE(SUM(CASE WHEN outcome='complete' AND duration_ms>0 AND listened_ms>=duration_ms*.8 THEN 1 ELSE 0 END),0) AS substantial_completions,
          COALESCE(SUM(CASE WHEN outcome='skip' AND duration_ms>0 AND listened_ms<min(30000,duration_ms*.25) THEN 1 ELSE 0 END),0) AS early_skips
          FROM selected""",args).fetchone())
        tracks=[dict(r) for r in con.execute(cte+"""SELECT id,source,MIN(title) AS title,MIN(artist) AS artist,
          SUM(listened_ms) AS listened_ms,COUNT(*) AS sessions FROM selected
          GROUP BY id,source ORDER BY listened_ms DESC,id LIMIT 10""",args)]
        artists=[dict(r) for r in con.execute(cte+"""SELECT MIN(artist) AS artist,SUM(listened_ms) AS listened_ms,
          COUNT(*) AS sessions FROM selected GROUP BY lower(trim(artist)) ORDER BY listened_ms DESC,artist LIMIT 10""",args)]
        daily=[dict(r) for r in con.execute(cte+"""SELECT date(started_at) AS day,SUM(listened_ms) AS listened_ms,
          COUNT(*) AS sessions FROM selected GROUP BY day ORDER BY day DESC LIMIT 365""",args)]
        sources={r["source"]:{"sessions":r["sessions"],"listened_ms":r["listened_ms"]} for r in con.execute(cte+
          "SELECT source,COUNT(*) AS sessions,SUM(listened_ms) AS listened_ms FROM selected GROUP BY source",args)}
    return {**totals,"period_days":days,"date_basis":"first_report_received_utc","sources":sources,
            "top_tracks":tracks,"top_artists":artists,"daily":list(reversed(daily))}
