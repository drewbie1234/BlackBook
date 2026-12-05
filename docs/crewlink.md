# Crew Link

Crew Link is Black Book's local, serverless link between crew phones. It lives in `lib/crewlink/` and is written so new features can plug in as **channels** and new radios as **transports**.

**Only crew data is ever shared: crew profile, scores and trackers.** Vault, assets, jobs, photos and documents are never sent. The demo crew is flagged `demo` and never leaves the phone.

## Layers

```
 features      SyncChannel ('sync')   CableLink ('cable', v2.21 link cable)   …spinner results (future)
 ─────────────────────────────────────────────────────────────
 hub           CrewLink (ChangeNotifier): peers, sessions, channel routing
 session       LinkSession: hello → key proof → 4-digit confirm → sealed messages
 framing       Chunker / Reassembler: any size message over small frames
 transports    NearbyTransport | LanTransport (UDP beacon + TCP) | MemoryTransport (tests)
```

| File | What it does |
|---|---|
| `link.dart` | `LinkTransport`/`LinkConn` interfaces, `Chunker`, `Reassembler`, `CrewIdentity`, `LinkSession`, `LinkChannel`, `CrewLink` hub |
| `transport_nearby.dart` | Google Nearby Connections (P2P_CLUSTER, service `uk.demo.fix_it.crewlink`), frames ≤ 30 000 bytes |
| `transport_lan.dart` | Same Wi-Fi or hotspot: UDP broadcast beacon on port 47811 every 2 s, TCP with 4-byte length-prefixed frames ≤ 64 KB (v2.32 phones: ≤ 1 MB to each other, 4 MB accepted) |
| `../crewsec/` | v2.32 `sec.dart` primitives, `noise.dart` Noise XX, `team2.dart` device keys / signed log / invites / items, `nearby_kx.dart` |
| `transport_memory.dart` | In-process network for tests; records every frame so tests can check nothing is plain text |
| `sync.dart` | `SyncChannel` and `CrewLinkService` (members + scores + trackers) |
| `../emu_link.dart` | `CableLink`, the `cable` channel: link-cable records for linked GB/GBA games (see docs/emulation.md) |

## Security (v2.32)

In plain words: each phone has its own keys, every link gets brand-new keys, the team list is signed, and anything
you send is locked so only the people you picked can open it.

- **Each phone's own keys** (`lib/crewsec/team2.dart` `DeviceKeys`): an Ed25519 key pair for signing and an X25519
  key pair for encryption, made once. The private halves are kept in `flutter_secure_storage`, which Android locks
  with a key in the Android Keystore. They never leave the phone. A phone's public "key card" (`KeyCard`) binds both
  keys to its crew member id with a signature.
- **Signed team log** (`Team2`): create, add, remove, leave, admin, rotate and rename are entries signed by the phone
  that made them. Every phone replays the same entries in the same order (Lamport count, then hash), so they agree on
  who is in, who is admin and which team key is current. An entry not signed by someone allowed to make it is
  ignored. A removed phone can't sneak in changes later: the removal lists the entries that phone had made, and any
  others from it are ignored.
- **Team key**: 32 random bytes per epoch. It is never sent in the clear. Each copy is sealed to one member's X25519
  key inside a log entry (X25519 + HKDF-SHA256 + AES-256-GCM). **Removing** someone puts a new key, sealed to everyone
  left, in the same signed entry. When someone **leaves**, the first admin phone that hears about it makes a new key
  the same way. Nobody rescans anything; the new key reaches each phone the next time it links with anyone in the
  team.
- **Invites** (`Invite`, QR `BBINV2:…`): team id and name, the admin's public signing key, a random one-time secret
  and an expiry (15 minutes). **No team key.** The joiner proves the secret inside the encrypted link, bound to that
  link (`HMAC(secret, handshake hash)`), so a copied proof is useless. The admin sees the person's name and a 4-digit
  code and taps **Allow**. Each invite works once.
- **Links** (`lib/crewsec/noise.dart`, `lib/crewlink/link.dart`): **Noise XX** (`Noise_XX_25519_AESGCM_SHA256`).
  Both phones prove their own X25519 key. The link's keys come from fresh one-off keys, so a key stolen later can't
  open recorded traffic (forward secrecy). Every message is AES-256-GCM with a counter; anything changed, replayed or
  reordered fails. Team members are checked against the log, with no code to compare. The code is still shown for a
  join or for the older crew-key link. The implementation matches the Python `noiseprotocol` package byte for byte
  (`test/v232_noise_test.dart`).
- **Discovery** still advertises only a tag: the first 8 hex of `sha256('bbcrew:' + teamId)` and a display name.
- **Items** (`SealedItem`): each shared thing gets its own random content key. That key is sealed either to the team
  key (anyone in the team) or to chosen people's own keys. **Vault items can only go to chosen people**, and only
  after the sender confirms who gets them. Items are signed by the author; a changed header or body fails.
- **Files** (`lib/file_share.dart`): each file gets its own content key, sealed to the receiver's key in a signed
  offer. The file goes in 1 MB chunks, AES-256-GCM with the chunk number in the nonce and the extra data. Chunks are
  sent as raw binary frames: no base64, no JSON, no second layer of encryption. On Android, AES-GCM runs in the
  phone's own crypto (ARMv8 AES instructions) through `cryptography_flutter`. Up to 6 chunks are in flight. A dropped
  link carries on from the last whole chunk. There is no fixed size limit between v2.32 phones: the receiver checks
  its free space first. Files are staged in the app's folder on shared storage, so a finished file is moved, not
  copied, when the app has all-files access.
- **Old crews (migration)**: **Upgrade crew security** (on the crew QR screen) makes your phone the admin of a v2 team
  with the same crew id. A teammate still on the old format links the old way (crew key + 4-digit code), but over
  Noise, and is then added to the new team automatically. Phones with an older app still link the v2.20 way until
  the crew drops its old key. That happens on the first removal, leave or **New team key**.
- **Send to a nearby phone** (`lib/share_ui.dart`, `lib/crewsec/nearby_kx.dart`): the file key is no longer sent
  next to the file. Both phones swap one-off X25519 public keys and work out the same key, mixed with the Nearby
  code both people confirm.
- **Backups and share files** (`lib/share_bundle.dart`): new PIN (mode 4) and passphrase (mode 5) files use
  Argon2id (64 MiB, 3 passes). PINs need 6 or more digits. A file that includes vault logins needs a passphrase.
  Older files (modes 1 and 3, PBKDF2) still open.
- **Limits:** if you leave while not linked to anyone, the others only find out when an admin removes you (which
  also makes the new key). Anything a person received before they left stays on their phone. A teammate moved over
  from an old crew is trusted because they had the old crew key and the code matched.

### v2.20 crew-key link (old phones)

- **Crew key**: 32 random bytes, shared only through the crew code (QR `BBTEAM1:…`). `sessionKey = HMAC-SHA256(crewKey, 'BBLINK1|' + sorted nonces)`, a sealed proof each way, a 4-digit code, then AES-256-GCM messages.

## Merge (conflict-safe)

Every member, score, tracker and tracker event has a unique id, an `updated` time (ms) and a `deleted` tombstone. Merge keeps the newer copy per id, so merging is repeatable and order-independent. Tracker events are separate records, so two phones logging tea rounds at the same time both keep both. Your own profile always comes from your phone. Scoreboard points are credited by **linked member id** (scoreboard player → member); a matching name is only a suggestion.

## Framing

`Chunker.split` cuts a message into frames: `'BL'`, version 1, u32 message id, u16 index, u16 count, payload (11-byte header). `Reassembler` accepts frames in any order, drops junk, and refuses messages over 8 MB. This removes the old 32 KB single-message limit (tested with 3 000 scores over 30 000-byte frames).

## Adding a channel

```dart
class SpinChannel extends LinkChannel {
  SpinChannel() : super('spin');
  @override
  void onOpen(LinkSession s) {}
  @override
  void onMessage(LinkSession s, LinkMessage m) {
    if (m.type == 'result') showResult(m.body['answer']);
  }
}
// register: hub.channels['spin'] = SpinChannel();  send: session.send('spin', 'result', {'answer': 'Pizza'});
```

Bodies are JSON maps. Keep channel names short and stable, version message types if they change, and never put non-crew data in them.

## Adding a transport

Implement `LinkTransport` (`name`, `maxFrame`, `bulkFrame`, `found` stream of `PeerInfo`, `incoming` stream of `LinkConn`, `start(me, tag)`, `connect(peer)`, `stop()`) and `LinkConn` (`frames`, `send(bytes)`, `close()`). Only list peers whose tag matches. Pass it to `CrewLinkService.build`.

## Limits and untested

- Tested in-process only (`test/crewlink_test.dart`). Nearby and Wi-Fi/hotspot haven't been tried on real phones yet.
- Some Android phones block UDP broadcast without a multicast lock, and guest/corporate Wi-Fi often isolates clients. Use Nearby there.
- Not on the web build.

## Duels channel (v2.25)

Channel `duel` (lib/duel.dart). Messages: `invite {v, g, seed}`, `accept`, `decline {busy?}`, `score {v}`, `shot {a, p}` (artillery angle/power), `bye`.
Both phones generate the same challenge from the seed, so only the seed, final scores and artillery shots are sent. The host credits the winner on
the crew leaderboard (kind `duel`, one point per win), and it syncs to the guest like any other score.

## Files channel (v2.29.3): Send file, game saves, invites

Channel `files` (lib/file_share.dart), on the same encrypted, crew-key-authenticated session as everything else. Nothing is sent unless the user picks it: no vault, asset or job data, no game library sync, and received files are never imported into Arcade by themselves.

Messages: `offer {id, k, n, z, m}` (k = `file` | `save` | `invite`, name, size, meta), `accept {id, from}`, `no {id, why?}`, `chunk {id, o, d}` (offset, base64, 48 KB), `done {id}`. The receiver always confirms an offer first. The id comes from kind, name, size and peer, so offering the same file again resumes: the receiver keeps a `.part` file and answers `accept` with how much it already has, and the sender carries on from there. A chunk at the wrong offset is ignored, and messages are handled one at a time. Finished files go to **Download/BlackBook/Received** (MediaStore on Android 10+, the app's own files folder on older phones).

- **Send file** (Crew Link screen): any file from the system picker, up to 4 GB, read in chunks from its content URI. Shows a progress bar on both phones.
- **Game saves** (game ⋮ → Send save): the battery save (`.sav`) or a save state (`.st1`–`.st3`) only. Game, disc and BIOS types (every core and external-app extension, plus .bin, .rom, .bios, archives, .apk) are refused, and so is anything over 8 MB. Both phones check this. The receiver picks which of their own games it goes on (same console, best title match first). Their current save is copied to `saves/backup/<game>.<time>.<ext>` before it is replaced. The offer carries the game's title and console so it can be matched; the game file itself and its hash never go.
- **Invites** (Crew Link → Invite): game night or a tournament that's on. No file, just accept or no; the tournament itself syncs on the `tourney` channel.

Tested in-process (test/v2293_share_test.dart): accept before anything is written, progress, resume from a part file, decline, blocking on both ends, save backup and apply, invites. Not tried between two real phones yet.

v2.29.4: a received file goes where the receiver chooses on accept: **BlackBook/Received** (when the BlackBook folder is set up) or **Choose folder** (any folder, through the SAF picker). The last choice is remembered (`bb_recv_v2294`). The Download/BlackBook/Received default is gone. Save sharing is unchanged.

Channel `dnp` (v2.30, lib/dolphin_netplay.dart): Dolphin netplay invites. Sends the game title, the game file's SHA-1, the Dolphin version and the host's local IP and port; never the game. Details in docs/emulation.md.


## v2.35.1: why joins failed, and what changed
- **Joiner with its own team**: a phone that had made its own team (e.g. after leaving the demo, or the first Crew Link set-up making it an admin) linked as a *member* of that team and merged the admin's welcome into it, so the join silently failed ("The admin didn't add this phone"). Now an invite in progress always wins, the welcome adopts the new team, and Crew Link set-up no longer makes a joining phone an admin.
- **Allow prompt on a closed page**: the confirm used the page that turned Crew Link on; if it had closed the answer was "no". It now uses the app's root navigator.
- **Old discovery tag**: scanning an invite after turning Crew Link on kept advertising the old team, so phones never saw each other. Crew Link now restarts discovery when the team or invite changes.
- **Auto-connect**: phones in the same team connect by themselves (the joiner starts; otherwise the name that sorts first). One outgoing link per phone.
- **Visible errors**: transport start errors, closed links and timeouts go to the activity log with a plain fix (`fixFor`). Join a team asks for Nearby devices / location / Wi-Fi up front and checks Bluetooth and Location are on.


## v2.36: Crew Link is now Team Link
Only the names changed: the Crew tab is **Team** (bottom bar, tab 5) and Crew Link is **Team Link** in every screen. The protocol, service ID, invites and stored data are unchanged, so phones on v2.35.1 and v2.36 still link.


## v2.36.1: Invite to team on the banner
Admins tap **Invite to team** on the Team hero (key `hq_invite`) for the QR, Copy invite and Share. Non-admins get a clear note. Team › Invite someone still works. Protocol unchanged.


## v2.36.3: membership enforced, joining a new team starts clean (PR #1, crofty88)
- The hub checks membership on every send and every received message (`CrewLink._authorized`): a member session needs the current team log to list its card; a legacy-key session needs the current 32-byte key. When the team log changes, sessions that are no longer authorised get the log once (2 s) and are then closed ("That phone has left the team").
- `Reassembler` limits: at most 8 messages in progress, 65 536 fragments, 8 MB buffered in total, and a 30-second idle timeout.
- Joining a **different** team (Team2 welcome, or accepting a v2.20 invite) clears the previous team's members (except this phone), scores, trackers, events, tournaments and team photo before the first sync, so nothing from the old team is forwarded. The join prompt says so. Same-team re-joins are unchanged. Protocol, service ID and invites are unchanged.


## v2.37: reliability (see /workspace/plan_teamlink/PLAN.md for the root causes)
- **Backoff instead of try-once.** `_tried` is gone. `_maybeConnect` keeps a failure count per peer and retries after `CrewLink.backoff(n)` (2, 4, 8, 16, 30 s + ≤30 % jitter), driven by a 3 s tick while `autoConnect` is on. A link that opens resets the count. `retryNow()` clears it and restarts.
- **Either side connects; dedupe.** There's no name ordering any more. When a second session reaches the same `peerId` (seen in the hello), both phones keep the one opened by the smaller member id (`_dedupe`) and close the other quietly ('duplicate', debug log only). The same rule covers Nearby + Wi-Fi. A Nearby "already connected" (8003) refusal is logged as a trace, not an error.
- **Half-done join.** When an admin gets a `join`-mode auth from a phone that's already a member, it sends the welcome again before `ok`. The joiner adopts it and opens without a second invite.
- **Step timers.** Handshake 20 s ("didn't answer in time"); code/Allow 90 s ("Nobody tapped Allow in time"). A session can no longer hang in *confirm*.
- **Heartbeat.** Open sessions send a sealed `{'t':'ping'}` every 10 s. A peer that has pinged and is then silent for 30 s is closed. v2.36 phones ignore the ping and, as they never ping, are never timed out. TCP keepalive is on.
- **Nap.** `nap()` waits `napDelay` (2 min) and skips while joining or while `keepAwake > 0` (join screen, test screen). `wake()` cancels it.
- **Serialised start/stop.** `start`, `stop`, `refreshIdentity` and `retryNow` run one at a time (`_serial`, with a 5 s guard so a stuck start can't block a stop).
- **Nearby.** A joiner discovers only (`RoleAware.setRole`); others advertise and discover. The strategy stays P2P_CLUSTER so v2.36 phones still see each other. `onDisconnected` fails a waiting connect at once; connect times out at 25 s.
- **Wi-Fi.** TCP prefers port 47812 (`lanLinkPort`; falls back to any free port). The beacon also goes to each interface's /24 broadcast address. A Wi-Fi multicast lock is held while searching (`fixit/teamlink` method channel, `CHANGE_WIFI_MULTICAST_STATE`).
- **Reach hints.** `Team2.newInvite(hints:)` adds `h: ["ip:port", …]` (up to 4, digits only) to the BBINV2 JSON. Older apps ignore the field. While joining, the hub tries each hint directly over Wi-Fi with the same backoff.
- **One owner.** `team_link.dart › ensureTeamLink` builds and starts the hub, registers every channel (sync, duel, cable, files, … and `diag`) and wires the debug log, multicast lock and invite hints. `ensureCrewHub` in the Duel screen just calls it.
- **diag channel.** `echo` / `echoed` with random bytes, for the round-trip check in the test screen.
- **Debug log.** `CrewLink.debugSink` → `TeamLinkLog` keeps 2,000 lines in `teamlink_debug.log` (app support folder). Names are redacted to initials, and `scrub()` removes BBINV2/BBTEAM1 codes and any long base64. The user exports it with the share sheet; nothing is sent automatically.
- **Compatibility.** The wire protocol is unchanged apart from the optional `ping` message and the optional invite `h` field, so v2.36 phones still link. Limits with a v2.36 phone: it still waits for the name rule (the v2.37 phone does the connecting), it doesn't answer the round trip, and its own half-done joins need the admin to be on v2.37.

## v2.37.1: joins that stalled after Allow
- **Cause.** The joiner opened extra links to the admin (overlapping Nearby connects with radio error 8007, hint retries, and the admin dialling back over Wi-Fi because the joiner beaconed). Dedupe could then close the link where Allow had happened. The new link took the admin's "already a member" path, so the admin showed nothing while the joiner was asked for the code again about every 10 s. A rejected welcome was dropped silently.
- **Fix.** Dedupe keeps a session that is past the handshake. `_maybeConnect` tracks connects in flight, makes one Nearby connect at a time, makes no new links while a join session is live, and backs off further after 8007/8011/8012. LAN doesn't beacon while joining (`RoleAware`). The welcome is idempotent: the joiner adopts it, replies `welcomed`, and auto-confirms instead of showing the code again. The admin logs "X is already allowed: sending the team list again" and "X joined the team". Every ignored welcome is logged with its reason. `onJoined` shows a Joined card on both phones.
- **Test.** `test/v2371_join_test.dart` covers a two-hub join, a rejoin, a slow radio, a late second link, and Allow on a link that dropped. The last test fails on v2.37.

## v2.37.2: single-attempt join over Nearby
- **Cause.** Real phones: the joiner found the admin on Nearby and Wi-Fi in the same second and connected on both. The 2.37.1 "one link" rule only counted links that already existed, not a Nearby connect still in progress. So two handshakes ran, each with its own 4-digit code and Allow card. When one link dropped, its card closed with `maybePop`, which closes the TOP card: the other link's card. That card then answered "no", so the app logged "Codes didn't match" although the user tapped Codes match. A team list that arrived before Allow was logged as an error, and an `ok` before the team list closed the link ("didn't add"). On top of that, the work Wi-Fi isolates clients, so LAN timed out.
- **Fix.** On the joiner, `joinBusy` (a connect in flight or a live link) blocks any other connect or incoming link on any transport. A join is Nearby only: LAN isn't started, its peers are ignored and invite hints aren't tried. The admin closes a second join link from a phone that already has a live one (`_otherLive`) and leaves the active one alone. Before Allow, the joiner just waits for the team list on the same link. Each `_AllowCard` closes only its own route (`_closeMine`). Two LAN timeouts set `lanBlocked` ("This Wi-Fi keeps phones apart"). `nearbyOnly` (the "Use Nearby only" switch, pref `tl_nearby_only`) turns LAN off for syncing too.
- **Test.** `test/v2372_join_test.dart`: two hubs with Nearby and Wi-Fi fakes discovering at once, repeated discoveries and a slow Allow. The joiner must make exactly one Nearby connect and no Wi-Fi connects, see one code shared by both phones and end up joined on both. A second case has Wi-Fi off on the joiner. A widget test checks that closing one card leaves the other card's answer untouched. On v2.37.1 the code fails both the first case and the widget test.

## Explicit readmission after leaving or removal

An admin can approve a returning phone with a fresh invite. The signed `add` references the exact effective departure in `after`, records the prior generation's accepted-entry cutoff in `keep`, starts a new membership generation (the approval entry hash), and seals a fresh team-key epoch to the current members and the returning phone. It does not share keys from the phone's absence. Later team-log actions from that phone carry the signed `gen`; actions from its previous membership stay rejected, including backdated actions received after readmission. A second departure requires a new approval of that departure, and concurrent approvals converge through the existing log order. Historical departures permanently disable the legacy shared crew key.

Original memberships keep their existing log format. Readmission of a previously departed device requires this updated app on the phones participating in that readmission and subsequent linking: older builds retain their permanent removal tombstone and cannot recognise the new membership. Update the team's phones before readmitting a former member.

## v2.37.3: PR #2 merged (crofty88)
- Nearby can be added or recovered on the existing hub after permissions are granted (`ensureTransport`, `activeTransports`). Live links and channels are kept.
- A finished join keeps its tag. `refreshIdentity` switches roles in place: Nearby starts advertising (`LiveRoleAware.refreshRole`) and LAN starts only if `_wifiOff()` is false. During a join, `nearbyOnly`, `lanBlocked` and the Nearby-only rule are all still honoured.
- Dedupe: a plaintext hello can no longer evict an authenticated member link. Member links pick a shared survivor ranked by opener, transport and nonces once auth is done. Join and legacy links that are past the handshake always win.
- Readmission (see above) only comes through a join with an invite and the admin's Allow. Review tweak: the automatic old-crew upgrade in `_open` skips devices in `removed`.

## v2.38: large backups and shares use FileShare
- `crewSend` packs a backup or share to a file. If it is bigger than `kDropInline` (16 MB) it is offered over the existing chunked FileShare path (`kind: file`, meta `bb: bundle`), not as a SealedItem JSON body or in `outbox.json`.
- The receiver keeps the part file and gets an **Open** action that runs `openBundleFile`. Small items still use SealedItem.
- Vault items still only go to people you pick, after a confirm, and stay encrypted.

## v2.38.1
No Team Link changes. Temp files from Send to team (`drop_*`, `send_*`, `recv_*`) are now included in the leftover sweep that runs at app start and before a backup (files younger than 10 minutes are kept while sharing). Sending a full backup to a crew mate uses the same fixed backup flow.

## v2.38.2: Nearby 8034, "nearby only" dead end, link drops
- **8034 = `MISSING_PERMISSION_ACCESS_COARSE_LOCATION`** (read from `ConnectionsStatusCodes` in play-services-nearby 19.2.0; table in `lib/crewlink/nearby_status.dart`). It came from `startDiscovery` (advertising had started: later starts logged 8001 already advertising). Cause: `permLinesFor` skipped Location from API 33, and the manifest left BLUETOOTH_SCAN and NEARBY_WIFI_DEVICES without `neverForLocation`. Both phones had Location on (`location=true` in the logs), so it was the permission, on API 36 and 37 alike.
- Fix: `perm_location` is required on every API level; `perm_loc_on` is required up to API 32 and a warning from 33. Permission states come from Android itself (`fixit/teamlink` `perms`: coarse, fine, scan, advertise, connect, wifi), so an Approximate grant counts. The manifest flags BLUETOOTH_SCAN and NEARBY_WIFI_DEVICES `neverForLocation`.
- `NearbyTransport.refreshRole` throws `NearbyStartError(step, cause)` whose text carries the decoded name; 8001/8002 count as running. `TeamLinkLog.scrub` no longer hides ALL_CAPS_NAMES (v2.38.1 hid the status name). The export header has a `permissions:` line and a start trace lists them.
- `nearby_fix.dart` `showNearbyFix`: shown (once, not blocking) when Nearby is left out for permissions or fails with a permission status. Allow → re-check; if still denied the sheet says Android will not ask again and opens app settings; coming back re-checks by itself and runs `retryNow`. `_wire()` also re-checks on app resume and calls `ensureTransport`.
- **Nearby only is never a dead end**: `CrewLink.nearbyUp` (a Nearby transport started and not failed). `_wifiOff() = nearbyUp && (nearbyOnly || lanBlocked || _joining)`. `lanBlocked` is only latched when `nearbyUp`; it is cleared by every `_start`, by `retryNow`, and by a Wi-Fi link arriving. When Nearby fails, Wi-Fi is started at once (it may have been skipped). The "could not search at all" error therefore only appears when nothing at all can start.
- Wi-Fi peers: a phone that restarts beacons from a new port; entries for the same host with another port are dropped. Peers not heard for `CrewLink.peerStale` (60 s) are dropped in the retry tick.
- `fixFor`: "tap Allow" only for `Join refused` / `didn't add`, and never when this phone is already a member (`member:`); a refused socket says Team Link is not running on the other phone.
- **Link drops after 40–67 s**: both phones logged `disconnected` within about 0.1 s of each other every time, and later Wi-Fi connects timed out. The log could not say why, so: `link ended:` trace (pipe reason, open time, last data age), TCP keepalive after 15 s / 10 s / 3 probes, and `LinkService` (Android foreground service `connectedDevice`, an ongoing "Team Link" notification, partial wake lock and Wi-Fi low-latency lock) held while any link is open (`CrewLink.holdHook` → `fixit/teamlink` `hold`). The cause is not proven; confirm with a two-phone test and the new `link ended` lines.

## v2.38.3: offers must arrive, ask, and show an honest state
- **Root cause of "waiting for team member to accept" with nothing on the other phone**: a FileShare offer (files, videos, saves, big Send-to-team packs, backups) was shown only in the small FILES card at the bottom of the Team Link screen. No prompt, no notification, no activity-log line, and the Home/Team "waiting" count ignored it. The sender sent the offer once and showed "Waiting for X to accept" before anything confirmed delivery. A failed send, a bad message or a dropped offer was swallowed (`catchError((_){})`, bare `return`). Neither debug log from Drew's phones had a single transfer line, so where exactly his offer was lost cannot be proven from them; the log was blind to it.
- `FileShare` (`lib/file_share.dart`): new states `waiting` (sent, not confirmed), `delivered` (receiver answered `got`), `queued` (no open link; reason in `note`). The receiver sends `got` on every offer it accepts for processing. Sender: `_watchDelivery` re-sends up to 3 times (`deliveryWait` 8 s), `_hubChanged` turns a dropped link into `queued`, `_resendTo(session)` runs from `onOpen` and re-offers resendable transfers for the same device id (resuming from the `.part` file), `queueLimit` 1 h then `failed`. A repeated offer on the link that already carries it only gets `got`, so a running transfer is never reset.
- Every step writes `hub.note('transfer' | 'error', …)`, so both phones' Team Link activity shows: Offered, has the offer, wants to send you (Tap Accept), You accepted / declined, Sent, Received, Not delivered (reason, fix). Every receiver rejection (unknown kind, secured-link mismatch, bad signature, blocked name or size) is logged as an error instead of dropped silently; message handler errors are traced to the debug log.
- `CrewDrop` (small items): `onIncoming`, plus log lines for sent / not delivered / queued / received / accepted / declined.
- **On-screen prompt** `lib/incoming_offers.dart` (`IncomingOffers.install()` from `_wire()`): when `FileShare.onIncomingOffer` or `CrewDrop.onIncoming` fires with the app resumed, a panel asks Accept / No / Later (one at a time, once per offer). In the background it posts a notification through `fixit/teamlink` `notify` (channel `teamlink_offers`, "Team transfers", high importance, tap opens the app) and asks on resume. `Permission.notification` is requested once, non-blocking (`askNotifyPermission`, pref `tl_notif_asked`). Files go through `receivePanel`; saves, invites and bundles through `FileShare.accept`; CrewDrop items through `CrewDrop.accept`.
- `crewSend` waits up to 4 s for the `got` and returns "Delivered to X. Waiting for them to accept", "Sent to X, no confirmation yet. It is sent again by itself" or "Not delivered to X yet. It goes when they link".
- Counts: Home/Team "waiting" includes incoming FileShare offers; Team › Share › Received lists them with Accept / No.
- `LanTransport.start` is idempotent (stops a running server, socket and beacon first), so a restart cannot leave a stale port behind.
- **Activity page grey screen**: `ListView(children:)` rows were keyed `Key('cl_log_${e.kind}')`; two events of the same kind in one list gave duplicate keys, which corrupts the sliver on the next rebuild (reproduced as an assertion on rebuild), and in a release build the framework replaces the subtree with the grey `ErrorWidget`. `LinkEvent.id` now gives each row its own key; `TeamLinkLogView` is a `ListView.builder` with `findChildIndexCallback`, copies the list defensively, builds each row in a try/catch, and `TeamLinkLog.watchErrors()` chains `FlutterError.onError` so any build or layout error is written to the debug log (`error screen: …`).
- Tests: `test/v2383_transfer_test.dart` (two-node send and accept, decline, queue then resend, link drop, silent-drop logging, CrewDrop log lines, the log page with live and odd events, build errors to the debug log, the prompt on 360×800, 412×874, 690×840, 800×960 and the background notification).
- Not proven without two phones: the end-to-end transfer on real hardware, the notification when backgrounded, and whether links now stay up after both phones run 2.38.2 or newer.

## v2.38.4: receive progress, finalised backups, one "Received"
- **Root cause of "can't use the received backup"**: a received `.blackbook` (offer meta `bb: bundle`) was never finalised. `_finish` only set `savedAt` to the staging path `Android/data/uk.demo.fix_it/files/received/<id>.part` and left it there: wrong name and extension, in an app-only folder no picker can browse (Android 11+), deleted on uninstall, and the Files card's Open button called `openBundleFile` without a PIN prompt. v2.38.3 logged it as received while nothing could open it.
- `FileShare._finish(t, sha:)` now runs once (`finishing` flag, only from `receiving`): checks the size, then the SHA-256 the sender put in the `done` message (`h`; streamed over the file, no memory spike; state shows "Checking the file…"). A mismatch deletes the file and fails the transfer with an explanation and an error line in the activity log. A matching file is renamed atomically (same folder, `File.rename`) from `<id>.part` to `received/done/<real name>.blackbook`, with " (1)", " (2)" for a name clash (`uniqueIn`). `Transfer.finalPath`/`savedAt` point at it, `bundleHook` gets it, and the log says "Received … (size and checksum match)".
- Sender (`_send2`) hashes while it reads (and hashes the already-sent prefix when resuming) and sends `{id, z, h}` in `done`. The hash is in `done` rather than the signed offer so offers stay compatible with 2.38.3 phones; a sender without `h` is still checked by size.
- **Duplicates**: a second `done` is ignored (`_finish` guard); a second `accept` for a finished or sending transfer is ignored; `offer()` of a file already `done` or `sending` returns the existing transfer ("X already has it") instead of re-offering. The duplicate in Drew's log (22:49:09) was a second offer of the same id (not logged because `tries > 1`), answered by an unlogged `accept(from = size)` that made the sender run `_send2` again and send a second `done`.
- `receivedFiles()` lists `done/*.blackbook` plus old `*.part` files that start with `FIXIT1` and have no live transfer (Drew's 2.38.3 file). `cleanStale()` removes junk `.part` files older than 7 days and never a backup. Backups › Received from team has Restore / Keep in app / Save-Share / Delete.
- Progress: `Transfer.tick()` keeps a smoothed `rate` (receiver and sender), `etaSeconds`. `lib/transfer_progress.dart`: `progressLine`, `TransferProgressBody` (percent, MB of MB, speed, time left; verifying; done with Restore / Keep / Save-share; failed with the reason), `acceptTransfer` (accept then open the progress panel), `TransferNotifier` (background: ongoing progress notification, channel `teamlink_progress`, at most once a second, then a result notification). Native `fixit/teamlink` `progress` method added.
- Security unchanged: the receiver accepts, the user picks Restore, Restore asks for the PIN and verifies as before, nothing is imported or sent automatically.

## v2.38.5: restoring a team-sent backup
- **Root cause**: `crewSend` builds the bundle with `packBundleZip`, a plain zip (`PK\x03\x04...`) because the team link is already end-to-end encrypted. FileShare v2 delivered it correctly (size and SHA-256 matched) and `_finish` renamed it to `received/done/<name>.blackbook`. Every restore opener (`peekProtection`, `openSealedToZip`, `openFixitBytes`) required the `FIXIT1` magic, so the entry point threw "That file isn't a Black Book backup or share file". The transfer was never the problem.
- **Fix** (`bundle_io.dart`): `isRawZipHeader`; `peekProtection` returns `(0, false, false)` (no PIN) and `openSealedToZip` returns the file as the zip at offset 0. Content is still validated by `openBundleFile` (it must contain a Black Book bundle, so an arbitrary zip is still refused). `openFixitBytes` (`backups.dart`) handles raw zip bytes through a temp file. No re-wrap or copy of the (up to hundreds of MB) file.
- `looksLikeBackupFile` (`file_share.dart`): `FIXIT1` head, or a zip header with a complete end-of-central-directory record. Used by `receivedFiles()` so old `<id>.part` leftovers from 2.38.3 that are whole zips are listed, and by `cleanStale()` so a backup is never auto-deleted.
- Security unchanged: the receiver accepts, the user taps Restore, the preview and confirmation come first, nothing is auto-imported. A team-sent backup has no PIN on disk; it is inside the app's private folder.
- Test: `test/v2385_restore_test.dart` sends a real `packBundleZip` file through FileShare (offer, accept, finalise) and restores it; it fails with the exact snackbar on 2.38.4's code.

## v2.38.6: importing a team-sent full transfer
- **Root cause of "Import failed" after Restore / Replace**: `PreviewScreen.dispose()` called `bundle.close()` (added in 2.38) and Replace/Merge use `Navigator.pushReplacement`, so the preview was disposed, and the zip closed, before the next screen's `applyBundle` read it. Every restore from a streamed bundle (a plain team zip or a sealed file) died with `FileSystemException: File closed` and the generic snackbar. Fix: Preview marks the bundle handed on; `MergeScreen` / `ImportRunScreen` own and close it; `Bundle.closeFn` is idempotent.
- Full restore + Replace opens `ImportRunScreen` (phase text, progress bar, failure card with Share log / Try again / Close); no merge or machine-match step (`MergeScreen` stays for merges).
- `applyBundleSafely` (bundle_io): free-space check (`ensureSpace`, attachments + 64 MB), `tempBusy` held (temp sweeps off), phase callbacks, steps and errors to `AppLog`. One attachment that cannot be staged is skipped, counted and logged; low space and locked-vault errors still fail.
- Game saves: `EmuRestoreStage.prepare` takes `has`/`extract` and streams each save from the zip to its staging file; a save with no file (an empty `.sav` made an unusable backup entry) is skipped. `EmuStore.backup` no longer lists an empty save.
- `AppLog` (`lib/app_log.dart`): ring of 1,500 lines, `app_debug.log` in app support, scrubbed (`TeamLinkLog.scrub` plus folder paths), `exportText()` header with version, Android API, free storage; `exportAppLog` shares `blackbook-applog-YYYYMMDD-HHMM.txt`. Written straight to disk on an error.
- Tests: `test/v2386_import_test.dart` (a real 330 MB `packBundleZip(ShareTarget.full())` with video, photo, voice, an empty save and a save state through open and import with bounded RSS; Preview → Replace and Preview → Merge in flows; failure UI at the four Fold sizes; log and low-space cases).

## v2.39: batches, the vault in a Full transfer, Arcade transfer
- **Batch** (`Batch` in `file_share.dart`): N ordinary file offers that share `meta.batch` (id), `bi` (1..N), `bn`, `bz`, `bname`. The receiver sees one prompt and taps **Accept all** once (`acceptBatch`, which checks free space for the whole batch and sends `bacc`). `pump` then accepts the offered files one at a time, so only one file streams at once. Each file keeps its own SHA-256 check, resume offset and `.part`. `batchProgress` gives "N of total" and bytes.
- **Failures**: a checksum or write failure marks that file `failed`; `retryFile` (receiver) resets only that file and re-accepts it. A file the sender cannot read sends `fail`, so the receiver skips ahead and the sender can retry that file. A declined batch (`declineBatch`) declines every file. Not enough space fails the batch with the reason.
- **Resume**: a dropped link pauses the running file; the ordinary re-offer on relink (`_resendTo`, up to `queueLimit` = 1 hour) re-sends the unfinished files and the receiver `pump`s on from where it was. `bacc` restarts the 1-hour clock for the files still to go. No second Accept.
- **Arcade batch** (`lib/arcade_transfer.dart`): file 1 is the manifest `arcade.json` (the Arcade record and file list), then every file in `EmuStore.arcadeInventory()`. Received files stay in `received/arcade/<batch>/` until **Merge into Arcade** (`mergeArcadeBatch`): files go to the Arcade folder only if not already there (paths pass `safeArcadeRel`, never `system/`, `tmp/` or `play/`), records and options already present are kept, and no other store is touched. **Discard** deletes the staged files.
- **Vault in a Full transfer**: `VaultStore.sealedExport()` = the passcode salt/iterations, the wrapped data key, the sealed entries (`vc.seal` with the data key), a count and the (still `.enc`) attachments. No plain title, user, password, note or photo is in the bundle. The sender must have the vault unlocked, and the send uses payload kind `vault` so the existing "Send this vault item?" confirm and whole-team guard apply. On Replace the receiver enters the passcode (`askVaultPasscode`: retry, Skip vault, Cancel); `VaultStore.installSealed` installs it with an undo if a later step fails, and clears the old fingerprint key. Sealed vaults are not offered on a merge.
- Tests: `test/v239_transfer_test.dart` (no plaintext in json/media/zip; right and wrong passcode; skip; Preview "(locked)"; inventory incl. a linked game and no BIOS; Full round trip; 13-file batch with one Accept, one at a time, 0..13 progress, merge keeps existing files and other stores; failed file retry; link drop and relink; decline; panel at 360 and 690).

## v2.39.1: Arcade batches
- Role `ext` files (console games) are in the batch as ordinary offers; there is no size cap between v2 phones (`kFileMax` applies only to a peer older than 2.32). `acceptBatch` checks free space for the whole batch plus the biggest console game.
- `mergeArcadeBatch` never keeps the sender's links; console games go through `placeConsoleGame` (hook) into the BlackBook folder. Tests: `test/v2391_links_test.dart`.

## v2.39.4
- No link or transfer change.

## v2.39.3
- No link or transfer change. A received backup (raw ZIP or FIXIT1) opens in the same Preview and now has the selective restore tick list (`lib/restore_pick.dart`); `PreviewScreen` hands the filtered bundle (`RestorePick.result`) on, so nothing is imported until the receiver accepts, as before.

## v2.39.2: idempotent offers, final Cancel
- State lives in `FileShare.i` (long-lived), never in widgets. `IncomingOffers._drain` runs one at a time, never while a prompt shows, and announces a batch once (`batch:<id>` key); `_stillOpen` skips anything `everAccepted` or in an accepted/declined batch.
- Accepted ids and batches are persisted in `<partDir>/accepted.json` (`b`,`t`); a re-offer of one auto-continues (resume from the `.part` size), no prompt. Cancelled/declined ids are in the same file (`xb`,`xt`, capped 200/600).
- New message `cancel {id}` (either direction). Receiver replies `no {why:'dead'}` to any offer of a dead id/batch or of a declined incoming transfer; the sender then marks it declined and the 1-hour retry skips it. A sender cancel made while offline is `cancelPending` and delivered in `_resendTo` on relink. `accept`/`ack` for a declined transfer are answered with `cancel`.
- A user-started `offer()` of a file whose previous outgoing transfer was declined gets a fresh id; internal retries pass `idOverride`.
- `_send2` has a generation token (`sendGen`) so a duplicate accept cannot start a second sender loop. Progress notifications are coalesced to 250 ms. A receiving transfer on a closed link becomes `paused` ("Transfer stopped…") and resumes on relink.
- Arcade batch: `queueArcadeBatch(..., only: <rels>)` sends the ticked subset (`ArcadeInventory.subset`).
- Tests: `test/v2392_fold_test.dart`, `test/v2392_pick_test.dart`.
