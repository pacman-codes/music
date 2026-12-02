"""Read-only, conservative local-track artwork discovery.

Only confirmed recording identifiers or exact title/artist matches are
accepted. Public CAA URLs are returned; neither audio nor credentials are
sent upstream. Existing catalog cache and shared rate limiter are reused.
"""
import asyncio

from fastapi import HTTPException
from music_bot.albums import album_cover_urls
from music_bot.catalog import CatalogError, normalize, parse_recording, valid_mbid


def recording_covers(rows, title, artist, confirmed=None):
    if not isinstance(rows, list):
        return []
    matches = []
    for row in rows:
        record = parse_recording(row)
        if record is None:
            continue
        if confirmed:
            if record.mbid != confirmed:
                continue
        elif (normalize(record.title), normalize(record.artist)) != (
                normalize(title), normalize(artist)):
            continue
        matches.append(row)
    # Multiple distinct recordings of the same title can be different mixes.
    if len({r["id"].lower() for r in matches}) != 1:
        return []
    urls = []
    for row in matches:
        releases = row.get("releases")
        if not isinstance(releases, list):
            continue
        for release in releases[:20]:
            if not isinstance(release, dict):
                continue
            if release.get("status") not in (None, "Official"):
                continue
            group = release.get("release-group")
            group_id = group.get("id") if isinstance(group, dict) else None
            for url in album_cover_urls(release.get("id"), group_id):
                if url not in urls:
                    urls.append(url)
                if len(urls) >= 3:
                    return urls
    return urls


def install_artwork(app, db, catalog, auth):
    active = set()

    @app.get("/v1/tracks/{track_id}/cover", dependencies=[auth])
    async def cover(track_id: int):
        if not 0 < track_id <= 9223372036854775807:
            raise HTTPException(422, "Invalid track ID")
        track = db.get_track(track_id)
        if track is None:
            raise HTTPException(404, "Track not found")
        if len(active) >= 3 or track_id in active:
            raise HTTPException(429, "Artwork lookup busy")
        active.add(track_id)
        try:
            linked = [ident for ident, tid in db.resolved_catalog_tracks().items()
                      if tid == track_id and valid_mbid(ident)]
            confirmed = linked[0] if len(linked) == 1 else None
            if confirmed:
                query = f"rid:{confirmed}"
            else:
                def quote(value):
                    value = value[:100].replace(chr(92), chr(92)*2).replace(chr(34), chr(92)+chr(34))
                    return '"' + value + '"'
                query = f"recording:{quote(track.title)} AND artist:{quote(track.artist)}"
            payload = await asyncio.wait_for(catalog._json(
                "mb", "/ws/2/recording/",
                {"query": query, "fmt": "json", "limit": 15}, ttl=86400),
                timeout=15)
            rows = payload.get("recordings", []) if isinstance(payload, dict) else []
            return {"cover_urls": recording_covers(rows, track.title, track.artist, confirmed)}
        except (CatalogError, TimeoutError):
            raise HTTPException(503, "Artwork metadata unavailable") from None
        finally:
            active.discard(track_id)
