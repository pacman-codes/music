# Android playback acceptance — LAIN 0.2.1

The Flutter unit tests exercise the completion guard, not Android's actual background scheduling. A successful build alone does not close the locked-screen playback issue.

Use the permanently signed upgrade over 0.2.0; preserve pairing, cache and downloads. Do not disable battery optimization or change phone settings for the baseline test.

| Scenario | Expected behavior |
| --- | --- |
| Local library, three queued playable tracks | Natural transitions with screen locked, no app interaction |
| Downloaded tracks, airplane mode | Natural transitions without network |
| Audius, three known playable tracks | Next stream starts without unlocking |
| Mixed queue, local to Audius and Audius to local | Both source transitions work in background |
| Wave queue reaches end during refill | Pending next track starts after refill; pause cancels automatic resume |
| Lock-screen skip/pause/resume | Controls and notification remain consistent |
| Repeat one | The same track restarts exactly once per completion |
| Brief network loss | No indefinite source-loading state; subsequent manual skip remains possible |

For each case record app build, Android version, playback mode, whether the notification remained visible, and whether the next track started while locked. Keep the screen off across at least two transitions and do not reopen LAIN during the baseline. Compare the locally cached and online cases before attributing a failure to networking.

If a failure persists, capture a limited ADB log locally around the transition (audio_service, just_audio, MediaSession, AndroidRuntime); redact authorization headers, private URLs, pairing codes and device tokens before sharing. Do not export the signing key.

Release gate: pass Flutter analysis and tests, produce candidate APK, verify permanent signature and upgrade on device, and pass locked-screen acceptance. Do not claim gapless playback or a confirmed fix until the real-device test passes.
