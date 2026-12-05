# Black Book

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

## Contents
- [What Black Book is](#what-black-book-is)
- [Install and update](#install-and-update)
- [First run](#first-run)
- [The work tabs](#the-work-tabs)
- [Backups, sharing and the vault](#backups-sharing-and-the-vault)
- [Team](#team)
- [Arcade](#arcade)
- [Deleting things (v2.35.1)](#deleting-things-v2351)
- [Troubleshooting](#troubleshooting)
- [Privacy and security](#privacy-and-security)
- [What changed in v2.36](#what-changed-in-v236)
- [What changed in v2.36.1](#what-changed-in-v2361)
- [What changed in v2.37: Team Link you can rely on](#what-changed-in-v237-team-link-you-can-rely-on)
- [What changed in v2.36.3](#what-changed-in-v2363)
- [What changed in v2.36.2](#what-changed-in-v2362)
- [What changed in v2.38.2](#what-changed-in-v2382)
- [What changed in v2.38.3](#what-changed-in-v2383)
- [What changed in v2.38.4](#what-changed-in-v2384)
- [What changed in v2.38.5](#what-changed-in-v2385)
- [What changed in v2.38.6](#what-changed-in-v2386)
- [What changed in v2.39](#what-changed-in-v239)
- [What changed in v2.39.1](#what-changed-in-v2391)
- [What changed in v2.39.4](#what-changed-in-v2394)
- [What changed in v2.39.3](#what-changed-in-v2393)
- [What changed in v2.39.2](#what-changed-in-v2392)
- [Legal and licences](#legal-and-licences)
- [Roadmap and on hold](#roadmap-and-on-hold)
- [Version history](#version-history)
- [For developers](#for-developers)

## What Black Book is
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

## First run
### Welcome cards and the tour
- The first time you open Black Book you see three short cards: **Black Book, for maintenance engineers**, **Everything stays on your phone** and **Back up and share when you choose**.
- Then choose **Start with demo data** (made-up machines, jobs and parts marked DEMO, good for a look round) or **Start empty**.
- A short **tour** follows: 13 spotlight steps covering the six tabs, search, Quick photo, the **⋯** menu, Me & settings, Assets, **+**, a job, Parts, Shift, Reference and the vault. Tap **Next**, or skip at any time.
- The first time you open each tab, 2 or 3 small **section tips** appear. They never repeat.
- Replay any of it from **Me › Settings › Help & tour** (Replay the full tour, Show the welcome cards, Reset section tips, User guide).
- People who update from an older version are not sent through the welcome again.

![Welcome](docs/img/welcome-1.png) ![Coach mark](docs/img/coach.png) ![Section tip](docs/img/tip.png)

### Your BlackBook folder
The Arcade keeps your games in one folder on your phone that you can see in your Files app.
- The first time you open Black Book after installing or updating, a panel explains it and opens your phone's folder picker at the top of Internal storage.
- Make a folder called **BlackBook** (or pick it if it's already there, for example after a reinstall), then tap **Use this folder** and **Allow**.
- Black Book makes these inside it: **Games** (GB, GBC, GBA, SNES, MegaDrive, PS1, PS2, GameCube, Wii), **BIOS** (PS1, PS2, GC) and **Received** (files team mates send you).
- Skipped it? The Arcade shows a **Set up your BlackBook folder** tile, and **Arcade › Game folders** sets it up at any time.
- Your work data (assets, jobs, vault and so on) does **not** live in this folder. It stays inside the app, encrypted.

![Folder setup](docs/img/folder-setup.png)

## The work tabs
The bottom bar has seven tabs: **Home, Assets, Jobs, Parts, Team, Arcade** and **Ref**. Shift lives on Home (hero and tile). Ref is also reachable from the Home **Tools & reference** shortcut.

### Home
Home is the hub for the whole app.
- **Shift hero** at the top: one line shows whether you're on now, the shift, its times and time left, with a progress bar and the next 14 days as colour dots. Today is highlighted.
- **Search** sits inside the hero. It searches parts, machines, jobs, documents and notes at once, offline.
- **Everything**: tiles for Assets, Jobs, Parts, **Shift** (rota and leave), **Tools & reference** (tables, calculators and docs), Vault, Photos (the Quick photo inbox) and **Team**. Backups live under Me › Settings › Storage & backups. Tap the shift hero to open Shift too.
- **Recent**: what you opened last, so you can get back to it. On an empty start, **Get started** offers to add your first machine, log your first job, set up your shift pattern, import a CSV or restore a backup.

![Home](docs/img/home.png)

### Assets
- **Long-press** or **⋯** on a machine opens its options: **Start job here**, **Repeat last job**, edit, photo, duplicate, **Move to group**, share and delete. (Long-press no longer moves it straight away.)
- Machine rows show a **Last job** tag; tap it to open that job.
- On a machine page, **Start job here** skips the machine question.
Your equipment, organised the way your site is: areas, cells and machines (groups can nest).
- Tap an area to drill in, or search every machine by name, maker, model, control or serial.
- A **machine page** has its hero (photo, asset ID/tag, maker, model, control), Information (notes, photos, voice, video, documents), linked jobs, manuals, parts, links and vault logins.
- **Edit asset** changes every hero field. The asset ID/tag can be edited or cleared, and an empty one is hidden.
- **Duplicate** (card ⋯ or machine ⋯) copies a machine with all its fields, links and Information, then asks for a name. A whole group can be duplicated too.


### Jobs
A job is what you did on a machine, step by step.
- Each **step** can hold photos, voice notes (recorded and transcribed on the phone), video, documents and the **parts used**, with quantities.
- Photos: **single tap** enlarges in place, **single tap again** shrinks, **double tap** opens full screen, and a **double tap** there closes it. This works the same on every picture in the app.
- Each job row shows LOTO and torque symbols, and a yellow **Pick machine** tag if none is linked (tap it to choose one). Status is gone from the list — progress only shows while you **Run** a job.
- Filters: **Last 7 days**, **With parts**, **With photos**, **No machine**, All, and more under Filter.
- On a job, the bottom bar is **Repeat** and **Add step**. **Run** is on the hero.
- **⋯** or a **long-press** on a job row opens one options panel: edit, change machine, mark done or waiting for parts, **Run job**, **Repeat this job** (a fresh copy with the same steps, safety, parts and media, nothing ticked, status Not started), export, share and delete.
- Dates: tap the calendar in Edit to pick one. A date that isn't real (31/02) is flagged so nothing is lost.
- **Add to step** has the media tiles (photo, voice, text, video, doc, part) and the **Safety & torque** tiles (PPE, De-energise, LOTO, Torque). They open the same pickers as the step screen, so you can add safety to a step you already made. New steps have the same row.
- Deleted jobs go to **Settings › Recently deleted** for 7 days.
- **Export list** at the top exports the jobs you can see.


### Run a job (step by step)
There is one feature for work: **Jobs**. Anything you used to keep as an SOP is now a job (v2.36 moved them over for you, status **Not started**, with a backup copy kept first).
- **Run** (job hero, or the job's ⋯ menu) opens a **Before you start** summary: the machine, all the PPE, what to de-energise, every isolation point and the torque values. Then one step at a time. **Next** stays locked until every isolation point on that step is ticked. Tap a bolt to record the actual torque (or **At spec**). **Finish** marks the job Done.
- To do the same work again, use **Repeat this job**: a fresh copy with nothing ticked.
- **Safety & torque** (in every step): **PPE**, **De-energise**, **LOTO** and **Torque**, each one tap. Steps then show small symbols, and exports list them with the recorded torque.
- Opening an old .blackbook file that holds SOPs turns them into Not started jobs.

### Parts
- **Long-press** a part for the quick panel: **Use on a job**, **Copy part no**, **Link machine**, **Search RS**.
- **⋯** opens the options panel (edit, stock, link, copy, share, delete). **Edit all** on the Details card edits every field on one panel.
- Optional **stock**: on hand and a reorder level that you keep yourself. Parts at or under it show **Reorder** and appear in the **Needs reorder** filter. Categories are in the Filter panel.
- A part page shows **Used in jobs**. Deleting a part listed on job steps asks whether to remove it from those steps too. Deleted parts are kept for 7 days in **Settings › Recently deleted**.
Your stores and spares.
- Search by part number, description, maker, RS number or location, or filter by category.
- A part page shows its photo, where it lives, which machines use it, notes and documents. **Search RS** opens the RS website for it.
- **Add a part** with the step-by-step wizard, or scan the label with the camera (offline text recognition).
- **Import** a CSV with your own column headers. Nothing about your stores is built in.

![Parts](docs/img/parts.png)

### Shift
Open it from Home (the shift hero or the **Shift** tile). Your shift pattern, time and leave.
- Set the pattern once (presets such as 4 on 4 off days/nights, or your own repeating pattern) and the calendar fills itself.
- **Tap a day** to add overtime, leave, lieu, training or a swap. The day panel closes as soon as you choose.
- The header shows lieu, leave left, overtime this year and days to your next rest day. The **Leave register** lists every entry.
- **Month snap**: the small icon next to the month name. When it's on, scrolling settles on whole months. Turn it off to scroll freely through the weeks. The app remembers your choice.

![Shift](docs/img/shift.png)

### Ref (Tools & reference)
Open it from the **Ref** tab, or the **Tools & reference** shortcut on Home. Reference material that works without signal. It has three parts, each with its own hero (counts, search and quick buttons) and switch buttons under the hero: **Tables**, **Calculators** and **Docs**.
- **Tables**: fasteners and bolt torques, threads, drawing (GD&T and welding) symbols and more. Values are indicative only; check the maker's data for anything critical. **Thread lookup** finds a thread from what you measure.
- **Calculators**: about 30 electrical, machining and general calculators, such as motor current, star/delta, 4–20 mA, voltage drop, bolt circle (PCD), cutting speed, milling feed, sine bar, weights and a unit converter.
- **Scientific calculator** (top of Calculators): a full-screen, offline, Casio-style calculator. **SHIFT** (amber) and **ALPHA** (purple) give the second functions printed above each key: trig, logs, powers and roots, fractions (**S⇔D**), degrees/minutes/seconds, ENG, nCr/nPr, memory, Ans and history. MODE sets Degrees, Radians or Grads. Matrix, vector, complex and statistics modes are marked *coming soon*.
- **Docs**: your manuals and PDFs, opened in the built-in PDF viewer. **Import file** adds one; **PDF from images** turns photos of a paper page into a PDF.

![Reference](docs/img/reference.png) ![Scientific calculator](docs/img/calc-sci.png)

### Me and Settings
Tap the person icon (top right) for **Me**.
- **Storage & backups**: how much space Black Book uses, a way into Backups, **Clear cache** and **Clean up unused files** (shows the list first; only files no item uses).
- **My stuff**: Team profile, Quick photo inbox, Gallery, Projects, Vault and Leave register.
- **Share & transfer**: Receive from a phone (Nearby), Import .blackbook file, and Full transfer to new phone.
- **Settings**, in groups:
  - **Appearance**: Dark mode, Glove mode (bigger targets), Metric units, Table zoom default, Layout preview (draft designs to try) and Today's dot.
  - **Capture & media**: Also save to phone gallery, Max video length, Compress videos, Transcribe voice notes.
  - **Vault & security**: Hide passwords until revealed, Auto-lock, Fingerprint / face unlock, Change passcode, Reset vault.
  - **Data**: CSV import, Link templates & Search RS, View customiser, Quick email addresses, Save now.
  - **Shift & leave**: Lieu ratio, Hours per day, Annual leave allowance, Leave year starts, Show other teams.
  - **Experimental**: AI tidy-up for job steps (works on the phone).
  - **Help & tour**: Replay the full tour, Show the welcome cards, Reset section tips, User guide (this guide).
  - **About**: Black Book version, BETA notes, Arcade cores (engines and licences), Image credits.
  - **Danger zone**: Reset app (start again with demo data or empty).

![Me](docs/img/me.png) ![Settings](docs/img/settings.png)

### The top bar
Every main tab has the same top bar. From left to right after the title:
- **+**: adds a new item for the tab you're on (a job, a machine, a part).
- **⋯**: the master menu. It lists every option on the page, including the bar's own buttons, plus share, back up, export and email.
- **Camera (Quick photo)**: asks **Single** or **Multiple**. Single opens the camera straight away, then an optional comment and **Done**. Multiple keeps the camera going with a big shutter, and you can tap a photo to give it its own comment. **Done** offers an optional group comment, which you can skip with one tap. Each capture lands in the **inbox as one entry**. Later, **File to…** a job or step, machine, part or project adds it as **one Information item** with the photos and comments together.
- **Search**: search everything.
- **Me**: profile and settings.

### Slide-up panels
Most choices open as panels that slide up from the bottom:
- **Mini**: a quick question or a short form.
- **Half**: a quick view, for example a part with a quantity stepper.
- **Full**: long lists and pickers.

Swipe down or tap ✕ to close.

![Quick photo](docs/img/quickphoto.png)

## Backups, sharing and the vault
### Backups
Open **Backups** from Home (or Me › Storage & backups).
- **Last backup** (top of Backups): when it ran, its size, and OK or the exact error. While a backup runs it says so, with **Show progress**.
- **While it runs**: the progress screen stays until the backup is finished (no X, no swipe away), and you can lock the screen or switch apps: an ongoing "Black Book backup" notification keeps it going (offline, no internet). **Cancel backup** stops it and deletes the half-made file. When it ends a card tells you the file name, size and where it went, or what went wrong, and stays until you tap **OK**. If the phone or Black Book is stopped mid-backup, the next time you open the app Backups says it was interrupted.
- **Temporary files**: a backup makes a temporary copy first (about the size of the backup). It is deleted when the backup finishes, fails or is cancelled, and leftovers are cleaned when the app starts and before the next backup. If Backups shows **Temporary backup files**, **Clear backup temp files** removes them. Storage › **Clear cache** does the same and is safe: it never touches kept backups, Downloads or your data.
- **Create a new backup**: first you see how big it will be, a progress line, and **Leave videos out** if you want a smaller file. If the phone is short of free space, you'll get a warning. Then **Save to Downloads** (Downloads/Black Book), **Save as…** (SD card, Drive…), **Share** (email, messages, Drive…) or **Keep on phone**. Those all write from the file on disk; the whole backup is not copied through memory. If something goes wrong you'll get a clear reason (out of memory, not enough space, file too large, or Downloads couldn't be written) that stays on screen until you tap OK. Needs about twice the backup's size free while it works (the temporary copy plus the finished file).
- **Include vault logins?** Choose **Unlock and include** (you enter your vault passcode) or **Without vault**. Vault logins only ever go in a passphrase-protected file.
- **Restore from file…** opens a `.blackbook` file, including large ones and older v2.37 (and earlier) backups. **Full transfer to new phone** moves everything, phone to phone.
- **Keep on phone** copies are deleted if you uninstall or use Reset app. Files in Downloads stay. Back up before you update or change phone.

### Sharing and import
- **Back up everything** to Downloads/Black Book, or choose a folder (SD card, Drive). Backups are `.blackbook` files; older `.blackbook` and `.fixit` files still open.
- **Share** a job, a part list, a machine or a whole area with a colleague: save the file, send it by email or messaging, or use **Nearby** (phone to phone, with a 4-digit code to confirm).
- **Scopes**: share just one item, a group, or everything (full transfer).
- **Choose what goes** (Share & backup › What's included): tap a chip (machines, jobs, steps, photos, videos, parts, documents) to open its list. Untick anything to leave it out; it is crossed out. Use **All** or **None** to tick or untick everything. The chips, the totals at the top and the attachment sizes change as you go. Leaving out a job also leaves out its steps and their photos and videos; leaving out a machine also leaves out its jobs. Save, Share via file, Keep in app, Nearby phone and **Send to team** all send only what is ticked. **Machines** lists the machines in the file, each named with its cell; **Also linked, not in this file** lists machines the shared SOPs or parts mention.
- **Import**: open a `.blackbook` file to see a preview of what's inside. Then **merge** (add new items and keep yours) or **replace** (swap the matching section for the incoming one). A full restore replaces everything.
- **Protection**: files are protected with a **PIN** (6–8 digits) or a **passphrase** (10+ characters, much stronger). Both use Argon2id, which makes every guess slow and memory-hungry. A file that includes vault logins needs a passphrase. You can save a file unprotected after a warning, but **vault logins are never written to an unprotected file**. Tell the other person the PIN or passphrase separately.


### The vault
A locked place for generic equipment logins (HMIs, PLCs, robot pendants, routers).
- Protected by your passcode. Entries are encrypted with AES-256-GCM, and the key is derived from your passcode.
- **Fingerprint / face unlock** uses a key held by Android's secure hardware that only works after a strong biometric. Adding a new fingerprint switches it off until you use your passcode.
- **Auto-lock** after inactivity. Wrong passcodes lock it out for longer each time, even across restarts.
- While the vault is open, screenshots are blocked and the recent-apps preview is blank.
- There is **no recovery**: forget the passcode and the vault can only be reset (erased).

![Vault](docs/img/vault.png)

### Exports
- **PDF, Word (DOCX), Excel (XLSX)** for jobs and part lists. Each has a clean header block, a numbered steps table with photo thumbnails, a parts table and notes. Non-Latin text is supported.
- **Export with media**: a zip of the PDF plus the original photos, videos and voice notes. PDFs show a video poster frame or audio icon with its length and transcript.
- **Quick email**: opens your mail app with the preset address, subject and file filled in. You press Send. Black Book never sends anything itself.

### PDF viewer and markup
- Continuous vertical scroll, pinch-zoom up to 8×, and pages re-rendered sharp as you zoom.
- **Double tap** zooms to that spot, and double tap again resets. Two fingers pan freely.
- **Fit width / fit page** toggle, a page indicator with jump-to-page, and **search**.
- **Draw** mode: one finger draws, or with an S Pen the pen draws and fingers pan and zoom. Two fingers always pinch and pan, and strokes stay anchored to the page.
- Pen colours and sizes, highlighter, eraser, undo and redo.
- **Save** as an annotation layer (the original is untouched) or as a marked-up copy.

![PDF viewer](docs/img/pdf.png) ![Markup](docs/img/markup.png)

## Team
Every hero button and menu is named for what's inside it; the full map is in docs/ui-map.md.
Open the **Team** tab. Everything works offline and is in full backups.
- **Your team** (the banner): your team's badge and name, how many people, who's nearby, and the buttons **Invite to team**, **Team**, **Team Link**, **Join a team** and **Message**. If you're not in a team the first button is **Join a team**.
- **Invite to team** (on the banner, one tap — you don't need to open the Team panel): shows the invite QR plus **Copy invite** and **Share**. On a secured team only an admin can create an invite; anyone else sees a clear note asking them to ask an admin. The same invite is still under **Team › Invite someone**.
- **Edit team** (the pencil next to the team name): change the team name and photo (Camera or Gallery, or Use initials). Only admins can change them. On a secured team the change reaches everyone the next time their phone links over Team Link.
- **Team**: one panel with every team action: **Invite someone**, **Join a team**, **Paste an invite**, **Team Link**, **Upgrade team security**, **Team settings**, **Start a new team** and **Leave**.
- **Joining a different team** clears the old team's people, scores, trackers, events and team photo from this phone (you're warned first). Your own work and vault stay.
- **Leaving** leaves you in **no team**. The Team page then shows two choices: **Join a team** (step by step) or **Start a team** (you become the admin).
- **Join a team** is a 3-step guide: 1) allow Nearby devices and turn on Bluetooth, 2) scan or paste the admin's invite, 3) turn on Team Link and watch the status. **Team Link activity** (the clock button) lists everything that happened, with the fix for any error. Joining uses Nearby (Bluetooth) only, so Wi-Fi can be off and you don't need a network. Turn on **Use Nearby only** in step 1 to keep Wi-Fi out of later syncing too. If you left a team, or were removed, you can come back with a new invite once the admin taps Allow. If you allowed Nearby only after starting, tap **Retry** and Team Link picks it up without restarting. When the join finishes, both phones show a **Joined** card. You type the code only once: if the link drops and reconnects, it isn't asked again. If a join stalls, open **Team Link activity** on the admin's phone. It shows "wants to join", "already allowed: sending the team list again" or "joined the team".
- **The demo team** is there on first run so you can try everything. It says so at the top of Team; leave it any time.
- Below the banner: **Members**, then **Play** (one **Head-to-head** tracker: who vs who, the game, tap **Win** to add one, undo, and the history), **Fun** (spinners and trackers; long-press a spinner to delete it, with undo) and **Send & receive** (send to team, received, shift handover, Team Link).
- **Profiles** are just your name, colour and an optional WhatsApp number.
- **Members**: everyone in your team. Tap a person to see them or edit your own profile.
- **Spinners**: **Takeaway**, **Pick someone** and your own wheels. The answer pops up in a small panel.
- **Trackers**: **Tea round** (whoever has made the fewest goes next), **Kitty** (money in and out) and **Days since** counters.


### Send to team
One panel, used everywhere: **⋮ › Send to team** on any job, asset, part, document, vault login or section backup; the **Send to team** button on a photo or video; a game's **⋮ › Send save**; a controller preset's **Send**; or Team › Send & receive › **Send to team** for a photo, video, file or full backup.
- Pick **Whole team** or **Choose people**. Vault logins only go to people you pick, and Black Book asks you to confirm first.
- Everything is encrypted on your phone and can only be opened by your team (or the people you picked). There is no server.
- People who aren't nearby get it the next time you link, unless the item is a large file: backups and other big Send to team packs stream the same way as photos and videos, only to people linked right now (the other person taps **Accept**, then **Open** for a backup). They are not stuffed into a waiting message or outbox.json.
- The other person sees it in Team › Send & receive › **Received from team** and taps **Accept**. Jobs, assets and the rest open the usual import preview; photos go to the quick-photo inbox. Nothing is sent or saved without a tap.

### WhatsApp (quick, light)
No WhatsApp Business account, no sign-in. Black Book only opens WhatsApp with the words already typed; you choose the chat and tap **Send** yourself.
- **Quick message** (Team banner): **Tea break**, **Running late**, **Need a hand**, **Game invite**, or type your own.
- **Message a teammate**: add a WhatsApp number in their profile (or yours), then **WhatsApp** on their page.
- **Team WhatsApp group**: an admin can add the group's invite link in **Team settings**; it then shows in Quick message.
- **Share a summary** (⋮ on a job or asset): a few plain lines, with an optional photo or PDF, through WhatsApp or any app.
- Work files, vault logins and anything sensitive should go by **Send to team** (Team Link), not WhatsApp.

### Team Link: joining your team
Team Link connects team phones directly. There is no server.
- **Upgrade team security** (Team › **Team**, once): your phone becomes the team admin. Teammates move over by themselves the next time they link with you.
- **Invite someone** (admin): tap **Invite to team** on the Team banner (or Team › Invite someone). It shows a one-time invite QR, with Copy and Share. It works for 15 minutes and holds no key. The new person scans it, then you both open **Team Link** and tap **Search**. Check the 4-digit code matches, then tap **Allow** on your phone.
- **Team Link** connects team phones over Nearby (Bluetooth / Wi-Fi Direct) or the same Wi-Fi or hotspot. Tap the **Team Link** button at the top of Team or Arcade to turn it on or off in one tap. The light shows its state: **grey** off, **amber** searching, **green** connected (with who). The first time, **Set up Team Link** switches on team security if your team hasn't got it yet. Anything that needs it (Send to team, the link cable, sync) asks **Turn on Team Link?** if it is off.
- **Removing someone** (admin) or **Leave this team** makes a new team key for everyone left. Nobody rescans. **Team settings › New team key** does the same if a phone is lost.
- **What is shared**: only your team profile, scores and trackers. Assets, jobs, photos, documents and the vault never leave the phone automatically. Every link is encrypted with fresh keys. The demo team is never shared.
- **Big files**: between phones on Black Book 2.32 or later there is no 4 GB limit. The other phone checks it has room first. A dropped link carries on where it stopped when you send again.

## Arcade
Open **Arcade** from Home. It plays games **you own**, offline. Black Book never downloads, supplies or links to games or BIOS files.

The top has **Continue** (the game you played last), **Free to play**, **Add game**, **Controllers**, **Game folders** and **Cores & licences**. Below: **My games**, **Versus** (Duels, Link up, Tournaments), **Quick games** (Reaction test, Dice, Coin flip) and **Game links** (your own links, opened only when you tap them).

### My games and the consoles
Every console has a card, even with no games yet. Each card shows its badge, name, **⚙**, a one-line summary, your games (8 at a time; **Show all** / **Show fewer**) and **+ Add** (or **Open** / **Get app**).

- **Built in** (play inside Black Book): Game Boy, Game Boy Color, Game Boy Advance, Super Nintendo, Mega Drive / Genesis and PlayStation (PS1).
- **External apps** (installed separately, free): **GameCube / Wii** open in **Dolphin**; **PlayStation 2** opens in **NetherSX2** or **AetherSX2**. **Get app** opens Dolphin's Play Store page or NetherSX2's GitHub releases page; it says **Open** once the app is found. Black Book never downloads apps itself.
- **Nintendo 64**: shown as **Coming later**.
- **⚙ on a card**: the engine and its licence, netplay hint, BIOS note, options, **Players & controllers**, and for GameCube / Wii and PS2 **Test** (checks the app is installed and each file still opens), **Choose app**, **Set up controls in NetherSX2 / Dolphin**, and for GameCube **Launch method** and **Launch log**. Controls for PS2 and GameCube are set inside that app, once.
- **A game's ⋮** (or long-press): Rename, Remove, Send save to a team mate, and for GameCube / Wii **Host Dolphin netplay**.
- **In a game**: **☰** (or Back, or Start + Select on a controller) opens the pause panel with save states, fast-forward, options and Save & quit. In-game saves go in full backups; games don't.

![Console cards](docs/img/arcade-cards.png)

### Adding games
- **Add game** at the top works out the console from the file (and asks if it could be two, such as a big `.iso`). A console's own **+ Add** only expects that console's files; if it doesn't recognise the type it warns you and adds it anyway.
- **File types**: Game Boy `.gb`, Game Boy Color `.gbc`, Game Boy Advance `.gba`, SNES `.sfc` `.smc`, Mega Drive `.md` `.gen` `.smd`, PlayStation `.bin` `.cue` `.img` `.iso` `.chd` `.pbp` `.m3u` `.ecm` `.mdf` `.ccd` `.cbn` `.exe`, GameCube / Wii `.iso` `.gcm` `.rvz` `.wbfs` `.wia` `.ciso` `.gcz` `.dol` `.elf` `.tgc` `.wad` `.m3u`, PS2 `.iso` `.chd` `.cso` `.zso` `.gz` `.bin` `.elf`.
- **PlayStation discs**: add the **.bin**; Black Book makes the cue for you. For a game on two or more discs, add each disc ("(Disc 1)", "(Disc 2)" in the name): they show as one game and you swap discs from the pause menu.
- **With your BlackBook folder set up**, adding a game **moves** it into its console's folder: it's copied, checked, and the original is removed if the app it came from allows it (otherwise Black Book offers to remove it, or tells you to use your Files app). Multi-disc games get their own folder. A game that's already in your BlackBook folder is used where it is.
- **Without the folder**, built-in console games are copied into the app, and GameCube / Wii and PS2 games stay where they are (Black Book keeps a link to the file).

### Game folders, Find games, Tidy up and Clean up
**Arcade › Game folders** manages your BlackBook folder:
- **Choose folder** / **Choose again**, and **Scan** to add games you put in the folders yourself.
- **Move N existing games here**: moves games added before the folder was set up.
- **Find games on my phone**: **Scan Downloads** (Android asks for All files access the first time; Black Book only uses it to find and move game and BIOS files) or **Choose a folder to search**. Tick what you want and tap **Move** or **Copy**. Games you already have and duplicates are left out.
- **Tidy up** appears if there is a BlackBook folder inside your BlackBook folder: it moves everything to the main folder and removes the empty inner one, never replacing a different file.
- **Clean up** appears if it finds exact copies named like "Game (1).iso": it removes the copies and keeps the originals.
- The folder paths to give Dolphin and NetherSX2 are shown here too.

![Folders](docs/img/folders.png) ![Find games](docs/img/find-games.png)

### BIOS files
- A BIOS is a console's start-up software. Black Book **never** supplies one. Only use a BIOS dumped from **your own** console.
- **PlayStation (PS1)** runs without a BIOS. For better compatibility, import your own from the PlayStation card's **⚙**; it is copied to BlackBook/BIOS/PS1.
- **PS2** needs a BIOS inside NetherSX2 / AetherSX2. Put yours in BlackBook/BIOS/PS2 and point that app at it. **GameCube** BIOS (BlackBook/BIOS/GC) is optional in Dolphin.

### Versus: Duels, Link up and Who won
- **Duels**: six quick games against a team mate, no emulator needed: **Reaction duel**, **Quickfire quiz**, **Make 24**, **Steady hand**, **Torque to spec** and **Artillery duel**. Connect with **Find team mate**, then tap **Challenge**; your team mate taps **Play**. **Practise** plays on your own.
- **Link up**: pick a game from My games and Black Book picks the right way to play: **link cable** for Game Boy games (battle and trade) or **player 1 v player 2** for SNES, Mega Drive and PlayStation. Each of you uses your own copy. Tap **Find team mate** on both phones, check the 4-digit code, then **Host**; your team mate picks their copy and taps **Join**. Only link signals or button presses go between the phones, encrypted. Save states and fast-forward are off while linked.
- **Dolphin netplay** (GameCube / Wii): link with a team mate on the same Wi-Fi or hotspot, then a game's **⋮** › **Host Dolphin netplay** › **Same Wi-Fi or hotspot** (see Team › Game night and Dolphin netplay). Black Book checks you both have the same game (by its fingerprint; the game itself is never sent) and Dolphin 2609 or newer, then opens Dolphin on both phones with the steps: the host taps ⋮ › Netplay › Direct connection › Host; the other phone connects to the IP and port shown.
- **Who won?**: duels log the winner automatically. After a linked or netplay game, it asks who won and your team mate's phone asks them to agree. It only counts if you both agree; otherwise it is **disputed** and not counted. Games played on one phone or a TV (PS2, GameCube, local players) can be logged on that phone alone, marked **unconfirmed**. Wins go on the leaderboards and seasons.


### Controllers and TV play
Open **Arcade › Controllers** (or a console's **⚙**, or **☰** in a game).
- **Pair a controller** shows how to put yours in pairing mode (DualShock 4, DualSense, Xbox, 8BitDo, Switch Pro and other Bluetooth pads) and opens Bluetooth. A DualShock 3 works with a USB-C cable.
- **Players**: give each controller a player number (**P1–P4** or **Nobody**) and, if you like, a team member. Choose who plays on the **Touch screen** and the **Keyboard** too. In a game, **press a button to join** on a new controller.
- **Test input**: see exactly what the game gets, D-pad included.
- **Map buttons**: press each button as asked. Use the screen for **Back**, **Skip** and **Cancel** (every controller press counts as an answer). In a game you can **Map for** that console only; **Use usual buttons** goes back to the standard layout.
- **Sticks**: dead zone and flips.
- **PS5 DualSense**: Create = Select, Options = Start, touchpad click = Select, PS button = pause menu.
- **Players per console**: SNES and PlayStation up to 4 (players 3 and 4 need a game that supports the multitap), Mega Drive 2, Game Boy 1.
- **In a game**: if a controller drops out the game pauses, and it comes back as the same player. A low battery shows a warning. Start + Select opens the pause menu.
- **Play on a TV**: plug in a USB-C to HDMI cable, cast with Smart View or Screen mirroring, or use Samsung DeX. Turn the phone sideways: the game fills the screen and the on-screen buttons hide while controllers are connected.
- **PS2 and GameCube** controls are set inside NetherSX2 / Dolphin, once (⚙ › Set up controls).

![Players](docs/img/players.png) ![Pairing](docs/img/pairing.png)

## Deleting things (v2.35.1)
- You can delete anything you made: **steps** and the items on a step (step ⋯ › Remove items for PPE, LOTO, torque and so on), **jobs**, **parts**, **machines** and **groups**. Each asks first and offers **Undo**.
- Deleted machines, groups, steps, jobs and parts wait in **Settings › Recently deleted** for 7 days. Restore puts back their links (machines on jobs, parts and SOPs).
- Deleting a machine keeps its jobs: they just lose that machine.
- **Jobs on more than one machine**: in a job tap **Machines** and pick one or more. The job shows in each machine's history, in search, filters and exports.

## Troubleshooting
### "Your BlackBook folder has moved or gone"
You moved, renamed or deleted the folder Black Book keeps games in. Tap **Choose it again** and pick the folder where it is now. Your games are matched up again; any that aren't there any more are listed as missing, so put them back or tap **Scan**.

![Folder gone](docs/img/folder-gone.png)

### A BlackBook folder inside your BlackBook folder
An earlier version could make BlackBook/BlackBook when you chose your folder again. **Arcade › Game folders** shows **Tidy up**: one tap moves the games and BIOS out to the main folder, skips copies you already have, never replaces a different file, and removes the empty inner folder.

### Dolphin or NetherSX2 says "not found"
If the card says *not found* but the app is installed, open the card's **⚙** and tap **Choose app** to pick it; Black Book remembers it. **Test** checks the app and every game file.

![Choose app](docs/img/choose-app.png)

### GameCube game didn't start, or goes to a black screen
Dolphin can only read games in a folder you added inside Dolphin. Open Dolphin, tap **+** (Add folder) and pick **BlackBook/Games/GameCube** (and **BlackBook/Games/Wii** for Wii games), then start the game from Black Book again. Since 2.31.2 Black Book hands Dolphin the game the same way Dolphin's own list does.
- **Force stop Dolphin first** (Settings › Apps › Dolphin › Force stop) if a game failed before: a stuck game left running in Dolphin makes every later start fail, even from inside Dolphin.
- Still not working? GameCube **⚙ › Launch method**: **Auto** (recommended; it starts Dolphin the same way as **Like ES-DE (TV screen)**, the method that worked on an S24 Ultra), **Like ES-DE (TV screen)**, **AutoStartFile (link)**, **File path** (only works if Dolphin itself has All files access) or **Open Dolphin only** (pick the game in Dolphin). **⚙ › Launch log** shows exactly what Black Book sent to Dolphin, with **Copy**.
- If Dolphin opens but the game doesn't, come back to Black Book: it asks **Did it start?** Tap **Open Dolphin** and play it from Dolphin's list.
- **NKit** files (.nkit.iso, .nkit.gcz) are not fully supported by Dolphin and can stop at a black screen even inside Dolphin. Use a full .iso or .rvz made from your own disc.

![Dolphin help](docs/img/dolphin-help.png)

### D-pad not working (PS5 DualSense and others)
Fixed in 2.31.1. Check in **Arcade › Controllers › Test input**: the D-pad lights up as you press it. If not, use **Map buttons**, and use the screen for Back, Skip and Cancel.

### "Black Book doesn't know that file type"
The file isn't a game file for any console Black Book supports (see the file types under Adding games). Zip, 7z and rar archives aren't opened: extract the game first. For PlayStation, pick the **.bin**, not the .cue. Some files, such as NKit and CD-sized .iso images, are checked by their contents, so Black Book can tell PS1, PS2 and GameCube apart.

### Adding a game that's already in your BlackBook folder
It's added where it is, no copying. If it was in the wrong console folder or in Received, it's moved into the right one. **Clean up** removes exact copies named like "Game (1).iso".

### A game file ending in ".iso (1)"
Older versions could save a second copy as "Game.iso (1)" (the number after the extension), and then start that name even after the file was renamed, so Dolphin stopped at a black screen. Since 2.31.4 Black Book renames such files back once, when the clean name is free, re-links your games, and always starts the real file in the folder. A clash now gets "Game (1).iso" instead.

### Controller presets (Dolphin and NetherSX2)
GameCube (or PS2) ⚙ › Extra tools › **Controller presets** keeps your controller set-ups on this phone, sends one to a team mate, and puts it back on another phone.

**Set up Dolphin.** The first time you open GameCube / Wii ⚙ (or tap Play before it's finished), Black Book opens **Set up Dolphin**: five steps, one main button that does the next one, and ticks that check themselves when you come back.

**Close Dolphin before Set up.** Dolphin keeps its controls in memory and writes them back when it closes, so if it is open in the background it puts its old, empty controls back. Set up asks you to swipe Dolphin away first, then checks each controls file after writing it. If port 1 still comes up empty, Controller presets shows **Apply again**. The built-in PS5 DualSense profiles (GameCube and Wii) are listed under **Built in** in Controller presets, so you can Save, Share or put them in Dolphin.
1. **Install Dolphin.** **Get Dolphin** opens its Play Store page. The tick appears once it's installed.
2. **Open Dolphin once**, so it makes its settings.
3. **Add your game folders in Dolphin.** In Dolphin's game list tap + (Add folder) and pick BlackBook › Games › GameCube, then do the same for Wii. Only Dolphin can ask Android for this. After step 4 the step shows GameCube ✓ Wii ✓.
4. **Connect Dolphin's folder.** Android asks once: pick **Dolphin**, then **Use this folder**. Black Book checks the connection is still working every time. If you reinstall Dolphin, the old connection stops working. Black Book says so, opens the picker for you, and carries on.
5. **Apply settings and controls.** Close Dolphin first (the **App info (Force stop)** button helps). This changes only the settings it needs (on-screen controls off, landscape, analytics off, games in subfolders) and puts in Black Book's PS5 DualSense profiles as "Black Book default": GameCube port 1 and Wii Remote 1. Backups of the old settings are kept.

Once everything is ticked, the ⚙ panel shows **Dolphin: all set ✓** at the top (tap it to check or apply again), then the usual settings. **Controller presets**, **Dolphin settings file**, **Controls in Dolphin** and the **launch log** are under **Extra tools**.

**Set up NetherSX2** (PS2 ⚙) works the same way with three steps. Black Book ticks **Install** itself. You tick **Open it once** (your own console's BIOS, and the BlackBook › Games › PS2 folder) and **Controls and no on-screen buttons** (Controller Settings, then Touchscreen › Touchscreen Controller View › None), because Black Book can't look inside NetherSX2.

**Controller presets** (Extra tools) lists your saved profiles under GameCube and Wii headings. **From Dolphin** copies every profile you saved in Dolphin (Profile › Save), and **Add file** adds a profile .ini. Each card has **To Dolphin** (then in Dolphin: Input › Port 1 or Wii Remote 1 › Profile › Load), **Save** (Downloads/Black Book), **Share**, **Send** and **Remove**. The **Dolphin settings file** tool copies, saves, shares or puts back Dolphin.ini.

If the buttons don't respond after Set up, in Dolphin open Settings › GameCube Input › Port 1 › Profile, choose "Black Book default" and tap Load.

**NetherSX2 / AetherSX2** has no shared folder, so Black Book can't put files into it. **Save & steps** saves the profile to Downloads/Black Book and shows how to copy it into Android/data/xyz.aethersx2.android/files/inputprofiles, then load it in Controller Settings › Load Profile. To turn the on-screen controls off: Settings › Controller Settings › Touchscreen › Touchscreen Controller View › **None**.

Each preset card has the same five buttons: **To Dolphin** (or **Steps** for NetherSX2), **Save** (to Downloads/Black Book; the message shows where), **Share** (Android's share menu, to email or upload it), **Send** and **Remove**.

**Send** sends just that one profile over Team Link, after they accept. It lands in their Controller presets as well as the folder they choose. Presets never include games, BIOS or saves.

### "App not installed" when updating
That's a signing mismatch from a test build. Make a backup first, uninstall, install the new APK, then restore.

### Big text
Black Book works with Android's larger text sizes. The bottom bar's labels stop growing at 1.3x so all seven tabs fit; everything else grows with your setting. At around 200% some cards can be clipped.

## Privacy and security
- **Local-first**: no account, no cloud, no analytics. Everything works offline.
- **Encrypted database**: the app's data is encrypted (AES-256-GCM) with a key kept in Android's Keystore.
- **No cloud backup**: Android backup and device-to-device transfer are off for Black Book. Use `.blackbook` backups instead.
- **Team Link shares only** your team profile, scores and trackers. Vault, assets, jobs and photos are never shared automatically. You can choose to send a file or a save, and game titles and fingerprints are compared so a link-up or netplay uses the same game.
- **Never ROMs**: Black Book never downloads, bundles, links to or sends games or BIOS files. Send save only sends saves.
- **The vault** is encrypted separately with your passcode; screenshots are blocked while it's open; there is no recovery.
- **Files you export** (backups, shares, PDFs) leave the app's protection. Protect `.blackbook` files with a PIN or passphrase, and delete old copies when you no longer need them.

## What changed in v2.36
- **One Jobs feature.** SOPs are gone as a separate thing: each one became a regular job (Not started) with its steps, safety and torque, media, parts, machines and description. A backup copy of your data was kept first.
- **Run** any job step by step; **Repeat this job** makes a fresh copy with nothing ticked.
- **Tabs:** Home, Assets, Jobs, Parts, Team, Arcade, and (from v2.36.1) **Ref**. **Shift** stays on Home.
- **Crew is now Team** (and Crew Link is Team Link).

## What changed in v2.36.1
- **In-app camera** (Quick photo, jobs, steps, assets, parts, team photo and label scans): two always-visible shutters — **photo** (snaps at once) and **video** (tap to start, tap again to stop). No Photo|Video toggle. **Flash**, **zoom** (pinch or slider; ultra-wide / tele lens chips when the phone has them), **tap to focus**, switch camera, **Gallery**. Needs the microphone for video with sound. If it can't start, **Use the phone camera** opens the phone's own camera app.
- **The strip**: each photo and video lands in a strip of thumbnails (videos show a small badge). Tap one for a quick **name** or **note**. Tap **Name this set** for a short title. **Done** saves them; **Move to a new job** makes a Not started job with the whole collection, then **Stay** or **Go to job**.
- **Ref** is back on the bottom bar (seventh tab). Labels fit on an S24 Ultra.
- **Invite to team** sits on the Team banner — one tap for the QR, Copy and Share. Admins only; everyone else sees a clear note. The Team panel still has Invite someone.

## What changed in v2.37: Team Link you can rely on
- **It keeps trying.** If a connection fails, Team Link tries again by itself (after 2, 4, 8 … up to 30 seconds). Either phone can start the link, so two phones with the same name now link too. If both connect at once, one link is kept.
- **Joining is quicker.** The invite QR now says where to find the admin's phone on Wi-Fi, so scanning it connects straight away when you're on the same network. While you join, your phone only searches (the admin's phone is the one that's found).
- **One progress screen.** Join a team › step 3 shows each step with a tick and how long it took, and one **Retry** button.
- **Allow card.** The admin sees a large slide-up card with the 4 digits and **Allow** / **Not now**. It closes by itself after 90 seconds or if the other phone goes.
- **No more stuck joins.** If the link dropped just after the admin tapped Allow, linking again finishes the join without a new invite.
- **It notices when a phone goes** (no reply for 30 seconds) and reconnects when it comes back.
- **Switching apps doesn't stop it.** Team Link keeps searching for 2 minutes in the background, and all the time while you're joining.
- **Better checks.** Join a team step 1 asks for exactly what your Android version needs, and warns about Wi-Fi off and battery saving (Samsung: Battery › Black Book › Unrestricted, and take it off Sleeping apps). **Open battery settings** takes you there.
- **Test Team Link** (Team › Team › Test Team Link, or Team Link activity › Test with a phone): run it on both phones at the same time. Each line goes green, amber or red, with a plain fix: permissions and switches, Wi-Fi, Nearby, secured link, and a timed round trip (1 KB, 100 KB, 2 MB of random bytes, no team data).
- **Export debug log** (Team Link activity, or the test screen): the last 2,000 Team Link lines as a .txt file, through the share sheet so you choose where it goes. Names are shortened to initials, and keys, codes, invites and team data are never in it. Nothing is sent automatically.

## What changed in v2.36.3
Thanks to crofty88 for the reliability work in this release.
- **Joining a different team** now clears the old team's people, scores, shared trackers, events and team photo from this phone, so nothing from your old team goes to the new one. You're told this before you join. Your own jobs, assets, parts and vault are not touched.
- **Team Link**: a phone that has left or been removed from the team is cut off straight away and can't send or receive.
- **Restoring a backup** is safer: nothing changes until every part has been checked, and if anything goes wrong your data is put back as it was. If the file is missing a few attachments, the rest still restores and the summary tells you how many were skipped.
- **Old SOP backups** restored twice don't make duplicate jobs.
- **Deleting** a photo or video only removes it from that item (a repeated job may still use the file). To free the space, use **Me › Settings › Storage & backups › Clean up unused files**: it lists the files nothing uses and deletes them only when you confirm. Vault files and anything from the last 24 hours are never touched.
- **Repeat** gives the new job its own copy of the attachment details. Changing the energy sources on a step clears its "de-energised" tick.
- **Vault**: the edit screen hides its fields when the vault locks. Imported vault photos stay inside the encrypted vault.

## What changed in v2.36.2
- Jobs: no Open / Waiting / Done / Not started on lists, filters or cards. Progress only while you Run a job. Repeat and Run stay.
- Team member page: scores removed (name, colour and WhatsApp only).
- Home: the **Backups** tile is now a **Team** shortcut (opens the Team tab). Backups stay under Me › Settings › Storage & backups.
- The in-app camera now has **two shutters side by side**: photo and video, always visible. Videos join the strip with a badge. Team photo uses the same camera. Mic permission for video with sound; ultra-wide / tele when the phone has them.

## What changed in v2.38.2
- **Team Link finds phones on Android 13 and newer.** Nearby needs the **Location** permission as well as **Nearby devices**, even though nothing is tracked. Black Book now asks for it (Approximate is enough). If you said no before, the **Allow Nearby** screen opens and takes you to the right place: Settings › Apps › Black Book › Permissions › **Location** › Allow, and **Nearby devices** › Allow. Also switch Location on in quick settings.
- **Use Nearby only** never stops Wi-Fi from working when Nearby isn't running. **Retry** and turning Team Link off and on clear it.
- A phone that is already in your team is no longer told "the admin needs to tap Allow" when a reconnect fails.
- While two phones are linked, Black Book shows a small **Team Link** notification and keeps the phone's Wi-Fi awake, so the link doesn't drop after about a minute. On Samsung also set Battery › Black Book › Unrestricted and take Black Book off **Sleeping apps**.
- The debug log now names the Nearby problem in words and says how each link ended.

## What changed in v2.38.3
- **A file sent to your team now asks you.** When a team mate sends you a file, video, save or backup, Black Book shows an **Incoming** screen with **Accept**, **No** and **Later**. Nothing is saved until you tap Accept. If Black Book is in the background you get a notification; tap it and the question appears. To allow it: Settings › Apps › Black Book › Notifications › Allow. Both phones need v2.38.3.
- **The sender sees what really happened.** The transfer says **Delivered, waiting for X to accept**, or **Not delivered** with the reason. If the other phone is not linked, it is kept and sent again by itself when they link (for up to an hour). Keep Black Book open on both phones.
- **Team Link activity** now lists every offer: offered, delivered, accepted, declined, sent, received, and anything that went wrong with a suggested fix. Items waiting for you also show in the count on the Team card and under Team › Share › Received.
- **Fixed: the Team Link activity page going grey** after a while. Rows now have their own identity and one odd entry can no longer blank the page. If something does go wrong it is written to the debug log.

## What changed in v2.38.4
- **You now see a file arrive.** After you tap Accept, a **Receiving** screen shows the percent, how many MB of the total, the speed and the time left. You can **Hide** it; the transfer carries on and shows in Team Link › Files. If Black Book is in the background, a notification shows the same progress, then **Received** or **did not arrive**.
- **A received backup can be restored.** When a .blackbook backup arrives, Black Book checks that the size and SHA-256 match what the sender had, then gives it its real name. The result screen has **Restore from this backup** (then the usual PIN prompt and preview, and nothing is imported until you confirm), **Keep in Backups** and **Save / share**. If the file does not match, you are told and nothing is kept.
- **Backups › Received from team** lists these files, including a backup received on 2.38.3 that was stuck as a `.part` file. Each one can be restored, kept in the app, saved or shared, or deleted.
- The log no longer says **Received** or **Sent** twice for one transfer. Both phones need v2.38.4.

## What changed in v2.38.5
- **Fixed: Restore on a backup you received from a team mate said "That file isn't a Black Book backup or share file".** A backup sent through Team Link travels as a standard zip, and Restore only recognised Black Book's own protected format. Restore now opens both. Nothing has to be sent again: tap **Restore** on the file already on your phone (Backups › Received from team, the Files card in Team Link, or **Restore from this backup** on the result screen).
- Backups sent this way have no PIN of their own (they were already encrypted on the way over and you chose to accept and restore them). Keep one in the app or save it only where you trust.
- A received backup that was left half-named from 2.38.3 or 2.38.4 now shows under Received from team and is never cleaned up automatically. Both phones should be on v2.38.5.

## What changed in v2.38.6
- **Fixed: a full restore from a received (or any large) backup failed at Import with "Import failed. Your previous records were kept".** The preview screen closed the backup file just before the import tried to read it. The import now keeps the file open until it has finished.
- **Replace on a full restore now goes straight to the import** (a progress screen with what it is doing and how far it is), with no empty "Where should it go?" step. Merging a job, machine or group still shows the duplicates and machine-matching step.
- **If an import fails it now says why** (for example "Not enough free space: needs about 480 MB, 210 MB free") and has **Share log**, **Try again** and **Close**. A free-space check runs before anything is changed.
- **One damaged or missing attachment no longer fails the whole restore.** It is skipped and counted on the summary (and named in the log). A full disk or a locked vault still stops it.
- **Game saves**: an empty save file no longer breaks a Full transfer, and save states are copied straight from the file instead of being loaded into memory.
- **New: App debug log** (Settings › About › App debug log, and Share log on a failed import). It is a .txt of the import, restore and backup steps and errors (error type, message and a short stack), with the app version, Android version and free storage. No names, jobs, photos, keys or vault data. Nothing is sent unless you choose where to share it.
- Settings › About now shows the real version.

## What changed in v2.39
- **Select several, then act on them all.** Press and hold a card on Jobs, Parts, Assets and machines (also inside a group), Projects, Docs and manuals, Backups (and Received from team) or Vault logins. That item is selected and a tick shows on it; tap others to add or remove them. The top bar shows **X**, **N selected**, **Select all** and a **⋯** menu. Back or X leaves selection and changes nothing. The bottom bar has the same actions each item already has on its own: **Share**, **Export** (Jobs and Parts), **Link machine** (Jobs and Parts), **Move** and **Duplicate** (Assets), and **Delete** everywhere.
- **Delete asks first, then lets you undo.** A slide-up panel says "Delete 5 jobs?" with a red **Delete** button. After it you have 8 seconds to tap **Undo** on the snackbar. Photos, videos and attachments are removed the same way a single delete does it, and come back with Undo. Vault logins need the vault unlocked and keep their extra confirmation.
- **Full transfer can now include your vault, locked.** On **Send to team › A full backup** turn on **Include the vault**. It goes only as it is kept on the phone: sealed with your vault passcode, never as plain text, after you have unlocked the vault and confirmed. The new phone asks for the vault passcode when you restore; a wrong passcode lets you try again, or **Skip vault** restores everything else. The preview shows **Vault: N logins (locked)**.
- **Full transfer now carries all your Arcade files.** Games you imported yourself (including ones kept in the BlackBook folder, as far as the phone lets Black Book read them), saves, save states and other per-game files. The preview shows how many games, saves and states, and the size. BIOS files are never sent. Turn **Include my Arcade game files** off to send only saves and states. Cover art: Black Book does not keep any. Dolphin and NetherSX2 links are not moved.
- **New: Arcade transfer** (Arcade › **Arcade transfer**, and **Send to team › Arcade transfer**). Pick a team mate, see what goes, tap **Send**. They get one **Accept all** for the whole batch; the files then arrive one after another with **3 of 12** progress, and each is checked. A file that fails shows **Retry** on its own; the rest carries on. If the link drops, it carries on when you link again (Black Book keeps trying for up to an hour). Nothing is merged until the other person taps **Merge into Arcade**, which never replaces games, saves or settings already there and never touches anything else on the phone. Game files are for moving to your own phone: Black Book does not bundle, download or link games or BIOS, and there is no shared library.

## What changed in v2.39.1
- **Fixed: games that came over with Arcade transfer would not play** ("Permission Denial … requires that you obtain access using ACTION_OPEN_DOCUMENT"). A game record that arrived in an earlier backup or transfer still pointed at a folder on the *other* phone, and the new copy was never used. Now every game file is written into this phone's own storage, the other phone's folder link is dropped, and the game plays from the copy. A game that still has no file says **Needs the game file: ask for it again or add it** instead of showing an error.
- **Each game file is checked.** A game's id is its own checksum; a file that does not match is refused (the game stays marked as needing its file) and a copy of the wrong size already on the phone is replaced.
- **PS2, GameCube and Wii games are now sent** with Arcade transfer (they were never in the list before: they are links to files for NetherSX2 or Dolphin, not games kept by Black Book). The other phone copies each one, in chunks, into its own BlackBook folder (Games/PS2, GameCube or Wii) and links it. With no BlackBook folder yet they wait, and **Merge into Arcade** finishes once Arcade › Folders is set up. A game Black Book can no longer open is named on the send panel instead of being skipped silently.
- **No size limit** between phones on 2.32 or later. Big games stream in pieces with their own progress, and the other phone's free space is checked first (room for the biggest console game twice while it is moved into the folder).
- You do not have to send everything again if the games already arrived: open the game once and it repairs itself. A game whose file did not arrive needs to be sent again.

## What changed in v2.39.4
- **Turn the GameCube / Wii screen.** GameCube ⚙ now has **Screen direction**: **Landscape**, **Portrait (turned 90°)**, **Reverse landscape** or **Auto** (follows how you hold the phone). It is Dolphin's own setting, so it applies to GameCube and Wii. Black Book asks you to close Dolphin first, keeps a copy of the old settings (Config/Dolphin.ini.blackbook-backup) and changes only that one setting. Then fully close Dolphin and open it again.
- **Set up Dolphin no longer puts the screen back to landscape.** It keeps the direction you chose and only sets Landscape when Dolphin has none yet.

## What changed in v2.39.3
- **Choose what to restore.** On the Import screen (Backups › Import, or a backup received from a team mate), every row in **Contents** is now a tick box: Machines, Groups, Jobs, Steps, Photos, Videos, Voice notes, Parts, Procedures, Documents, Projects, Vault, Settings, Arcade games / saves / save states, Shift and the rest. Everything is ticked to start with, and **Select all / Select none** are above the list. Only what is ticked is restored; everything else on this phone is left exactly as it is.
- The button says what it will do: **Replace** (everything ticked, same as before), or **Restore 3 of 9** when you picked some. Restoring only some replaces just those categories. Replace-everything is only offered when everything is ticked. A share of one section or item is merged instead (**Merge 3 of 9**).
- Things that belong together stay together: ticking **Steps** ticks **Jobs**, ticking **Machines** ticks **Groups** (a short note says so), and unticking Jobs or Groups unticks Steps or Machines. **Photos, Videos and Voice notes** are restored with the steps, parts or machines they belong to; ticked on their own, they are skipped and a note tells you which to tick.
- The vault passcode is asked for only when **Vault** is ticked.
- Works for both file backups (ZIP) and the locked (passcode) ones.
- **Fixed: "Cancel" showed as "Cance" and "l"** beside Replace. Cancel and the action button now always stay on one line (the text shrinks a little if the space is very small), on every screen that has two buttons side by side.

## What changed in v2.39.2
- **Fixed: folding the phone (or turning it, or switching apps) during a transfer.** The app used to ask "receive this file?" again for files of a transfer you had already accepted, and a second return to the app while that box was open could freeze it. Now an accepted transfer is never asked about again, a transfer that is already arriving is never offered twice, and a dropped link carries on from where it stopped, by itself. If it cannot, you see one **Transfer stopped** line with **Cancel transfer**, not a stream of invitations.
- **Cancel and No are final, on both phones.** Cancel (on the Files list, in the progress box, or **Cancel transfer** on an Arcade batch) or No tells the other phone, which stops and forgets it. The automatic retry never offers it again. Only you tapping Send again starts a new offer.
- **Arcade transfer: choose what to send.** The panel lists your games by console with each game's size and its saves and save states underneath. Everything is ticked to start with; **Select all / Select none** work for the whole list and for each console, and the total shows how many files and how much data will go. Only ticked items are sent, and the other phone still accepts once for the whole batch.
- If Black Book ever crashes or freezes, the error is now written to the debug log (Settings › Debug log) with the time the app left and came back and the screen size, so it can be sent to us.

## Legal and licences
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

## Version history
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

## For developers
- **Tools**: Flutter (stable, Dart 3.13+), Android SDK and NDK, CMake 3.22.1. `flutter pub get`, then `flutter analyze` and `flutter test` (every release runs both, plus `cd android && ./gradlew :app:testDebugUnitTest`).
- **Build**: `flutter build apk --release --split-per-abi --target-platform android-arm64`. Only arm64 is shipped, as `BlackBook-vX-arm64.apk`.
- **Version numbers**: the Android versionCode goes up by 10 per dot release (2.31 = 7100, 2.31.1 = 7110). The pubspec build number is versionCode − 2000 (`version: 2.31.1+5110`), because the arm64 split adds 2000.
- **Internal names kept from Fix-it** so updates install over it and data stays readable: application ID `uk.demo.fix_it`.
- **Cores cache**: the native emulator cores are built once and cached. `python3 tool/cores_cache.py check` must print *reuse cached .so* for every core before a release build.
- **Web preview** (screenshots): `flutter build web`, serve `build/web`, and open with `?screen=…` (keys in `lib/dev_shots.dart`). Rebuild and restart the server after changes.
- **Docs**: edit `assets/help/guide.md` (shown in the app) and this generator, then run `python3 tool/gen_readme.py`. A test checks the README contains the guide word for word. Also update `docs/emulation.md`.
- **Release process**: tag the previous release `-stable`; branch, commit, push; merge to `main` with `--no-ff`; tag `vX-prototype`; `gh release create --prerelease` with the APK and screenshots (each under 25 MB); then `gh release download` and check the sha256 against the local APK.
- **Rules**: licence-compatible cores only; never bundle, download or link ROMs or BIOS files; fully offline; only crew profile, scores and trackers are shared automatically.
