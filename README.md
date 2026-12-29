# Talfooz

A Windows player for Xtream Codes subscriptions. Movies work; Live TV and Series come next.

## Commands

| Task | Command |
|---|---|
| Build the app into `dist/` | `powershell -ExecutionPolicy Bypass -File tool/build.ps1` |
| Make `Talfooz.exe` for a release | `powershell -ExecutionPolicy Bypass -File tool/release.ps1` |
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

## Releasing a version

1. Raise `version` in `pubspec.yaml` and commit.
2. Run `tool/release.ps1`. It checks, tests, builds and makes `dist/release/vVERSION/Talfooz.exe`.
   Add `-Trial` to try the exe without the release rules.
3. Push, then upload both files on the GitHub page it prints. The tag must be `vVERSION`.

`Talfooz.exe` holds the whole app. It unpacks itself once per version to `%LOCALAPPDATA%\TalfoozApp`
and starts from there. The app looks for a newer GitHub release each time it starts
and can update itself. The uploaded file must be named `Talfooz.exe`, or updating stops working.

After changing the updater or `tool/launcher`, run `tool/release.ps1 -Trial` and then `tool/update_test.ps1`,
which updates a real app from a local server.

## Data on the PC

`%LOCALAPPDATA%\Talfooz` holds `player.db` and `logs\activity-DATE.jsonl`.
Logins are encrypted for the current Windows user and removed from the logs.
Logs are deleted after 14 days. Set `TALFOOZ_DATA_DIR` to use another folder.

## Real-app tests

`powershell -ExecutionPolicy Bypass -File tool/integration.ps1` opens the real app and plays
real video from the fake server. Add `-Name "part of a test name"` to run one test.
