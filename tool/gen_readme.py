#!/usr/bin/env python3
"""Builds README.md: intro + install + assets/help/guide.md (word for word; the app shows it as Settings › Help & tour › User guide)
+ legal, roadmap, version history and the developer section. Run from the repo root: python3 tool/gen_readme.py
Each release: add a row at the top of `hist` (one or two plain sentences)."""
import re
guide = open('assets/help/guide.md').read().strip()
head = """# Black Book

![Black Book](docs/img/icon.png)

**Every maintenance engineer's little black book**, as an Android app: machines, jobs, SOPs, parts, your shift, reference data, an encrypted vault, your crew and an offline arcade, all on your phone and all working without signal.

*Formerly **Fettle** (v2.12–2.13) and **Fix-it** (up to v2.11). Same app, same data: it installs over both.*

> **Prototype.** Black Book is a working prototype for Android. Back up before updating. This guide matches **v2.39.4**.

## Screenshots

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/home.png" width="250" alt="Home"><br><sub>Home</sub></td>
    <td align="center"><img src="docs/screenshots/assets.png" width="250" alt="Assets"><br><sub>Assets</sub></td>
    <td align="center"><img src="docs/screenshots/assets-cell.png" width="250" alt="Inside a cell"><br><sub>Inside a cell</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/machine.png" width="250" alt="Machine"><br><sub>Machine</sub></td>
    <td align="center"><img src="docs/screenshots/jobs.png" width="250" alt="Jobs"><br><sub>Jobs</sub></td>
    <td align="center"><img src="docs/screenshots/job-steps.png" width="250" alt="Job with steps"><br><sub>Job with steps</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/parts.png" width="250" alt="Parts"><br><sub>Parts</sub></td>
    <td align="center"><img src="docs/screenshots/shift.png" width="250" alt="Shift calendar"><br><sub>Shift calendar</sub></td>
    <td align="center"><img src="docs/screenshots/team.png" width="250" alt="Team"><br><sub>Team</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/arcade.png" width="250" alt="Arcade"><br><sub>Arcade</sub></td>
    <td align="center"><img src="docs/screenshots/reference.png" width="250" alt="Reference tables"><br><sub>Reference</sub></td>
    <td align="center"><img src="docs/screenshots/calculators.png" width="250" alt="Calculators"><br><sub>Calculators</sub></td>
  </tr>
</table>
"""
intro = """## What Black Book is
Black Book is for engineers who look after machines on a shop floor: CNC, EDM, grinders, robots, presses and the services around them. It puts the things you'd normally keep in a notebook, a phone gallery and your head into one app:

- **Assets**: your areas, cells and machines, each with its manuals, SOPs, parts, photos and logins.
- **Jobs**: what you did, step by step, with photos, voice notes, video, documents and parts used.
- **SOPs**: your own procedures with a guided mode, and exports to PDF, Word and Excel.
- **Parts**: your stores, searchable by number, maker, RS number or location.
- **Shift**: your pattern, lieu, leave and overtime.
- **Reference**: tables, calculators and your PDF manuals.
- **Vault**: encrypted equipment logins.
- **Crew**: your shift's team page with leaderboards, spinners, trackers, seasons and tournaments.
- **Arcade**: play games you own, on your own or against a crew mate.

It's built for the shop floor: big buttons, glove mode, one-tap Quick photo and offline everything. There's no account and no cloud.

Black Book was built with [Grok](https://grok.com).

## Install and update
Black Book is installed from an APK file, not the Play Store.

1. On your phone, open the **[latest release](https://github.com/drewbie1234/BlackBook/releases/latest)** and download `BlackBook-v…-arm64.apk`.
2. Open the downloaded file (from the notification, or **My Files › Downloads**).
3. Android says it can't install apps from this source. Tap **Settings** and turn on **Allow from this source** for your browser or Files app.
   - Samsung: **Settings › Apps › ⋮ › Special access › Install unknown apps › Chrome (or My Files) › Allow**.
4. Tap **Install**, then **Open**. You can turn *Install unknown apps* off again afterwards.

**Requirements:** Android 7.0 or newer on an **arm64** phone (almost every phone from the last several years). There is no 32-bit build.

### Updating
- Download the newer APK and install it **over** the old one. Your data, vault and settings stay.
- Each release has a higher version code, so Android accepts it as an update. There is no auto-update.
- If Android says *App not installed*, make a backup first (Home › Backups), uninstall, install the new APK, then restore.
- **Coming from Fettle or Fix-it?** Black Book installs straight over both. Old `.fettle` and `.fixit` backups still open.
"""
legal = """## Legal and licences
- **Your own games only.** The Arcade plays game files and BIOS files you have made from games and consoles you own. Black Book never bundles, downloads, links to or shares games or BIOS files, and has no game store.
- **Emulator cores built into the app** (each is open source, and Settings › About › Arcade cores lists them):

| Console | Core | Licence |
|---|---|---|
| Game Boy, Game Boy Color, Game Boy Advance | mGBA | MPL-2.0 |
| Super Nintendo | bsnes | GPLv3 |
| Mega Drive / Genesis | clownmdemu | AGPLv3 |
| PlayStation | PCSX ReARMed | GPLv2 |

- **External apps** (Dolphin, NetherSX2 / AetherSX2) are installed by you from their own pages and keep their own licences. Black Book only opens them.
- **Source offer**: the source code of each core, as used in Black Book, is available from its project (links in `lib/emu_cores.dart` and in the app under Arcade cores), and Black Book's own source, including how the cores are built in, is in this repository. Ask through the repository's issues for a copy of the exact source used in any release.
- **Black Book's own source** is licensed under the [MIT Licence](LICENSE). Third-party emulator cores keep their own licences, listed above and in `docs/licences/`.
- Demo photos are from Wikimedia Commons (public domain / CC0); see [docs/demo-image-credits.md](docs/demo-image-credits.md).
- Reference values are indicative only. Always check the maker's data for anything critical.

## Roadmap and on hold
- **Nintendo 64**: shown in the Arcade as *Coming later*.
- **DOSBox (PC games)**: planned for v2.32, **on hold**.
- **ARMSX2 (PS2)**: researched (it would open games in ARMSX2 like NetherSX2, with controller presets), **on hold**, no code yet.
- **Fold layout**: on a Galaxy Z Fold's inner screen Black Book uses the phone layout stretched; a proper two-pane layout is on hold.
- **iOS**: not available. The web build is a preview for screenshots only (no camera, Nearby, OCR or secure storage).
- See [docs/emulation.md](docs/emulation.md) for the emulation notes.
"""
hist = """## Version history
| Version | Highlights |
|---|---|
| **2.38.4** | A file sent to you now shows **progress while it arrives** (percent, MB, speed, time left; a notification if Black Book is in the background) and a clear Received or did not arrive result. A received `.blackbook` backup is checked (size and SHA-256), saved under its real name instead of a hidden `.part` file, and has a one-tap **Restore from this backup**, **Keep in Backups** and **Save / share**. **Backups › Received from team** lists them, including one received on 2.38.3. The log no longer says Received or Sent twice. Both phones need 2.38.4. |
| **2.38.5** | **Fixed Restore on a backup received from a team mate**, which said "That file isn't a Black Book backup or share file". Restore now opens backups sent over Team Link; tap Restore on the file already on your phone (no resend needed). An old half-named received file from 2.38.3 / 2.38.4 now shows under Backups › Received from team. Both phones should be on 2.38.5. |
| **2.39.4** | **Turn the GameCube / Wii screen.** GameCube ⚙ has a new **Screen direction** row: Landscape, Portrait (turned 90°), Reverse landscape or Auto (follows how you hold the phone). It changes Dolphin's own setting (so it covers GameCube and Wii), after asking you to close Dolphin and keeping a backup; fully close and reopen Dolphin afterwards. **Set up Dolphin now keeps the direction you chose** instead of forcing landscape. |
| **2.39.3** | **Choose what to restore.** On the Import screen every row of Contents (Machines, Groups, Jobs, Steps, Photos, Videos, Parts, Vault, Settings, Arcade games / saves / states and more) is a tick box, all ticked to start, with Select all / none. Only what is ticked is restored and the rest of the phone is untouched; the button says **Restore 3 of 9**. Steps come with Jobs, Machines with Groups, and photos / videos with what they belong to. The vault passcode is asked only when Vault is ticked. **Fixed Cancel wrapping to "Cance / l"** next to Replace and on other two-button footers. |
| **2.39.2** | **Fixed the app asking again, then freezing, when you fold or switch away during a transfer.** An accepted transfer is remembered (even after a restart) and never offered twice; a dropped link carries on quietly from where it stopped. **Cancel and No are now final on both phones** (the other phone is told; the retry never re-offers). **Arcade transfer: choose what to send** (checklist by console, saves and states under each game, Select all/none, running size). Crashes are written to the debug log. |
| **2.39.1** | **Fixed received games that would not play** (an error about "Permission Denial … ACTION_OPEN_DOCUMENT"): game files are now written into the phone's own storage and the other phone's folder link is dropped. Files are checked, a missing one says so plainly. **PS2, GameCube and Wii games are now sent** with Arcade transfer and linked in the BlackBook folder. No size limit between current phones. |
| **2.39** | **Select several items and act on them at once**: press and hold a card (Jobs, Parts, Assets, Projects, Docs, Backups, Vault) to select, tap to add or remove, then Share, Export, Move, Duplicate, Link machine or **Delete** (with a confirm panel and 8-second Undo). **Full transfer can include your vault**, sealed and locked (the new phone asks for the vault passcode), and carries **all your Arcade files**. New **Arcade transfer** to a team mate: one Accept for the whole batch, files one after another with "3 of 12" progress, per-file Retry, resumes after a dropped link, then **Merge into Arcade**. |
| **2.38.6** | **Fixed a full restore failing at Import** ("Import failed. Your previous records were kept"): the preview closed the backup file just before the import read it. Replace on a full restore now goes straight to an import progress screen; failures say why and offer **Share log**. New **App debug log** (Settings › About) for import, restore and backup steps and errors. A damaged attachment is skipped instead of failing everything, and an empty game save no longer breaks a backup. |
| **2.38.3** | A file, video, save or backup sent to your team now **asks the other phone**: an Incoming screen with Accept, No and Later, or a notification if Black Book is in the background (allow it in Settings › Apps › Black Book › Notifications). The sender sees Delivered, waiting for them to accept, or Not delivered with the reason, and an offer for a phone that is not linked is kept and sent again when it links. Team Link activity logs every offer on both phones, and the activity page no longer goes grey. Both phones need 2.38.3. |
| **2.38.2** | Team Link works on Android 13 and newer. Nearby could not start (Google status **8034**, `MISSING_PERMISSION_ACCESS_COARSE_LOCATION`) because Black Book never asked for Location on those phones, and the debug log hid the name. It now asks for Location (approximate is enough), and if Android will not ask again, shows a one-tap **Allow Nearby** screen with the exact Settings path. "Use Nearby only" is never switched on while Nearby is not running, so Wi-Fi keeps working; Retry or a restart clears it. A phone that is already on your team is never told "the admin needs to tap Allow". Links that dropped after about a minute: Team Link now keeps the app, CPU and Wi-Fi awake while linked (a small ongoing notification) and the debug log says how each link ended. |
| **2.38.1** | A backup no longer disappears before it finishes. The progress screen stays until the backup is done, then a result card with the file name, size and where it went stays until you tap OK (or the real error, if it failed). Backups shows a **Last backup** line, and a running backup keeps going with the screen off (an ongoing notification, offline). Temporary files from backups are now removed after every backup, failed, cancelled or finished, and leftovers are cleaned when the app starts. **Clear backup temp files** is in Backups. |
| **2.38** | Backups and big Send-to-team packs are written and sent in chunks, so a phone with lots of videos no longer runs out of memory. Before a backup starts you see the size, progress, a **Leave videos out** option and a warning if space is short; errors say what went wrong. Older `.blackbook` files still open. Vault logins stay in a passphrase-protected file, and sharing still goes only to people you pick, after you confirm. |
| **2.37.3** | PR #2 by crofty88. Cleanup never deletes a photo that is still saved. A re-imported procedure keeps its changed instructions. Team Link recovers Nearby after you grant permissions, without dropping live links. After joining, the phone starts advertising and turns Wi-Fi back on unless **Use Nearby only** is on or the Wi-Fi keeps phones apart. Two links to the same phone settle on the same one on both phones. A phone that left can come back with a new invite and the admin's Allow, getting a fresh team key. |
| **2.37.2** | Joining rebuilt as one attempt at a time over **Nearby only** (works with Wi-Fi off). The joining phone ignores repeat sightings and second links, and the admin keeps one join per phone. Each code card answers only for its own link (closing one card used to answer another, which showed "Codes didn't match" after Codes match). A team list sent before Allow is no longer an error. Wi-Fi that keeps phones apart is detected, and new **Use Nearby only** switch in Join a team. |
| **2.37.1** | Joining fixed on real phones: once the code is accepted it isn't asked again, the joiner makes one link (no Wi-Fi beacon while joining, one Nearby connect at a time, waits after radio errors), a second link can't undo an accepted join, the team list is resent and acknowledged, and a **Joined** card shows on both phones. The admin's activity log names every join attempt and retry. |
| **2.37** | Team Link reliability: retry with backoff, either phone connects (one link kept), stuck half-joins finish, step timeouts, heartbeat, no stop when you switch apps, multicast lock + subnet broadcast, invite QR carries a Wi-Fi hint, per-Android-version checks incl. battery. Slide-up Allow card with countdown, one Retry on the join progress. New **Test Team Link** (two phones) and **Export debug log** (no keys, codes or team data; you choose where it goes). |
| **2.36.3** | Merged crofty88's reliability PR: staged, rolled-back restores; Team Link enforces membership; joining a new team clears the old team's data (with a warning); vault photos stay encrypted on import. Restores skip missing attachments (counted), old SOP backups don't duplicate jobs, and Storage has **Clean up unused files** (preview + confirm). |
| **2.36.2** | Jobs lose status on lists/filters/cards (progress only in Run); member page loses scores; in-app camera: always-visible photo and video shutters (no mode toggle), video badges on the strip, ultra-wide/tele lens chips, mic for video, team photo uses the same camera. Home Backups tile replaced by a Team shortcut (Backups stay in Settings). |
| **2.36.1** | Ref is the 7th bottom-bar tab again (Home, Assets, Jobs, Parts, Team, Arcade, Ref); labels fit on an S24 Ultra. Shift stays on Home; Tools & reference on Home jumps to the Ref tab. Invite to team sits on the Team banner (QR, Copy, Share; admins only, clear note for everyone else). In-app camera everywhere photos are taken (flash, zoom, tap to focus, multi-shot strip with names and notes, set name, Gallery, Move to a new job, fallback to the phone camera). Guide Team section tidied. |
| **2.36** | One Jobs feature: every SOP became a regular job (Not started) with its steps, safety and torque, media, parts, machines and description, after a one-time backup copy; Run any job step by step; Repeat this job makes a fresh copy with nothing ticked; old .blackbook files with SOPs import as jobs; parts show Used in jobs. Six tabs: Home, Assets, Jobs, Parts, Team, Arcade, with Shift and Tools & reference as Home tiles. Crew is now Team (Crew Link is Team Link). Same-height heroes and a new first-run tour. |
| **2.35.1** | Delete anything you made (SOPs, steps, step items, machines, groups) with confirm, Undo and Recently deleted; jobs on more than one machine; leaving a team leaves you in no team with clear Join / Start choices; a step-by-step Join a team guide with live Crew Link status, errors with the fix, a timeout message and an activity log (and a fix for joins silently failing when the joiner had its own team); simpler profiles (name, colour, WhatsApp); a decluttered Crew page with one Head-to-head tracker; Dolphin Show contents, one-tap Apply to port and Auto-apply on launch. |
| **2.35** | Jobs, Assets and Parts overhaul: job status (Open / Waiting parts / Done) with filters and row tags, Finish job, Repeat job, a calendar date picker that flags bad dates, job numbers never reused, and Recently deleted (7 days) for jobs and parts. Every menu is now a slide-up panel, and long-press opens it. Start job here on machines, a part quick panel, optional stock and reorder levels, and deleting a part offers to remove it from SOP steps. Safety & torque tiles are on every Add to step panel (job and SOP steps). |
| **2.34** | Step safety: one-tap PPE (symbols, recents, custom), De-energise, LOTO (isolation points remembered per machine) and Torque on every job and SOP step, with small symbols on each step. Run mode starts with a safety summary, LOTO ticks unlock Next, and torque actuals are recorded into the job and its export. SOP to job now keeps the description and safety. Step options and quantities moved to slide-up panels. |
| **2.33.3** | Edit team: a pencil on the Crew banner changes the team name and photo (admins only), and the change reaches the team over Crew Link. Set up Dolphin now asks you to close Dolphin first (an open Dolphin put its old, empty controls back) and checks every controls file it writes. The built-in DualSense profiles are listed in Controller presets. |
| **2.33.2** | Share & backup: tap any chip in What's included to tick or untick single items (machines, jobs, steps, photos, videos, parts, SOPs, documents). Crossed-out items stay out of the file, Nearby and Send to crew, and the counts and sizes update live. Fixed the Machines list showing machines that weren't in the file, and same-named machines looking like repeats. |
| **2.33.1** | Crew Link is now one clear switch: a Crew Link button with a status light (off, searching, connected and who) at the top of Crew and Arcade, and on the Home Crew card. A one-time setup turns on team security. Anything that needs Crew Link offers to turn it on and then carries on. |
| **2.33** | New Crew page: a Your team banner, then Play, Fun and Share. Send to crew from anywhere, encrypted to your team or chosen people (vault: chosen people only). Light WhatsApp: quick messages, teammate numbers, summaries, a brag image and a shift-end handover, always with you tapping Send. Dolphin netplay fills in Dolphin's settings and checks the game, version and Dual Core first. Game night lobby, tournament scores with photo proof, a Crew card on Home. Leaving a team gives you your own team, with you as admin. |
| **2.32.1** | Clearer buttons. Every hero button and menu is named for what's inside, and all team actions (invite, join, sync, upgrade security, team settings, leave) are in one **Team** button at the top of Crew. Players is now Controllers, Folders is Game folders; the full map is in docs/ui-map.md. |
| **2.32** | Crew security, stage 1. Each phone gets its own keys, every link gets fresh keys (Noise), the team list is signed, invites are one-time with no key in them, and removing or losing someone makes a new team key with no rescans. Files are locked for the person you send them to and go faster with no 4 GB limit. Backup PINs are much harder to guess. |
| **2.31.1** | Fix: the D-pad on a PS5 DualSense (and DualShock 4 and other Bluetooth pads that report it the same way) now works in games, Test input and Map buttons, diagonals included, and pads that report it both ways don't… |
| **2.31** | Controllers, wireless first. |
| **2.30.4** | Hotfix. |
| **2.30.3** | Tidy-ups. |
| **2.30.2** | **GameCube / Wii games start from Black Book again**: Dolphin is handed the game with a lasting read permission (it used to lose access when its start screen closed), started fresh each time, and given the file's… |
| **2.30.1** | **Find games on my phone** (Arcade › Folders): **Scan Downloads** (asks for All files access only when tapped, with a plain explanation and a link to the switch; if you say no, pick a folder instead) or **Choose a… |
| **2.30** | **Challenge via Dolphin netplay** (GameCube / Wii): invite over Crew Link, same game checked by SHA-1 (never the file), Dolphin 2609+ checked and mismatches warned, host's local IP and port shared, Dolphin opened on… |
| **2.29.4** | **One BlackBook folder** (Internal storage/BlackBook) set up in one step on first open: Games/<console>, BIOS/{PS1,PS2,GC}, Received; reminder if skipped, reused after a reinstall. |
| **2.29.3** | **Finds more emulator builds**: NetherSX2 from GitHub (`xyz.aethersx2.android`) or the Play listing (`com.theemulatorapp.nethersx2`), Dolphin, MMJR2 and the handheld build. |
| **2.29.2** | **Games sit inside their console box** in My games, as compact rows (title, size, last played, ⋮ and play). |
| **2.29.1** | **My games shows every platform**, even with no games: Game Boy, Game Boy Color, Game Boy Advance, SNES, Mega Drive, PS1 (built in), GameCube / Wii (Dolphin), PS2 (NetherSX2) and Nintendo 64 (coming later). |
| **2.29** | **Gamer profile** in each crew profile: gamer tag, avatar colour, favourite game, main character, pads owned, wins / losses / streak / trophies, and **Challenge**. |
| 2.28 | **Arcade by intent**: Continue and season wins at the top, then **My games** (one library of all your games grouped by console, one **Add game** that detects the console; GameCube / Wii and PS2 open in Dolphin /… |
| 2.27 | **Seasons and trophies** (Crew): every month is a season with its own standings, a **shift-vs-shift championship**, eight **badges** and a **trophy cabinet** with past champions. |
| 2.26.1 | Steady hand duel is gentler: the wire has fewer, softer bends and stays nearer the middle of the screen. |
| 2.26 | **Console games**: one-tap launch of games you own in Dolphin (GameCube/Wii) and NetherSX2/AetherSX2 (PS2), with a Test button and a who-won prompt on return that logs wins to the crew leaderboard. |
| **2.25** | **Duels**: six built-in head-to-head games over Crew Link (Arcade › Head to head › Duels): reaction duel, quickfire quiz from the Reference tables, Make 24 race, steady-hand wire loop, torque to spec, and a… |
| **2.23** | **PlayStation** in the Arcade (PCSX ReARMed, GPLv2): CHD / PBP / ISO / BIN games you own, DualShock layout with an on-screen analogue stick and L1/L2/R1/R2, controller sticks. |
| **2.22** | **Super Nintendo and Mega Drive** in the Arcade (bsnes, GPLv3; clownmdemu, AGPLv3) with their own on-screen layouts. |
| **2.21** | **Link cable**: two phones link Game Boy / Game Boy Color / Game Boy Advance games you each own (Pokémon trades and battles in the Cable Club, two-player modes) over Crew Link, from Arcade › Head to head or the… |
| 2.20 | **Crew and Arcade** are now two Home tiles. |
| 2.19 | **Arcade**: an offline Game Boy Advance / Game Boy / Game Boy Color player in Crew › Games for games you own (mGBA core, MPL-2.0). |
| 2.18.1 | The header mark, title and tagline are now exactly the same size on every tab. |
| 2.18 | Slimmer heroes everywhere: stats are one low-profile line (number and label side by side, at most four). |
| 2.17.2 | Every section hero (Home, Assets, Jobs, SOPs, Parts, Shift) is now exactly the same height; Shift shows its shift key in the search slot. |
| 2.17.1 | Home hero: the shift is one compact line (status, shift, date and times, countdown), with a progress bar and the next 14 days as colour dots. |
| 2.17 | **Home is the hub**: the shift hero is now the standard banner size with search inside it, plus one compact tile for every area (Assets, Jobs, SOPs, Parts, Shift, Reference, Calcs, Vault, Photos, Backups, Crew, Today). |
| 2.16.1 | Home: removed the 'Your time' boxes under the hero (lieu, overtime and rest are already in it). |
| 2.16 | The **Banner** hero is now the standard design for everyone (Layout preview can switch back to Classic cards). |
| 2.15 | Every tab gets the Home-style header: the mark, the tab's name and a fading amber line. |
| 2.14 | Renamed **Fettle → Black Book**: new name everywhere, the watchful-book mark (concept 4: a matte black banded notebook with a debossed eye) as app icon, Home header and splash (Android 12+ splash API and web). |
| 2.13 | The **Ref** tab is now the **Black Book** (*Book* in the nav bar), with its own mark: a matte black banded notebook with a debossed cog and amber keyhole. |
| 2.12 | Renamed **Fix-it → Fettle**: new name everywhere, new icon, `.fettle` files, Downloads/Fettle and the Fettle gallery album. |
| 2.11 | First-run welcome cards, spotlight tour, first-visit section tips, Help & tour in Settings with an in-app guide, this README. |
| 2.10 | Passphrase-protected files (600k-round key stretching), encrypted database, FLAG_SECURE for the vault, no Android cloud backup, Keystore-bound fingerprint unlock, Quick photo (single/multiple with comments, filed as… |
| 2.9.2 | New PDF viewer (pdfium): smooth zoom to 8×, double-tap zoom, fit width/page, search, Draw mode with pen, highlighter, eraser, undo/redo, save as layer or copy. |
| 2.9.1 | Parts on SOP steps, Duplicate machines and groups, documents open from steps, editable asset ID/tag, every photo uses the same tap behaviour. |
| 2.9 | Step photos and media shown in SOPs and exports, shared photo tap behaviour, inline video and voice playback, export with media (zip), faster startup, autosave only when changed, vault lockout persists. |
| 2.9-clean | Full code review and cleanup (no behaviour change), review report. |
| 2.8.1 | Quick email, professional PDF/Word/Excel exports, redesigned Home. |
| 2.8 | Unified Information section, filters for jobs/SOPs/parts, SOP parts, protected and unprotected bundles. |
| 2.0 – 2.7 | Shift and leave, projects and part lists, Nearby sharing, backups and restore, design system, slide-up panels. |
| 1.0 – 1.9 | Vault, document library, OCR part labels, SOP builder and guided mode, jobs with photos, CSV import. |
| 0.3 – 0.9 | First clickable prototypes. |

Every release with its APK is on the [releases page](https://github.com/drewbie1234/BlackBook/releases).
"""
dev = """## For developers
- **Tools**: Flutter (stable, Dart 3.13+), Android SDK and NDK, CMake 3.22.1. `flutter pub get`, then `flutter analyze` and `flutter test` (every release runs both, plus `cd android && ./gradlew :app:testDebugUnitTest`).
- **Build**: `flutter build apk --release --split-per-abi --target-platform android-arm64`. Only arm64 is shipped, as `BlackBook-vX-arm64.apk`.
- **Version numbers**: the Android versionCode goes up by 10 per dot release (2.31 = 7100, 2.31.1 = 7110). The pubspec build number is versionCode − 2000 (`version: 2.31.1+5110`), because the arm64 split adds 2000.
- **Internal names kept from Fix-it** so updates install over it and data stays readable: application ID `uk.demo.fix_it`.
- **Cores cache**: the native emulator cores are built once and cached. `python3 tool/cores_cache.py check` must print *reuse cached .so* for every core before a release build.
- **Web preview** (screenshots): `flutter build web`, serve `build/web`, and open with `?screen=…` (keys in `lib/dev_shots.dart`). Rebuild and restart the server after changes.
- **Docs**: edit `assets/help/guide.md` (shown in the app) and this generator, then run `python3 tool/gen_readme.py`. A test checks the README contains the guide word for word. Also update `docs/emulation.md`.
- **Release process**: tag the previous release `-stable`; branch, commit, push; merge to `main` with `--no-ff`; tag `vX-prototype`; `gh release create --prerelease` with the APK and screenshots (each under 25 MB); then `gh release download` and check the sha256 against the local APK.
- **Rules**: licence-compatible cores only; never bundle, download or link ROMs or BIOS files; fully offline; only crew profile, scores and trackers are shared automatically.
"""
body = intro + "\n" + guide + "\n\n" + legal + "\n" + hist + "\n" + dev
toc = ["## Contents"] + [f"- [{h}](#{re.sub(r'[^a-z0-9 -]', '', h.lower()).replace(' ', '-')})" for h in re.findall(r'^## (.+)$', body, re.M)]
open('README.md', 'w').write(head + "\n" + "\n".join(toc) + "\n\n" + body)
print('README.md written')
