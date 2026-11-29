"""Private, provider-specific taste data; never creates local audio records."""
from typing import Literal
from music_bot.audius_genres import AudiusGenre
from fastapi import HTTPException, Query
from pydantic import BaseModel, Field
import re
from music_bot.audius_recommend import rank_candidates
from music_bot.taste_profile import current_context
from music_bot.native_audius_playback import install_playback,recent_signals

GENRES = ("Drum & Bass", "Jungle", "Dubstep", "Experimental")
ID = re.compile(r"[A-Za-z0-9]{1,32}\Z")
MAX_REACTIONS = 10000


class AudiusReaction(BaseModel):
    title: str = Field(min_length=1,max_length=250)
    artist: str = Field(min_length=1,max_length=250)
    genre: AudiusGenre
    status: Literal["add","maybe","never","later","interesting"]


class AudiusCandidate(BaseModel):
    id: str = Field(pattern=r"^[A-Za-z0-9]{1,32}$")
    title: str = Field(min_length=1,max_length=250)
    artist: str = Field(min_length=1,max_length=250)
    genre: AudiusGenre


class AudiusCandidates(BaseModel):
    candidates: list[AudiusCandidate] = Field(min_length=1,max_length=80)


def install_audius_taste(app, db, auth):
    install_playback(app,db,auth)
    with db.con() as con:
        con.execute("""CREATE TABLE IF NOT EXISTS native_audius_reactions(
            provider_id TEXT PRIMARY KEY, title TEXT NOT NULL, artist TEXT NOT NULL,
            genre TEXT NOT NULL, status TEXT NOT NULL,
            updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)""")

    @app.post("/v1/audius/recommend",dependencies=[auth])
    def recommend(payload: AudiusCandidates):
        candidates=[row.model_dump() for row in payload.candidates]
        if any(not ID.fullmatch(row["id"]) or not row["title"].strip() or not row["artist"].strip() for row in candidates):
            raise HTTPException(422,"Invalid candidate metadata")
        with db.con() as con:
            reactions=[dict(row) for row in con.execute(
                "SELECT provider_id AS id,title,artist,genre,status FROM native_audius_reactions")]
        _,_,_,_,prefs=current_context(db)
        return rank_candidates(candidates,reactions,prefs["artist_affinity"],recent_signals(db))

    @app.get("/v1/audius/collections",dependencies=[auth])
    def collections():
        with db.con() as con:
            counts={r[0]:r[1] for r in con.execute(
                "SELECT status,COUNT(*) FROM native_audius_reactions GROUP BY status")}
        return {"results":[{"status":s,"count":counts.get(s,0)}
                            for s in ("add","maybe","later","interesting","never")]}

    @app.get("/v1/audius/collections/{status}",dependencies=[auth])
    def collection(status: Literal["add","maybe","later","interesting","never"],
                   offset: int = Query(0,ge=0,le=MAX_REACTIONS),
                   limit: int = Query(20,ge=1,le=20)):
        with db.con() as con:
            rows=con.execute("""SELECT provider_id AS id,title,artist,genre,status,updated_at
                FROM native_audius_reactions WHERE status=?
                ORDER BY updated_at DESC,provider_id LIMIT ? OFFSET ?""",
                (status,limit+1,offset)).fetchall()
        return {"results":[dict(r) for r in rows[:limit]],"has_more":len(rows)>limit,
                "next_offset":offset+limit if len(rows)>limit else None}

    @app.get("/v1/audius/reactions",dependencies=[auth])
    def reactions(genre: AudiusGenre | None = None,
                  offset: int = Query(0,ge=0,le=MAX_REACTIONS), ids: str | None = Query(None,max_length=659)):
        if ids is not None:
            selected=list(dict.fromkeys(ids.split(",")))
            if len(selected)>20 or any(not ID.fullmatch(x) for x in selected):
                raise HTTPException(422,"Invalid track IDs")
            with db.con() as con:
                marks=",".join("?" for _ in selected)
                rows=con.execute(f"""SELECT provider_id AS id,title,artist,genre,status,updated_at
                    FROM native_audius_reactions WHERE provider_id IN ({marks})""",selected).fetchall()
            return {"results":[dict(row) for row in rows],"has_more":False}
        with db.con() as con:
            rows=con.execute("""SELECT provider_id AS id,title,artist,genre,status,updated_at
                FROM native_audius_reactions WHERE (? IS NULL OR genre=?)
                ORDER BY updated_at DESC,provider_id LIMIT 101 OFFSET ?""",
                (genre,genre,offset)).fetchall()
        return {"results":[dict(row) for row in rows[:100]],"has_more":len(rows)>100}

    @app.put("/v1/audius/reactions/{ident}",dependencies=[auth])
    def react(ident: str, payload: AudiusReaction):
        if not ID.fullmatch(ident) or not payload.title.strip() or not payload.artist.strip():
            raise HTTPException(422,"Invalid track metadata")
        with db.con() as con:
            con.execute("BEGIN IMMEDIATE")
            exists=con.execute("SELECT 1 FROM native_audius_reactions WHERE provider_id=?",(ident,)).fetchone()
            if not exists and con.execute("SELECT COUNT(*) FROM native_audius_reactions").fetchone()[0]>=MAX_REACTIONS:
                raise HTTPException(409,"Reaction limit reached")
            con.execute("""INSERT INTO native_audius_reactions(provider_id,title,artist,genre,status)
                VALUES(?,?,?,?,?) ON CONFLICT(provider_id) DO UPDATE SET title=excluded.title,
                artist=excluded.artist,genre=excluded.genre,status=excluded.status,updated_at=CURRENT_TIMESTAMP""",
                (ident,payload.title.strip(),payload.artist.strip(),payload.genre,payload.status))
        return {"ok":True}

    @app.delete("/v1/audius/reactions/{ident}",dependencies=[auth])
    def clear(ident: str):
        if not ID.fullmatch(ident):
            raise HTTPException(422,"Invalid track ID")
        with db.con() as con:
            con.execute("DELETE FROM native_audius_reactions WHERE provider_id=?",(ident,))
        return {"ok":True}
