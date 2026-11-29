"""Authenticated, opt-in source acquisition. Never accept remote URLs from clients."""
from fastapi import HTTPException, Query
from music_bot import native_jamendo as jamendo
from music_bot.importer import MediaImportError

def install_providers(app,db,prefetch,auth):
    @app.get("/v1/providers/jamendo",dependencies=[auth])
    def status():
        return {"enabled":bool(jamendo.client_id()),"tags":jamendo.TAGS,
                "results":prefetch.jamendo_library()}

    async def limited(key, work):
        if not jamendo.client_id():raise HTTPException(503,"Jamendo not configured")
        lease=db.acquire_media_import("taste",key,ttl=60)
        if lease is None:raise HTTPException(409,"Provider request already running")
        try:return await work()
        except MediaImportError:raise HTTPException(503,"Provider unavailable or download not authorized") from None
        except ValueError:raise HTTPException(422,"Invalid provider request") from None
        finally:db.release_media_import("taste",key,lease)

    @app.get("/v1/providers/jamendo/search",dependencies=[auth])
    async def search(q: str=Query("",max_length=100),tag: str=Query("",max_length=40)):
        rows=await limited("native-jamendo-search",lambda:jamendo.search(q.strip(),tag))
        return {"results":prefetch.jamendo_rows(rows)}

    @app.post("/v1/providers/jamendo/{ident}/prepare",dependencies=[auth])
    async def prepare(ident: str):
        row=await limited("native-jamendo-prepare",lambda:jamendo.lookup(ident))
        tid=prefetch.register_jamendo(row)
        job=prefetch.enqueue([tid])[0]
        return {**job,"recording":prefetch.jamendo_rows([row])[0]}
