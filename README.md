# IPTV Player

A Windows player for Xtream Codes subscriptions. Movies work; Live TV and Series come next.

## Commands

| Task | Command |
|---|---|
| Build the app into `dist/` | `powershell -ExecutionPolicy Bypass -File tool/build.ps1` |
| Run the tests | `flutter test` |
| Make test media (once) | `powershell -ExecutionPolicy Bypass -File tool/make_fixtures.ps1` |
| Start the fake IPTV server | `dart run tool/fake_server.dart` |

The fake server is `127.0.0.1:8899`, with `demo` as both username and password. Its
"Connection tests" folder has slow, dropped, stalled and refused streams.

## Where things are

| Folder | Purpose |
|---|---|
| `lib/core` | Database, activity log, login protection |
| `lib/xtream` | Talking to the IPTV server |
| `lib/profiles`, `lib/home`, `lib/movies` | Screens and their logic |
| `lib/player` | Playback. `video_engine.dart` is the only link to the video package |

## Data on the PC

`%LOCALAPPDATA%\IptvPlayer` holds `player.db` and `logs\activity-DATE.jsonl`.
Logins are encrypted for the current Windows user and removed from the logs.
Logs are deleted after 14 days. Set `IPTV_DATA_DIR` to use another folder.

## Real-app tests

`powershell -ExecutionPolicy Bypass -File tool/integration.ps1` opens the real app and plays
real video from the fake server. Add `-Name "part of a test name"` to run one test.
