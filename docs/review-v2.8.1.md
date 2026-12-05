# Fix-it v2.8.1 – code review and cleanup report

> Note: written when the app was called **Fix-it**; it was renamed **Fettle** in v2.12 and **Black Book** in v2.14. The text below is unchanged.


Date: 11 Oct 2026 · Reviewed: `main` at tag `v2.8.1-stable` · Cleanup branch: `v2.9-clean` (pushed, not released)

Severity: **High** = fix before wider use · **Med** = fix soon · **Low** = nice to have.

---

## 0. Top planned feature: Quick photo (inbox capture with comments)

Modelled on the existing *Create PDF from images* flow. Goal: as close to one touch as possible. Comments are always optional and never block saving.

**Behaviour**

- Tap the quick camera and a small chooser offers **Single** (default, remembered) or **Multiple**.
  - **Single:** the camera opens straight away with no prompt. Shoot, then a MINI panel shows the photo, an optional comment field and a big **Done**. One tap on Done (or Skip) saves it.
  - **Multiple:** a full-screen capture page with a big shutter. Each shot drops into a thumbnail strip, and tapping a thumbnail adds an optional per-photo comment. **Done** saves straight to the inbox. An optional "Add a comment for the group" step follows, skippable with one tap (it is also editable later in the inbox).
- The capture is saved to the inbox as **ONE entry**: photo(s) + per-photo comments + group comment.
- Filing the entry into an asset, job, step, SOP, part or project adds **one Information item**: a *photo group* holding the photos (each with its own comment) and the group comment as its caption. It is not added as loose photos.

**Design**

- New content kind `ContentKind.group` with `ContentItem.group(List<(Photo, String)> shots, String note)`. It is stored in each item's `info` list (already saved, backed up and shared), so no schema change to `notes`/`photos`.
- The inbox changes from `List<Photo>` to `List<InboxEntry>`. On load, old loose photos become single-photo entries with no comment (lossless).
- Filing reuses the existing "file to…" picker and appends one group item. Old "file as loose photos" stays as an option in ⋯ for bulk import.
- `InformationSection` renders a group as one card: up to 4 thumbnails, the photo count, then the comment. Tapping it opens the viewer, which shows each photo's comment.
- Defaults: Single remembered per user; comment fields empty; Done is the primary bottom button; volume key = shutter.
- Tests: inbox migration, round-trip through backup/share, filing into each target adds exactly one item.

**Mock flow**

```
 Home ─ [📷 Quick photo]
          │
    ┌─────┴──────────────┐
  Single (default)     Multiple
    │                    │
  Camera opens ────▶   ┌──────────────────────────┐
    │                  │  live camera             │
  [MINI panel]         │                          │
  ┌──────────────┐     │  [▢][▢][▢] + tap ▢ = 💬  │  ← per-photo comment (optional)
  │ ▢ photo      │     │        ( ◉ SHUTTER )     │
  │ Comment…(opt)│     │  [Cancel]       [Done]   │
  │ [Skip][Done] │     └───────────┬──────────────┘
  └──────┬───────┘                 │ Done
         │               [MINI] "Comment for the group (optional)"
         │                 [Skip]           [Save]
         ▼                         ▼
   Inbox: 1 entry  ─────────  Inbox: 1 entry (3 photos · 2 comments · group note)
         │
   Process inbox ▸ File to… ▸ Job J-0160 ▸ Step 2
         ▼
   Step 2 › Information:  [▢▢▢ 3 photos — "Bearing housing cracked, see 2nd pic"]   (one item)
```

Value: High · Effort: M (3–4 days incl. tests).

---

## 1. Bugs

### Fixed during the cleanup (no visible behaviour change)

| # | Severity | Issue | Fix |
|---|---|---|---|
| B1 | Med | 16 places used a `BuildContext` after an `await` with no `mounted` check (backups restore, keep-in-app, Downloads restore, project CSV, vault PIN change, doc share). If the page closed mid-operation, these could throw "deactivated widget" errors. | Added `mounted` guards. `snack()` is now one design-system helper that is itself mounted-safe. |
| B2 | Low | `backups.dart` computed "days since last backup" and never used it (a dropped reminder). | Removed dead code. Reminder logged as idea F6. |
| B3 | Low | `backups.dart` imported names that `share_ui.dart` doesn't export (`isFixit`, `needsPin`). It only compiled because they came in another way. | Import fixed. |
| B4 | Low | Deprecated APIs: `ReorderableListView.onReorder` (manual index correction) and `Radio.groupValue/onChanged`. These will break on a future Flutter. | Migrated to `onReorderItem` and `RadioGroup`, same behaviour. |
| B5 | Low | Lifecycle overrides renamed the `state` parameter (lint). | Renamed. |

### Needing a decision

| # | Severity | Issue | Recommendation |
|---|---|---|---|
| D1 | **High** | Vault wrong-PIN lockout (`fails`, `lockedUntil`) is in memory only. Killing and reopening the app resets it, so the 30 s back-off can be bypassed. | Persist the fail count and lock time in secure storage. |
| D2 | Med | The autosave timer rebuilds the full JSON snapshot every 4 s (then compares) even when nothing changed. That costs CPU and battery with big data sets. | Add a dirty flag set by stores. Save on change (debounced 2 s) and on pause. |
| D3 | Med | Excel exports show "Yes" in the Photo column (no embedded images). | Accept for now, or add xlsx drawings (Effort M). |
| D4 | Low | `.fixit` bundles are still written with the archive package's zip encoder. Fix-it reads them fine, but it's the same inconsistent-header bug that broke Office files. | Switch bundles to `zipStrict` in v2.9 (reader unchanged, so backward compatible). |
| D5 | Low | The PDF uses the built-in Helvetica, so non-Latin text (e.g. Polish ł, Chinese) is shown as `?`. | Bundle a Noto Sans TTF (~500 KB) for PDFs. |

---

## 2. Security

| # | Severity | Finding | Recommendation |
|---|---|---|---|
| S1 | **High** | **PIN-protected `.fixit` files can be brute-forced offline.** The PIN is 4–8 digits and the key is PBKDF2-SHA256 with 60k rounds. A 4–6 digit PIN falls in seconds to minutes on a laptop once someone has the file (email, Downloads, cloud). | Require a 6+ character passphrase for files that leave the phone, raise rounds to ≥600k (or Argon2id), and say plainly in the UI that the PIN is not strong protection. |
| S2 | **High** | **`android:allowBackup` is not set (defaults to true).** The app database (plain JSON), media, and secure-storage entries can be copied by `adb backup` (older Android) or Google cloud backup and device-to-device transfer. | Set `allowBackup="false"` and add `dataExtractionRules` excluding everything (Fix-it has its own backups), or at least exclude the vault and secure storage. |
| S3 | **High** | **No FLAG_SECURE on vault screens.** Vault logins and passwords appear in the recent-apps thumbnail and can be screenshotted or screen-recorded. | Set FLAG_SECURE while the vault is unlocked (MethodChannel, ~20 lines). Optional setting for the whole app. |
| S4 | Med | **The main store is not encrypted at rest.** Jobs, notes, photos and contacts sit in app-private JSON. That's fine on a locked, non-rooted phone but exposed via S2 or a rooted phone. The vault itself is AES-256-GCM. | Fix S2 first. Optional: encrypt the DB with a Keystore-wrapped key (Effort M). |
| S5 | Med | **Biometric unlock stores the vault key in secure storage without user-auth binding.** The fingerprint prompt is a UI gate only: the key is readable by the app whenever the phone is unlocked. | Use a Keystore key with `setUserAuthenticationRequired(true)` (`flutter_secure_storage` biometric options or `biometric_storage`). |
| S6 | Med | **Exported files stay in Downloads/Fix-it forever.** Unprotected `.fixit` files, PDFs and DOCX are readable by any app with storage access and by anyone using the phone. | Show "N files in Downloads/Fix-it" in Storage with a one-tap clean-up. Default email/share to the app cache (as Quick email already does). |
| S7 | Low | **Unprotected `.fixit` files:** vault logins are always stripped (tested), and a warning is shown. Good. | Keep. Also strip vault-linked photos from job/asset items (check S6 data). |
| S8 | Low | **FileProvider exposure:** the new `fixit.files` provider is `exported=false`, grant-per-intent, and limited to `cache/email/`, which is cleared before each Quick email. | OK. Also clear the folder on app start. |
| S9 | Low | **Android permissions:** location (fine/coarse), Bluetooth scan/advertise and Nearby Wi-Fi are needed by Nearby Connections. `BLUETOOTH_SCAN` lacks `neverForLocation`, so on Android 12+ the user sees a location prompt. | Add `usesPermissionFlags="neverForLocation"` and `maxSdkVersion=30` on location if Nearby still works. Request at first use only (already the case). |
| S10 | Low | **Input parsing of imported files:** `.fixit` and CSV are parsed with `jsonDecode`/`ZipDecoder` without size limits. A crafted or huge file could exhaust memory (zip bomb). Types are cast without checks, so a bad file shows a generic error rather than a crash. | Cap the import size (e.g. 500 MB) and total uncompressed size, and validate the manifest before decoding media. |
| S11 | Low | The vault uses PBKDF2 with 120k rounds plus Keystore-protected wrapped keys and AES-GCM with random IVs. This is sound. On web it drops to 20k rounds (demo only). | OK for a prototype. Move to ≥310k (OWASP 2023) when convenient. |

---

## 3. UI / UX

| # | Severity | Issue | Recommendation |
|---|---|---|---|
| U1 | Med | Too many items in ⋯ menus (job: 9 items). Export / Quick email / Share / Backup are similar and confusing. | Group them under one "Share & export…" entry that opens a MINI panel: PDF · Word · Excel · Quick email · Send to phone · Back up. |
| U2 | Med | Excel export has no photos (see D3), and the Word layout is fixed portrait. Wide parts tables wrap a lot. | Landscape option for part lists. |
| U3 | Low | The Home search hint animates while idle, which is distracting and costs battery. | Animate only for the first 10 s, or when Home becomes visible. |
| U4 | Low | Empty Information sections show the full add grid, which is visually heavy. | Collapse to one "+ Add information" row until there is content. |
| U5 | Low | Filter chips and header counts are consistent, but the filter icon is small (22 px) in glove mode. | Scale it with glove mode (see usability). |
| U6 | Low | Some text still says "DEMO" or "mock" (voice/photo search on Home). | Hide mock actions behind a "demo features" setting before user trials. |

## 4. Usability

| # | Severity | Issue | Recommendation |
|---|---|---|---|
| X1 | Med | **Glove mode** enlarges tiles and buttons but not icon buttons (filter, ⋯, +) or chip heights. | Apply a 48→56 dp minimum to all IconButtons and chips when glove mode is on. |
| X2 | Med | **One-handed reach:** top-right ⋯ menus hold key actions (export, delete, edit). Bottom actions only exist on some pages. | Bottom action bar on job, SOP and part pages (Add step · Export · ⋯). Swipe actions on list rows. |
| X3 | Low | **Offline:** everything works offline. RS search and link templates open the browser, and when offline that just fails with no message. | Detect no network and say "Saved for later" (queue links in the inbox). |
| X4 | Low | **Speed:** the PDF export of a 30-step SOP with photos can take a second or more (not measured on device) with no progress shown. | Show a small "Building PDF…" overlay. |
| X5 | Low | **Empty states** exist for lists. Missing on: Backups when Downloads has none, project with no items in export (prints "No items"). | Fine. Add a friendly line on Backups. |
| X6 | Med | **Onboarding:** first run only asks for a name and shift. Vault, backups and Quick email addresses are never introduced. | Add a 3-card "Get set up" checklist on Home (backup PIN, Quick email address, first machine) that you can dismiss. |

## 5. Performance

| # | Severity | Issue | Recommendation |
|---|---|---|---|
| P1 | **High** | **Thumbnails decode full-size photos.** No `cacheWidth`/`ResizeImage` anywhere, so a gallery of 50 × 1600–2000 px photos holds ~600 MB of decoded bitmaps. This risks out-of-memory crashes and janky scrolling. | Wrap list and grid images in `ResizeImage(width: 2× tile px)`. One helper in `ds.dart`. |
| P2 | Med | Autosave rebuilds the whole snapshot every 4 s (D2). This scales with data size. | Dirty flag plus debounce. |
| P3 | Med | **Storage growth:** photos are capped at 1600–2000 px / q60–75 (~300–600 KB each). Videos can be large. Backups are kept in-app with no limit, and old export files stay in Downloads. | Keep the last N backups (default 5) with a size readout. Clean up exports (S6). |
| P4 | Low | **Startup:** all stores load before the first frame, which is fine with demo data but grows with data. | Show Home first, lazy-load projects, docs and vault metadata. |
| P5 | Low | PDF/DOCX thumbnails are re-encoded per export (decode + resize). | Cache 360 px thumbnails alongside photos. |

## 6. Feature ideas (ranked by value ÷ effort)

| Rank | Feature | Value | Effort |
|---|---|---|---|
| 1 | **Quick photo with comments → one inbox entry → one Information item** (section 0) | High | M |
| 2 | Share & export panel (U1) + glove-sized icon buttons (X1) | High | S |
| 3 | Thumbnail memory fix (P1) + FLAG_SECURE (S3) + allowBackup off (S2) | High | S |
| 4 | Strong passphrase for files that leave the phone (S1) | High | S |
| 5 | Backup reminder ("last backup 12 days ago") on Home/Me (F6) | Med | S |
| 6 | SOP sign-off: "Approved by / date" field and a status workflow (Draft → Approved) shown in the export header | Med | M |
| 7 | Job timer / labour time per step, included in job export | Med | M |
| 8 | QR/NFC tag on a machine → opens its asset page | Med | M |
| 9 | Spare parts min-stock alerts from the Parts list | Med | M |
| 10 | Offline speech-to-text for voice notes (on-device) | Med | L |

---

## 7. What the cleanup changed (`v2.9-clean`, no behaviour change)

- **Analyzer:** 106 issues → **0** (warnings, infos and deprecations all cleared, none suppressed except two documented engineering-symbol names and one documented false positive).
- **Dead code removed:** the old pre-v2 `HomeScreen`, `TodayCard`, `SearchScreen`, `ToolsScreen`, `OhmScreen`, `StarDeltaScreen`, `ReferenceScreen`, `ResistorTab` (replaced long ago by Home/Calculators/Reference), `StatTiles`, `captureBar`, `photoStrip`, `openBackups`, the old HTML/CSV SOP export helpers and an unused asset (`clip_thumb.jpg`). Dozens of unused imports were removed too.
- **Split files:** `screens.dart` 905 → 38 lines (`sop_screens.dart`, `setup_screens.dart`, `thread_lookup.dart`); `main.dart` 826 → 309 (`dev_shots.dart`, `global_search.dart`, `sops_tab.dart`); `hub.dart` 826 → 203 (`jobs.dart`); `ds.dart` 927 → 730 (`ds_panels.dart`, `ds_hero.dart`). The old files re-export the new ones, so imports elsewhere are unchanged.
- **Design-system dedupe:** 6 private snackbar helpers and ~13 inline copies were merged into one mounted-safe `snack()` in `ds.dart`.
- **Tests:** 113 → 117 (new `cleanup_test.dart`: strict zip writer, empty SOP export, job part totals, PDF character mapping). All pass.
- Line coverage: 42% (3,692 of 8,815 lines). The lowest are platform I/O shims, the part wizard, voice and reset UI, which are good next targets for widget tests.
- Packages: all declared dependencies are used, so none were removed.
