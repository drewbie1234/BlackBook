# Black Book UI v2: rationale

**Goal:** fewer taps to the thing you need while standing at a machine, often wearing gloves.

## Navigation
- **Six top-level tabs** (as the user asked): Home, Assets, Jobs, SOPs, Reference and Calcs. Each core job is one tap from anywhere. Six labelled destinations fit the S24 Ultra width at 56dp+, so no drawer is needed.
- **The logo goes to Home** from every tab.
- **Search is global**: an icon in every tab header, plus the big bar at the top of Home. One search covers assets, jobs, alarm codes, all reference tables (titles and cell contents), calculators and Search RS.
- **Quick capture is a global FAB** on every tab, straight to the camera.
- **Me (profile icon)** holds the rarer things: Today, Vault, part lists, Health check and Settings. **Settings** now holds the setup screens (import wizard, view customiser, link templates), which were taking up top-level space.

## Home is task-first
- Big tiles: Look up, Calculators, My machines, Jobs, SOPs and Search RS. Then the Today card, then Recent.

## Consistency
- **Tab pages** use one header: logo, title, search, Me, DEMO.
- **Pushed pages** have a back arrow and a breadcrumb-style title (e.g. "Reference › Fasteners").
- Navigation is at most two levels deep: tab → list → item.
- Every calculator uses the same layout: inputs, a highlighted result card, then the formula and assumptions.
- Every reference table uses the same viewer: breadcrumb, an INDICATIVE banner where it applies, a row filter, a scrolling table, notes, the source, and a favourite star.

## Gloves and the shop floor
- Dark by default, with a high-contrast amber accent.
- Glove mode makes text 1.2× and enlarges tiles, rows and table rows.
- Main actions sit at the bottom, within thumb reach.

## Reference data
- The tables are structured JSON under `assets/reference/`, built by `tool/gen_reference.py`. Each table has a `source` field and an `indicative` flag.
- The values are rebuilt from public standards data, not copied page layouts.

## v4 additions
- **Design system** (`lib/ds.dart`):
  - Tokens: `Space`, `Radii`, `AppColors` (including the category accents) and `AppText`.
  - `buildTheme()`, which sets cards, buttons, inputs, list tiles, chips, the navigation bar and the camera button from those tokens. Glove mode scales them.
  - Shared widgets: SectionHeader, SectionCard, AppTile, PrimaryButton, SecondaryButton, AddButton, EmptyState, AppChip, AppField and Banner2.
- **Persistent bottom bar:** each tab has its own Navigator inside an IndexedStack. Back pops within the tab, and tapping the active tab returns to its root.
- **Table viewer:**
  - Sticky coloured header row and a frozen first column, with horizontal scrolling kept in sync.
  - Zebra striping, and right-aligned numbers in tabular figures. Units are in the headers.
  - Compact or comfortable density.
  - Search matches highlighted.
  - Tapping a row opens a detail sheet with copy buttons.
  - Source and indicative badges at the top.

## v0.6 changes
- **Shift colours:** every calendar view (month, agenda, legend, cycle strip, Next shift card, Home tiles) reads colours from the saved shift types. Rest days now use their own colour instead of a fixed grey. The palette icon and the legend chips open an instant colour sheet that saves straight away. The wizard also has a **Save** button on every step when you edit an existing pattern, so a colour change no longer needs all 5 steps.
- **Bottom sheets:** all sheets use `showAppSheet` with a 48 dp full-width drag area, a handle and an X close button.
- **Capture:** the floating camera button is gone. A camera icon sits next to search in every tab header.
- **Compact add controls:** hub sections use a 44 dp tonal "+" with a tooltip. Job steps use a row of 44 dp tonal icons (56 dp on the step screen).
- **Photos:** first-photo thumbnails (with a +N badge) appear on job list rows, job history and group hubs. Tapping one opens a full-screen viewer with pinch-zoom, pan, swipe and a filmstrip. **Edit** opens markup: pen, arrow, circle, rectangle and text, 6 colours, 3 widths, undo and redo. **Save copy** adds a new version next to the original.
- **Equipment hierarchy:** Assets is a collapsible tree of groups with unlimited depth. A group page is a hub with breadcrumbs, counts, sub-groups, assets, the jobs, SOPs and manuals of everything below it, and its own notes and documents. You can create, rename, move and delete groups, and add new or existing assets. Deleting a group moves its contents up one level. The tree is persisted with shared_preferences.
- **Home:** live stat tiles sit under the Today card.

## v1.0 – app-wide overhaul
- Design system (`lib/ds.dart`): `HeroHeader` (tinted gradient or photo hero, icon badge, count-up stats), `AppSearchField` (raised rounded search), `ListCard` + `IconBadge` (tinted list rows; `AppTile` now uses them), `SectionCard` (tinted header strip + left accent), `SectionLabel`, refreshed `EmptyState`, `Appear`/`CountUp` moved here from Home, a fade/slide page transition, rounded sheets/dialogs, floating snackbars.
- Every main screen opens with a hero: Assets levels, asset page, Jobs, job, SOPs, SOP capture/guided, Parts, part detail, Shift next-shift card, wizard, leave register, Reference, category, Calculators, Search, Me, Settings, Vault, Health, Import, Link templates.
- Asset-page section palette, in order: teal SOPs, amber Job history, indigo Manuals, green Parts, pink Notes, sky Photos, lime Logins, slate Links. No two neighbours share a hue family; the jump-to chips use the same colours.

## v1.1
- Asset ⋯ menu (cards and page header): Edit details (name, make, model, area, control, serial, custom fields), Change photo (camera/gallery/demo), Move, Delete (blocked while jobs link to it). Edit and photo buttons on the asset hero. Edits persist locally (photos taken on the phone are in-memory only).
- Section add buttons: one compact '+ Add' pill in each section's colour (`AddButton`, 48dp hit area); `PillButton` for other subtle actions.
- SOPs: linked machines (multi-select picker with search, grouped by area), shown as chips. 'Run guided' is now 'Start job'.
- Parts: photo thumbnails on tiles; step-by-step add-part wizard (part number required, every other step skippable, progress bar, review).
- OCR: scan icon in part number, description, location, model, serial and custom-field inputs. Photo > drag a highlight box (or tap a detected line) > ranked candidate chips > edit > Use. Android: ML Kit Latin text recognition, unbundled (Google Play services delivers the model once, then it runs on-device). Web: sample text.
- Jobs: Add part on every step (pick or quick-add + quantity), a parts box on steps that have parts, a parts summary on the job and '· N parts' on job cards.
- Shift: stats (lieu, leave left, OT this year, days to rest) in the next-shift hero, plus Leave register and Pattern pills.
- Reference tables: real zoom 60–160 % (buttons, pinch, tap % to reset), remembered.

## v1.4 – Buttons (rules)
One height, radius and type scale for every button: 48 dp (56 dp in glove mode), full pill radius, 15 sp bold (17 sp in glove mode), 20 dp icons. Set once in the theme (`buildTheme`) and exposed as three widgets in `lib/ds.dart`:

| Level | Widget | Look | Use |
|---|---|---|---|
| Primary CTA | `PrimaryButton` | Filled amber pill | The ONE main action on a screen (Save, Next step, Start job, Add step, Read text, Use). Never two on one screen. |
| Secondary | `SecondaryButton` | Amber-tinted outline pill | Supporting actions next to the primary (Back/Previous, Skip, Add step on SOPs, Re-crop, Turn into SOP). |
| Tertiary | `TertiaryButton` | Text button | Low-emphasis actions (Export, Clear, Cancel, Reset). |

Section/add controls stay as the compact '+ Add' pill (`AddButton`) and `PillButton`. No FABs and no oversized custom buttons: the old SOP 'Add step' FAB, the 56–72 dp guided/job buttons and the Home quick-capture FAB were replaced.

Also in v1.4:
- App bars show a subtle **BETA** badge (outlined amber) instead of DEMO. DEMO labels stay on the demo data itself.
- Step capture and the step '+ Add' sheet share one `AddActionGrid` (Photo, Voice, Text, Video, Doc, Part).
- Every photo add goes through one helper, `pickPhoto` (Camera / Gallery, plus demo photos). On a phone, a camera error shows a message and never falls back to demo images.

## v1.5 – Document library
- **Ref ▸ Docs** is the third sub-tab (Tables | Calculators | Docs). It has a hero header with counts and storage used, search over titles and tags, type chips, one primary "Import documents" button, and document cards with a ⋯ menu.
- **Import:** `file_picker` (PDF, DOC/DOCX, XLS/XLSX, CSV, TXT, JPG/PNG/WEBP). Files are copied into the app's documents folder (`<app docs>/docs/`). Metadata (title, type, size, date, linked machines, tags) is stored as JSON in shared_preferences (`fixit_docs_v1`), so it survives restarts.
- **View:** PDFs open in the app using pdfx, which uses Android's built-in PdfRenderer and adds very little to the APK. Pages scroll vertically with pinch-zoom, up/down buttons and "Page X of N" (tap it to jump to a page). Other types open in the phone's own app via `open_filex`. Text search inside a PDF isn't possible with pdfx and would need syncfusion (too big for the 25 MB limit).
- **⋯ menu:** Rename, Link machines (the shared machine picker), Tags, Share (`share_plus`), Delete (with confirm). Deleting removes the file and unlinks the document from machines, job steps and group documents. Renaming updates those links too.
- **Shared picker:** the asset Manuals section, step Doc links and group documents all use the same library picker (`pickDoc`), which also offers "Import from phone…". Step doc chips open the document.
- **Web:** no file system, so imported files stay in memory until reload (labelled DEMO). Bundled demo PDFs render with PDF.js.

## v1.6 – Vault and project part lists
**Vault (lib/vault.dart, lib/vault_crypto.dart)**
- No app-level lock screen any more: the app opens straight to Home. Only the vault is locked. The demo logins are gone.
- **First use:** create a 4–12 digit passcode, confirm it, then optionally turn on fingerprint/face unlock (local_auth).
- **Keys:** the passcode goes through PBKDF2-HMAC-SHA256 (120k iterations on the phone, run off the UI thread) with a random salt. The resulting key wraps a random 256-bit data key with AES-GCM. Salt, iteration count and the wrapped key are kept in flutter_secure_storage (Android Keystore). A wrong passcode fails the GCM check. After 5 wrong tries there's a 30 s+ delay.
- **Biometric:** turning it on stores the data key in secure storage, and reading it back requires a local_auth success.
- **Entries:** encrypted with AES-256-GCM using the data key, including photos. Only a plain index of entry id → machine ids is kept unencrypted, so asset pages can show "N logins linked" while the vault is locked. Linked documents stay in the (unencrypted) document library.
- **Auto-lock:** after inactivity (30 s to 10 min, default 2 min), or when the app returns from the background after that long. There's also a lock button.
- **Entry page:** Credentials (username, password, host, custom fields, each with copy; the clipboard auto-clears after 30 s), Linked machines (link via the shared picker, unlink by tapping a chip's ×), Notes, and Photos & attachments (shared photo chooser and document picker).
- **Passwords:** shown in plain text by default. Settings ▸ Vault ▸ "Hide passwords until revealed" masks them and adds a Reveal button. Settings also has auto-lock, biometric on/off, change passcode and reset vault. There's no recovery for a forgotten passcode, only a reset.
- **Asset ▸ Logins:** '+ Add' unlocks the vault if needed, then opens the new-login form with the machine pre-linked. The section lists linked logins (unlink icon) and has 'Link existing login'.

**Project part lists (lib/projects.dart)**
- **Projects list:** hero header with project, item, to-order and received counts; search; a progress ring on each card.
- **Projects:** New project and Edit (name, description, due date, linked machines). The ⋯ menu has Edit, Share/export and Delete (with Undo).
- **Project page:** status filter chips and an Items section. Add an item from Parts (with quantity) or via quick add (wizard with Skip). Tap a status pill to cycle needed → ordered → received, and tap ×N to change the quantity. The item ⋯ menu has Edit, Move up/down, Search RS and Remove (with Undo).
- **Item page:** status buttons, details (name, part number, quantity, supplier, RS number), Search RS, Notes, Photos and Documents.
- **Share/export:** text (share sheet), CSV file, or copy. Saved locally as JSON.

## v1.7 – Start job from project
- **Starting a job:** the project page has "Start job from project" as its primary action (also in its ⋯ menu). It opens the machine picker, preselected when the project has exactly one linked machine. The job title is the project name, and the job is linked via `Job.projectId` and `Project.jobIds`.
- **Project parts panel:** at the top of the job page. It shows each project item with an allocated/qty badge, "N allocated · M left", progress ("2/4 items used", "16/46 pcs"), Open project, and "Finish & update project". The job header has a project chip that links back.
- **Allocating to a step:** a step's '+ Add > Part' first offers "From project list", showing only items with stock left and using a quantity stepper capped at what's free. Then "Parts list or quick add". Allocations live in the step's parts map under the key `proj:<projectId>:<itemId>`. Removing one from a step returns it automatically, because remaining = qty − sum of allocations (lib/projects.dart, tested in test/allocation_test.dart).
- **Finishing:** lists unused items as a gentle reminder (nothing is changed for those) and offers "Mark used items as received/used on the project".
- **Linked jobs:** the project page lists them. Persistence: projects save the job ids, but jobs themselves are still in-memory only, so after a restart a linked job shows as "Not available: jobs aren't saved between app restarts yet".

## v1.8 – Search, Me flow and saving

### Search (rule)
- One widget: `AppSearchField` (ds.dart). It's a raised 56dp pill with an amber search icon, a single-line hint and a clear (×) button that appears once you type. It keeps its own controller when you don't pass one.
- Placement: on every tab root except Home and Shift, the search bar sits in the `HeroHeader.bottom` slot. That covers Assets levels, Jobs, SOPs, Parts, Ref tables, Calculators, Docs, Projects and Vault. Pickers and sheets use the same widget at the top of the sheet.

### Me flow
- The profile icon calls `openMe()`, which pushes `MeFlow` on the ROOT navigator, outside the tab navigators. MeFlow has its own nested navigator, so Settings, Vault, Projects, Health and the rest stay in that flow.
- Its bottom bar shows no tab selected: the indicator is transparent and every icon and label is drawn unselected. Tapping a tab closes the flow and opens that tab at its root. The × on Me (or system back at the Me root) closes the flow and returns you to where you were.

### Persistence (store.dart)
- There is one versioned JSON document, `fixit_db.json`, in the app documents folder (`schema: 1`, with a `migrate()` hook). Each write goes to a `.tmp` file first, the previous file is copied to `.bak`, then the temp file is renamed into place. If the main file is missing or empty, the app reads the `.bak` instead.
- The document holds jobs (steps, photos, videos, voice, doc links, part allocations including `proj:` keys, and project links), SOPs (steps, version, revisions), SOP linked machines, parts and their machine links, asset hubs (notes, links, manual titles, photos, free-text parts), asset photos, the quick-capture inbox, and settings (dark, glove, metric, AI tidy).
- Photos taken in the app and markup copies are written once to `documents/media/` and saved as file paths. Bundled demo photos are saved as asset references. On web, photos are stored inline as base64 in localStorage.
- The app autosaves every 4 seconds when the data has changed, and also when it's paused or closed. Settings › Saved on this phone shows the data size, photo storage and last save time, with a Save now button.
- Demo data seeds only on the first run, when no file exists yet. Shift, groups and asset edits, documents, projects, the vault and table zoom keep their existing stores.

## v1.9 – STANDARD ADD component and hybrid media

### Add content (the standard)
- `AddContentSection` (lib/add_content.dart) is the app's standard way to add mixed content to anything. It's a SectionCard whose header has a '+ Add' pill. The pill opens the same sheet as the job step '+ Add', built from `AddActionGrid` and `stepAddOptions`, with Photo, Voice, Text, Video, Doc and Part.
- Items are a mixed `List<ContentItem>` (kind, text, photo, doc ref or part id plus qty, timestamp):
  - Photos show as an 84dp thumbnail row. Tapping one opens the viewer.
  - Everything else is a row with a tinted icon badge. Tapping opens the doc, the part page, or the editor for text, voice and video.
  - Every item has a ⋯ menu (Open, Edit or Change quantity, Remove). Remove has an undo snackbar.
- To drop it in anywhere: `AddContentSection(items: list, onChanged: save, title: 'Content', kinds: [...], assetId: id, sensitive: false)`. Serialise with `ContentItem.toJson` / `fromJson`. Photos serialise inline, so an encrypted owner such as the vault keeps them encrypted. `addContent()` and `choosePart()` can also be used on their own.
- Used on: the vault login page ("Information"). Other screens are unchanged until chosen.

### Hybrid media
- The app copy is the master (private app storage). The Settings toggle "Also save photos/videos to phone gallery" is off by default. When on, new camera shots are copied to a "Black Book" album (via `gal`). This never happens for vault media (`sensitive: true`).
- Every photo viewer has Share and Export to gallery. Exporting a vault photo warns first, because the gallery copy isn't encrypted.
- Me › Gallery is a 3-column grid of every photo in the app:
  - Filters: All, Inbox, Jobs, Assets, Parts and SOPs, plus Vault only while it's unlocked.
  - Each tile shows its linked item; tap the label to open that item.
  - Long-press (or the Select icon) starts multi-select. From there: File (inbox shots only) to a job step, machine or part; Share; Export; or Delete. Delete warns when photos are linked and removes them from those items.

## v2.0 – Real video
- `VideoClip` (data.dart) holds: master file path (or a bundled demo asset, or a web blob URL), JPEG thumbnail bytes, duration, size, label and an `enc` flag.
- `pickClip()` (video.dart) is the shared Camera/Gallery chooser, used everywhere Video is offered: the job step '+ Add', step capture, and the standard Add content section.
  - Camera recording is limited to the Settings › Max video length value (default 60 s).
  - Optional Settings › Compress videos (video_compress, medium quality).
  - The file is copied to `documents/media`. The thumbnail comes from get_thumbnail_video; duration and size are read too.
  - With "Also save photos/videos to phone gallery" on, recorded videos are copied to the Black Book album. Vault videos never are.
- Vault videos are encrypted with the vault data key (AES-256-GCM, run in an isolate) and saved as `.enc` files. For playback, share or export they are decrypted to a temp file, which is deleted afterwards.
- `VideoPlayerScreen` uses video_player and chewie: play/pause, scrub, full screen and mute, plus Share and Export to gallery in the app bar. `ClipThumb` shows the thumbnail with a play icon and a duration badge.
- Gallery adds a Videos filter, video tiles with a duration badge, and share/export/delete for videos.

## v2.0 – Real voice notes
- `recordVoice()` (voice.dart) opens a recording sheet: `record` writes m4a/AAC (64 kbps mono, mic permission). It shows a timer, a live level meter, Pause/Resume, Discard and Save.
- With Settings › Transcribe voice notes on (the default), `speech_to_text` runs during recording in on-device dictation mode and restarts after each pause. The live transcript can be edited before saving and at any time afterwards. If the phone's recogniser isn't available, you can type a transcript instead.
- `VoiceNote` (data.dart) holds the master file in `documents/media`, duration, size, transcript and an `enc` flag. Vault notes are AES-GCM encrypted and decrypted to a temp file for playback, which is deleted afterwards.
- `VoicePlayer` (just_audio) gives play/pause, a scrub slider and duration, with the transcript below; tap the transcript to edit it. It's used in job steps, step capture and the standard Add content section.
- Transcripts are searchable: Jobs search, vault search, and SOP-from-job text.

## Sharing (v2.0)

- **Share button** (share icon in the app bar, or "Share" in the ⋯ menu) on jobs, parts, SOPs, machines, groups/cells (everything inside: sub-groups, machines, their jobs, parts, SOPs and documents) and vault logins. All open the same **Share sheet** (`ShareSheetScreen`): what's included, attachment switches (photos / videos / voice notes / documents) and two actions: **Nearby phone** (primary) and **Share via file** (secondary).
- **Nearby** uses Android Nearby Connections (`nearby_connections`, P2P point-to-point: Bluetooth discovery + Wi-Fi Direct, no internet). Receiver: Me › Receive from a phone (advertises). Sender discovers, taps the phone, and both phones show the same **4-digit code** (from Nearby's authentication token); both tap "Codes match".
- **Bundle**: `.fixit` = "FIXIT1" | mode | salt | AES-256-GCM(zip of `bundle.json` + `media/*`). Nearby: random 32-byte session key sent over the authenticated channel, then the file. File mode: key = PBKDF2-SHA256(PIN, salt, 60k).
- **Receiving**: Preview (type, counts of machines, jobs, steps, photos, videos, voice notes, parts, SOPs, docs, logins, linked machines), then Accept, then the Merge screen: duplicates (Keep both / Replace / Merge, plus apply-to-all), machines not found by ID or name (pick one or none), and where new machines/groups go.
- **Vault logins**: the sender needs the vault unlocked plus an extra confirmation; the receiver must unlock its vault, and entries/media are saved encrypted.
- **Full transfer to new phone** (Me): everything, optionally the vault. On Accept the receiving phone's records are replaced (after a confirmation).
- **Test mode on one phone**: Share via file (PIN) then Me › Import .fixit file runs the same preview / accept / merge.

## Me and Settings (v2.1)

- **Me** is a personal hub (root flow, no tab selected, close X): editable name/initials header with next shift and a summary, then My stuff, Share & transfer, Health, and a Settings button.
- **Settings** is configuration only, one grouped list: Appearance, Capture & media, Vault & security, Data, Shift & leave, Experimental, About, Danger zone. No settings live anywhere else (the Leave register's "Leave settings" opens Settings).
- **Row standard (`SettingRow`)**: icon badge · title · one-line description · chevron, switch or value. Groups use `SettingGroup` (uppercase label + card with inset dividers).

## Panels (v2.7): the only pop-up style

There are no dialog boxes. Every pop-up is a slide-up panel from `showPanel` in `lib/ds.dart`. Every panel has the same header (`SheetHeader`: 48dp drag handle, title, close X) and, when there is something to confirm, the same footer (`PanelFooter`: outlined **Cancel** on the left, filled yellow primary on the right).

| Size | `PanelSize` | Height | Use for |
|---|---|---|---|
| MINI | `mini` (default) | hugs content, max 60% | quick edits (one field), confirms and deletes, short option lists (Camera/Gallery, Share/Export) |
| HALF | `half` | 55% | multi-field forms: edit job, edit project, edit asset details |
| FULL | `full` | 94% | **pickers and long lists, app-wide**: Link machine, Add manuals & docs, Add part / Link part, Pick a part, Link existing login, Move to group, Add an asset to a group, Pick a backup |

Rules:
- FULL pickers follow the **Add manuals & docs** layout: padded `AppSearchField` at the top, then option tiles (`ListCard` with icon: New…, Import…), then a yellow `SectionLabel` for each group, then rows as `ListCard` (thumbnail, title, one info line, trailing check or radio for selection). Multi-select pickers end with `PanelFooter`; single-tap pickers close when a row is tapped.
- Old call sites: `showAppSheet` now calls `showPanel`. `showPanelDialog` + `PanelDialog` take the same arguments as `showDialog` + `AlertDialog` and render as a MINI panel with the standard footer.
- The keyboard inset is handled by `showPanel`; don't add `viewInsets` padding inside a panel.
- System date/time pickers are the only exception (platform widgets).
- A test (`test/panel_test.dart`) fails if `showDialog`, `AlertDialog`, `SimpleDialog` or `Dialog(` appears anywhere in `lib/`.

## Container header buttons (v2.7.1)
A container header (`SectionCard` / `HubSection`) holds at most TWO buttons: a plain **+** icon (no text, low-key, in the container's accent via `AccentScope`, 44dp hit area) placed immediately LEFT of the **⋯** (`ContainerMenu`). Everything else (Open, Save revision, Edit notes, Export, Link all…) lives in the ⋯. A count badge is not a button and may sit before them. Applies to the asset, job, SOP and part pages (checked by `test/panel_test.dart`). Outside headers, `AddButton` keeps its slim 28dp tonal pill.

## Item-page bottom bar (v2.7)
`BottomActions`: two buttons with exactly equal width (1:1), 52dp height and pill shape. Left = outlined yellow (secondary), right = filled yellow (primary), on every item page: Job (Make SOP | Add step), SOP (Add step | Start job), Part (Link machine | Search RS), Asset (Link part | New job).

## v2.8 standards
- **Information section** (`InformationSection`, lib/add_content.dart) is THE notes/photos/docs/voice/video section on assets, jobs, SOPs, parts, projects and project items (vault logins already had it). Existing notes/photos/docs stay in their fields via `InfoSlots`; other kinds go to the item's `info` list. Lossless both ways.
- **List filters** (lib/list_filter.dart): subtle tune icon inside the search field → HALF filter panel (yellow labels per dimension, Cancel | Apply); active filters show as removable chips under the filter bar; the yellow header count is the filtered count. No separate "N of N" lines.
- **Panels** never sit under the status bar: FULL = 92% of the height below `padding.top`; HALF/MINI are capped to the same.
- **Shift header**: hero + one row of slim chips (Leave register, Pattern, Key & colours) so a full month shows on a 412×915 screen.
- **Protect with PIN** (on by default) on every save/share/backup. Off → MINI warning; vault logins and their media are always left out of unprotected files. Backups show a lock / open-lock badge.
