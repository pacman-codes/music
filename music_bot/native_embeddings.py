"""Versioned music embeddings from a separately executed trusted extractor.

The normal API uses only stdlib and bounded SQLite reads. No model runtime in
the playback process, no remote inference, no upload endpoint.
"""
from __future__ import annotations

import hashlib
import json
import math
import re
import struct
import time
from pathlib import Path

MODEL = "msd-musicnn-1"
DIM = 200
VERSION = 1
MAX_ROWS = 3000
HASH = re.compile(r"[a-f0-9]{64}\Z")


def normalized(values):
    if not isinstance(values,(tuple,list)) or len(values)!=DIM:
        raise ValueError("Invalid embedding dimensions")
    if any(type(x) not in (int,float) or not math.isfinite(x) or abs(x)>1e8 for x in values):
        raise ValueError("Invalid embedding values")
    norm=math.sqrt(sum(x*x for x in values))
    if norm<1e-10:raise ValueError("Empty embedding")
    return tuple(x/norm for x in values)


def cosine(a,b):
    return max(-1.0,min(1.0,sum(x*y for x,y in zip(a,b))))


class Embeddings:
    def __init__(self,store):
        self.store,self.db=store,store.library
        with self.db.con() as con:
            con.executescript("""
            CREATE TABLE IF NOT EXISTS native_embedding_model(
              singleton INTEGER PRIMARY KEY CHECK(singleton=1), digest TEXT NOT NULL);
            CREATE TABLE IF NOT EXISTS native_embeddings(
              sha256 TEXT NOT NULL, model_digest TEXT NOT NULL, version INTEGER NOT NULL,
              vector BLOB, requested_at INTEGER NOT NULL DEFAULT 0,
              attempts INTEGER NOT NULL DEFAULT 0, due INTEGER NOT NULL DEFAULT 0,
              PRIMARY KEY(sha256,model_digest,version));
            """)

    def model(self):
        with self.db.con() as con:
            row=con.execute("SELECT digest FROM native_embedding_model WHERE singleton=1").fetchone()
        return row[0] if row and HASH.fullmatch(row[0]) else None

    def activate(self,digest):
        if not isinstance(digest,str) or not HASH.fullmatch(digest):raise ValueError("Invalid model digest")
        with self.db.con() as con:
            con.execute("""INSERT INTO native_embedding_model VALUES(1,?)
                ON CONFLICT(singleton) DO UPDATE SET digest=excluded.digest""",(digest,))

    def deactivate(self):
        with self.db.con() as con:
            con.execute("DELETE FROM native_embedding_model WHERE singleton=1")

    def request(self,ids):
        digest=self.model()
        if not digest:return
        with self.db.con() as con:
            for tid in dict.fromkeys(ids):
                row=con.execute("SELECT sha256 FROM native_audio WHERE track_id=?",(tid,)).fetchone()
                if row and HASH.fullmatch(row[0]):
                    con.execute("""INSERT INTO native_embeddings(sha256,model_digest,version,requested_at)
                       VALUES(?,?,?,?) ON CONFLICT(sha256,model_digest,version)
                       DO UPDATE SET requested_at=excluded.requested_at""",(row[0],digest,VERSION,int(time.time())))

    def put(self,sha,digest,values):
        if not HASH.fullmatch(sha) or not HASH.fullmatch(digest):raise ValueError("Invalid identity")
        blob=struct.pack("<200f",*normalized(values))
        with self.db.con() as con:
            if not con.execute("SELECT 1 FROM native_audio WHERE sha256=?",(sha,)).fetchone():
                raise ValueError("Asset not found")
            con.execute("""INSERT INTO native_embeddings(sha256,model_digest,version,vector)
                VALUES(?,?,?,?) ON CONFLICT(sha256,model_digest,version)
                DO UPDATE SET vector=excluded.vector""",(sha,digest,VERSION,blob))

    def status(self,tid):
        digest=self.model()
        if not digest:return {"state":"disabled","model":None}
        if not self.store.audio(tid):return {"state":"unavailable","model":MODEL}
        with self.db.con() as con:
            row=con.execute("""SELECT e.vector,e.attempts FROM native_audio a
                 LEFT JOIN native_embeddings e ON e.sha256=a.sha256 AND e.model_digest=? AND e.version=?
                 WHERE a.track_id=?""",(digest,VERSION,tid)).fetchone()
        state="ready" if row and row["vector"] else "failed" if row and (row["attempts"] or 0)>=3 else "pending"
        return {"state":state,"model":MODEL,"version":VERSION}

    def rows(self):
        digest=self.model()
        if not digest:return {}
        with self.db.con() as con:
            rows=con.execute("""SELECT a.track_id,a.sha256,e.vector FROM native_audio a
                JOIN native_embeddings e ON e.sha256=a.sha256
                WHERE e.model_digest=? AND e.version=? AND e.vector IS NOT NULL
                ORDER BY a.track_id DESC LIMIT ?""",(digest,VERSION,MAX_ROWS)).fetchall()
        if not rows:return {}
        available=self.store.available_ids()
        out={}
        for r in rows:
            if r["track_id"] not in available:continue
            try:vec=normalized(list(struct.unpack("<200f",r["vector"])))
            except (ValueError,TypeError,struct.error):continue
            out[r["track_id"]]=(r["sha256"],vec)
        return out

    def excluded(self):
        ratings=self.db.ratings()
        return self.db.suppressed_verdict_track_ids()|self.db.disliked_ids()|{tid for tid,v in ratings.items() if v<5}

    def similar(self,tid,limit=20):
        rows=self.rows()
        if tid not in rows:return []
        sha,seed=rows[tid]
        blocked=self.excluded()
        ranked=sorted((1-cosine(seed,v),other) for other,(ident,v) in rows.items()
                      if ident!=sha and other not in blocked)
        seen=set();out=[]
        for d,other in ranked:
            ident=rows[other][0]
            if ident in seen:continue
            seen.add(ident);out.append((other,round(d,5)))
            if len(out)>=limit:break
        return out

    def _seeds(self,rows):
        blocked=self.excluded()
        likes,ratings,verdicts=self.db.liked_ids(),self.db.ratings(),self.db.track_verdicts()
        disliked=self.db.disliked_ids()
        positive,negative={},{}
        for tid,(sha,v) in rows.items():
            status=verdicts.get(tid)
            if status=="never" or tid in disliked or ratings.get(tid,10)<5:
                negative.setdefault(sha,(tid,v))
            elif tid not in blocked and (tid in likes or ratings.get(tid,0)>=8 or status=="add"):
                positive.setdefault(sha,(tid,v))
        # Explicit negative evidence wins for byte-identical assets.
        for sha in negative:
            positive.pop(sha,None)
        return list(positive.items())[:12],list(negative.items())[:8]

    def _personal(self,rows):
        positive,negative=self._seeds(rows)
        if not positive:return [],positive,negative
        blocked=self.excluded()
        seed_hashes={sha for sha,_ in positive+negative}
        ranked=[]
        for tid,(sha,v) in rows.items():
            if tid in blocked or sha in seed_hashes:continue
            neighbors=sorted(((cosine(v,seed),seed_id) for _,(seed_id,seed) in positive),reverse=True)
            closest,seed_id=neighbors[0]
            # One close seed suffices; multiple agreeing seeds strengthen confidence.
            agreement=sum(max(0.0,(s-.5)*2) for s,_ in neighbors[:3])/min(3,len(neighbors))
            penalty=max((max(0.0,(cosine(v,seed)-.65)/.35) for _,(_,seed) in negative),default=0.0)
            score=max(0.0,min(1.0,.8*max(0.0,(closest-.5)*2)+.2*agreement-.35*penalty))
            ranked.append((tid,sha,score,seed_id))
        ranked.sort(key=lambda r:(-r[2],r[0]))
        return ranked,positive,negative

    def affinity(self):
        ranked,_,_=self._personal(self.rows())
        return {tid:score for tid,_,score,_ in ranked}

    def personal(self,limit=20):
        rows=self.rows()
        ranked,positive,negative=self._personal(rows)
        seen=set();results=[]
        for tid,sha,score,seed_id in ranked:
            if score<=0 or sha in seen:continue
            seen.add(sha)
            results.append({"id":tid,"seed_id":seed_id,"affinity":round(score,5)})
            if len(results)>=limit:break
        return {"method":"musicnn_taste_v1","state":"disabled" if not self.model() else
                "needs_analysis" if not rows else "needs_feedback" if not positive else "ready",
                "analyzed_tracks":len(rows),"positive_seeds":len(positive),"negative_seeds":len(negative),
                "results":results}

    def next_job(self,digest,*,now=None):
        now=int(time.time()) if now is None else now
        with self.db.con() as con:
            con.execute("BEGIN IMMEDIATE")
            con.execute("""INSERT OR IGNORE INTO native_embeddings(sha256,model_digest,version)
                SELECT DISTINCT sha256,?,? FROM native_audio""",(digest,VERSION))
            rows=con.execute("""SELECT e.sha256,e.attempts,MIN(a.track_id) AS tid FROM native_embeddings e
                JOIN native_audio a ON a.sha256=e.sha256 WHERE e.model_digest=? AND e.version=?
                AND e.vector IS NULL AND e.attempts<3 AND e.due<=?
                GROUP BY e.sha256 ORDER BY e.requested_at DESC,tid DESC LIMIT 100""",(digest,VERSION,now)).fetchall()
            for row in rows:
                if not HASH.fullmatch(row["sha256"]):continue
                path=self.store.root/row["sha256"]
                if not path.is_file() or path.is_symlink():continue
                con.execute("""UPDATE native_embeddings SET attempts=attempts+1,due=?
                    WHERE sha256=? AND model_digest=? AND version=?""",
                    (now+60*2**row["attempts"],row["sha256"],digest,VERSION))
                return row["sha256"],row["tid"]
        return None


def verify_model(path,expected):
    if not HASH.fullmatch(expected):raise ValueError("Model SHA-256 required")
    path=Path(path)
    if not path.is_file() or path.stat().st_size>100*1024**2:raise ValueError("Invalid model file")
    with path.open("rb") as f:actual=hashlib.file_digest(f,"sha256").hexdigest()
    if actual!=expected:raise ValueError("Model checksum mismatch")
    return actual
