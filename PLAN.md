# Talfooz: decisions, state and next steps

Last updated 2026-12-30. Version 0.1.3.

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
| Movie info | Side panel beside the grid. Opening a folder selects its first movie |
| Live TV | Small preview beside the channel list with now/next; double-click for fullscreen |
| Missing movie info | Provider data only for now. TMDB: undecided until the user has judged their provider's info |
| Playback | Resume, next episode, audio/subtitle choice, auto-reconnect, mini player |
| Skipping | The user skips a lot: 10 s, 1 min, 5 min, both ways. Quick skips combine into one |
| Diagnostics | Stream info overlay, plain-language reason for hangs, activity log, Mark a problem |
| Volume | Remembered for all movies and profiles. The mouse wheel over the video changes it |
| Movie numbers | The server's own `num` (1, 2, 3... in each folder) stays with the name in every sort, small and grey after it. Typing it finds the movie |
| Movie list while watching | The mouse at the right edge shows the whole folder with the current movie in view. A click saves the place and plays the other movie, from its own saved place |
| Lists | Continue watching and Favorites: remove one, or Remove all with confirmation |
| Technology | Flutter with media_kit (mpv). Rust was considered; the user went ahead with Flutter |
| Sharing | One `Talfooz.exe` per version on GitHub Releases, for friends. No installing. It must contain no login or logs |
| Code home | github.com/the-ashraf/talfooz, public. Bitbucket (`bitbucket` remote) was first; its Free plan blocks file downloads |
| Updates | The app updates itself: a button downloads the new `Talfooz.exe`, checks it, and a second click restarts into it. If that fails, it offers the download page |
| Making a release | One command on the user's PC: `tool/release.ps1` |
| Version number | Every release first raises `version` in `pubspec.yaml`, and the GitHub release is `v` plus that number. The app shows it on the home and profile screens |
| First release | Movies, with the updated video library |
| Quality | Scalable, optimized, secure, tested, in Git |

## Done

- Movies end to end: profiles, home, folders, search, sort, info panel, player, resume,
  favorites, continue watching.
- Slow, dropped, stalled, refused and connection-limit streams are recognised and explained.
- The user opened the app on 2026-12-29 and reported the volume and list-removal requests. Both are
  done and installed in `dist/`. They have not yet confirmed them.
- Version 0.1.0 (Movies) was published on GitHub on 2026-12-30. The download matches the file built here.
- The app has its own icon, runs from one `Talfooz.exe`, and updates itself.
- Version 0.1.1: original movie numbers, movie list at the right edge of the player, wheel volume, first movie
  selected in each folder, recovery from skips the server never answers, no false error 416.
  Published on 2026-12-30. The user's desktop PC updated itself from 0.1.0 to 0.1.1 from GitHub.
- Version 0.1.2: a short info box when a movie opens, a small buffer until the viewer settles, the server's number
  small after the name, a button to copy the name, and the app version on screen.
- Version 0.1.3: the movie grid keeps its place when the window size changes. Before, it kept the scroll
  distance, so another number of columns showed other movies.
- After the rename, all 28 quick tests and all 8 real-app tests passed.

## Next

1. Friends can get the link: https://github.com/the-ashraf/talfooz/releases/latest
2. Ask how 0.1.3 works with the real provider: Maximize and Restore, skipping, movie numbers, the list at the right edge.
3. Ask how Movies works with the real provider, and whether its movie info is good enough (TMDB).
4. Live TV.
5. Series: seasons, episodes, next up.
6. Mini player.

## Bandwidth ideas (kept on 2026-12-30; the first is built)

1. Built, in 0.1.2: read only 30 seconds ahead after opening or a jump outside the buffer, then the full 128 MB after 30 seconds of steady watching. Tested on 2026-12-30 with the real provider and the app's mpv: setting `cache-secs` to 30 held the buffer at 30 seconds, raising it during playback worked, and the fast speed (about 2.2 MB/s) came back at once.
2. Simpler: a fixed limit of about 2 minutes ahead.
3. Preview pictures on the seek bar. Much more work, and may need a second connection.

From the logs of 2026-12-29 and 2026-12-30:
- `demuxer-readahead-secs` = 60 had no effect and is removed. mpv uses the larger of it and `cache-secs`, so it must stay below 30.
- Each new connection starts at about 2 to 3 MB/s, then settles near 230 KB/s before the buffer is full. This is probably a provider limit. It is not known if it is fixed or follows the movie's bitrate.
- 24 of the 28 movies that opened were closed within a minute.

## Not tested

- Switching audio and subtitle tracks (the test movie has one audio track and no subtitles).
- A PC that is not the user's.

## Things learned the hard way

- **Build with `tool/build.ps1`, not `flutter build` here.** This folder's path is too long for Microsoft's
  compiler, and Developer Mode is off. The script solves both.
- On first start, Talfooz moves saved data from `%LOCALAPPDATA%\IptvPlayer` (`AppPaths.dataFolder`). If the old
  app is open, the old folder stays in use until the next start.
- App icon: `assets/icon/talfooz.svg` is the source; `windows/runner/resources/app_icon.ico` is made from it.
- `windows/mpv.cmake` replaces the 2023 mpv that media_kit ships with a fixed December 2026 build. The project that
  makes it may delete old builds; if the download fails, choose a newer one there and run `tool/integration.ps1`.
- The newer mpv runs `youtube-dl` when a stream is refused, and gives it the address with the login.
  `MpvEngine` sets `ytdl=no`; keep that.
- "Failed to create EGL surface" in the log is harmless. The 2023 mpv wrote it too.
- The app records the path it was built in, so the build folder is `C:\talfooz_build`, not one under the user's name.
  `tool/release.ps1` stops if a file contains the path of the user folder.
- Never quit with Flutter's `exitApplication`: it crashes this app (0xC000041D) and blocks an update for
  12 seconds. Use `closeAppWindow`.
- `dist/release/` has one folder per version with the same file names. The 0.1.0 file was once uploaded as 0.1.1,
  and the app then offered the update forever. After each upload, compare GitHub's `digest` with the local file.
- After files on a release are replaced, GitHub can describe the old ones for about a minute. Updating then fails
  the checksum; reopening the app later works.
- The updater checks the SHA-256 that GitHub reports for the file. That catches damaged downloads, but not
  someone who gets into the GitHub account, so that account needs two-factor sign-in.
- `Talfooz.exe` unpacks to `%LOCALAPPDATA%\TalfoozApp\app`. Keep that apart from the data folder
  `%LOCALAPPDATA%\Talfooz`: creating the data folder early would stop the move from `IptvPlayer`.
- The build waits until the user closes the app. Never close it for them.
- media_kit passes on the server's error code only for the first movie, so the app asks the server itself
  (`XtreamClient.movieStatus`).
- Error 416 while a movie plays means all of it has arrived: without a file size, the 2023 mpv asked past
  the end. The 2026 mpv did not in our test (it logs `curl:`, the old one `ffmpeg: http:`).
  Server errors are shown only when playback has stopped, and forgotten when data flows again.
- mpv repeats its last speed when data stops. An unchanged speed while waiting or skipping means no data.
- The user's plan allows one connection. The 2026 mpv closes the old one before opening the next. After a
  freeze, `PlayerController` closes, pauses, then reopens. Skips made while one is loading are sent as one.
- mpv reports the target as its position before a skip has loaded, so that alone doesn't mean it arrived.
- A dropped connection looks like the movie finishing. `PlayerController` compares the position.
- Remove logins from log text before shortening addresses; a password can contain `@`.
- The user types their real login into the app only. Test with the fake server (`demo` / `demo`).
- To look into a reported problem, read `%LOCALAPPDATA%\Talfooz\logs\activity-DATE.jsonl`
  around the time given and look for `problem_marked`, `stall`, `reconnect`, `gave_up` and `app_error`.
