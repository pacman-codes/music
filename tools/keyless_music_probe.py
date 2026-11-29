"""Read-only, credential-free Audius discovery probe; never fetches audio.

Run on the VPS: python3 tools/keyless_music_probe.py
Fixture checks: python3 tools/keyless_music_probe.py --self-test
No database, credentials, application deployment or audio downloads.
"""
import argparse
import json
import re
import sys
import time
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import HTTPRedirectHandler, ProxyHandler, Request, build_opener

API = "https://api.audius.co/v1/tracks/search"
QUERIES = ("drum and bass", "jungle", "dubstep", "experimental electronic")
MAX_BYTES = 2 * 1024 * 1024
MAX_ROWS = 20


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def parse(payload):
    rows = payload.get("data") if isinstance(payload, dict) else None
    if not isinstance(rows, list):
        raise ValueError("unexpected response schema")
    result, seen = [], set()
    for row in rows[:MAX_ROWS]:
        if not isinstance(row, dict):
            continue
        ident = row.get("id")
        user = row.get("user")
        artist = user.get("name") if isinstance(user, dict) else None
        title = row.get("title")
        if not isinstance(ident, str) or not re.fullmatch(r"[A-Za-z0-9]{1,32}", ident):
            continue
        if not all(isinstance(v, str) and 0 < len(v.strip()) <= 250 for v in (title, artist)):
            continue
        if ident in seen:
            continue
        seen.add(ident)
        result.append({
            "id": ident,
            "title": title.strip(),
            "artist": artist.strip(),
            "download_flag": row.get("is_downloadable") is True,
            "download_gate_present": bool(row.get("download_conditions")),
            "stream_gate_present": bool(row.get("stream_conditions")),
        })
    return result


def search(query):
    params = urlencode({"query": query, "limit": MAX_ROWS, "sort_method": "recent"})
    req = Request(API + "?" + params, headers={
        "User-Agent": "LAIN-music-discovery-probe/1.0",
        "Accept": "application/json",
        "Accept-Encoding": "identity",
    })
    opener = build_opener(ProxyHandler({}), NoRedirect())
    with opener.open(req, timeout=12) as response:
        if response.status != 200 or response.headers.get_content_type() != "application/json":
            raise ValueError("unexpected HTTP response")
        raw = response.read(MAX_BYTES + 1)
        if len(raw) > MAX_BYTES:
            raise ValueError("response too large")
    return parse(json.loads(raw))


def self_test():
    sample = {"id": "aB123", "title": " Track ", "user": {"name": " Artist "},
              "is_downloadable": True, "download_conditions": {"usdc_purchase": {}}}
    got = parse({"data": [sample, sample, {}, None, {**sample, "id": "../x"},
                          {**sample, "id": "other", "is_downloadable": "true"}]})
    assert len(got) == 2
    assert got[0]["title"] == "Track" and got[0]["download_gate_present"]
    assert got[0]["download_flag"] and not got[1]["download_flag"]
    assert len(parse({"data": [{**sample, "id": str(i)} for i in range(50)]})) == MAX_ROWS
    try:
        parse({"data": None})
    except ValueError:
        pass
    else:
        raise AssertionError("invalid response accepted")
    print("KEYLESS_MUSIC_FIXTURES_OK")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        self_test()
        return 0
    successful = total = 0
    for i, query in enumerate(QUERIES):
        if i:
            time.sleep(2)
        try:
            rows = search(query)
            successful += 1
            total += len(rows)
            print(json.dumps({"query": query, "count": len(rows),
                              "download_flag_count": sum(r["download_flag"] for r in rows),
                              "examples": rows[:3]}, ensure_ascii=True), flush=True)
        except HTTPError as exc:
            print(json.dumps({"query": query, "http_status": exc.code}), flush=True)
            if exc.code in (401, 403, 429):
                break
        except (URLError, OSError, ValueError) as exc:
            print(json.dumps({"query": query, "error": type(exc).__name__}), flush=True)
    print("KEYLESS_AUDIO_FETCHED=no")
    print("KEYLESS_SUCCESSFUL_QUERIES=" + str(successful))
    print("KEYLESS_RESULTS=" + str(total))
    ok = successful == len(QUERIES) and total > 0
    print("KEYLESS_MUSIC_PROBE_OK" if ok else "KEYLESS_MUSIC_PROBE_INCONCLUSIVE")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
