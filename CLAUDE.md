# IPTV Player

Read `PLAN.md` first: it has the user's decisions, the current state, next steps and known pitfalls.
`README.md` has the commands and folder layout.

- Keep `PLAN.md` up to date when a decision or the state changes.
- Never log, print or commit logins or full stream addresses.
- Before handing over a change: `flutter analyze`, `flutter test`, and `tool/integration.ps1` for player changes.
- Keep `lib/player/video_engine.dart` as the only link to the video package.
