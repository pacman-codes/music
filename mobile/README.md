# LAIN mobile (Android and iOS)

First standalone native client. Uses the independent /v1 API, not Telegram.
This is development software; device playback and signing must be verified.

## Run locally

Install current stable Flutter, Android SDK (Android) and Xcode (iOS).
From mobile/:

```sh
python3 tool/bootstrap.py
flutter pub get
flutter analyze
flutter test
flutter run
```

The bootstrap generates the standard Android/iOS shell from Flutter and adds
audio foreground service, loopback-only Android network security config, iOS
background audio and keychain settings. Generated platform directories are
not committed. Remote server URLs must use HTTPS and a trusted certificate.
No token or key is embedded in the binary.

The native API must be reachable over HTTPS (separate reverse proxy to
standalone's port 8086); the existing Telegram-only hostname won't work unless
the proxy routes /v1/ to the native API. Generate a pairing code via the VPS CLI
from docs/STANDALONE.md. The app remembers the device token in secure storage.
A session expires after 90 days; re-pair if expired. On logout the client
attempts revocation and clears its local credentials and audio cache; if the
server is unreachable, use the administrator CLI to revoke the session.

## What works in the code

- Native background audio handler with media controls and seeking. Current
  track streams over authenticated HTTPS or plays from a cached local file.
- Wave obtains available music immediately and queues approved sources on
  the server. It polls preparation statuses and refills before the local queue
  runs out. Ready tracks may be appended, never unready placeholders.
- Configurable temporary LRU cache: 256 MiB to 4 GiB; prepare 0, 1, 3 or
  5 upcoming tracks. Explicit permanent downloads are separate from cache,
  have a 1/5/10/20 GiB admission limit and are not LRU victims. Permanent downloads use original audio; current file is protected from cleanup. OS cache eviction is possible.
- Search, library pages, editable playlists, five reactions, ratings,
  Wave settings and native history. Full playlists (up to 1000 tracks) play in order or shuffle; unavailable audio is skipped explicitly. No automatic import from unapproved URLs.
- Reports playback start only after approximately two seconds of position
  progression, natural completion and explicit next; seeks, stopping and
  interruptions do not count as completion. Server applies conservative
  thresholds and idempotent play IDs. Reporting is best effort, not offline
  durable. No artificial Telegram sent-history events.

## CI artifacts

Workflow lain-mobile builds a debug APK on Linux and an unsigned iPhone
application bundle packaged into an IPA on macOS. Find artifacts under the
GitHub Actions run. Debug APK signatures can differ across CI runners; do not
assume upgrades will install without uninstalling. A separate manual signed Android release workflow supports a permanent signing key and increasing version codes. Signed iOS distribution remains a later step. The unsigned
IPA requires valid signing/provisioning before it can launch on an iPhone.
Neither AltStore signing nor playback on real devices has been tested.

Flutter stable and dependency constraints are used; full SDK/dependency
pinning and committed platform shells are future reproducibility work.


## Discovery and collection

The fifth tab, Открытия, searches MusicBrainz recordings, MusicBrainz/iTunes
albums, and artists, and shows personal track/album recommendations. It
distinguishes metadata from locally playable audio, exposes five catalog
reactions and a wishlist, and supports explicit identity linking (including
iTunes album track positions), saved artists, discographies and saved albums.
Cover Art Archive thumbnails are public and sent without credentials.
The source index can prepare exact MBIDs from an operator-approved manifest;
see the server documentation. It cannot retrieve arbitrary streaming-service
audio. Native smart playlists use native playback history rather than legacy
Telegram delivery counts. Full playlists can be created, renamed, deleted,
reordered, and played in order or shuffled. Queue and profile are shared with
the native server. These changes still require real-device verification.


## Offline playback and full player

Select Скачать офлайн from a track, album, artist or playlist. A download
screen processes ready tracks sequentially, with per-track success/failure
counts and cancellation between files. Explicit downloads are retained in
the application's private support directory across restarts. They are
not removed by automatic prefetch eviction or clearing temporary cache.
Only completed audio files are published. Downloads are limited to
200 MiB/file and 2000 indexed tracks; the explicit download quota controls
new admissions, not deletion of already downloaded files. No background
download service for a killed application and no automatic transcoding.
Original source format is used for permanent downloads.

The Скачанная музыка screen uses local files only, with ordered or shuffled
playback. An unavailable local file cannot silently turn into a network
stream in offline mode. Ordinary online queues may also use a local copy.
Cache and download size, prefetch depth, and clear-cache controls are under
Хранилище и предзагрузка. Sign-out explicitly warns that device-local
downloads, queue snapshots and unsynchronized events are deleted.

Tap the mini-player to open full player controls, seek on release, volume,
repeat-one and upcoming-track reorder/removal. Album art in catalog views
is unchanged; the player currently uses a generic illustration.
A device-local snapshot retains up to 1000 tracks, active index and position
every five seconds and at control transitions. Relaunch restores the queue
paused; pressing play resumes the saved position, with a new play ID.
It does not invent a completion for the previous process.

Playback reports now use an atomic local outbox (up to 2000 reports);
server retries remain idempotent. Explicit offline playback doesn't
automatically send its events; switch to online playback or use the sync
button to flush. Failed network/auth requests retain reports, while invalid
reports are dropped. Older entries can be dropped when the cap is reached;
abrupt process termination between periodic snapshots may lose recent
position or a not-yet-written event. No cross-device queue synchronization
yet. Physical-device verification is still required.


## Audio quality, similarity and equalizer

Under storage settings select original or economy streaming. The server
needs its optional media worker for economy. Next tracks are prioritized
for processing, temporary compressed files remain separate from original
downloads, and a pending representation does not silently stream a larger
file. Local original copies can play without network transfer.

Track actions open a Звучание page with measured approximate frequency
balance, dynamics, optional tempo estimate, and similar playable local
tracks. The server uses a small capped sound-based ranking bonus. These
are classical signal descriptors, not AI embeddings or verified genres.

On Android only, the profile contains an experimental equalizer. Opt in,
restart the application, start a track and refresh the equalizer screen.
It uses the actual frequency bands and gain limits exposed by just_audio
AndroidEqualizer, with a conservative ±6 dB additional bound and flat,
bass, voice, and treble presets. The audio effect is disabled by default;
turn it on explicitly. The boot opt-in persists but gains are session-local.
If the device effect fails, turn off the opt-in and restart. No iOS EQ is
claimed. Android effects, Bluetooth output and background transitions still
need testing on physical phones.


## Device continuation and listening statistics

Profile → Устройства и продолжение: save the current online queue/position
manually, or enable automatic publication (~15 seconds while playing and
on pause). Each device has an independent checkpoint. Choose a device,
preview the current song, position and queue length, then explicitly
restore. Local playback stops and the new queue stays paused until Play;
the other phone is unaffected. Offline-only queues are never published.
Deleting a checkpoint disables automatic publishing on that device.
Local queue restoration remains available without the server.

Profile → Статистика прослушивания: 7 days, 30 days, 365 days or all time,
reported listening time, sessions, unique tracks/artists, substantial
completions, early skips, and rankings by listening time. Progress is
reported after ~30 additional seconds of measured playback and on pause,
coalesced in the local outbox and retried idempotently. Offline events
remain local until synchronization. Newer progress is retained even if an
older request is in flight. No real-time synchronization or playback
remote control. Date buckets reflect first server receipt in UTC, not
necessarily the actual offline listening date. Some time may be lost if
the app is killed between checkpoints. Real device testing remains pending.


## Neural music similarity

The sound insights screen shows whether the optional MusiCNN model is
disabled, waiting, ready or failed. When compatible neural vectors exist,
the similar-track shelf uses cosine distance from the actual audio;
otherwise it falls back to classical acoustic descriptors. The screen
labels which method was used. Preparing a track also raises neural
priority if the model has been activated by an administrator. Model
inference is not executed on the phone or in the HTTP server. The
existing Wave acoustic bonus remains capped; user ratings and reactions
retain precedence. No model is downloaded by the mobile application.


## Experimental Audius listening

Discoveries → New music · Audius, or Wave → Online discoveries, lists public weekly trending tracks for four genre filters and a personalized multi-genre selection. The phone fetches metadata and streams directly through the official public Audius endpoint without LAIN credentials. The existing LainPlayer audio engine and media session now handle online playback: play a collection, advance automatically, pause, seek, repeat, switch tracks and remove upcoming tracks. Leaving the Audius page does not stop playback.

Audius IDs are kept in a separate online queue, with namespaced media-session identifiers. Starting Audius replaces the active local queue; starting local playback replaces the online queue. Mixed playback is available separately as a finite collection or a bounded auto-refilling Wave. Online and mixed queues can be restored locally as paused finite queues. Online audio is not cached, downloaded, rehosted, or included in local checkpoint synchronization. Playback reports are stored separately from local-track history. No new server container or audio proxy.

Five Audius decisions are stored on the paired LAIN server in a separate table, shared between paired devices. The current browse list prioritizes positive reactions, moves later to the end and hides never/interesting by default; a switch reveals them and reactions can be cleared. Rejecting an upcoming track from the browse screen removes it from the active online queue. The default Audius view, For you, retrieves up to 80 candidates across four genres (20 each), then privately sends their metadata to the paired LAIN server for ranking. Existing local/imported artist affinity and Audius artist/genre feedback affect unseen tracks. Exact provider rejections and matching normalized artist/title exclusions take precedence; postponed tracks are excluded from this personalized list. A diversity penalty reduces repeated artists and genres. At most 40 ranked results with explainable reason labels are returned. This is metadata affinity, not acoustic similarity, and does not yet affect the main Wave. The four individual genre views remain available even if the personal endpoint fails.

Choose Personal online Wave in the For you view for automatic queue refill. When at most five upcoming tracks remain, the shared player requests another page (20 candidates per genre, up to 80 total) of the official trending catalog, beginning with weekly offset 20, then month, year and allTime up to offset 80. The cursor is finite (19 refill rounds); repeats are excluded by provider ID and normalized artist/title for the current session, including manually removed queued tracks. New candidates are re-ranked against current server taste; each refill appends up to 20 results. Requests are paced, one refill per active session at a time, and stop on authentication/permission/rate-limit responses, catalog exhaustion, or switching playback modes. The queue retains recent history and is capped at 80 entries. If playback reaches the end while a refill is pending it can resume when new tracks arrive; pausing/stopping/switching cancels automatic continuation. This is a bounded continuous radio, not an unlimited catalog or acoustic matching. Mixed Wave uses its own refill session, separate from the online-only Wave. Deploy the updated server before using reactions; older servers still permit public browsing and streaming.

### Mixed collection

In Audius → For you, choose the online share (25%, 50%, or 75%) and select Mix with library. LAIN obtains ready local tracks from the existing balanced Wave endpoint and combines them with the current personalized Audius candidates. The deterministic planner preserves the approximate requested ratio when both sources are available, bounds the queue at 40 entries, filters unplayable local tracks, and avoids matching artist/title duplicates across sources. If one source is empty, the remaining source is used; actual source counts are shown in the main queue. Both source types share one audio engine and use distinct IDs. Local playback events still go into the existing local journal. Only local tracks can use the offline file/download path; mixed queue prewarming and cross-device checkpoint sync are disabled. Both sources contribute to all-source listening statistics. The finite collection remains available. Choose Mixed Wave instead to enable bounded automatic refill at five remaining upcoming tracks. Candidate pools retain unused tracks and exclude already queued recordings by source ID and normalized artist/title. Each round pulls at most one local batch and one Audius page; buffered online candidates are re-ranked against current server taste. At most 20 tracks are appended, the live queue is capped at 80, and completed history is trimmed. If one source is unavailable the other may continue; the target ratio is approximate, not guaranteed. Refills end after 24 rounds or exhaustion, with three consecutive empty local fetches stopping further local requests. Stop or change mode to cancel the session; pause prevents automatic resume. The current mixed queue and position are restored locally after relaunch; cross-device position sync remains disabled. Existing local and online-only Waves remain unchanged.

Run flutter analyze and flutter test in mobile/, then verify on a physical Android device: start the online Wave, skip to near its end, confirm new tracks arrive without repeats, stop/switch while a request is pending, then play a collection, seek and force-close/relaunch the app, verify the restored queue remains paused until Play, leave the catalog, use the mini-player, seek, skip, change an assessment, remove an upcoming track, background the app and use notification controls, return to local playback, and check offline playback/history/checkpoint behavior. Confirm real stream redirects and playback; the VPS probe established only metadata and initial HTTPS redirects. iOS installation is deferred; see docs/IOS_INSTALL_BLOCKER.md.

### All-source listening statistics

The existing player measures actual advancing playback time, excluding seek jumps and pauses, and submits Audius reports through the existing durable bounded outbox. Sessions are keyed by authenticated device and play ID; retries do not duplicate time, and the first terminal outcome wins. Reports shorter than two seconds are not counted. The all-source summary aggregates local and Audius sessions before ranking tracks and artists, with source totals and 7/30/365-day or all-time views. Source-specific track identities are not deduplicated across catalogs. Dates remain first receipt UTC and client-measured time is an estimate. Recent Audius completions (at least 80% played) and early skips (less than 30s and 25% of duration) contribute capped weak artist/genre affinity; recent exposure reduces repeats. Explicit rejection still takes precedence. The provider playback table is capped at 50,000 sessions; outbox drops rejected/unsupported/over-limit reports rather than blocking local reports. Updated server required for online playback reporting; old servers show local-only summaries. No retroactive history or acoustic analysis.

### Restoring online and mixed queues

Device-local queue snapshots now support version 2 for up to 80 source-native entries, index and last measured position. The snapshot uses typed metadata only, not stream URLs, credentials, or playback-report IDs. It is written atomically every five seconds during playback and at control transitions; old version 1 local snapshots remain readable. Restoration is paused, with no synthetic playback events, and failed online resume preserves the saved position for retry. Explicit Stop clears the snapshot. Auto-refill cursors, candidate pools and previously seen session IDs are intentionally not restored: after relaunch the queue is finite until the user starts another Wave. Online availability and seek support depend on the provider; the resume path still needs real Android verification. Cross-device checkpoints remain local-track only. A forced close can lose the last few seconds since the last snapshot.

### Artwork and player presentation

Audius tracks retain validated 150px thumbnails and preferred 480px covers, with up to three allowed image origins per size from provider metadata and mirrors. Album playback carries the existing confirmed Cover Art Archive URLs from the album screen into the local track model. Missing or unavailable artwork falls back to a gradient icon; other local files do not yet have embedded-art extraction or automatic album matching. Public covers are fetched by the phone, without LAIN credentials or server proxy, capped at 1.5 MiB per response, with an 8 MiB / 40-entry in-memory cache. Cover Art Archive redirects are restricted to HTTPS archive.org storage; Audius redirects are not followed and known mirrors are tried instead. This conservative policy may omit artwork on other decentralized content nodes. The queue snapshot retains validated artwork metadata, not media stream URLs or image bytes. Covers appear in discovery, album, mini-player, now-playing and upcoming queue views; notification/lock-screen artwork and persistent offline artwork are not implemented. Online seeking also displays the dragged position before release. Validate actual artwork on a physical Android device after installing the new APK.

### Personal neural shelf

Profile → По звучанию displays the MusiCNN taste shelf for local playable assets, with honest disabled/needs-analysis/needs-feedback/ready states, analyzed track count (bounded sample of 3000), and counts of up to 12 distinct positive and 8 explicit negative audio seeds. Positive seeds are favorites, ratings >=8 or add reactions; explicit never, dislikes and ratings <5 are negative seeds. Byte-identical negative seeds take precedence. Candidate affinity combines closest positive cosine similarity, agreement across up to three seeds, and a capped negative-neighbor penalty. Excluded tracks and seed audio hashes are omitted from the shelf; up to 20 distinct candidates with positive scores are returned with nearest positive example metadata. This is a ranking heuristic, not a probability or a trained user-specific network. Existing Wave uses neural scores where available and classical descriptor fallback for other tracks, with the existing capped bonus. No additional inference runtime in API/mobile, no online audio analysis, and no new container. Existing optional MusiCNN worker still requires a verified model file and separate operator activation; tests use synthetic embeddings, not an actual model inference run. VPS deployment/activation remains pending.

## Android in-app updates (private distribution)

Profile → Обновления LAIN checks the paired HTTPS API for an operator-published release. It displays the actual installed Android version and offers only a higher version code. The app streams the APK from that same origin using the paired session, without redirects or GitHub credentials, into its private temporary directory (200 MiB maximum). It verifies byte length and SHA-256, then the native activity verifies the APK package name, version and exact installed signing certificate(s). Only then does it open the Android system installer via a scoped FileProvider; Android requires confirmation and may require granting install-from-this-source permission. There is no silent update. The user can retry after granting permission. No iOS updater is included.

The existing debug APKs may have incompatible signing keys. If the installed debug APK was signed by a different key, Android will refuse an in-place installation of the first stable release. Do not uninstall it before planning preservation of data; server-side history and preferences remain on the paired server, but locally stored downloads and settings can be lost when uninstalling. A permanent key should be chosen and backed up before distribution. All future APKs must keep the package ink.soodoo.lain, use the same signing certificate, and have increasing version codes.

The manual lain-android-release workflow is separate from PR CI and allowed only from main. Set up a protected GitHub environment named android-release restricted to main with required approval where available. Configure environment secrets LAIN_ANDROID_KEYSTORE_B64, LAIN_ANDROID_STORE_PASSWORD, LAIN_ANDROID_KEY_PASSWORD and LAIN_ANDROID_KEY_ALIAS, and environment variable LAIN_ANDROID_CERT_SHA256 (trusted signing certificate fingerprint). Keep an offline backup of the private keystore and passwords; never commit them or paste them into a chat. The workflow checks the signed APK certificate, application ID and version and produces LAIN.apk plus android.json as a private build artifact. It does not publish to production automatically. See docs/STANDALONE.md for publication. The signing environment is not configured by this change; signed releases and real Android updates are not yet tested.

### Keyless Audius search and extended genre browsing

Online discovery now includes a Search mode for explicit artist/title queries (2–100 characters) and the official music-only genre vocabulary (47 values). Search uses the public /v1/tracks/search endpoint, 20 upstream results per request, offsets 0–80, no redirect following and no LAIN credentials. Only public streamable tracks with supported music genres and valid IDs/metadata are retained; gated/purchasable results and nonmusic categories are excluded. Search pagination is manual, including after a filtered empty page; duplicate IDs and normalized artist/title are suppressed across pages. Search results use the same source-specific reactions and playback history as the original catalog. The backend accepts the extended genre vocabulary in recommendations, reactions and playback. The automatic personal and mixed radio still use the original four genres; additional genres do not cause automatic request fan-out. Jamendo remains a separate optional provider PR requiring a client ID. This is expansion of Audius discovery, not a second keyless audio provider. Live search was previously probed from the VPS; the expanded mobile search is covered by mocked tests and still requires device validation.

### Five saved online reaction collections

Playlists → Онлайн-списки Audius and Audius → Мои оценки open five synchronized lists (add, maybe, later, interesting, never). Counts and 20-entry pages derive directly from the existing private reaction table; changing or clearing a reaction moves/removes the entry with no additional stored playlist copies. Rows remain visible even if the public provider is temporarily unavailable. Saved metadata is a reference, not a proof of current playability. Explicit playback is allowed for add/maybe/later, with the current public track record fetched from /v1/tracks/{id} and the same ID/music/stream eligibility checks applied before queueing. Batch play verifies at most ten tracks sequentially, with 500 ms between calls; 401/403/429 abort further lookups. Never/interesting are management-only lists. No offline audio or external playlist-account sync. Existing local playlists are independent. Refresh reads cross-device changes; offset paging can shift after concurrent edits. Tests use mocked provider responses; live saved-track replay remains unverified.

### Unified reaction library

Playlists → Мои оценки combines explicit local, MusicBrainz catalog and Audius decisions without copying their tables or conflating identifiers. Existing linked local/catalog deduplication remains in effect; equal names or numeric-looking Audius IDs do not merge unrelated sources. The private API returns five counts, source filters and 20-entry pages. Edits use the original source-specific endpoints. Metadata-only catalog entries remain visible but cannot play until local audio is available. Positive and postponed lists can explicitly play up to ten displayed entries in their current order, using the existing mixed queue; provider records are checked again before streaming and provider 401/403/429 stops further external lookups while local entries remain available. No additional Wave candidates are inserted. Negative lists are management-only. Clearing a reaction is currently offered only for Audius; local/catalog entries can change status through their existing APIs. Cross-device changes appear on refresh; offset pages can shift during concurrent edits. No migration, automatic acquisition or external-account synchronization is introduced. Device playback still requires validation.

### Stable signing and migration checklist

Before distributing the first stable release, inspect the installed APK on the authorized Android device with `powershell -NoProfile -File mobile/tool/android-signing-diagnose.ps1` from the checkout. The read-only script uses ADB and apksigner, copies the installed base APK into a private temporary directory, prints only certificate SHA-256 and version, and removes that temporary copy. Optionally compare `-CandidateApk C:\path\to\LAIN.apk`. Matching certificates are necessary but not sufficient: the candidate must also have the same package and a higher build number. The installed certificate is public, not a private key. It cannot be used to recover a missing signing key.

If the original private signing key is available and appropriate for permanent use, it can preserve in-place updates. If it is a disposable CI debug key that cannot be recovered, do not try to bypass Android signature checks. Plan a one-time migration: verify the paired server and server-side history, sync supported local checkpoints, record settings and the offline download list, and ensure the first stable APK is available before uninstalling. Local secure storage, downloads, pending reports and queue snapshots are not guaranteed to survive uninstall; a complete migration backup is not implemented. Re-pair and redownload as necessary. Do not remove the currently working APK before this verification.

For a new permanent key, use local JDK keytool outside the repository, e.g. `keytool -genkeypair -storetype PKCS12 -keystore <private-path>/lain-release.p12 -alias lain-release -keyalg RSA -keysize 3072 -validity 10000`. Enter passwords interactively, back up the key and passwords privately, and configure the protected GitHub release environment described above. Never store the key in the checkout, CI artifacts, VPS update folder or chat. The release manifest now carries signer_sha256 from actual apksigner verification. The client refuses mismatching manifests before download, rechecks cached APK length/digest on retry and validates package/version/certificate again at system install. The publisher rejects changes to the previously published signer fingerprint. The initial publisher still trusts the operator-verified release artifact; it does not independently verify APK signatures. CI uses a disposable, never-published test key to verify the real APK manifest helper and reject a wrong fingerprint.

### Foreground update notice and upgrade smoke test

On Android, the paired home screen checks the authenticated update manifest on startup and foreground resume, at most once per six hours during that app session. Failures are nonblocking; no background service, automatic APK download or forced installation. The notice is dismissible for the current version until another app launch; manual checks in Profile remain available. A mismatched signer produces an incompatibility notice rather than a download. The dedicated lain-android-upgrade-smoke workflow builds two debug APKs with different version codes and the same disposable CI certificate, and a third APK with a different disposable certificate. A fresh Android emulator verifies in-place ADB installation, preservation of a private app marker, the new installed version code, and rejection of the differently signed APK. These APKs and keys are test-only, not production release artifacts. The smoke test does not exercise the full system installer UI, physical-device playback or production credentials. The first signed release still requires checking the installed APK fingerprint, selecting/backing up a permanent signing key, and configuring the protected release environment.

### Local signing option (recommended for the first stable release)

The manual main-only `lain-android-release` workflow now has a `signing` choice. The default `local` builds an optimized release candidate without using the permanent key and uploads LAIN-android-candidate-NOT-FOR-INSTALLATION. Its APK may still carry Flutter's disposable build signature; it is not suitable for installation or publication. The alternative `github` uses protected environment secrets, checks their certificate before building, and creates the signed release artifact. Both modes are deliberately operator-triggered and serialized; neither deploys anything. The local mode can use the same protected environment without adding signing secrets.

On Windows with Android SDK build-tools, JDK keytool and Python 3.11+, inspect the installed APK and compare a candidate local key:

```powershell
powershell -NoProfile -File mobile/tool/android-signing-diagnose.ps1 -Keystore 'C:\private\lain-release.p12' -KeyAlias lain-release
````

A matching fingerprint does not prove possession of a usable private key; actual signing verifies that. If the installed signer is unavailable, plan the one-time migration described above. Keep the existing app installed until the verified release is available. The first release version code must be greater than the installed one.

After obtaining the trusted release candidate from GitHub Actions, sign locally (example version only; use the actual build version and higher version code):

```powershell
powershell -NoProfile -File mobile/tool/sign-android-release.ps1 -CandidateApk 'C:\release\LAIN-candidate.apk' -Keystore 'C:\private\lain-release.p12' -KeyAlias lain-release -CertificateSha256 '<trusted-certificate-fingerprint>' -Version 0.2.0 -VersionCode 2 -OutputDirectory 'C:\release\signed-0.2.0'
````

The script prompts for passwords using Android/JDK tools, validates the selected certificate before signing, verifies actual APK package/version/signer and computes SHA-256 using release_artifact.py. It creates a new output directory only after successful verification, containing LAIN.apk and android.json; it refuses to overwrite an existing output. Keep the private keystore outside the checkout and never upload it to the VPS. The candidate must come from the trusted, reviewed main branch; signing arbitrary APKs is unsafe. The signed pair can then be published through the existing operator-only publisher. Local signing script and GitHub release modes still require a real operator run; no permanent key has been generated as part of this change.
