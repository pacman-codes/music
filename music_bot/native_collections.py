"""Combined reaction view without copying or conflating source identities."""
from typing import Literal
from fastapi import Query

Status=Literal["add","maybe","later","interesting","never"]
Source=Literal["all","local","catalog","audius"]
STATUSES=("add","maybe","later","interesting","never")


def install_collections(app,db,store,auth,public):
    # Reuse the library's existing local/catalog deduplication semantics.
    union="""WITH library_items AS ("""+db._VERDICT_ITEM_QUERY+"""),
      items AS (
        SELECT source,track_id,mbid,NULL AS provider_id,title,artist,NULL AS genre,updated_at
        FROM library_items
        UNION ALL
        SELECT 'audius',NULL,NULL,provider_id,title,artist,genre,updated_at
        FROM native_audius_reactions WHERE status=?
      ) """

    @app.get("/v1/collections/reactions",dependencies=[auth])
    def counts():
        with db.con() as con:
            results=[]
            for status in STATUSES:
                counts={r[0]:r[1] for r in con.execute(union+
                  "SELECT source,COUNT(*) FROM items GROUP BY source",(status,status,status))}
                results.append({"status":status,"count":sum(counts.values()),"sources":counts})
        return {"results":results}

    @app.get("/v1/collections/reactions/{status}",dependencies=[auth])
    def page(status:Status,source:Source="all",offset:int=Query(0,ge=0,le=1000000)):
        with db.con() as con:
            rows=[dict(r) for r in con.execute(union+"""
                SELECT * FROM items WHERE (?='all' OR source=?)
                ORDER BY updated_at DESC,source,track_id,mbid,provider_id LIMIT 21 OFFSET ?
                """,(status,status,status,source,source,offset))]
        available=store.available_ids()
        results=[]
        for row in rows[:20]:
            track=db.get_track(row["track_id"]) if row["track_id"] is not None else None
            results.append({**row,"status":status,"track":public([track],available)[0] if track else None})
        return {"results":results,"has_more":len(rows)>20,"next_offset":offset+20 if len(rows)>20 else None}
