# UI map (v2.32.1 audit)

Every tab's hero buttons, ⋮ menus and ⚙ / slide-up panels, before and after the 2.32.1 tidy-up.
Rule: a parent's name says what's inside it, and key actions are no more than 2 taps from their tab
(checked by `test/v2321_test.dart`). Panels are slide-up (`showPanel`), hero buttons are `HeroQuick` pills.

Flags: **M** = label doesn't match contents · **B** = buried (more than 2 taps, or under an unrelated parent) · **D** = duplicate / scattered · ✓ = fine as is.

## Hero buttons and panels

| Tab / screen | Before (label → contents) | Flag | After |
|---|---|---|---|
| Home | Shift calendar, Leave register | D (Leave register also on Shift and Me; kept as shortcuts) | unchanged |
| Assets | **Add** → new area | M (add what?) | **Add area** |
| Assets | Quick photos, Gallery | D (also on Jobs/SOPs, intentional shortcuts) | unchanged |
| Assets › group ⋮ | Group options (rename, move, share, delete) | ✓ | unchanged |
| Jobs | New job, Quick photos, Gallery; ⋮ share & backup | ✓ | unchanged |
| SOPs | New SOP, Gallery; ⋮ SOP options | ✓ | unchanged |
| Parts | Add part, Import CSV, Export list; ⋮ repeats export / email / CSV | D (hero = most used, ⋮ = everything; kept) | unchanged |
| Shift | Leave register, **Pattern** → edit the rota, Key & colours | M | **Edit pattern** |
| Shift › leave wizard | **Leave settings** → allowance and leave year | M (sounds like "leave the settings") | **Leave allowance settings** |
| Reference | Calculators, Docs, Thread lookup; ⋮ docs share & backup | ✓ | unchanged |
| Calcs | Scientific calculator, Tables, Docs, Thread lookup | ✓ | unchanged |
| Docs | Import file, PDF from images, Tables; ⋮ document options | ✓ | unchanged |
| Crew | **Connect** → crew QR / invite, scan, paste, *upgrade security*, *reset key*, *leave* | M, B (Leave and Upgrade hidden inside an invite screen) | **Team** → Invite someone, Join a team, Paste an invite, Crew Link, Upgrade team security, Team settings, Leave this crew |
| Crew › Team › Team settings | (didn't exist; rename/admins/remove spread over member pages) | D | **Team settings** → Rename team (admin), New team key, people list with Make admin / Remove |
| Crew | Crew Link, Spin takeaway, Log a score, Free to play | ✓ | unchanged |
| Crew sections | **Team** (member list), …, **Connect** (My crew QR, Scan a teammate) | M (two things called Team/Connect) | **Members**, …, **Team & sync** (Team, Join a team) |
| Member profile | Edit, Log a score, **My crew code**, Remove | M, B (Leave was 3 taps deep under it) | Edit, Log a score, **Team**, Remove |
| Crew Link | Search, Send file, **Invite** → game invite, **Crew QR** | M (Invite meant a game, not a person) | Search, Send file, **Invite to game**, **Team** |
| Crew Link › invite panel | **Crew QR** → QR, scan, paste, copy, upgrade, reset, leave | M, B | **Invite to your crew** → QR, Scan, Paste, Copy (team actions moved to Team) |
| Leaderboard | Log a score, Crew Link | ✓ | unchanged |
| Scoreboard | Add team, History, Reset | ✓ | unchanged |
| Seasons / Tournaments | Trophy cabinet / This season; New tournament | ✓ | unchanged |
| Arcade | Continue, Free to play, Add game, **Players** → players *and* controllers, test input, map buttons | M | **Controllers** |
| Arcade | **Folders** → BlackBook game folder, Find games, Tidy up, Clean up | M (which folders?) | **Game folders** |
| Arcade | Cores & licences | D (also Settings › About › Arcade cores; kept, About is the legal copy) | unchanged |
| Arcade › console ⚙ | Setup, settings, EXTRA TOOLS | ✓ | unchanged |

## Me & settings (top bar 👤)

| Before | Flag | After |
|---|---|---|
| My stuff: Crew profile, Quick photo inbox, **Gallery & inbox**, Projects, Vault, Leave register | D (inbox listed twice) | …, **Gallery** ("All photos and videos"), … |
| Share & transfer: Receive, Import, Full transfer | ✓ | unchanged |
| Settings → Appearance, Media, Vault (auto-lock, passcode, reset), Data (CSV import, link templates, view customiser, quick email, save now), Shift, Help, About, Reset app | ✓ (2 taps: 👤 › Settings) | unchanged |

## 2-tap reachability (tested)

| Tab | 1 tap | 2 taps |
|---|---|---|
| Home | Shift calendar, Leave register | |
| Assets | Add area, Quick photos, Gallery | |
| Jobs | New job, Quick photos, Gallery | |
| SOPs | New SOP, Gallery | |
| Parts | Add part, Import CSV, Export list | |
| Reference | Calculators, Docs, Thread lookup | |
| Arcade | Add game, Controllers, Game folders, Cores & licences | |
| Crew | Team, Crew Link | Team › Invite, Join, Sync, Upgrade security (until upgraded), Team settings, Leave this crew |
| Any tab | 👤 Me & settings | Settings, Vault, Receive, Crew profile |

## Stage 2 compatibility
`showTeamPanel`, `showConnect` and `_teamSettings` are plain functions with stable `team_*` keys, so the stage 2 Crew redesign (and the WhatsApp quick-message rows) can reuse or regroup them without changing the tests' meaning.

## v2.33 Crew redesign (stage 2)

| Where | Contents |
|---|---|
| Home › **Crew card** | Team name, people, nearby, waiting items (received, netplay invites, free-to-play), game night. Tap → Crew |
| Crew › **Your team** hero | Team badge, name, nearby; stats (in the team, on your shift, your rank); buttons **Team**, **Crew Link**, **Game night**, **Quick message**, **Free to play** |
| Crew › Team panel | Invite someone, Join a team, Paste an invite, Crew Link, Upgrade team security, Team settings, **Start a new team**, Leave (this crew / the demo team) |
| Team settings | Crew WhatsApp group link (admins), Team name (admins), New team key, people (Make admin / Remove) |
| Crew › Members | People by shift, + New |
| Crew › **Play** | Game night, Tournaments, Leaderboards (people / shifts / departments), Season, Shift championship, Trophy cabinet, Scoreboards + New |
| Crew › **Fun** | Spinners + New, Trackers + New |
| Crew › **Share** | Shift over? (after your shift), Send to crew, Received from crew, Quick message (WhatsApp), Team, Join a team, Crew Link, privacy notes |
| Every ⋮ share menu (items, groups, sections, backups) | Share, **Send to crew**, **Share a summary** (not vault), Back up |
| Photo / video viewer | Share, **Send to crew**, Export |
| Member page | Edit, Log a score, **WhatsApp**, Remove / Team |
| Leaderboard | Log a score, Crew Link, **Brag image** |
| Game night panel | Start / I'm in / I'm ready / I'm out, Dolphin netplay, Tell the WhatsApp group, End (host) |
| Tournament match | Play, **Enter the score** (+ photo proof), Who won? |

2-tap check (still tested): Crew › Team › every team action; plus Crew › Game night, Quick message, Send to crew are 1 tap.

## v2.33.1 Crew Link
| Where | What |
|---|---|
| Crew hero, Arcade hero, Leaderboard hero | **Crew Link** pill with status light (grey off / amber searching / green connected + who); one tap on/off |
| Home › Crew card | same light and status line |
| First turn-on | one-time **Set up Crew Link** panel (does team security upgrade if needed) |
| Send to crew, link cable, netplay, duels, game night, Free to play, Dolphin invite, sync | **Turn on Crew Link?** prompt when off; continues the action after turning on |

## v2.33.2 Share & backup › What's included
| Where | What |
|---|---|
| Every Share & backup / Back up screen (asset, group, job, part, SOP, doc, project, vault, section) | Chips are tappable → slide-up list with checkboxes, **All / None**, "n of N included · size", crossed-out excluded items, "left out with its job/step/machine" for dependents |
| Chips / hero stats / Attachments rows | update live ("2 of 3 jobs", crossed out at 0) |
| Machines line | machines in the file only, with their cell; separate "Also linked, not in this file" line |
| Bottom bar | new low-key **Send to crew** (sends exactly what's ticked) |

## v2.33.3
| Where | What |
|---|---|
| Crew › Your team hero | pencil **Edit team** next to the name → slide-up: badge preview, Camera / Gallery / Use initials, Team name, Save (admin); non-admin sees "Only an admin…, ask X" |
| GameCube / Wii ⚙ › Set up Dolphin | first asks **Close Dolphin first** ("Dolphin is closed"); verifies written files; result lists any file that read back empty |
| Controller presets (Dolphin) | **BUILT IN (PS5 DUALSENSE)** cards (GC + Wii) with To Dolphin / Save / Share / Send; **Apply again** warning card if port 1 is empty after Set up |

## v2.34 Step safety
| Where | What |
|---|---|
| Job › step › Open step; SOP › step editor | **Safety & torque** row: PPE · De-energise · LOTO · Torque (one tap → slide-up picker); badges under; torque card (job) records actuals |
| Job step rows, SOP step rows, run mode hero | badges: PPE ×n (symbols), De-energise, LOTO ×n, n Nm |
| SOP › Start job | **Before you start** summary (machine, PPE, de-energise, isolation points, torque) → Step i/n; LOTO/de-energise ticks gate Next; ticks kept on Previous; Finish job logs it all |
| Job step ⋯ | slide-up panel (was pop-up menu): Edit text, Open step, Move up/down, Delete |
| Quantity | slide-up panel (was dialog) |

## v2.35 Jobs, Assets, Parts
| Where | What |
|---|---|
| Jobs list | chips Open · Waiting parts · Done this week · All…; row tags (status/step x/n, LOTO, Nm, Pick machine); ⋯ and long-press → job options panel; hero: New job · Quick photos · Export list |
| Job page | bottom: Add step · Finish job / Reopen job; ⋯ → slide-up options (Edit, Change machine, Mark done, Waiting for parts, Repeat this job, Turn into SOP, Export, Quick email, Share…, Delete) |
| Job step › Add to step | media grid + SAFETY & TORQUE grid (PPE, De-energise, LOTO, Torque) → same pickers |
| SOP step row | ⊕ Add to step (Safety & torque tiles, Photo/voice/doc, Part, Edit step) · ✎ Edit |
| Assets | ⋯ / long-press → options (Start job here, Repeat last job, Edit, Photo, Duplicate, Move to group, Share, Back up, Delete); Last job tag → job; group ⋯ → panels |
| Machine page | bottom: Link part · Start job here (no machine question) |
| Parts list | chips All · Linked · Has RS no · Needs reorder (categories → Filter); long-press → quick panel (Use on a job, Copy part no, Link machine, Search RS, Open full details); ⋯ → options |
| Part page | ⋯ → options panel; Details › Edit all (one panel incl. category chips and stock); Stock row → −/+ panel |
| Settings › Data | Recently deleted (jobs and parts, 7 days, Restore) |


## v2.35.1
| Where | What |
|---|---|
| Crew hero | Team (or Join a team when you have none) · Crew Link · Join a team · Message; stats: in the team, nearby, last sync |
| Crew page | Members · Play (Head-to-head) · Fun (Spinners, long-press → Delete + Undo; Trackers) · Send & receive (Send to crew, Received, Shift handover, Crew Link) |
| Removed from Crew | Game night, Tournaments, Seasons, Shift championship, Trophy cabinet, Leaderboards, Scoreboards, Free to play button, top-three strip (data kept) |
| No team | "You're not in a team": Join a team (wizard) · Start a team |
| Join a team | 1 Permissions · 2 Scan/Paste invite · 3 Link with live status; clock icon → Crew Link activity |
| Crew Link screen | error row with fix; Crew Link activity (log) |
| SOP | ⋯ → options panel incl. Delete SOP; SOP card menu → Delete SOP; step Add-to-step → Remove items |
| Job | Machines → multi-select; hero chip → Open machines; step ⋯ → Remove items / Clear text / Delete |
| Settings › Recently deleted | jobs, parts, SOPs, machines, groups, steps (7 days) |
| Dolphin presets | Dolphin's controller files (GCPadNew.ini, WiimoteNew.ini) with Show contents; each GC/Wii profile: Apply to port… / Auto-apply on Dolphin launch / Show contents; Dolphin.ini card: Show contents |


## v2.36
| Where | What |
|---|---|
| Bottom bar | Home · Assets · Jobs · Parts · Team · Arcade (keys nav_0–nav_5) |
| Home | shift hero → Shift; tiles Assets · Jobs · Parts · Shift (Rota, leave) · Tools & reference (Tables, calcs, docs) · Vault · Photos · Backups |
| Tools & reference | Tables · Calculators · Docs (back arrow returns to Home) |
| Jobs | filter chips incl. Not started; hero Run; ⋯ → Run job · Repeat this job (fresh copy, nothing ticked) |
| Run job | Before you start (machine optional) → one step at a time; LOTO locks Next; torque actuals; Finish → Done |
| Part page | Used in jobs card; filter Used in a job |
| Team | was Crew; hero line shows head-to-head summary or Team Link status |
| Arcade | own tab; hero line "Last played…" |
| Removed | SOPs tab, SOP builder, Turn into SOP, SOP search results (all SOPs migrated to jobs; backup fixit_db.pre-v2.36.enc) |


## v2.36.1
| Where | What |
|---|---|
| Bottom bar | Home · Assets · Jobs · Parts · Team · Arcade · **Ref** (nav_0–nav_6); labels 11 sp, bar height 68, text clamp 1.15× so seven fit on a 384 dp phone (S24 Ultra) |
| Home | Shift stays here; **Tools & reference** tile remains a shortcut that jumps to the Ref tab |
| Ref tab | Tables · Calculators · Docs (same as before) |
| Team hero | **Invite to team** (hq_invite) first when you are in a team — opens the invite QR with Copy invite and Share; non-admins see a clear "ask an admin" note; Team panel still has Invite someone |
| Tour | Seven tabs + Ref step; section tips length 7 |
| Camera (app_camera.dart) | top: Close · Name this set · Flash · Switch; preview: tap to focus, pinch / slider zoom; strip of thumbnails (tap → name / note / remove); bottom: Gallery · Shutter · Done · n; subtle **Move to a new job** → Stay / Go to job; fallback "Use the phone camera" |

## v2.37
| Where | What |
|---|---|
| Team › Team panel | adds **Test Team Link** (`team_test`) |
| Team Link activity panel | footer: **Export debug log** (`tl_export`) · **Test with a phone** (`tl_open_test`) |
| Team Link test screen (`tl_test`) | hero: fine / warnings / problems; Checks card lines `t_perms`, `t_on`, `t_wifi`, `t_nearby`, `t_secure`, `t_rtt` (key suffix `_ok/_warn/_bad`); bottom: Export log (`tl_export2`) · Run again (`tl_run`) |
| Allow card (slide-up, half) | `allow_card`: big code `link_code`, countdown `allow_left`; footer `link_no` (Not now / Codes differ) · `link_ok` (Allow / Codes match) |
| Join a team step 1 | per-Android-version lines (`perm_nearby`, `perm_wifi` 13+, `perm_location` + `perm_loc_on` ≤12, `perm_bt_on`, `perm_wifi_on`, `perm_battery`); **Open battery settings** (`jw_battery`) |
| Join a team step 3 | steps `jw_step_<phase>` with seconds; one **Retry** (`jw_link`) |

## v2.36.3
| Where | What |
|---|---|
| Join prompt (Join / Add from another team) | warns: the previous team's people, scores, trackers and team photo are cleared from this phone |
| Storage & backups › Cache card | **Clean up unused files** (`clean_unused`) → slide-up panel `cleanup_panel`: count, size, up to 20 names · `cleanup_cancel` / `cleanup_confirm` |
| Restore summary | adds "N missing attachments skipped" when a file lacks attachments |

## v2.36.2
| Where | What |
|---|---|
| Camera | Two always-visible shutters: photo (white) and video (red). No mode toggle. Strip badges videos. Lens chips 0.5× / 1× / 2× when available. Mic for video. Team photo uses in-app camera. |
| Home hub | Backups tile → **Team** (opens Team tab); Backups via Settings › Storage & backups |
| Jobs list | no status chips or status tags; filters: All · Last 7 days · With parts · With photos · No machine; row ⋯ → Run · Repeat |
| Job page | bottom: Repeat · Add step (no Finish/Reopen); hero Run |
| Member page | no points / rank / Log a score / Scores / Recent |

## v2.37.1
| Where | What |
|---|---|
| Joined card (`joined_card`, both phones) | tick, `joined_text` ("You joined X" / "X joined the team"), Done (`joined_done`) |
| Allow card | closes by itself once the link no longer needs the code |

## v2.37.2
| Where | What |
|---|---|
| Join a team › step 1 | **Use Nearby only** switch (`jw_nearby_only`); the "Continue with Wi-Fi only" link and the "Wi-Fi is on" line are gone |

## v2.37.3
No UI changes. Retry on the join screen now also recovers Nearby after permissions are granted.

## v2.38
| Screen | What changed |
|---|---|
| Create full backup | First sheet (`backup_plan`): size estimate, **Leave videos out** (`backup_leave_videos`), free-space line or warning (`backup_space_warn`), then Continue. Packing shows a progress line. Destination is unchanged (Keep / Downloads / Save as… / Share) but all write from a file path |
| Storage & backups card (Me) | Create backup and Backups stack when the card is narrower than 360 dp (Fold cover); they stay in a row on the inner screen |
| Team › Send & receive | A large backup or share offered as a file (`bb: bundle`) has **Accept**, then **Open** when it has arrived |

## v2.38.1
| Screen | What changed |
|---|---|
| Create full backup › progress | Sheet `backup_progress` on the root navigator: no X, no drag, no tap-away, Android Back ignored. Shows the stage, a bar (`backup_bar`) and **Cancel backup** (`backup_cancel`). It closes itself when the job ends (it never pops the Me flow) |
| Create full backup › result | Card `backup_result_ok_card` (file name, where, size, what is in it) or `backup_result_error_card` (the reason). Only **OK** (`backup_result_dismiss`, pinned under the text) closes it |
| Backups | New status card `backup_status` above Restore from file: **Last backup** line (`last_backup`, `last_backup_detail`), running state with **Show progress** (`backup_show_progress`), and **Clear backup temp files** (`clear_backup_temp`) with the leftover size when there is any |
| Storage › Cache | Subtitle also mentions unfinished backup files. **Clear cache** says to wait while a backup is running |
| Android | Ongoing "Black Book backup" notification (channel Backup progress) with progress while a backup runs; asks for notification permission once (Android 13+) |

## v2.38.2
| Screen | What changed |
|---|---|
| Allow Nearby sheet (`nearby_fix`) | New half-height sheet on the root navigator, shown when Team Link cannot start Nearby for a permission. Lists what is missing (`nearby_fix_perm_location`, …) with the exact Settings path, **Allow** (`nearby_fix_allow`), then **Open app settings** (`nearby_fix_settings`) when Android will not ask again, **Not now** (`nearby_fix_later`). Text scrolls, buttons stay pinned; fits 360×800 to 800×960. Closes itself when everything is allowed |
| Join a team › step 1 and Test Team Link | A new **Location** line (required on every Android version). **Location is on** is a warning from Android 13 |
| Team Link activity | Errors show the decoded Nearby status (`8034 MISSING_PERMISSION_ACCESS_COARSE_LOCATION`). A member is never told "the admin needs to tap Allow" |
| Export debug log | New `permissions:` line and `link ended` lines |
| Android | While a Team Link connection is open: ongoing "Team Link" notification (channel Team Link) |

## v2.38.3
| Screen | What changed |
|---|---|
| Incoming offer (new panel, root navigator) | Shown when a team mate sends a file, video, save, backup or item: title "X wants to send you something", what it is, **No** (`offer_no`), **Later** (`offer_later`), **Accept** (`offer_accept`). Fits 360×800 to 800×960. One at a time. In the background it is a notification (channel Team transfers) and the panel opens when the app is back |
| Team Link activity | Rows are keyed by event, built defensively, new `transfer` icon (swap arrows). Never goes grey; errors are written to the debug log |
| Team › Share › Received | Also lists incoming file offers with No / Accept (`recv_file_<id>`) |
| Home / Team card | The "waiting" count includes incoming file offers |
| Send to team result | "Delivered to X. Waiting for them to accept" / "Sent to X, no confirmation yet…" / "Not delivered to X yet…" |
| Team Link › Files card | New states: Delivered, Queued (with the reason) |
| Android | New notification channel **Team transfers** (offers while Black Book is in the background) |

## v2.38.4
| Screen | What changed |
|---|---|
| Receiving panel (new, after Accept) | Title, From, bar (`tp_bar`), "42% · 134.0 MB of 319.0 MB · 31.5 MB/s · about 6 s left" (`tp_line`), **Hide** (`tp_hide`). While checking: "Checking the file is complete and unchanged…". Done: **Restore from this backup** (`tp_restore`), **Keep in Backups** (`tp_keep`), **Save / share** (`tp_save`). Failed: the reason and Close. Fits 360×800 to 800×960 |
| Team Link › Files card | Progress line with speed; **Progress** (`watch_<id>`) while receiving; **Restore** (`open_<id>`, replaces Open) on a received backup |
| Backups | New section **Received from team** (`recv_<file>`) with Restore, Keep in app, Save / Share, Delete. Includes a 2.38.3 backup that was left as `.part` |
| Notifications | New channel **Team transfer progress** (ongoing, quiet) while a file arrives in the background; a result notification at the end |

## v2.38.5
| Screen | What changed |
|---|---|
| Restore (Backups › Received from team `recv_<file>`, Team Link Files `open_<id>`, `tp_restore`) | Works on a backup that arrived from a team mate (zip format); no more "That file isn't a Black Book backup". No PIN prompt for these. No layout changes |
| Backups › Received from team | Also lists an old whole-zip `.part` file from 2.38.3 / 2.38.4 |

## v2.38.6
| Screen | What changed |
|---|---|
| Import preview › Replace (full restore) | Goes to the new **Import** progress screen (`import_run_bar`, `import_run_phase`), not Merge. On failure: `import_run_error`, `import_run_reason`, **Share log** (`import_share_log`), **Try again** (`import_try_again`), **Close** (`import_close`) |
| Merge screen (`merge_import`) | Only for merges. Failure snackbar now gives the reason and a **Share log** action |
| Settings › About | New **App debug log** (`app_debug_log`) row; the version row shows the real version |

## v2.39
| Screen | What changed |
|---|---|
| Jobs, Parts, Assets (and group levels), Projects, Docs, Backups, Vault | Long-press a card → multi-select (`SelectionHost`, `ListCard(selection:)`). Top bar `sel_exit`, `sel_count`, `sel_all`, `sel_more` (⋯: `sel_opt_all`, `sel_opt_invert`, `sel_opt_none`, plus per-list extras); bottom `SelectionActionBar` (`sel_act_<action>`: share, export, move, duplicate, machines, delete). Delete → slide-up confirm (`bulk_delete_title`, `bulk_delete_ok`, `bulk_delete_cancel`) → 8 s Undo snackbar (`bulk_undo_bar`). Shell Back and tab switch leave selection |
| Arcade | New hero button **Arcade transfer** (`arcade_transfer`) → sender panel (`arcade_send_panel`, `arcade_send_games`, `arcade_send_note`, `arcade_send_go`) |
| Send to team | New row **Arcade transfer** (`send_arcade`). **A full backup** opens `full_send_panel` (`full_send_vault`, `full_send_games`, `full_send_note`, `full_send_go`) |
| Import preview | Vault tile `import_vault_sealed` ("N logins (locked)"), Arcade tile `import_arcade`; Replace on a Full transfer with a vault asks `vault_pass_field` (`vault_pass_ok`, `vault_pass_skip`, `vault_pass_cancel`) |
| Team Link › Files / Incoming | A batch is one row (`BatchRow`) and one Accept; panel `batch_panel` (`batch_line` "3 of 12", `batch_bar`, `batch_retry_N`, `batch_accept`, `batch_no`, `batch_merge`, `batch_discard`) |

## v2.39.1
| Screen | What changed |
|---|---|
| Arcade › Arcade transfer panel | Counts console games (PS2, GameCube, Wii); `arcade_send_skipped` names games that can no longer be opened |
| Arcade library | A game without its file shows "Needs the game file: ask for it again or add it" |
| Emulator screen | A game that cannot start shows a plain message, not a platform error |
| Batch panel | Merge reports console games linked, files that did not match, and console games waiting for a BlackBook folder |

## v2.39.4
| Screen | What changed |
|---|---|
| GameCube / Wii ⚙ (Dolphin) | `dolphin_direction` "Screen direction" row, under Launch method. Opens a panel (`dolphin_directions`) with `dir_0` Landscape, `dir_1` Portrait (turned 90°), `dir_8` Reverse landscape, `dir_-1` Auto (current one marked) and `dir_note` (applies to GameCube and Wii; fully close and reopen Dolphin). Picking asks to close Dolphin, then writes only that key (backup first) |

## v2.39.3
| Screen | What changed |
|---|---|
| Backups › Import / received backup (Preview) | Contents is a tick list (`restore_picker`): one `cat_<id>` row per category (machines, groups, jobs, steps, photos, videos, voice, parts, sops, docs, vault, projects, shift, settings, arcade_games, arcade_saves, arcade_states, safety, crew, team, profile, inbox), `restore_all` / `restore_none`, `restore_count` ("N of M"), `cat_sub_<id>` (detail or "Skipped…"), `restore_note` (dependency note), `import_vault_sealed`, `import_media_size`. The action button `accept_share` reads Replace / Merge in (all ticked) or "Restore N of M" / "Merge N of M"; it is disabled with nothing ticked. Replace needs everything ticked. Cancel is `cancel_share` |
| Every two-button footer | `PrimaryButton` / `SecondaryButton` labels are one line (`oneLine` in `ds.dart`): the text scales down instead of wrapping |

## v2.39.2
| Screen | What changed |
|---|---|
| Arcade › Arcade transfer panel | The "Include game files" switch is replaced by a checklist (`arcade_picker`): console groups (`pick_group_<id>`, All/None per console), games with Save / Save state sub-rows, `arcade_pick_all` / `arcade_pick_none`, running total `arcade_pick_total`, Send button shows the count (`arcade_send_go`) |
| Team Link › Files | Cancel (`cancel_<id>`) on a transfer that is waiting, sending, receiving or paused; receiving shows Progress while paused |
| Progress box | `tp_cancel` "Cancel transfer" next to Hide |
| Batch panel | `batch_cancel` "Cancel transfer"; `batch_stopped` line when the link dropped |
