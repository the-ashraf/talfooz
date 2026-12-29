# Talfooz: decisions, state and next steps

Last updated 2026-12-30. Version 0.1.0.

## What the user wants

A Windows app for their Xtream Codes subscription, because their current one has clumsy
browsing, no movie info, bad playback and no resume. The model is IPTV Smarters on their
Samsung TV. The user does not know Flutter or Rust, so explain things in plain language.

## Decisions

| Topic | Decision |
|---|---|
| Name | Talfooz. It was called IPTV Player until 2026-12-30 |
| Use | Desk, mouse and keyboard, resizable window |
| Profiles | One per IPTV login |
| Home | Live, Movies, Series |
| Browsing | Folder sidebar, grid/list toggle |
| Movie info | Side panel beside the grid |
| Live TV | Small preview beside the channel list with now/next; double-click for fullscreen |
| Missing movie info | Provider data only for now. TMDB: undecided until the user has judged their provider's info |
| Playback | Resume, next episode, audio/subtitle choice, auto-reconnect, mini player |
| Skipping | The user skips a lot: 10 s, 1 min, 5 min, both ways. Quick skips combine into one |
| Diagnostics | Stream info overlay, plain-language reason for hangs, activity log, Mark a problem |
| Volume | Remembered for all movies and profiles |
| Lists | Continue watching and Favorites: remove one, or Remove all with confirmation |
| Technology | Flutter with media_kit (mpv). Rust was considered; the user went ahead with Flutter |
| Sharing | One `Setup.exe` for their laptop and maybe friends. It must contain no login or logs |
| Quality | Scalable, optimized, secure, tested, in Git |

## Done

- Movies end to end: profiles, home, folders, search, sort, info panel, player, resume,
  favorites, continue watching.
- Slow, dropped, stalled, refused and connection-limit streams are recognised and explained.
- The user opened the app on 2026-12-29 and reported the volume and list-removal requests. Both are
  done and installed in `dist/`. They have not yet confirmed them.
- After the rename, all 28 quick tests and all 8 real-app tests passed.

## Next

1. Ask how Movies works with the real provider, and whether its movie info is good enough (TMDB).
2. Live TV.
3. Series: seasons, episodes, next up.
4. Mini player.
5. Update the 2023 mpv library that media_kit ships, before sharing the app.
6. Installer. Check it on a PC without the Microsoft C++ runtime.

## Not tested

- Switching audio and subtitle tracks (the test movie has one audio track and no subtitles).
- Any PC other than this one.

## Things learned the hard way

- **Build with `tool/build.ps1`, not `flutter build` here.** This folder's path is too long for Microsoft's
  compiler, and Developer Mode is off. The script solves both.
- On first start, Talfooz moves saved data from `%LOCALAPPDATA%\IptvPlayer` (`AppPaths.dataFolder`). If the old
  app is open, the old folder stays in use until the next start.
- The build waits until the user closes the app. Never close it for them.
- media_kit passes on the server's error code only for the first movie, so the app asks the server itself
  (`XtreamClient.movieStatus`).
- mpv repeats its last speed when data stops. An unchanged speed while waiting means no data.
- A dropped connection looks like the movie finishing. `PlayerController` compares the position.
- Remove logins from log text before shortening addresses; a password can contain `@`.
- The user types their real login into the app only. Test with the fake server (`demo` / `demo`).
- To look into a reported problem, read `%LOCALAPPDATA%\Talfooz\logs\activity-DATE.jsonl`
  around the time given and look for `problem_marked`, `stall`, `reconnect`, `gave_up` and `app_error`.
