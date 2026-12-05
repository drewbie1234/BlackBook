# Shop-Floor Maintenance Companion – Concept Review and Requirements

**Status:** v1.4, **Scope frozen for prototype** · **Date:** 10 October 2026 · **Platform:** Flutter, Android first (Samsung Galaxy S24 Ultra), iPhone later · **Builder:** Grok Bot

---

## Final review (before prototyping)

### a) Remaining open questions

Everything else is resolved (see section 10, Decisions, D13–D23). v1.1 applied the accepted final-pass proposals (A1–A20, B1–B12; see `final-pass-proposals.md`). v1.2 applied the user's feature picks for 3.15 (D20). v1.3 restores simple shift handover notes, adds a Later local shift-report join (D21) and adds a Phase 2 shift planner (C15) and removes C7 consumables tracking (D22). v1.4 applies the user's answers to `review-v1.3.md` and **freezes the scope**: new ideas go to the parking lot (section 12) (D23). One point remains:

1. **"Tek 4" control:** the exact make of the converted basic CNC control on the EDM machine (possibly a brand beginning with "H"). This only affects the example data and which alarm reference pack is worth building first.

*Resolved:* colleague installs (D15) and the AI tidy-up (D16).

### b) Sanity check of direction and scope

**The direction is sound.** The app is a personal, offline-first, encrypted toolkit with no built-in company data, fully custom datasets, user-defined views and links, and Flutter on Android. That matches what the user asked for.

**Scope:** the MVP is large (13–17 weeks indicative). The recommendation is to keep the MVP list but deliver it in two installable drops:

- **1a: data core.** Datasets, views, links and Search RS, global search, jobs and photos (with locked quick capture), notes, PDF library, vault, calculators/reference, manual backup and the health check.
- **1b: SOP capture and project lists.**

Each drop is usable on the phone straight away.

**Contradictions found and resolved in this version:**

| # | Contradiction | Resolution |
|---|---------------|-----------|
| 1 | "Offline-first, no network" vs RS lookups and public PDF downloads | Everything works offline. The network is used only when the user taps a link, uses Search RS or downloads a public PDF. |
| 2 | Backups stay on the phone vs the risk of losing the phone | On-phone backups don't protect against loss or failure of the phone. Backups are manual only, and the health check shows the date of the last manual backup (V2). |
| 3 | "No redistribution of imported documents" vs sharing with colleagues | Share packages leave out imported PDFs and manuals by default, and share links to public PDFs instead. |
| 4 | "Single user, no sync" vs sharing | It is still a single-user app with no server or sync. Sharing is a manual exchange of encrypted files, plus on-screen QR codes for config/settings between phones, always with an import preview. |
| 5 | Jobs listed video as "Later", but SOP capture includes video in the MVP | Jobs now reuse the same capture tools (video and on-device voice) in the MVP. |
| 6 | Voice-to-text for jobs was "Should", although the speech engine ships in the MVP | Moved to Must, since it reuses Android's built-in recogniser. |
| 7 | The vault was "generic logins only", but now holds any login | The security requirements are unchanged and strong. The vault is excluded from share packages, and the IT note stays minor. |
| 8 | Effort assumed a part-time human developer | Grok Bot builds the app. Estimates are now relative sizing, and elapsed time mainly depends on how quickly the user can test each build on the phone. |
| 9 | The target was Android 8+, but the device is an S24 Ultra and on-device speech needs Android 13+ | Optimised for the S24 Ultra on its current Android version. The minimum is Android 10, with voice capture switched off below Android 13. |
| 10 | Manual record entry was a Should, but creating assets by hand was a Must | Adding and editing records by hand is now a Must (A1). |
| 11 | Search target of 10,000 items vs testing at 50,000 records | One target: under 300 ms at 50,000 records (A2). |
| 12 | Control platform was both a column role and a pick-list table | The role values are the single source (A3). |
| 13 | QR "backups" would be gigabytes of photos and video | QR is for config/settings only; backups move as encrypted files (A11). |
| 14 | Crash reporting implied an online service | Replaced by a local crash log the user exports manually; no analytics (A8). |

### c) Improvement ideas for a maintenance engineer

**Status:** the five Must items (I1–I5) are **confirmed** and in the MVP. The Should and Later items are **nice-to-haves**; the user is fine either way, and they can be dropped or deferred without affecting the scope.

| # | Idea | Priority |
|---|------|----------|
| I1 | **Fault/fix history by alarm code:** each job has alarm code fields. Searching an alarm code (e.g. "25000") shows every past fault and fix across assets, plus the matching reference-pack entry. | Must |
| I2 | **Quick capture:** one button on the home screen (and a widget later) for a photo, voice note or clip that goes into an "Inbox" or the open job, to be sorted later. | Must |
| I3 | **Favourites and recents** for everything: records, tables, calculators, SOPs and PDFs (including PDF pages). | Must |
| I4 | **Quick thread/torque lookup:** type "M8" to get pitch, tap drill, clearance hole and typical torque by grade, with a metric/imperial toggle. | Must |
| I5 | **Dark mode, high contrast and a "glove mode"** with even larger tap targets and fewer gestures. | Must |
| I6 | **PM checklists:** recurring checklists per asset (daily, weekly, monthly), run in guided mode, with local reminders and a completion history. | Should |
| I7 | **Isolation/LOTO register for each asset:** record the isolation points once and reuse them in jobs and SOPs. | Should |
| I8 | **Android home-screen widgets:** search, Search RS, quick capture and a favourite calculator. | Should |
| I9 | **S Pen support** on the S24 Ultra for photo markup, handwritten notes and sketching on PDFs. | Should |
| I10 | **Offline shop-floor map:** import a floor plan image or PDF, pin assets on it, and tap a pin to open the asset. | Later |
| I11 | **"Share to app" from other apps:** share text, a PDF or a link from the browser, email or Teams into a note, job or Search RS. | Should |

### d) Clickable prototype: screens

The prototype is a Flutter build installed as an APK on the S24 Ultra. It uses only **synthetic dummy data** generated for the prototype, with no company data, and is tested in light and dark mode and with gloves.

**Technical spikes run inside the prototype:**

- **Spike 1, backup and restore (A4):** run a complete manual backup protected by a user-chosen PIN, then restore it on a second Android device or a wiped install, with Argon2id key derivation and attempt limits.
- **Spike 2, voice and audio (A7):** on the S24 Ultra, record audio and get an on-device transcript at the same time, or via `EXTRA_AUDIO_SOURCE` on Android 13+, using Samsung's and Google's recognisers. Decide what to fall back to if that doesn't work.

1. **Unlock and first-run guide:** app lock with fingerprint (mocked), then the first-run guide: import a first CSV, set up the RS templates, and an optional "DEMO" dataset (A16).
2. **Home:** the search bar, quick capture button, Search RS, favourites and recents, and pinned views.
3. **Global search results**, grouped by type, including an alarm-code result (I1).
4. **Dataset list:** cards with a saved view switcher, filters and grouping.
5. **Record/asset detail page:** grouped fields, highlights, link buttons (RS), and linked jobs, notes, documents, SOPs and credentials.
6. **Import wizard:** pick the file and sheet; then the detected column types, key column and roles preview; then the merge preview on re-import.
7. **View customiser:** card and detail fields, order, labels, hidden fields, groups and highlight rules.
8. **Link template editor:** a live URL preview using the two RS templates, plus the Search RS action from selected text.
9. **Job page:** fault, alarm code, actions, and the photo/video gallery.
10. **Camera screen:** the gentle reminder about company part information, then photo markup.
11. **SOP capture:** a step list with an add-step sheet (photo, voice, text, PDF page), drag to reorder, and step fields (PPE, LOTO, torque).
12. **SOP guided mode:** one step per screen, with checkboxes, LOTO confirmation under the fixed site-procedure notice (A9), and up/down reordering in glove mode (A12).
13. **Calculator** (3-phase motor full-load current, showing the formula, steps and assumptions) and the **quick thread/torque lookup** with its friction and grade assumption shown, plus the metric/imperial toggle.
14. **Reference table viewer:** metric thread table with its source shown.
15. **PDF library and viewer:** opening a manual at a linked page.
16. **Vault:** locked, then unlocked list, then an entry with reveal, copy and the clipboard countdown.
17. **Project part list:** items from datasets or RS, quantities, and CSV/XLSX export.
18. **Settings:** units, dark/glove mode, manual backup (complete, protected by a PIN, with a size estimate), backup export, the data inventory, the local crash log, and the share package.
19. **Today card (V1):** your shift today and next, open jobs, due items, (Today removed, D24).
20. **Health check (V2):** the date of the last manual backup, backup size, and storage use for each module, with green or amber badges.

---

## 1. Vision

**A fully interactive resource in your pocket.** There is a great deal for a maintenance engineer to remember. This personal phone app puts the knowledge needed for day-to-day repairs in one place: reference tables, electrical and fluid-power guides, calculators, the user's own imported lists, equipment logins, manuals, notes and job photos. Everything is cross-linked, works offline and stays on the phone. The aim is to save time at the machine and support professional, right-first-time work.

**Principles**

- **One go-to source.** If it's needed to fix a machine, you can reach it in three taps or one search.
- **No company data built in, and no fixed schema.** The app ships empty of company information. The user imports their own lists from any CSV or Excel file, and the app builds each table around the user's own column headers. All of it stays local and encrypted.
- **Offline-first.** Every feature works with no signal. There is no analytics and no online crash reporting. The network is used only when the user taps a link, uses Search RS or downloads a public PDF.
- **Public sources, not copied books.** Reference tables are rebuilt from public standards data, with sources stated. The app links to, or downloads, freely published PDFs instead of redistributing copyrighted book layouts (e.g. Zeusbook is the inspiration, not the source). The user can still import their own documents.
- **Metric first.** Imperial is a secondary option, switched with a toggle.
- **Built for the shop floor.** It works one-handed, with gloves, in poor light and in noise.

## 2. Users and shop-floor scenarios

**Primary user:** a single maintenance engineer in an aerospace machine shop, using a Samsung Galaxy S24 Ultra (512 GB). Colleagues can receive shared packages (see 3.14). The equipment covers CNC grinding, EDM (including the "Tek 4" machine), automation cells, FANUC robots, Mitutoyo CMMs and wash tanks. The work spans electrical, mechanical, automation, robotics and machining.

| # | Scenario | What the app does |
|---|----------|-------------------|
| S1 | A grinder is down with a spindle drive fault | Search the asset, open its linked drive manual at the bookmarked page, check past jobs and notes for the same alarm, and log a new job with photos. |
| S2 | A replacement proximity sensor is needed | Search the part number across the user's own imported lists. The card shows the columns the user chose to see, and an "RS" button built from the user's template opens the RS product page. If there is no RS number, long-press the description and choose **Search RS**. |
| S3 | A FANUC robot teach pendant asks for a login | Unlock the vault with a fingerprint, find the "FANUC R-30iB – default" entry and copy the password (the clipboard clears automatically). |
| S4 | A motor is being rewired star/delta | Open the star/delta diagram, then use the motor full-load-current and cable-sizing calculators. |
| S5 | A tapped hole on a fixture needs repairing | Check thread tables for the tap drill, thread pitch and tolerance class. Use the fits calculator for a dowel bore. |
| S6 | A wash tank pneumatic valve is leaking | Identify the valve from the ISO 1219 symbol guide, check the cylinder force calculation, and attach the valve datasheet to a note. |
| S7 | A shift handover | Review the job list and open notes, and export a job summary (PDF) to share. |
| S8 | A tricky repair has been done for the first time | During the job, capture photos, voice notes and short clips at each step. Afterwards, tap "Turn this job into an SOP", tidy up the draft, and run it in guided mode next time. |
| S9 | A small project needs fixings and fittings | Create a project part list, add items with Search RS and from the user's own lists, set quantities and export the list. |
| S10 | A colleague needs the same procedure | Export the SOP as an encrypted share file. The colleague imports it into their copy of the app. |

## 3. Modules and requirements

Priorities: **Must** = MVP, **Should** = next release, **Later** = backlog.

### 3.1 Engineering reference (Zeusbook-style)

- **Must:** Browsable, searchable tables: metric/UNC/UNF/BSP/NPT threads with tap drill sizes; ISO 286 limits and fits; general tolerances (ISO 2768); material properties (common steels, aluminium, titanium, nickel alloys and plastics); hardness conversion; unit conversions. Tables are **rebuilt from public data**: values come from freely published derivatives (e.g. manufacturer catalogues and published data sheets), never copied from paid standards such as ISO 286, ISO 2768 or BS 7671. The source is cited on each table, and a reference build plan lists every source (A10). Freely published PDFs (e.g. manufacturer catalogues and datasheets) are linked or downloaded on request, not bundled. **Metric first, with an imperial toggle.**
- **Must:** Quick thread/torque lookup (I4): type a size such as "M8" to get pitch, tap drill, clearance hole and typical torque by grade. The **friction and grade assumption is always shown** next to torque values, with a link to the bolt torque calculator for other conditions (B3).
- **Should:** Favourites and recently used tables. Tables the user imports are ordinary datasets (A15). Also bearing designations, O-ring sizes, keyways and circlips.
- **Later:** Interactive drawings (e.g. thread profile with dimensions), and surface finish (Ra/Rz) conversions with process guidance.

### 3.2 Electrical charts and guides

- **Must:** Wire gauge (mm² / AWG) with current ratings taken from freely published cable manufacturers' data, clearly marked as indicative only. Users should check against BS 7671 and the manufacturer's data. Fuse and MCB types and curves (B/C/D). Resistor colour code (interactive). Star/delta wiring diagrams. IP ratings. Cable colour codes (harmonised and old UK).
- **Should:** Contactor/overload selection guide, motor terminal box layouts, sensor wiring (PNP/NPN, 2/3/4-wire), 4–20 mA loops, thermocouple/RTD colour codes.
- **Later:** Interactive circuit snippets, e.g. a DOL/star-delta starter with tap-to-highlight current paths.

### 3.3 Pneumatics and hydraulics

- **Must:** ISO 1219 symbol library (valves, actuators, FRLs, pumps), with search by name and by picking the symbol type. Port and thread sizes and fitting types.
- **Should:** Component guides (valve functions such as 5/2 and 5/3, cylinder types, seals), common fault-finding checklists, and hose/pipe sizing.
- **Later:** An interactive circuit viewer.

### 3.4 Calculators

- **Must:** A fast, offline calculator set with units shown on every field (metric by default, with an imperial toggle in settings and on each calculator), input validation, a copy-result button and an optional "save to note/job" action. Each calculator **shows the formula, worked steps and assumptions** (e.g. friction factor, power factor), **warns on implausible inputs** and remembers the last inputs (B2). Each one is tested against cited worked examples (A20).
- **Should:** History, favourites, and presets per asset (e.g. a spindle's maximum rpm).
- **Later:** User-defined formula calculators.

**Starter list (MVP: about 20)**

| Area | Calculators |
|------|-------------|
| Electrical | Ohm's law / power; 3-phase motor full-load current (kW, V, PF, efficiency); star vs delta current/voltage; cable voltage drop; resistor colour code ↔ value; series/parallel resistance; 4–20 mA ↔ engineering units scaling; PT100 resistance ↔ °C; VFD frequency ↔ motor rpm (poles, slip) |
| Machining | Cutting speed ↔ rpm; feed rate (fz, teeth, rpm); grinding wheel surface speed (m/s) and maximum safe rpm check; tap drill size; thread pitch diameter / 3-wire measurement; ISO 286 fit (hole/shaft limits and clearance) |
| Mechanical | Bolt torque (size, grade, friction); torque unit conversion; thermal expansion (shrink/press fits); right-angle trigonometry and chamfer; PCD / bolt-hole positions; sine bar setting; belt length and pulley speed ratio; gear ratio; material weight from dimensions |
| Fluid power | Pneumatic cylinder force (extend/retract); air consumption; hydraulic cylinder force, speed and flow; pump power; pressure unit conversion |
| General | Unit converter (length, pressure, temperature, torque, flow, power) |

### 3.5 Datasets: fully custom from import (core)

**Priority: Must.** Every list the user keeps is a **dataset** built entirely from their own CSV or Excel file. The app ships no fixed schema and no built-in list types of any kind. Assets are simply one dataset the user may choose to create (see 3.7).

- **Must:**
  - **Import CSV/Excel (.xlsx)**, choosing the sheet and the header row. Any number of columns can be imported, under the user's own header names.
  - **Auto-detect each column's type** from a sample of rows: text, number, date or URL. The user can override any type in the preview.
    - Values with leading zeros (e.g. `004512`) are kept as text so identifiers aren't damaged.
    - Dates are read as UK day/month/year by default, and the app asks when the format is ambiguous.
  - **Choose a key column.** The app warns about duplicate or blank keys.
  - **Optional, user-defined column roles.** No role list ships. The user creates their own roles (e.g. "Asset ID", "Part number", "Control platform") and tags columns with them. A role can be used across datasets.
    - Each role can switch on generic behaviours:
      - **Identifier:** boosted, prefix-matching search.
      - **Barcode (optional input):** scanning an existing barcode on a part label with the phone camera finds the matching record.
      - **Match key:** used to link records across datasets.
    - Columns without a role are still stored, shown and searchable.
  - **Add and edit records by hand** on the phone in any dataset, including creating a dataset from scratch (A1).
  - **Multiple datasets**, each with its own name, icon and settings.
  - **Re-import an updated file with a change preview and merge.**
    - Records are matched on the key column. The preview shows counts of new, changed (field by field) and missing records, plus any new or removed columns.
    - The user chooses how to handle missing records: keep, archive or delete. **Archived records stay linkable.** Records that are still linked to jobs, SOPs or notes can't be hard-deleted, and the merge preview shows those links (A18).
    - Columns the user added in the app, and personal notes, are never overwritten.
    - Each import is applied as one batch that can be undone.
  - **Add and rename columns later.** The user can add their own columns (e.g. "My notes" or "Last used"), rename columns, and change a column's type or role. Renaming doesn't touch the stored data.
  - **Saved import mappings**, so the next export from the same source maps automatically.
  - **Encryption:** all datasets live in the encrypted local database. The source file is deleted after import unless the user chooses to keep it.
- **Must: first-run guide (A16).** It walks through importing a first CSV and setting up the RS link templates. There is an optional synthetic **"DEMO"** dataset, clearly labelled and deletable in one tap.
- **Should:** Validation rules on columns (required, allowed values), and exporting a dataset to CSV, Excel or JSON with the user's own headers. Also a **personal columns** group that re-import never touches, and one-tap saved filter chips on the list screen (B11).
- **Later:** Calculated columns, and dataset templates the user can save and reuse.

### 3.6 Display customisation and custom links

**Priority: Must.** Each dataset looks and behaves the way the user sets it up, and every setting is saved with that dataset.

- **Must: display customisation**
  - **List cards:** the user picks the title, subtitle and up to about six further fields, in their chosen order.
  - **Detail page:** the user decides which fields appear, in what order, and how they are **grouped** into named sections (e.g. "Identification", "Electrical", "My notes"). Any field can be **hidden**.
  - **Labels:** the user sets a display label for any column without changing the imported header (e.g. show `PLC_TYPE` as "Controller").
  - **Highlighting:** the user can emphasise chosen fields (large text or a colour badge), and set simple rules such as "show amber when *Status* = Out of service".
  - **Saved views:** each dataset can have several saved views, each with its own sorting, filters and grouping. Views can be pinned to the home screen.
- **Must: custom links**
  - **URL templates** are user-defined patterns built from column values and shown as tappable buttons on cards and detail pages. Values are URL-encoded automatically. The main use is RS lookup by stock number or search term; other uses include project items, fasteners, fixtures and fittings. Examples:
    - RS product page: `https://uk.rs-online.com/web/p/{RS No}`
    - RS search: `https://uk.rs-online.com/web/c/?searchTerm={Part No}`
    - another supplier's search (placeholder): `https://supplier.example.com/search?q={Part number}`
  - **Quick Search RS:** from any text or field in the app (long-press, text selection or a field's menu), choose **Search RS** to open `https://uk.rs-online.com/web/c/?searchTerm={selected text}`. The same action is available from the home screen and, later, a widget. The target site can be changed in settings.
  - The full URL is previewed while editing a template. The link only opens when tapped, in the phone's browser. A button is hidden when its source column is empty for that record.
  - **Links between datasets:** the user links any column in one dataset to a matching column in another (exact match, ignoring case and trailing spaces). Related records then show on both detail pages, and the links refresh after each re-import.
- **Should:** Templates with more than one column, `tel:` and `mailto:` templates, and sharing a view's layout between datasets.
- **Later:** Conditional templates (e.g. a different site depending on the *Supplier* column).

### 3.7 Assets

- **Must:**
  - Assets are not a fixed module. They are a dataset the user imports or creates by hand, configured like any other (see 3.5–3.6). The headers and fields are entirely the user's own.
  - If the user marks a dataset as their asset list, it becomes the hub for jobs, notes, documents, photos and credentials. Its detail page shows the user's chosen fields plus all of those linked items.
  - A column the user tags with their own "Control platform" role lets the app offer matching reference packs. **That role's values are the single source of control platforms** (A3). There is no separate pick list.
- **Should:** **Reference packs for each control platform**, imported by the user from their own manuals or exports. Examples are a SINUMERIK alarm lookup, FANUC alarm codes and SIMATIC/TIA Portal diagnostic notes. An asset's page then offers the alarm lookup that matches the value in its control platform column.
- **Should:** An asset hierarchy built from a parent column the user nominates.
- **Should:** PM checklists for each asset, with local reminders (I6).

> **Example placeholder data only.** None of this ships with the app. The equipment below illustrates the kind of records a user might import. The headers shown are just one possible layout; the user's own file defines them:
>
> | Asset ID | Name | Make / model | Control platform |
> |----------|------|--------------|------------------|
> | EX-GR-01 | Example surface grinder | Demo (CNC grinder) | Siemens SINUMERIK |
> | EX-EDM-02 | Example EDM machine | "Tek 4" EDM *(name as supplied)* | Converted basic CNC control, make to be confirmed (possibly a brand beginning with "H") |
> | EX-ROB-03 | Example robot cell | FANUC robot | FANUC R-30iB |
> | EX-AUT-04 | Example automation cell | Siemens SIMATIC PLC (programmed in TIA Portal) | Siemens SIMATIC S7 |
> | EX-CMM-05 | Example CMM | Mitutoyo CMM | Mitutoyo controller |

### 3.8 Jobs and photo galleries

- **Must:**
  - Create a job: asset record, fault, **alarm code(s)**, actions, items used (from any dataset **or as free text with a quantity**, A13), status and dates.
  - **Fault/fix history:** search by alarm code across all assets (I1).
  - Each job has a gallery of photos and short video clips. They are captured in the app, stored in encrypted app storage (not the phone gallery), and can have captions and markup.
  - **Voice-to-text** for fault and action fields, using Android's built-in on-device recogniser.
  - **Camera reminder:** a gentle, dismissible note on the camera screen: *"Photos are fine. Avoid capturing company part information or data."* There is an option to show it less often.
  - **Quick capture** goes into the open job or an Inbox (I2). **When the app is locked, capture still works but is write-only:** items go straight into the encrypted Inbox, and viewing them needs an unlock (R6).
- **Should:** Before/after photo pairing, job templates, PDF export of a job report, and S Pen markup (I9). A simple **status flow** (Open, Waiting for parts, Monitoring, Closed), with "Waiting for parts" linked to a project part list (B4). One-tap **blur/redact** on photos before saving (B12).
- **Later:** Alarm statistics for each asset.

### 3.9 Notes

- **Must:** Rich-text notes (headings, checklists, tables) linked to any record, job or document. Manuals and official docs can be attached to a note, and notes support tags.
- **Should:** Note templates (fault-finding procedure, setup sheet), `@`-mentions to link items inline, and pinned notes per asset.
- **Later:** Handwriting and sketch input.

### 3.10 Document library (PDF)

- **Must:** Import PDFs (from phone storage, USB or share-to-app) into the encrypted library. A built-in PDF viewer with text search and bookmarks. Organise documents by folder, tag and linked asset. A document can be linked from notes, jobs and assets, including links to a specific page.
- **Should:** A full-text index across all PDFs, OCR for scanned manuals, and highlights. Downloaded public PDFs keep their **source URL** for re-checking later, and each asset page shows its **manual page shortcuts** (B5).
- **Later:** Linking a specific diagram or region inside a PDF.

### 3.11 Credentials vault

**Purpose:** any username/password login the user needs, such as machine, HMI, robot, controller, CMM and system logins, service passwords, keycodes and access levels. **Priority: Must.** Security stays strong because the vault can hold any type of login.

- **Must:**
  - **A separate unlock**, independent of the app unlock: biometric (Android BiometricPrompt, Class 3/strong), with a master passphrase as fallback.
  - **Encryption at rest:** a dedicated vault key (AES-256-GCM). The key is either derived from the master passphrase with Argon2id, or wrapped by a hardware-backed Android Keystore key that requires biometric authentication. Vault data is encrypted separately from the main database.
  - **Auto-lock** after 60 seconds of inactivity (configurable) and immediately when the app goes to the background.
  - **Clipboard auto-clear** after 30 seconds, with the clipboard item flagged as sensitive on Android 13+. Passwords are masked until the user taps reveal.
  - **No plain-text export.** Vault backup is only possible as an encrypted file protected by the master passphrase. **The vault is never included in share packages.**
  - **Screenshots and screen recording blocked** (FLAG_SECURE), and vault contents hidden from the recent-apps preview.
  - **Lockout** with increasing delays after failed attempts.
  - **Biometric changes and recovery (A5):** enrolling a new fingerprint can invalidate the key bound to biometrics. The user then re-enrols by entering the master passphrase. **There is no recovery for a forgotten master passphrase, by design**, so the user is prompted to keep it safely offline.
  - **Fields:** title, equipment/system, control platform, linked asset(s), username, password/PIN/keycode, access level, notes.
  - *Example placeholder entries, not shipped and with no real values:* "SINUMERIK HMI – manufacturer access level", "SIMATIC HMI panel – service login", "TIA Portal project – protection password", "FANUC R-30iB – teach pendant", "Mitutoyo CMM – PC login".
- **Should:** Vault entries appear in global search by title only, and only while the vault is unlocked. Optional password generator. A "last changed" date.
- **Later:** Optional TOTP code support. Re-authentication before revealing a password after 5 minutes, and optional password-age reminders (B6).

### 3.12 SOP builder

**Purpose:** turn real repair work into a reusable, step-by-step standard operating procedure (SOP), captured while the job is being done rather than written up afterwards. **Priority: Must for capture, Should for polish.**

- **Must (capture):**
  - **Capture a step** in one tap from a job or an SOP draft. A step can hold:
    - photos with markup (arrows, circles, text), with the same camera reminder as jobs
    - typed text
    - **voice notes transcribed offline by Android's built-in on-device voice-to-text** (no extra model download), with the original audio kept with the step where the S24 Ultra allows it. This is confirmed in prototype spike 2 (A7); if simultaneous capture isn't possible, the transcript is kept and audio is recorded only on request.
    - **short video clips** (e.g. 30 seconds or less; the limit can be changed)
    - links to documents or a **specific PDF page**
  - Captured steps build up automatically into an **ordered, step-by-step SOP draft**.
  - **Edit the draft:** reorder steps by dragging, or with **up/down buttons in glove mode** (A12). Merge, split and delete steps.
  - **Structured fields on each step:**
    - warning, caution and note callouts
    - PPE
    - **isolation/LOTO points**
    - tools
    - parts (linked to records in any dataset)
    - **torque values** (with units)
  - **Linking:** an SOP links to assets and jobs. A **"Turn this job into an SOP"** button creates a draft from a job's captured steps, photos and notes.
  - **Privacy:** speech-to-text runs on the device, so audio never leaves the phone. SOP content is stored encrypted like all other data.
- **Should (polish):**
  - **Simple revision history in the app:** each saved revision has a revision number, date and short change note. Past revisions are kept read-only and can be viewed or restored.
  - **Basic export** to a plain Word document (**DOCX**) or Excel workbook (**XLSX**), with an optional **PDF**. Exports carry no company branding or template.
    - **DOCX:** title, linked asset(s), then numbered steps with their text, callouts, PPE, isolation/LOTO points, tools, parts, torque values and photos.
    - **XLSX:** one row per step with the same fields, and photos as embedded thumbnails or file references.
  - The user moves the content into their company's own template or system themselves.
  - Every export is marked **"Uncontrolled personal draft"**.
  - **Guided mode:** run an SOP step by step with checkboxes, large photos and isolation/LOTO points that must be confirmed. The run is saved against the job as a record of completion.
    - A fixed notice reads: **"Personal aid only. Follow the site LOTO procedure and permits."** The app never marks an isolation as "safe" (A9).
    - **Per-step timers** (e.g. cure or wait times), and moving to the next step with a large button or a volume key (B7). No AI is involved.
  - **Optional AI tidy-up** (rewording, spelling, consistent formatting) is **off by default**.
    - A clear **toggle in Settings** turns it on.
    - When used, a **preview** shows exactly what text would be sent, and to where, before anything leaves the phone. The user confirms each use.
    - Media, vault content and dataset values are never sent. An on-device model is used where possible.
- **Later:** Reusable step library (e.g. a standard isolation sequence), and compressed video export.

### 3.13 Project part lists

- **Must:**
  - Saved **shopping/part lists for each project** (e.g. "Fixture rebuild", "Wash tank pipework").
  - Add items from any dataset record, from an RS link or Search RS result, or as free text.
  - Each item has a quantity, a note and an optional RS stock number or URL, and opens via the user's link templates.
  - Export a list to CSV or XLSX, or copy it as text.
- **Should:** Group items by category (fasteners, fittings, electrical), a ticked-off "ordered/received" status, and duplicating a list for a similar project. Also Search RS for each item, merging duplicate items, and sharing a list as plain text or CSV to email for ordering (B8).
- **Later:** Optional price notes and totals entered by the user, with no live price scraping.

### 3.14 Sharing with colleagues (no server)

**Priority: Should (Phase 2).**

- **Share packages:** the user selects items (SOPs, notes, reference tables, link templates, view setups, dataset subsets or project lists) and exports them as a single **encrypted file** protected by a user-chosen PIN or passphrase, with the same rules as backups (section 6). The file is sent however the user likes: Quick Share, email, Teams or USB.
- **On-screen QR codes for config/settings between phones (A11).** A QR code is shown on one phone's screen and scanned by the other, and is **never printed**.
  - Used for **app config/settings** only: link templates, view setups, units and preferences.
  - **Backups move as encrypted files**, because backups with photos and video are far too large for QR. If a backup key is ever passed by QR, both phones show a **short confirmation code** and the QR code **expires after 60 seconds**.
  - Content items (SOPs, notes, lists) are shared as encrypted files.
- **Import preview and merge:** the colleague sees exactly what is in the package before importing. Items are merged by ID, with no silent overwrites.
- **Exclusions:**
  - The **vault is never included**.
  - Imported PDFs and manuals are left out by default; links to public PDFs are shared instead.
  - The user gets a gentle reminder not to share company-confidential data.
- **No server, no accounts and no live sync.** It stays a single-user app with manual exchange. The only exception is the Later local shift-report join (C14, 3.15): a short, host-approved session between nearby phones, still with no server.

### 3.15 Maintenance tools (Phase 2 and Later)

These tools all build on the generic datasets, jobs and guided mode, so nothing is built in and every list stays the user's own. The original IDs from `final-pass-proposals.md` are kept for traceability; C1, C3 and C8 were removed by the user (D20), and C7 consumables tracking was removed in v1.3 (D22). C2 returns in a simpler note form (D21).

| # | Tool | Description | Priority |
|---|------|-------------|----------|
| C2 | **Shift handover note** | A simple **dated handover note for each shift** (date, shift, author, free text and checklist). It can **optionally pull in links to that day's jobs** and open items. **End-of-shift handover (V3):** one tap creates the note for the current shift, already linked to the jobs touched during it. It can be exported as text, PDF or DOCX, or **shared through the Android share sheet** (messages, email, Teams and so on), or sent as an encrypted share file. No downtime timer. Supports S7. | Should |
| C4 | **PLC/robot tag and I/O lookup** | Tag and I/O data is **entered manually or imported from CSV/Excel** into an ordinary dataset with an "Address" role behaviour. Address search is normalised, so "I0.3", "%I0.3" and FANUC "DI[101]" all match. Results jump to the asset and wiring notes. | Should |
| C5 | **Troubleshooting decision trees** | User-built yes/no fault flowcharts for each asset or fault, run in guided mode, with each answer linking to PDFs, steps or parts. No AI is involved. | Should |
| C6 | **Due-date tracker** | A generic "due date" role behaviour on any dataset (e.g. torque wrenches, gauges, CMM probes or lifting gear), with local reminders and an overdue badge. Nothing is built in. | Should |
| C9 | **Control backup register** | **Manual input only.** Records where each control backup is kept (e.g. a SINUMERIK archive or FANUC image), the last backup date and the method, with an optional reminder. **No backup files are stored** in the app. | Should |
| C10 | **Unit converter widgets** | A home-screen widget and a pull-down quick converter for pressure, torque, temperature, length and flow. Metric first. | Should |
| C15 | **Shift planner** | The user **enters by hand** their own rota and the other shift teams in their department. **Custom shift times and a custom rota** are supported (e.g. 4-on-4-off, days/nights, 2-2-3 or any cycle), with a **visual pattern editor (V7)** where the user taps days as D, N or Off and starts from generic presets (not company rotas). Shifts that **cross midnight** and the **UK clock changes** are handled: each shift is stored as a local start time plus a duration in Europe/London, and a shift and its handover note belong to the date the shift starts. Team members default to **"Engineer 1, Engineer 2…"**, editable by the user or importable from CSV. It shows a **calendar of who's on today and next**, a **home-screen widget** ("Today: Days, Team B · Next: Nights from Thu"), and links from each shift to its handover note (C2). Everything is stored locally and encrypted. | Should |
| C11 | **Readings log (maybe later)** | Quick entry of readings (hours, pressures, temperatures, currents, vibration), with a simple trend for each asset and flags against the user's own limits. | Later |
| C12 | **Camera measuring aid (ARCore) (maybe later)** | Rough distances only (about ±1 cm), with a fixed "not for inspection or tolerances" notice. | Later |
| C14 | **Local shift-report join (maybe later)** | Phones running the app **join locally**, with no server and no internet needed: Wi-Fi Direct or Bluetooth (e.g. Android Nearby Connections offline). Colleagues can then add their input to a shared shift report. The host approves each contribution, everything is encrypted between phones, and the vault and imported documents are never exchanged. | Later |

NFC tags are **not** included (D18).

### 3.16 Today card and Due list

- **Today card (V1, Should):** a home-screen card with your shift today and next (C15), open jobs, items due today or overdue, (Today removed, D24). Each line opens the item.
- **Due list (V4, Should, provisional):** one list of everything due across all datasets, PM checklists and the control backup register, with snooze and "done, set next due". Reminder notifications are kept minimal: one optional daily summary.

## 4. Global search and cross-linking

- **One search bar** on the home screen covering every dataset (all columns, with identifier columns given more weight), notes, jobs, document titles and text, reference tables and calculators. Results are grouped by type. Search must work offline and return results in **under 300 ms at 50,000 records** (SQLite FTS5), tested with synthetic data (A2).
- **Typo-tolerant, prefix-matching search across identifier columns**, so "R-30" finds FANUC R-30iB and fragments of the user's codes match.
- **Cross-linking:** any item can link to any other, and every item has a "Linked items" panel. Records in the user's asset dataset are the natural hub: they link to jobs, notes, documents (and pages), photos, credentials and related records. Links between datasets that the user defines (see 3.6) are created automatically on import.
- **Search also covers** handover notes, shift planner entries, troubleshooting flowcharts (C5), I/O addresses (C4), PM checklists and the Inbox, with **"due"** and **"overdue"** filters (R9).
- **Search RS** is offered on any search term or selected text (see 3.6). **Favourites and recents** cover every item type (I3).
- **Domain tags** for filtering across all modules. The tags are **user-editable** (A14): six defaults (Electrical, Mechanical, Automation, Robotics, Machining, Fluid power) can be renamed or deleted.
- **Should: smart queries (B1).** "M8" opens the thread/torque card, a number such as "25000" also matches alarm codes, and "10 bar to psi" converts in line. Optional on-device **voice search**.
- **Should:** A "recent" and "pinned" home screen.
- **Optional input:** scanning an existing barcode on a part label fills in the search, using a column with the barcode role.

## 5. Data model

**Approach:** a generic dataset/column/record design, so no fixed schema ships with the app.

- **Storage:** each record keeps its values as **one JSON field in SQLite** (inside SQLCipher). The values are keyed by stable column IDs, not by header names, so renaming a column changes only the column's metadata.
- **Indexing:**
  - Columns tagged with a role are copied into an indexed lookup table for fast exact and prefix matching.
  - A flattened text copy of each record feeds FTS5 full-text search.
- **Display and links:** ViewConfig, LinkTemplate and DatasetRelation hold all the user's display and linking settings for each dataset. None of them ship pre-filled.
- **Why JSON rather than EAV:** a classic entity-attribute-value (EAV) table was considered. JSON needs fewer joins and makes faster card lists on the phone, and SQLite's JSON functions still allow filtering and sorting on any column.

| Entity | Key fields |
|--------|-----------|
| Dataset | id, name, icon, isAssetList, keyColumnId, savedImportMapping, defaultViewId |
| Column | id, datasetId, header (user's own), type (text / number / date / URL), roleId?, origin (imported / user-added) |
| Role | id, name (user-defined), behaviours (identifier, barcode, matchKey, controlPlatform, address (C4), dueDate (C6)); shared across datasets |
| Record | id, datasetId, keyValue, values (JSON: columnId → value), archived, lastImportBatchId |
| RoleIndex | recordId, roleId, normalisedValue (indexed): powers identifier search, barcode lookup and cross-dataset matching |
| ViewConfig | id, datasetId, name, cardFields (ordered), detailGroups [{label, columnIds (ordered)}], labelOverrides {columnId → label}, hiddenColumnIds, highlightRules [{columnId, condition, style}], sort, filters, groupBy, pinned, isDefault |
| LinkTemplate | id, datasetId, label, icon, urlPattern (e.g. `https://…/{Column}`), requiredColumnIds, placement (card / detail) |
| DatasetRelation | id, fromDatasetId, fromColumnId, toDatasetId, toColumnId, matchMode (exact, ignoring case and spaces), label |
| ImportBatch | id, datasetId, fileName, importedAt, counts (new / changed / missing), columnChanges, so a whole batch can be rolled back |
| RecordChange | batchId, recordId, columnId, oldValue, newValue: the merge history used for undo |
| ControlPlatformMap | platformValue (a distinct value of the control platform role), referencePackIds: maps the user's own values to reference packs; there is no separate pick list (A3) |
| ReferencePack | id, platformValue, title, type (alarm codes, parameters, diagnostics), source, importedAt; rows are held in ReferenceTable |
| Job | id, assetRecordId, title, fault, alarmCodes[], actions, status, openedAt, closedAt |
| JobItem | jobId, recordId? (any dataset), description? (free text), qty (A13) |
| Note | id, title, body (rich text), pinned |
| Document | id, title, fileRef (encrypted blob), type, pageCount, source |
| Media | id, ownerType (job / sopStep / note / handoverNote / inbox), ownerId?, type (photo / video / audio), fileRef, caption, annotations, transcript?, takenAt: one generic owner link (R9); items captured while locked have ownerType = inbox |
| Credential | id, title, system, platformValue?, username\*, secret\*, accessLevel, notes\* (\* encrypted in the vault) |
| Tag | id, name, domain |
| Link | fromType, fromId, toType, toId, pageRef?, label: a generic many-to-many edge powering cross-links (records, notes, jobs, documents, media, credentials). Hard deletes are blocked while links exist (A18) |
| ReferenceTable | id, category, title, schema, rows, sources (cited): only for the built-in tables rebuilt from public data. Tables the user imports are ordinary datasets (A15) |
| Sop | id, title, status (draft / saved / archived), currentRevisionId, sourceJobId?, linked assets (via Link) |
| SopStep | id, sopId, order, title, text, warnings, cautions, ppe, isolationPoints, tools, partRecordIds, torqueValues [{value, unit, fastener}], media [{type: photo / video / audio, fileRef, annotations, transcript}], docRefs [{documentId, page}] |
| SopRevision | id, sopId, revisionNo, changeNote, snapshot (frozen JSON of the SOP and its steps), createdAt |
| SopRun | id, sopRevisionId, jobId?, startedAt, completedAt, stepChecks [{stepId, checkedAt}] |
| ProjectList | id, name, status, notes, createdAt |
| ProjectListItem | id, listId, recordId?, description, rsStockNo?, url?, qty, note, status (to order / ordered / received) |
| Favourite / Recent | itemType, itemId, pageRef?, at |
| DecisionTree (C5) | id, title, assetRecordIds, nodes [{id, question, yesNodeId, noNodeId, links[]}] |
| PmChecklist (I6) | id, title, assetRecordIds, items [user-defined text, optional reading or tick], frequency (user-defined: days / weeks / hour-meter / custom), nextDue |
| PmRun (I6) | id, checklistId, startedAt, completedAt, results [{itemIndex, done, value?, note?}] |
| ShiftPattern (C15) | id, label, cycle [{type: user-defined label such as D / N / Off, startTimeLocal, durationHours}], cycleStartDate, timeZone = Europe/London, isMine: custom times and rota; handles midnight crossings and clock changes |
| ShiftTeam (C15) | id, name, shiftPatternId, offsetDays, members [default "Engineer 1", "Engineer 2"…; editable or CSV import] |
| HandoverNote (C2) | id, date, shift, shiftTeamId?, author, body (rich text), checklist[], jobLinks [jobId] (optional), exportedAt? |
| Reading (C11, maybe later) | id, assetRecordId, name, value, unit, at, limitLow?, limitHigh? |
| Settings: DomainTag, CrashLog | DomainTag (id, name; user-editable); CrashLog (local only; exported manually) |
| SharePackage (Phase 2) | manifest {id, createdAt, sender label, item list, app version}, encrypted payload (AES-256-GCM, key derived from the user-chosen PIN or passphrase with Argon2id) |

*Example placeholder records (illustrative only):*

- `Role{name:"Asset ID", behaviours:["identifier","matchKey"]}`
- `LinkTemplate{label:"RS", urlPattern:"https://uk.rs-online.com/web/p/{RS No}"}`
- `LinkTemplate{label:"Search RS", urlPattern:"https://uk.rs-online.com/web/c/?searchTerm={Part No}"}`
- `ViewConfig{cardFields:["Name","Make / model"], hiddenColumnIds:["c9"], highlightRules:[{column:"Status", equals:"Out of service", style:"amber"}]}`
- `Record{keyValue:"EX-GR-01", values:{c1:"EX-GR-01", c2:"Demo", c5:"SINUMERIK"}}`
- `ReferencePack{platform:"FANUC", type:"alarm codes", source:"user import"}`
- `Credential{title:"SINUMERIK HMI – example", system:"HMI", platformValue:"SINUMERIK"}`

All records carry `createdAt`, `updatedAt` and a UUID, so later sync or merge work is possible without changing the schema.

## 6. Local security model

- **No cloud.** There is no account, no telemetry and no network calls except user-initiated actions: link buttons, Search RS and public PDF downloads, which open in the phone's browser or download on request. **There is no analytics and no online crash reporting.** Crashes go to a **local crash log** that the user can export manually (A8).
- **Single user, no multi-user sync.** Colleagues exchange data by manual encrypted share packages (3.14, Phase 2), with no server.
- **Joining nearby phones (C14, Later):**
  - The host starts each session explicitly, and both screens show a short pairing code that must match.
  - Traffic is encrypted end to end with a session key from the pairing.
  - Sessions are time-limited, and the host approves each contribution.
  - Only shift-report content is exchanged: never the vault, datasets or imported documents.
  - Android's nearby-devices permission (with Bluetooth and Wi-Fi on) is requested only when the feature is used.
- **Backups (manual only):**
  - A backup is **complete**: database, documents and all media (photos, video, audio), with the vault in its own encrypted layer. It is created **only when the user runs it**. There are no scheduled, automatic or incremental backups, and so no battery-exemption handling is needed for them.
  - The app shows a size estimate before running, and checks the backup after creating it.
  - The backup is kept on the phone and can be **exported manually** (USB, PC, share sheet). There is no cloud destination.
  - **The person creating a backup sets a user-chosen PIN** and gives it to the recipient separately (e.g. when importing on a new phone).
    - The PIN must be **at least 4 digits; 6 or more are recommended**, and a longer passphrase is allowed.
    - The key is derived with **Argon2id** (slow and memory-hard). The app applies **attempt limits**, with increasing delays and a lock-out after repeated failures.
    - A copied file can be attacked offline, where attempt limits don't apply, which is why 6+ digits are recommended.
  - A backup is never encrypted only with a Keystore key, because Keystore keys don't move to another phone. Prototype spike 1 tests the restore (A4).
  - **Health check (V2, Must):** shows the date of the last manual backup, its size and storage use. That is the only backup reminder.
- **Encryption at rest:**
  - The database is encrypted with SQLCipher (AES-256). Its key is generated on the device and wrapped by the Android Keystore (Keychain on iOS).
  - All media (photos, video, audio) and documents are encrypted inside app-private storage (A17).
  - The vault adds a second, separate key layer (see 3.11).
- **App lock:** device biometrics or a PIN when the app opens, with a configurable timeout.
- **Platform hardening:** Android auto-backup disabled for app data, FLAG_SECURE on the vault and optionally across the whole app, and no data written to shared storage or the phone gallery.
- **Import:** CSV, Excel (.xlsx) and JSON. Each table is built from the file's own headers (see 3.5), with type detection, preview, duplicate-key checks, a change preview and merge on re-import, and rollback per import batch. Files being imported are processed in app-private storage. Source files are not kept unless the user chooses to keep them.
- **Export:** CSV, Excel and JSON for any dataset (with the user's own headers), jobs and notes. A full backup is a single encrypted archive protected by a PIN. The vault is never exported in plain text.
- **Copyright:** the app ships only tables rebuilt from freely published sources (not copied from paid standards), with every source cited (A10). It links to, or downloads on request, freely published PDFs rather than redistributing copyrighted book layouts. Documents the user imports stay personal and are left out of share packages by default.
- **Should (B10):** a **data inventory** screen showing what is stored and the size of each module, with a "wipe everything" option behind re-authentication.
- **IT-policy note (minor):** photos are allowed on site unless they show company part information or data, and the camera screen gives a gentle reminder. The vault can hold any login and is protected accordingly. Following company policy on what goes into the app and into share packages is the user's responsibility.

## 7. Platform recommendation

- **Framework: Flutter (Dart), confirmed.** Grok Bot, the user's AI assistant, builds the app from one codebase for Android now and iPhone later. Flutter has mature offline, camera, PDF and scanner packages.
- **Key packages:**

| Need | Package |
|------|---------|
| Database | Drift + SQLite FTS5, with `sqlcipher_flutter_libs` for encryption |
| Keys | `flutter_secure_storage` |
| Biometrics | `local_auth` |
| PDF | `pdfrx` or `syncfusion_flutter_pdfviewer` (check the licence) |
| Barcode scanning (part labels, optional) and reading on-screen QR codes | `mobile_scanner` |
| Camera | `camera` |
| Widgets and sharing (Phase 2) | `home_widget`, `receive_sharing_intent`, `share_plus`, `qr_flutter` |
| Import/export | `excel` / `csv` |
| On-device speech-to-text | Android's built-in on-device `SpeechRecognizer` (Android 13+, offline English (UK) language pack), with no extra model download |
| Video and audio | `camera` (video mode), `video_player`, `record` |
| SOP export | a basic DOCX writer (plain Office Open XML, no template); `excel` for XLSX; `pdf` for the optional PDF |

- **Target device:** Samsung Galaxy S24 Ultra (512 GB), on its current Android version. The minimum is Android 10, with voice capture needing Android 13 or later. **Distribution supports both:** installing the APK directly (sideloading), and a **private Google Play closed test** track for easier installs and updates, including for colleagues. iPhone compatibility comes later through TestFlight.
- **Signing and updates (A6):**
  - One release signing key is used for all builds and stored securely by the user. A lost or changed key forces an uninstall, which wipes the data.
  - Play App Signing is used for the closed test track.
  - The app requires a fresh backup before any reinstall.
  - Database migrations are tested on every release.
- **On the S24 Ultra:** use the large 6.8" screen for two-pane record views in landscape (optional), support the S Pen for markup (Should), and suggest Samsung's "Touch sensitivity" setting for gloves.
- **Shop-floor UI:**
  - Main actions sit in thumb reach at the bottom of the screen, with tap targets of 56dp or larger for gloved use.
  - Body text is 16sp or larger and key values 20sp or larger, in high contrast. **Dark mode and glove mode are Must** (I5).
  - Portrait by default and one task per screen.
  - Scanning and steppers replace typing wherever possible.
  - Undo instead of confirmation dialogs.
  - Vibration and sound feedback on scan and save.
  - Everything works offline.
  - **Should (A19):** TalkBack labels, support for system font scaling, and colour-blind-safe highlights (each highlight has an icon or text as well as colour).
- **Quality and testing (A20, Must):**
  - golden tests for every calculator and lookup against worked examples with cited sources
  - database migration tests on every release
  - import fuzz tests (odd encodings, merged cells, leading zeros, UK and US dates)
  - performance tests at 50,000 records

## 8. Phased roadmap

| Phase | Scope | Indicative effort* |
|-------|-------|-------------------|
| **0 – Prototype** | Clickable Flutter APK covering the 20 screens in the Final review (d), using synthetic dummy data, plus an import spike that runs synthetic CSV/Excel files (no real company files) through type detection, roles and merge. **Spike 1:** encrypted backup and restore on a second device (A4). **Spike 2:** voice and audio capture on the S24 Ultra (A7). Tested with gloves, in light and dark mode | 2–3 weeks |
| **1 – MVP** | Encrypted local database and app lock; **fully custom datasets**: CSV/Excel import using the user's headers, type detection, key column, user-defined roles, re-import with change preview and merge, adding/renaming columns, multiple datasets, adding and editing records by hand, protection for linked records on re-import, the first-run guide; **display customisation** for each dataset (card and detail fields, order, labels, hidden fields, groups, highlights, saved views and filters); **custom links** (URL template buttons, the two RS templates, links between datasets) and **Search RS** from any text; global search with favourites and recents; jobs with photo/video galleries, alarm codes and fault/fix history, voice-to-text, the camera reminder and quick capture; notes with attachments; PDF library and viewer; credentials vault (all Must items); **SOP capture** (steps from photos with markup, text, on-device voice notes, short video and document/PDF-page links; reorder, merge and split; warnings, PPE, isolation/LOTO, tools, parts and torque values; "Turn this job into an SOP"); **project part lists**; about 20 calculators with a metric/imperial toggle, showing the formula and assumptions with warnings on implausible inputs; quick thread/torque lookup with its assumptions shown; dark and glove mode; core reference rebuilt from public data (threads, fits, wire/fuse, resistor code, star/delta, ISO 1219 symbols); complete manual backup protected by a PIN (Argon2id, attempt limits), with manual export and restore; the health check (V2); quick capture while locked into the encrypted Inbox; local crash log; release signing and migration tests; golden calculator tests. Delivered as drop 1a (data core) and drop 1b (SOP capture and project lists) | 13–17 weeks |
| **2a – Shift and sharing** | **SOP polish:** simple revision history, basic DOCX/XLSX export (optional PDF), guided mode; **sharing with colleagues** (encrypted share files with PIN rules, plus on-screen QR transfer of config/settings between phones, no server); **C2 shift handover note** with the end-of-shift handover (V3) and share-sheet sharing; **C15 shift planner** with the visual pattern editor (V7) and its widget; **Today card** (V1) | 6–8 weeks |
| **2b – Depth** | Optional barcode scanning of existing part labels; PM checklists; LOTO register; other home-screen widgets (I8, C10); share-to-app; S Pen markup; full-text PDF search and OCR; job PDF reports; templates; more reference tables; calculator history and presets; B1, B4, B5, B7, B8, B10, B11, B12 and A19; **C4, C5, C6 and C9** (3.15); **Due list** (V4, provisional) | 5–7 weeks |
| **3 – Polish and iOS** | iPhone build, offline shop-floor map, interactive diagrams, conditional link templates, TOTP and the vault extras (B6), and maybe later the readings log (C11), camera measuring aid (C12) and local shift-report join (C14) | 7+ weeks |

\*Effort is relative sizing for a build done by Grok Bot. Elapsed time mainly depends on how quickly the user can install, test and give feedback on each APK. It is a rough estimate only.

## 9. Risks

| Risk | Impact | Mitigation |
|------|--------|-----------|
| Copyright of reference content and manuals | Legal or takedown | Values taken from freely published sources, never from paid standards, each one cited (A10); links to or on-request downloads of public PDFs; no copied book layouts; imported documents left out of share packages by default |
| Incorrect calculator or reference values used on safety-critical work | Equipment damage or injury | Unit tests against known worked examples; sources shown on every table; "indicative, verify against the manufacturer's manual or standard" notices on electrical ratings |
| Phone lost or stolen | Data exposure | Encryption at rest, app lock, vault second factor, Keystore-backed keys |
| Data loss (phone lost or failed; backups are manual only) | Data since the last manual backup is lost | Complete manual backups; the health check shows the last backup date (V2); manual export to USB/PC |
| Photos capturing company part information or data | Breach of site rules | Gentle reminder on the camera screen; media stored only in encrypted app storage, never the phone gallery; media left out of share packages unless chosen |
| Messy or changing company export formats | Imports fail or create duplicates | Schema built from the file's own headers; saved mappings; a change preview before merging; rollback per batch |
| Wrong type detection (leading zeros, UK vs US dates, merged cells) | Damaged identifiers or dates | Leading zeros kept as text; UK date default with a prompt when unclear; the user can override types before import |
| A generic schema is more complex to build and slower on large datasets | Delays or a sluggish phone UI | JSON values plus an indexed role table and FTS5; tested at 50,000 records against the under-300 ms target (A2) |
| Custom link buttons send column values to external sites | Data leaves the phone without the user meaning it to | Links open only when tapped; the full URL is previewed; a warning for non-HTTPS addresses; templates the user hasn't defined never exist |
| Too much configuration before the app is useful | Set-up fatigue | Sensible automatic defaults on import (first columns on the card, all columns on the detail page); configuration is optional and can be done gradually |
| Personal SOPs mistaken for official, controlled procedures | Non-compliant work instructions in use (aerospace quality system, e.g. AS9100) | Every export is marked "Uncontrolled personal draft"; exports are plain DOCX/XLSX with no approval fields or branding; the user moves the content into the company's own system |
| Poor transcription in a noisy shop (Android's built-in recogniser) | Garbled step text | Audio kept with the transcript; quick edit; check the offline English (UK) pack is installed; tested with shop noise in the prototype; typed text as fallback |
| Share packages leaking data to the wrong person | Data exposure | Encrypted with a passphrase; import and export previews; vault never included; reminder about company-confidential data |
| Video storage growth | Large complete backups (storage itself is ample at 512 GB) | Clip length limit, compression, a size estimate before each backup, a storage view in the health check |
| Lost or changed APK signing key | Updates force an uninstall, which wipes local data | One signing key kept securely; Play App Signing; a backup required before any reinstall (A6) |
| Forgotten vault master passphrase | Vault contents lost (no recovery by design) | Prompt to keep the passphrase safely offline; re-enrol biometrics through the passphrase (A5) |
| Weak backup or share PIN (4 digits) | A copied file could be brute-forced offline | Argon2id key derivation, in-app attempt limits, a strong recommendation of 6+ digits or a passphrase |
| Widgets or locked capture exposing data | Data seen without unlocking | Widgets show non-sensitive labels only; locked capture is write-only into the encrypted Inbox |
| Errors in an AI-built app's calculations or migrations | Wrong values or data loss | Golden tests against cited worked examples, migration and import tests on every release (A20) |
| LOTO confirmations mistaken for the official procedure | Safety incident | Fixed "Personal aid only. Follow the site LOTO procedure and permits" notice; never shows "safe" (A9) |
| Scope creep (very broad brief) | MVP never ships | **Scope frozen at v1.4**; Phase 2 split into 2a/2b; new ideas go to the parking lot (section 12) |
| Performance with large PDF libraries | Slow search, storage pressure | Background indexing, storage usage view, lazy loading |
| Company IT policy on storing work data on a personal phone *(minor)* | Use restricted | All data stays local and encrypted; strong vault security; camera reminder |

## 10. Decisions

| # | Topic | Decision |
|---|-------|----------|
| D1 | Import sources and sample files | No sample files. Everything is fully custom from the user's own CSV/Excel. The prototype uses synthetic dummy files only. |
| D2 | Photos on site | Photos are allowed unless they show company part information or data. A gentle reminder appears on the camera screen. |
| D3 | Reference content | Public sources only. Tables are rebuilt from public standards data with sources stated, and public PDFs are linked or downloaded rather than copyrighted book layouts being redistributed. |
| D4 | Backups | Encrypted backups stay on the phone and can be exported manually. No cloud. |
| D5 | Internet and link templates | The phone has internet. Link templates are used mainly for RS lookup by stock number (`https://uk.rs-online.com/web/p/{RS No}`) or search term (`https://uk.rs-online.com/web/c/?searchTerm={Part No}`), and also for project items, fasteners, fixtures and fittings. A quick Search RS action works from any text or field, and project part lists are saved. |
| D6 | Who builds it | Grok Bot (the user's AI assistant) builds it. Flutter is confirmed. |
| D7 | Device | Samsung Galaxy S24 Ultra, 512 GB. Android is the priority, with iPhone compatibility later. |
| D8 | Units | Mainly metric, with imperial secondary (a toggle). |
| D9 | Vault scope | Any type of username/password login. Security stays strong, and the IT note stays minor. |
| D10 | "Tek 4" | An EDM machine with a converted basic CNC control, possibly a brand beginning with "H". To be confirmed (see Final review a). |
| D11 | Voice | Android's built-in on-device voice-to-text. No extra model download. |
| D12 | Sharing | Sharing with colleagues is needed, via encrypted export/import share files, plus on-screen QR codes for config/settings between phones, with no server. It is Phase 2; the single-user, no-sync assumption is adjusted accordingly. |
| D13 | Must improvements | All five Must improvements (I1–I5) are confirmed: fault/fix history by alarm code, quick capture, favourites and recents, quick thread/torque lookup, and dark/high-contrast/glove mode. |
| D14 | Should improvements | The Should and Later items (I6–I11) are nice-to-haves, and the user is fine either way. They stay in Phase 2/3 and can be deferred. |
| D15 | Distribution | Both the direct APK install and a private Google Play closed test track are supported, for the user and colleagues. |
| D16 | AI tidy-up | Kept as an option that is off by default, with a clear Settings toggle and a preview of exactly what gets sent before each use. |
| D17 | QR codes | No QR tags on assets or machines (nothing printed and stuck on equipment). On-screen QR codes stay for moving app config/settings between phones. Backups move as encrypted files; a backup key passed by QR needs a confirmation code and expires after 60 seconds (A11). Content sharing (SOPs, notes, lists) uses encrypted files. Scanning existing barcodes on parts stays as an optional input. |
| D18 | NFC | No NFC tags on assets or machines, in line with D17 (nothing stuck on equipment). Scanning existing asset plates and part barcodes stays as the optional input. |
| D19 | Final-pass proposals | Accepted as recommended: A1–A20 and B1–B12 at their suggested priorities, C1–C10 in Phase 2 (Should), C11–C12 Later (3.15 scope later narrowed by D20). A4 and A7 run as prototype spikes. C13 (NFC) dropped. |
| D20 | Feature picks for 3.15 | **Removed:** C1 downtime timer, C2 shift handover notes, C3 "what changed" log and C8 min-stock watchlist, with their data model tables (DowntimeEntry, ChangeLogEntry). **Kept for Phase 2:** C4 PLC/robot I/O lookup (manual input or CSV import), C5 troubleshooting flowcharts, C6 due-date reminders, C7 simple consumables tracking (no stock levels), C9 control backup register (manual input only, no files stored) and C10 unit converter widgets. **Maybe later:** C11 readings log and C12 camera measuring. NFC stays out (D18). Phase 2 is re-estimated from 11–14 to 10–12 weeks. |
| D21 | Shift handover restored | This corrects D20. **C2 is restored for Phase 2 (Should)** in a simple note form: a dated handover note for each shift that can optionally pull in links to that day's jobs and can be exported. There is no downtime timer (C1 stays removed). **New Later item C14** (numbered C14 because C13 was the dropped NFC idea): phones join locally (Wi-Fi Direct or Bluetooth, no server) so colleagues can contribute to a shared shift report. This is separate from NFC, which stays out (D18). Phase 2 is re-estimated from 10–12 to 10–13 weeks. |
| D22 | Shift planner and C7 removal (v1.3) | **C15 is added for Phase 2 (Should).** The user enters their own rotating pattern (4-on-4-off, days/nights, custom cycles) and the other department shift teams **by hand only**. It provides a calendar of who's on today and next, a home-screen widget, and links to handover notes (C2), all stored locally. **C7 consumables tracking is removed entirely** (requirements, roadmap and references); due-date reminders (C6) remain available for any dataset the user chooses. With the planner added (+1 week) and C7 removed (about −1 week), Phase 2 stays at **10–13 weeks**. |
| D23 | Answers to review v1.3 (v1.4) | **Backups are manual only:** complete (all media), with no scheduled, automatic or incremental backups and no battery-exemption handling for them. **Shared backups use a user-chosen PIN** (at least 4 digits, 6+ recommended) with Argon2id and attempt limits. **Locked quick capture** goes write-only into the encrypted Inbox. **Shift planner:** custom times and rota, midnight crossings and UK clock changes, members default to "Engineer 1, 2…" (editable or CSV import), plus the visual pattern editor (V7). **Data model:** added PmChecklist, PmRun and a generic Media owner. Security for joining nearby phones and the extra search coverage are added. **Accepted:** Today card (V1), health check focused on backups and storage (V2), end-of-shift handover with share-sheet sharing (V3), Due list (V4, provisional). **Unchanged:** widgets (V5), and the widget-privacy finding (R5). **Parked:** the 30-day bin (V6). **Scope is frozen**, with Phase 2 split into 2a (6–8 weeks) and 2b (5–7 weeks). |
| D24 | Today and shift handover removed (v2.21) | **The Today card/screen and C2 shift handover notes are scrapped for now** (supersedes D21 and the Today card). The Home tile and every link to the Today screen are removed, so Home has an even 12 tiles. Today was demo content only and no handover data was ever stored; all stored data is untouched. The C2, S7, Today card and HandoverNote rows above are kept only as history. |

## 11. Remaining open questions

Only one remains: the **"Tek 4" control make** (see Final review a). It doesn't block the prototype.

## 12. Parking lot (scope frozen at v1.4)

Ideas recorded here are **not** in scope. They are revisited only after the prototype.

1. **30-day "recently deleted" bin** (V6): unanswered, so parked.
