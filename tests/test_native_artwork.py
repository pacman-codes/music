from music_bot.native_artwork import recording_covers

RECORDING = "12345678-1234-1234-1234-123456789abc"
RELEASE = "12345678-1234-1234-1234-123456789abd"

def row(title="Song", artist="Artist", ident=RECORDING):
    return {"id": ident, "title": title, "artist-credit": [{"name": artist}],
            "releases": [{"id": RELEASE, "status": "Official"}]}

def test_cover_requires_exact_match_or_confirmed_recording():
    expected = [f"https://coverartarchive.org/release/{RELEASE}/front-250"]
    assert recording_covers([row()], "song", "artist") == expected
    assert recording_covers([row(artist="Other")], "Song", "Artist") == []
    assert recording_covers([row(title="Song Remix")], "Song", "Artist") == []
    assert recording_covers([row()], "Other", "Other", RECORDING) == expected
    assert recording_covers([row(), row(ident=RELEASE)], "Song", "Artist") == []

def test_untrusted_release_id_cannot_become_url():
    record = row()
    record["releases"] = [{"id": "https://evil.example/cover.png"}]
    assert recording_covers([record], "Song", "Artist") == []
