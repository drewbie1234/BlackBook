# Crew and games: research note (v2.18)

Plain-language notes on where Crew could go next. Nothing here is built yet. Everything assumes the app stays offline-first, with no server of our own.

## 1. Using Crew scoreboards across the app
- **Shift-aware teams.** The Shift tab already knows the teams (A/B/C/D or Days/Nights). A scoreboard could start with those teams and the people on them, so "Days vs Nights" needs no setup.
- **Points from real work (opt-in, light-touch).** Award a point when a job is closed, an SOP is captured, a part is linked to a machine. Keep it off by default and make it per-board. It should never become a performance tool: no names on a manager view, and easy to reset.
- **Small surfaces.** Show the leader on Home (a chip in the Crew tile), a "+1 to …" action on the job-done panel, and a weekly "board of the week" summary on the Crew page
- **Sharing.** Boards already travel in full backups. The next step is a "Share board" item in the existing share/backup menu, using the same encrypted `.blackbook` file and Nearby transfer as everything else.

## 2. RetroArch and other emulators on Android
- **Launching is possible.** RetroArch on Android starts as an activity (`com.retroarch…/com.retroarch.browser.retroactivity.RetroActivityFuture`). It takes the game file path (`ROM`) and the emulator core path (`LIBRETRO`) as intent extras, with an optional `CONFIGFILE`. The package can be `com.retroarch`, `com.retroarch.aarch64` or `com.retroarch.ra32`. Since early 2025 the full core path is safest.
  Source: libretro docs, "Command-Line Interface", Android section.
- **How we'd do it.** Add a "Launch app" link type in Crew › Games:
  - **Plain launch:** open any installed app by its package name, such as RetroArch, a standalone emulator or an arcade app.
  - **Launch with game:** for RetroArch, the user picks their own game file and core once; we store those paths and send them with the launch intent.
  - **Code needed:** a small Android method channel, or the `android_intent_plus` package. `url_launcher` cannot pass extras.
- **Limits.**
  - Android's scoped storage means RetroArch must be able to read the game file itself (for example from a folder under its own storage, or one the user gave it access to).
  - Package and core paths vary by device, so the setup should test the launch and show a clear message if it fails.
  - We cannot embed RetroArch. Its licence (GPLv3) and size rule it out; linking out is the clean route.
- **Legality.** Emulators themselves are legal. Game files (ROMs) are copyrighted, so the app should never bundle, download or link to ROM sites. It should only launch files the user already owns or has made, with a one-line note saying so. Freely licensed homebrew games are fine to suggest.
- **Other apps.** Standalone emulators and official classic collections can be launched the same "by package" way, or through their Play Store link if they aren't installed.

## 3. Web / HTML5 classic arcades
- The current game links already open in the browser, and only when tapped. That's the safest option and needs no changes.
- An in-app web view (`webview_flutter`) could keep people inside Black Book. But it adds a network surface, cookies and ads that don't fit the privacy stance, so links are better.
- Prefer official or freely licensed sources: browser versions of open-source clones, publishers' own web demos, and games released under free licences. Avoid "free ROMs" sites.

## 4. Built-in offline game ideas (small, tasteful, quick)
- **Reaction test** (done): add a "best of 5" average and a per-team best.
- **Coin and dice** (done): add "pick a number 1–N" and a "who's buying" roll-off between players.
- **Tea-round tracker:** whose turn it is, rotating fairly, with the spinner as a tiebreak.
- **Quick quiz:** 10 engineering questions (thread sizes, symbols, units) drawn from the Reference tables already in the app, so no new content licensing.
- **Word or number puzzle of the day:** a 5-letter engineering word (BOLTS, SHAFT…) or a "make 24" puzzle, generated on the phone.
- **Steady hand:** keep a dot inside a moving ring using touch, as a nod to tool-change skill.
- All of these are pure Flutter with no new permissions, and fit in a few hundred lines each.

## 5. Multiplayer and leaderboards with no server
- **Pass-and-play:** one phone handed round, with scores going straight onto a Crew board. This is the simplest option and works now.
- **Nearby share (already in the app):** Nearby Connections lets two phones in the same room swap a board or a challenge (e.g. "beat my 212 ms"). That's a merge of two encrypted bundles, which the app already does for jobs and parts.
- **QR challenges:** show a QR code holding the game seed and score; a colleague scans it with the in-app camera to play the same puzzle and compare. No network involved.
- **Shared file on a works drive:** export a board to `.blackbook` and re-import it on another phone. Clunky, but it uses only existing features.
- **Avoid:** cloud leaderboards, accounts or Play Games sign-in. They need a server or Google services, and they clash with "everything stays on the phone".

## Recommended plan
1. **Now (small):** add "Launch app" links in Games (by package name, with a Play Store fallback), plus a guided RetroArch "launch with my game" set-up with a test button and a clear own-games-only note.
2. **Next:** add Shift-aware boards (Days vs Nights from the Shift teams) and a "Share board" option via the existing share/Nearby flow.
3. **Then:** add two built-in games, an engineering quick quiz (from the Reference tables) and a daily puzzle, plus QR challenges for score comparisons.
4. **Later, opt-in only:** work-linked points (job closed, SOP captured), off by default.
5. **Not planned:** bundled emulators, ROM downloads, in-app web arcades with ads, or any server-backed leaderboard.
