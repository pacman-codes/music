"""Bounded, explainable metadata recommendations; no audio inference."""
from collections import defaultdict
from music_bot.recommend import artist_key

WEIGHTS = {"add": 3.0, "maybe": 1.0, "never": -3.0, "interesting": -1.5, "later": 0.0}


def identity(row):
    return (" ".join(row["title"].casefold().split()), artist_key(row["artist"]))


def rank_candidates(candidates, reactions, affinity, playback=()):
    """Only rank supplied candidates. Never infer recording identity from metadata."""
    artists, genres = defaultdict(float), defaultdict(float)
    blocked_names = set()
    decisions = {}
    for row in reactions:
        status = row["status"]
        decisions[row["id"]] = status
        w = WEIGHTS.get(status, 0)
        artists[artist_key(row["artist"])] += w
        genres[row["genre"]] += w
        if status in ("never", "interesting", "later"):
            blocked_names.add(identity(row))

    listened_artists, listened_genres, exposure = defaultdict(float), defaultdict(float), defaultdict(int)
    for row in playback:
        exposure[row["id"]] += 1
        duration=row["duration_ms"]
        if not duration or decisions.get(row["id"]) in ("never","interesting","later"):
            continue
        signal=0.0
        if row["outcome"]=="complete" and row["listened_ms"]>=duration*.8:
            signal=.5
        elif row["outcome"]=="skip" and row["listened_ms"]<min(30000,duration*.25):
            signal=-.5
        listened_artists[artist_key(row["artist"])]+=signal
        listened_genres[row["genre"]]+=signal*.25

    pool, seen_ids, seen_names = [], set(), set()
    for pos, row in enumerate(candidates):
        ident, key = row["id"], identity(row)
        status = decisions.get(ident)
        if ident in seen_ids or key in seen_names or key in blocked_names:
            continue
        if status in ("never", "interesting", "later"):
            continue
        seen_ids.add(ident)
        seen_names.add(key)
        artist = key[1]
        genre = row["genre"]
        provider = max(-5.0, min(5.0, artists[artist]))
        local = max(0.0, min(3.0, float(affinity.get(artist, 0.0))))
        genre_weight = max(-2.0, min(2.0, genres[genre] * 0.35))
        # Prefer discovery to replay; explicit feedback outranks weak imported likes.
        base = provider + local + genre_weight + (0.8 if status is None else -0.5)
        listening=max(-1.5,min(1.5,listened_artists[artist]))+max(-.75,min(.75,listened_genres[genre]))
        base += listening-min(2.0,exposure[ident]*.5)
        reasons = []
        if listening > 0: reasons.append("positive_listening")
        if provider > 0: reasons.append("positive_artist_reactions")
        if local > 0: reasons.append("existing_taste_artist")
        if genre_weight > 0: reasons.append("preferred_genre")
        if status is None: reasons.append("unrated")
        pool.append((base, pos, row, reasons))

    used_artists, used_genres = defaultdict(int), defaultdict(int)
    results = []
    while pool and len(results) < 40:
        def score(item):
            base, pos, row, _ = item
            return (base - 2.5 * used_artists[artist_key(row["artist"])]
                    - 0.7 * used_genres[row["genre"]], -pos)
        best = max(pool, key=score)
        pool.remove(best)
        _, _, row, reasons = best
        used_artists[artist_key(row["artist"])] += 1
        used_genres[row["genre"]] += 1
        results.append({"id": row["id"], "reasons": reasons})
    return {"results": results, "decisions": {r["id"]:decisions[r["id"]] for r in candidates if r["id"] in decisions},
            "method": "metadata_affinity_v1", "reaction_count": len(reactions)}
