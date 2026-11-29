"""Second-stage read-only Audius probe. No credentials, persistent audio, or DB writes."""
import json
import re
import sys
import time
import unicodedata
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode, urlsplit
from urllib.request import Request, build_opener, ProxyHandler
from keyless_music_probe import NoRedirect, parse, MAX_BYTES, MAX_ROWS

BASE = "https://api.audius.co/v1"
GENRES = ("Drum & Bass", "Jungle", "Dubstep", "Experimental")
HEADERS = {"User-Agent": "LAIN-music-discovery-probe/2.0", "Accept-Encoding": "identity"}


def normalize(value):
    return " ".join(unicodedata.normalize("NFKC", value).casefold().split())


def select(payload, genre):
    parsed = parse(payload)
    raw = {}
    for row in payload["data"][:MAX_ROWS]:
        if isinstance(row, dict) and isinstance(row.get("id"), str):
            raw.setdefault(row["id"], row)
    seen, results = set(), []
    for row in parsed:
        original = raw[row["id"]]
        if normalize(str(original.get("genre", ""))) != normalize(genre):
            continue
        if original.get("is_streamable") is not True:
            continue
        if any(original.get(k) for k in ("stream_conditions", "streamConditions", "is_purchaseable", "is_unlisted", "is_delete", "is_deleted")):
            continue
        key = (normalize(row["artist"]), normalize(row["title"]))
        if key in seen:
            continue
        seen.add(key)
        results.append({**row, "genre": genre})
    return results


def opener():
    return build_opener(ProxyHandler({}), NoRedirect())


def trending(genre):
    req = Request(BASE + "/tracks/trending?" + urlencode({"genre": genre, "time": "week", "limit": MAX_ROWS}),
                  headers={**HEADERS, "Accept": "application/json"})
    with opener().open(req, timeout=12) as res:
        if res.status != 200 or res.headers.get_content_type() != "application/json":
            raise ValueError("unexpected response")
        raw = res.read(MAX_BYTES + 1)
        if len(raw) > MAX_BYTES:
            raise ValueError("response too large")
    return select(json.loads(raw), genre)


def stream_probe(ident):
    # Request a bounded range, inspect headers only, never follow redirects.
    if not re.fullmatch(r"[A-Za-z0-9]{1,32}", ident):
        raise ValueError("invalid track id")
    req = Request(BASE + "/tracks/" + ident + "/stream",
                  headers={**HEADERS, "Range": "bytes=0-1023", "Accept": "audio/*"})
    try:
        with opener().open(req, timeout=12) as res:
            return {"status": res.status, "content_type": res.headers.get_content_type(),
                    "range_supported": res.status == 206,
                    "audio_response": res.headers.get_content_type().startswith("audio/")}
    except HTTPError as exc:
        try:
            result = {"status": exc.code}
            if exc.code in (301, 302, 303, 307, 308):
                p = urlsplit(exc.headers.get("Location", ""))
                result["https_redirect"] = p.scheme == "https" and bool(p.hostname) and p.username is None and p.password is None
            return result
        finally:
            exc.close()


def self_test():
    sample = {"id": "abc", "title": " Track ", "user": {"name": " Artist "},
              "genre": "Jungle", "is_streamable": True}
    rows = [sample, {**sample, "id": "def", "title": "track"},
            {**sample, "id": "ghi", "genre": "Pop"},
            {**sample, "id": "jkl", "title": "Gated", "stream_conditions": {"purchase": {}}},
            {**sample, "id": "mno", "title": "Unknown", "is_streamable": None},
            {**sample, "id": "pqr", "title": "Second"}]
    assert [r["id"] for r in select({"data": rows}, "Jungle")] == ["abc", "pqr"]
    print("AUDIUS_V2_FIXTURES_OK")


def main():
    if sys.argv[1:] == ["--self-test"]:
        self_test()
        return 0
    if sys.argv[1:]:
        return 2
    total = successful = 0
    candidates = []
    for genre in GENRES:
        try:
            rows = trending(genre)
            successful += 1
            total += len(rows)
            print(json.dumps({"genre": genre, "eligible": len(rows), "examples": rows[:3]}, ensure_ascii=True), flush=True)
            if rows:
                candidates.append(rows[0]["id"])
        except (HTTPError, URLError, OSError, ValueError) as exc:
            print(json.dumps({"genre": genre, "error": type(exc).__name__, "status": getattr(exc, "code", None)}), flush=True)
            if getattr(exc, "code", None) in (401, 403, 429):
                break
        time.sleep(2)
    for ident in candidates:
        try:
            print(json.dumps({"id": ident, "stream": stream_probe(ident)}), flush=True)
        except (URLError, OSError, ValueError) as exc:
            print(json.dumps({"id": ident, "error": type(exc).__name__}), flush=True)
        time.sleep(2)
    print("AUDIUS_V2_GENRES=" + str(successful))
    print("AUDIUS_V2_CANDIDATES=" + str(total))
    print("AUDIUS_V2_AUDIO_SAVED=no")
    print("AUDIUS_V2_REDIRECTS_FOLLOWED=no")
    ok = successful == len(GENRES) and total > 0
    print("AUDIUS_V2_DISCOVERY_OK" if ok else "AUDIUS_V2_INCONCLUSIVE")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
