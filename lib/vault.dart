// v1.6 – Real vault: PIN (PBKDF2) + optional biometric unlock, AES-256-GCM encrypted entries, auto-lock.
import 'share_bundle.dart';
import 'share_menu.dart';
import 'share_bundle.dart' show ShareTarget;
import 'share_ui.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb, compute, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'selection.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'asset_edit.dart';
import 'data.dart';
import 'docs.dart';
import 'ds.dart';
import 'add_content.dart';
import 'hub.dart' show confirm;
import 'main.dart' show bar, go;
import 'vault_crypto.dart' as vc;

class VaultEntry {
  final String id;
  String title, user, pass, host, notes;
  final Set<String> assets;
  final List<Photo> photos;
  final List<String> docs;
  final List<List<String>> fields; // [name, value]
  /// v1.9: the standard Add content list (notes, photos, voice, video, docs, parts), encrypted with the entry.
  final List<ContentItem> content;
  DateTime updated;
  VaultEntry({required this.id, this.title = '', this.user = '', this.pass = '', this.host = '', this.notes = '', Set<String>? assets, List<Photo>? photos, List<String>? docs, List<List<String>>? fields, List<ContentItem>? content, DateTime? updated})
      : assets = assets ?? {}, photos = photos ?? [], docs = docs ?? [], fields = fields ?? [], content = content ?? _legacy(notes, photos, docs), updated = updated ?? DateTime.now();
  Map<String, dynamic> toJson() => {
        'id': id, 'title': title, 'user': user, 'pass': pass, 'host': host, 'assets': assets.toList(),
        'fields': fields, 'content': [for (final c in content) c.toJson()], 'updated': updated.toIso8601String(),
      };
  static List<ContentItem> _legacy(String notes, List<Photo>? photos, List<String>? docs) => [
        if (notes.trim().isNotEmpty) ContentItem(ContentKind.text, text: notes),
        for (final p in photos ?? const <Photo>[]) ContentItem(ContentKind.photo, photo: p),
        for (final d in docs ?? const <String>[]) ContentItem(ContentKind.doc, ref: d),
      ];
  String get contentText => content.map((c) => '${c.text} ${c.ref ?? ''}').join(' ');
  /// Pre-v1.9 entries had separate notes, photos and docs: they migrate into [content] (in that order).
  factory VaultEntry.fromJson(Map j) {
    final content = j['content'] is List
        ? [for (final c in j['content'] as List) ContentItem.fromJson(c)]
        : _legacy(j['notes'] ?? '', [for (final p in (j['photos'] ?? []) as List) photoFromJson(p)], List<String>.from(j['docs'] ?? []));
    return VaultEntry(
        id: j['id'], title: j['title'] ?? '', user: j['user'] ?? '', pass: j['pass'] ?? '', host: j['host'] ?? '',
        assets: Set<String>.from(j['assets'] ?? []), fields: [for (final f in (j['fields'] ?? []) as List) List<String>.from(f)], content: content, updated: DateTime.tryParse(j['updated'] ?? ''));
  }
}

/// Settings: plain-text passwords by default; optional masking.
final hidePasswords = ValueNotifier<bool>(false);
const vaultTimeouts = [30, 60, 120, 300, 600];

Uint8List _sealIso(List<Object> a) => vc.sealBytes(a[0] as Uint8List, a[1] as Uint8List);
Uint8List _openIso(List<Object> a) => vc.openBytes(a[0] as Uint8List, a[1] as Uint8List);
Uint8List _pbIso(List<Object> a) => vc.pbkdf2(a[0] as String, a[1] as Uint8List, a[2] as int);
Future<Uint8List> derive(String pin, Uint8List salt, int it) => kIsWeb ? Future.value(vc.pbkdf2(pin, salt, it)) : compute(_pbIso, <Object>[pin, salt, it]);

class VaultStore extends ChangeNotifier with WidgetsBindingObserver {
  static final i = VaultStore._();
  VaultStore._();
  static const _sec = FlutterSecureStorage();
  static const _kSalt = 'fixit_vault_salt', _kIter = 'fixit_vault_iter', _kWrap = 'fixit_vault_wrap', _kBio = 'fixit_vault_bio';
  /// v2.9: wrong-PIN count and lock-out end, persisted so closing the app doesn't reset the back-off.
  static const _kFails = 'fixit_vault_fails';
  static const _kData = 'fixit_vault_data', _kLinks = 'fixit_vault_links', _kHide = 'fixit_vault_hide', _kTimeout = 'fixit_vault_timeout';

  bool ready = false, isSetUp = false, bioEnabled = false, bioAvailable = false;
  int timeout = 120;
  Uint8List? _key;
  final entries = <VaultEntry>[];
  /// Plain index of entryId → machine ids, so asset pages can show a count while locked (no titles or secrets).
  final links = <String, Set<String>>{};
  Timer? _idle;
  DateTime? _bg;
  int fails = 0;
  DateTime? lockedUntil;

  bool get unlocked => _key != null;
  /// Number of logins, known even while locked (the plaintext link map has one key per entry).
  int get count => unlocked ? entries.length : links.length;
  /// Encrypt / decrypt a blob with the vault data key (runs in an isolate on the phone).
  Future<Uint8List> sealBlob(Uint8List b) { final k = _key!; return kIsWeb ? Future.value(vc.sealBytes(k, b)) : compute(_sealIso, <Object>[k, b]); }
  Future<Uint8List> openBlob(Uint8List b) { final k = _key!; return kIsWeb ? Future.value(vc.openBytes(k, b)) : compute(_openIso, <Object>[k, b]); }

  Future<void> load() async {
    WidgetsBinding.instance.addObserver(this);
    removeListener(syncSecureFlag);
    addListener(syncSecureFlag); // v2.10
    final p = await SharedPreferences.getInstance();
    hidePasswords.value = p.getBool(_kHide) ?? false;
    timeout = p.getInt(_kTimeout) ?? 120;
    try {
      isSetUp = await _sec.read(key: _kWrap) != null;
      bioEnabled = await _sec.containsKey(key: _kBio);
      final f = await _sec.read(key: _kFails);
      fails = 0;
      lockedUntil = null;
      if (f != null) {
        final parts = f.split('|');
        fails = int.tryParse(parts[0]) ?? 0;
        lockedUntil = parts.length > 1 && parts[1].isNotEmpty ? DateTime.tryParse(parts[1]) : null;
      }
    } catch (_) {}
    final l = p.getString(_kLinks);
    if (l != null) {
      links..clear()..addAll({for (final e in (jsonDecode(l) as Map).entries) e.key as String: Set<String>.from(e.value)});
    }
    if (!kIsWeb) {
      try {
        final a = LocalAuthentication();
        bioAvailable = await a.isDeviceSupported() && (await a.getAvailableBiometrics()).isNotEmpty;
      } catch (_) {}
    }
    ready = true;
    notifyListeners();
  }

  int get _iters => kIsWeb ? 20000 : 120000;

  Future<void> create(String pin, {bool bio = false}) async {
    final salt = vc.randomBytes(16);
    final dek = vc.randomBytes(32);
    final kek = await derive(pin, salt, _iters);
    await _sec.write(key: _kSalt, value: base64Encode(salt));
    await _sec.write(key: _kIter, value: '$_iters');
    await _sec.write(key: _kWrap, value: vc.seal(kek, dek));
    isSetUp = true;
    _key = dek;
    entries.clear();
    await _persist();
    if (bio) await setBiometric(true);
    touch();
    notifyListeners();
  }

  /// Returns null on success, else an error message.
  Future<String?> unlockPin(String pin) async {
    if (lockedUntil != null && DateTime.now().isBefore(lockedUntil!)) return 'Too many tries. Wait ${lockedUntil!.difference(DateTime.now()).inSeconds + 1} s';
    final salt = base64Decode((await _sec.read(key: _kSalt))!);
    final it = int.parse(await _sec.read(key: _kIter) ?? '120000');
    final kek = await derive(pin, salt, it);
    try {
      final dek = vc.open(kek, (await _sec.read(key: _kWrap))!);
      fails = 0;
      lockedUntil = null;
      await _saveFails();
      await _unlockWith(dek);
      return null;
    } catch (_) {
      fails++;
      if (fails >= 5) { lockedUntil = DateTime.now().add(Duration(seconds: 30 * (fails - 4))); }
      await _saveFails();
      return 'Wrong passcode';
    }
  }

  Future<String?> unlockBiometric() async {
    if (!bioEnabled) return 'Biometric unlock is off';
    try {
      final k = await _sec.read(key: _kBio);
      if (k == null) return 'Biometric key missing. Use your passcode';
      if (k.startsWith('ks:')) {
        // v2.10: Keystore-bound. The native prompt IS the unlock: the key can't be decrypted without the biometric.
        final dek = await _bioCh.invokeMethod<Uint8List>('unwrap', {'blob': base64Decode(k.substring(3))});
        if (dek == null) return 'Not recognised';
        await _unlockWith(dek);
        return null;
      }
      final ok = await LocalAuthentication().authenticate(localizedReason: 'Unlock the Black Book vault', biometricOnly: true);
      if (!ok) return 'Not recognised';
      await _unlockWith(base64Decode(k));
      if (keystoreBio) await _wrapBio(); // one-time upgrade of a pre-v2.10 key (one more prompt)
      return null;
    } on PlatformException catch (e) {
      if (e.code == 'invalidated') { await setBiometric(false); return 'Fingerprints changed, so biometric unlock was turned off. Use your passcode'; }
      return e.message ?? 'Biometric unavailable';
    }
  }

  Future<void> _unlockWith(Uint8List dek) async {
    final p = await SharedPreferences.getInstance();
    final d = p.getString(_kData);
    entries.clear();
    if (d != null) {
      final js = jsonDecode(utf8.decode(vc.open(dek, d))) as List;
      entries.addAll([for (final j in js) VaultEntry.fromJson(j)]);
    }
    _key = dek;
    touch();
    notifyListeners();
  }

  /// v2.10: true on Android, where the vault key is wrapped by a biometric-only Keystore key.
  static bool get keystoreBio => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static const _bioCh = MethodChannel('fixit/biokey');

  Future<bool> _wrapBio() async {
    try {
      final blob = await _bioCh.invokeMethod<Uint8List>('wrap', {'key': _key!});
      if (blob == null) return false;
      await _sec.write(key: _kBio, value: 'ks:${base64Encode(blob)}');
      return true;
    } on PlatformException {
      return false;
    }
  }

  Future<void> setBiometric(bool on) async {
    if (on) {
      if (_key == null) return;
      if (keystoreBio) {
        if (!await _wrapBio()) return;
        bioEnabled = true;
        notifyListeners();
        return;
      }
      try {
        final ok = await LocalAuthentication().authenticate(localizedReason: 'Turn on fingerprint / face unlock for the vault', biometricOnly: true);
        if (!ok) return;
      } on PlatformException {
        return;
      }
      await _sec.write(key: _kBio, value: base64Encode(_key!));
      bioEnabled = true;
    } else {
      await _sec.delete(key: _kBio);
      if (keystoreBio) await _bioCh.invokeMethod('clear').catchError((_) => null);
      bioEnabled = false;
    }
    notifyListeners();
  }

  Future<String?> changePin(String oldPin, String newPin) async {
    final e = await unlockPin(oldPin);
    if (e != null) return e;
    final salt = vc.randomBytes(16);
    await _sec.write(key: _kSalt, value: base64Encode(salt));
    await _sec.write(key: _kIter, value: '$_iters');
    await _sec.write(key: _kWrap, value: vc.seal(await derive(newPin, salt, _iters), _key!));
    return null;
  }

  Future<void> _saveFails() async {
    try {
      if (fails == 0 && lockedUntil == null) {
        await _sec.delete(key: _kFails);
      } else {
        await _sec.write(key: _kFails, value: '$fails|${lockedUntil?.toIso8601String() ?? ''}');
      }
    } catch (_) {}
  }

  /// Wipes everything (the only option for a forgotten passcode: there is no recovery).
  Future<void> reset() async {
    if (keystoreBio) await _bioCh.invokeMethod('clear').catchError((_) => null);
    for (final k in [_kSalt, _kIter, _kWrap, _kBio, _kFails]) {
      await _sec.delete(key: k);
    }
    final p = await SharedPreferences.getInstance();
    await p.remove(_kData);
    fails = 0;
    lockedUntil = null;
    await p.remove(_kLinks);
    entries.clear();
    links.clear();
    _key = null;
    isSetUp = bioEnabled = false;
    notifyListeners();
  }

  /// Reset: forget entries, links, the key and the set-up state.
  void wipeMemory() {
    entries.clear();
    links.clear();
    _key = null;
    isSetUp = false;
    bioEnabled = false;
    notifyListeners();
  }

  void lock() {
    _idle?.cancel();
    _key = null;
    entries.clear();
    notifyListeners();
  }

  /// Any vault activity restarts the auto-lock timer.
  void touch() {
    if (_key == null) return;
    _idle?.cancel();
    _idle = Timer(Duration(seconds: timeout), lock);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) _bg ??= DateTime.now();
    if (state == AppLifecycleState.resumed) {
      if (_bg != null && DateTime.now().difference(_bg!).inSeconds >= timeout) lock();
      _bg = null;
    }
  }

  Future<void> setTimeout(int s) async {
    timeout = s;
    (await SharedPreferences.getInstance()).setInt(_kTimeout, s);
    touch();
    notifyListeners();
  }

  Future<void> setHide(bool v) async {
    hidePasswords.value = v;
    (await SharedPreferences.getInstance()).setBool(_kHide, v);
  }

  Future<void> _persist({bool requireUnlocked = false}) async {
    final p = await SharedPreferences.getInstance();
    final key = _key;
    if (requireUnlocked && key == null) throw StateError('The vault locked during import. Unlock it and try again');
    // Capture data and its public index together before either asynchronous write.
    final savedLinks = {for (final e in entries) e.id: Set.of(e.assets)};
    final data = key == null ? null : vc.seal(key, utf8.encode(jsonEncode([for (final e in entries) e.toJson()])));
    if (data != null && !await p.setString(_kData, data)) throw StateError('Could not save vault');
    if (requireUnlocked && !unlocked) throw StateError('The vault locked during import. Unlock it and try again');
    links..clear()..addAll(savedLinks);
    if (!await p.setString(_kLinks, jsonEncode({for (final e in savedLinks.entries) e.key: e.value.toList()}))) throw StateError('Could not save vault links');
  }

  Future<void> save(VaultEntry e, {bool persist = true}) async {
    e.updated = DateTime.now();
    if (!entries.contains(e)) entries.insert(0, e);
    if (persist) await _persist();
    touch();
    notifyListeners();
  }

  /// Import commits once after all records and attachments have been checked.
  Future<void> persistImported() async {
    if (!unlocked) throw StateError('The vault locked during import. Unlock it and try again');
    await _persist(requireUnlocked: true);
    if (!unlocked) throw StateError('The vault locked during import. Unlock it and try again');
  }

  Future<void> delete(VaultEntry e) async {
    entries.remove(e);
    await _persist();
    notifyListeners();
  }

  /// v2.39 bulk delete with undo (the vault must be unlocked; the sealed store is rewritten each time).
  Future<Future<void> Function()> deleteMany(List<VaultEntry> l) async {
    if (!unlocked) throw StateError('Unlock the vault first');
    final at = {for (final e in l) e: entries.indexOf(e)};
    for (final e in l) { entries.remove(e); }
    await _persist();
    notifyListeners();
    return () async {
      final order = at.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
      for (final x in order) { entries.insert(x.value.clamp(0, entries.length), x.key); }
      await _persist();
      notifyListeners();
    };
  }

  // ───── v2.39: the vault inside a Full transfer, only ever as it is kept on this phone: sealed with its data key, which is itself
  // wrapped by the passcode. Nothing in it is readable without the vault passcode (no titles, no logins, no photos). ─────

  /// The sealed vault for a transfer (null while locked: the vault must be unlocked to send it). Contains the passcode salt and
  /// wrapped key, the sealed logins, how many there are, and the file paths of the (still sealed) attachments in [files].
  Future<Map<String, dynamic>?> sealedExport() async {
    final key = _key;
    if (key == null) return null;
    final salt = await _sec.read(key: _kSalt), iter = await _sec.read(key: _kIter), wrap = await _sec.read(key: _kWrap);
    if (salt == null || wrap == null) return null;
    final js = [for (final e in entries) e.toJson()];
    final paths = <String>{};
    void walk(Object? o) {
      if (o is String) { if (o.startsWith('/') && o.length > 3 && !o.contains('\n')) paths.add(o); }
      else if (o is Map) { for (final v in o.values) { walk(v); } }
      else if (o is List) { for (final v in o) { walk(v); } }
    }
    walk(js);
    return {'v': 1, 'salt': salt, 'iter': iter ?? '120000', 'wrap': wrap, 'data': vc.seal(key, utf8.encode(jsonEncode(js))), 'count': entries.length, 'paths': paths.toList()};
  }

  /// Checks a passcode against a sealed vault from another phone. Returns the vault's data key, or null for a wrong passcode.
  static Future<Uint8List?> openSealedKey(Map blob, String pin) async {
    try {
      final kek = await derive(pin, base64Decode('${blob['salt']}'), int.tryParse('${blob['iter']}') ?? 120000);
      return vc.open(kek, '${blob['wrap']}');
    } catch (_) { return null; }
  }

  /// Makes this phone's vault the sent one (passcode, logins, attachments). [paths] maps each original attachment path to where it now is.
  /// The vault is left unlocked (the passcode was just typed). Returns what puts the old vault back if a later step fails.
  Future<Future<void> Function()> installSealed(Map blob, Uint8List dek, Map<String, String> paths) async {
    final list = jsonDecode(utf8.decode(vc.open(dek, '${blob['data']}'))) as List;
    Object? fix(Object? o) => o is String ? (paths[o] ?? o) : o is Map ? {for (final e in o.entries) e.key: fix(e.value)} : o is List ? [for (final x in o) fix(x)] : o;
    final next = [for (final j in list) VaultEntry.fromJson(Map.from(fix(j) as Map))];
    final oldSalt = await _sec.read(key: _kSalt), oldIter = await _sec.read(key: _kIter), oldWrap = await _sec.read(key: _kWrap);
    final oldKey = _key, oldEntries = List<VaultEntry>.of(entries), oldLinks = {for (final e in links.entries) e.key: Set<String>.of(e.value)};
    Future<void> put(String k, String? v) async { if (v == null) { await _sec.delete(key: k); } else { await _sec.write(key: k, value: v); } }
    Future<void> undo() async {
      await put(_kSalt, oldSalt); await put(_kIter, oldIter); await put(_kWrap, oldWrap);
      _key = oldKey;
      entries..clear()..addAll(oldEntries);
      links..clear()..addAll(oldLinks);
      notifyListeners();
    }
    try {
      await put(_kSalt, '${blob['salt']}'); await put(_kIter, '${blob['iter']}'); await put(_kWrap, '${blob['wrap']}');
      _key = dek;
      isSetUp = true;
      entries..clear()..addAll(next);
      links..clear()..addAll({for (final e in next) e.id: Set.of(e.assets)});
      touch();
      notifyListeners();
    } catch (_) { await undo(); rethrow; }
    // the fingerprint key belonged to the old vault key
    if (bioEnabled) { try { await setBiometric(false); } catch (_) {} }
    return undo;
  }

  int countFor(String assetId) => links.values.where((s) => s.contains(assetId)).length;
  List<VaultEntry> forAsset(String assetId) => [for (final e in entries) if (e.assets.contains(assetId)) e];
}

// ───────────────────────── Unlock / set-up ─────────────────────────

/// Makes sure the vault is set up and unlocked. Returns true when it is.
Future<bool> ensureVault(BuildContext c) async {
  final v = VaultStore.i;
  if (!v.ready) await v.load();
  if (v.unlocked) { v.touch(); return true; }
  if (!c.mounted) return false;
  final ok = await Navigator.of(c, rootNavigator: true).push<bool>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => v.isSetUp ? const VaultUnlockScreen() : const VaultSetupScreen()));
  return ok == true && v.unlocked;
}

class PinPad extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  final VoidCallback? onDone;
  final String doneLabel;
  final Widget? extra;
  const PinPad({super.key, required this.value, required this.onChanged, this.onDone, this.doneLabel = 'Continue', this.extra});
  @override
  Widget build(BuildContext c) {
    Widget key(String k) => Padding(
        padding: const EdgeInsets.all(6),
        child: SizedBox(
            width: 76,
            height: 64,
            child: FilledButton.tonal(
                key: Key('pin_$k'),
                style: FilledButton.styleFrom(padding: EdgeInsets.zero, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.l))),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  if (k == '⌫') {
                    if (value.isNotEmpty) onChanged(value.substring(0, value.length - 1));
                  } else if (value.length < 12) {
                    onChanged(value + k);
                  }
                },
                child: k == '⌫' ? const Icon(Icons.backspace_outlined) : Text(k, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)))));
    return Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(
          height: 28,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < (value.length < 4 ? 4 : value.length); i++)
              Container(margin: const EdgeInsets.symmetric(horizontal: 6), width: 14, height: 14, decoration: BoxDecoration(shape: BoxShape.circle, color: i < value.length ? AppColors.vault : Colors.transparent, border: Border.all(color: AppColors.vault, width: 2))),
          ])),
      const SizedBox(height: Space.m),
      for (final row in const [['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9']]) Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (final k in row) key(k)]),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [SizedBox(width: 88, height: 76, child: Center(child: extra)), key('0'), key('⌫')]),
      const SizedBox(height: Space.m),
      Padding(padding: const EdgeInsets.symmetric(horizontal: Space.xl), child: PrimaryButton(doneLabel, key: const Key('pin_done'), icon: Icons.check, onPressed: value.length >= 4 ? onDone : null)),
    ]);
  }
}

class VaultSetupScreen extends StatefulWidget {
  const VaultSetupScreen({super.key});
  @override
  State<VaultSetupScreen> createState() => _VaultSetupState();
}

class _VaultSetupState extends State<VaultSetupScreen> {
  int step = 0; // 0 enter, 1 confirm, 2 biometric
  String a = '', b = '';
  String? err;
  bool busy = false;
  Future<void> _finish(bool bio) async {
    setState(() => busy = true);
    await VaultStore.i.create(a, bio: bio);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext c) {
    final bioStep = step == 2;
    return Scaffold(
        appBar: bar('Set up vault'),
        body: ListView(children: [
          HeroHeader(
              eyebrow: 'Vault · step ${step + 1} of ${VaultStore.i.bioAvailable ? 3 : 2}',
              title: ['Create a vault passcode', 'Confirm your passcode', 'Fingerprint / face unlock'][step],
              subtitle: bioStep ? 'Optional. Your passcode always works too.' : '4–12 digits. There is no recovery if you forget it: the vault can only be reset (erased).',
              icon: bioStep ? Icons.fingerprint : Icons.pin,
              color: AppColors.vault),
          if (err != null) Banner2(err!, color: AppColors.danger, icon: Icons.error_outline),
          const SizedBox(height: Space.m),
          if (busy) const Padding(padding: EdgeInsets.all(Space.xl), child: Center(child: CircularProgressIndicator()))
          else if (!bioStep)
            PinPad(
                value: step == 0 ? a : b,
                doneLabel: step == 0 ? 'Next' : 'Create vault',
                onChanged: (v) => setState(() { err = null; step == 0 ? a = v : b = v; }),
                onDone: () {
                  if (step == 0) { setState(() => step = 1); return; }
                  if (a != b) { setState(() { err = 'Passcodes don\'t match. Try again'; b = ''; }); return; }
                  if (VaultStore.i.bioAvailable) { setState(() => step = 2); } else { _finish(false); }
                })
          else
            Padding(
                padding: const EdgeInsets.all(Space.l),
                child: Column(children: [
                  const Icon(Icons.fingerprint, size: 96, color: AppColors.vault),
                  const SizedBox(height: Space.l),
                  PrimaryButton('Use fingerprint / face', key: const Key('bio_on'), icon: Icons.fingerprint, onPressed: () => _finish(true)),
                  const SizedBox(height: Space.s),
                  TertiaryButton('Not now, passcode only', onPressed: () => _finish(false)),
                ])),
        ]));
  }
}

class VaultUnlockScreen extends StatefulWidget {
  const VaultUnlockScreen({super.key});
  @override
  State<VaultUnlockScreen> createState() => _VaultUnlockState();
}

class _VaultUnlockState extends State<VaultUnlockScreen> {
  String pin = '';
  String? err;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    if (VaultStore.i.bioEnabled) WidgetsBinding.instance.addPostFrameCallback((_) => _bio());
  }

  Future<void> _bio() async {
    final e = await VaultStore.i.unlockBiometric();
    if (!mounted) return;
    if (e == null) { Navigator.pop(context, true); } else { setState(() => err = e); }
  }

  Future<void> _pin() async {
    setState(() => busy = true);
    await Future.delayed(const Duration(milliseconds: 30));
    final e = await VaultStore.i.unlockPin(pin);
    if (!mounted) return;
    if (e == null) { Navigator.pop(context, true); return; }
    HapticFeedback.heavyImpact();
    setState(() { busy = false; err = e; pin = ''; });
  }

  @override
  Widget build(BuildContext c) => Scaffold(
      appBar: bar('Unlock vault'),
      body: ListView(children: [
        const HeroHeader(eyebrow: 'Vault · locked', title: 'Enter your vault passcode', subtitle: 'Equipment logins are encrypted on this phone', icon: Icons.lock, color: AppColors.vault),
        if (err != null) Banner2(err!, color: AppColors.danger, icon: Icons.error_outline),
        const SizedBox(height: Space.m),
        if (busy)
          const Padding(padding: EdgeInsets.all(Space.xl), child: Center(child: CircularProgressIndicator()))
        else
          PinPad(
              value: pin,
              doneLabel: 'Unlock',
              onChanged: (v) => setState(() { pin = v; err = null; }),
              onDone: _pin,
              extra: VaultStore.i.bioEnabled ? IconButton.filledTonal(key: const Key('bio_unlock'), tooltip: 'Fingerprint / face', iconSize: 30, onPressed: _bio, icon: const Icon(Icons.fingerprint)) : null),
        Center(child: TertiaryButton('Forgot passcode?', onPressed: () async {
          if (await confirm(c, 'Reset the vault?', 'There is no recovery. Resetting erases every vault entry on this phone. Other data is not affected.', 'Erase vault')) {
            await VaultStore.i.reset();
            if (c.mounted) Navigator.pop(c, false);
          }
        })),
      ]));
}

// ───────────────────────── Clipboard ─────────────────────────
Timer? _clip;
void copySecret(BuildContext c, String label, String text) {
  Clipboard.setData(ClipboardData(text: text));
  _clip?.cancel();
  _clip = Timer(const Duration(seconds: 30), () async {
    final now = await Clipboard.getData('text/plain');
    if (now?.text == text) await Clipboard.setData(const ClipboardData(text: ''));
  });
  VaultStore.i.touch();
  ScaffoldMessenger.of(c).hideCurrentSnackBar();
  ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('$label copied. The clipboard clears in 30 s'), duration: const Duration(seconds: 3)));
}

// ───────────────────────── Screens ─────────────────────────

Widget _locked(BuildContext c, VoidCallback after) => ListView(children: [
      HeroHeader(eyebrow: 'Vault', title: VaultStore.i.isSetUp ? 'Vault locked' : 'Set up your vault', subtitle: VaultStore.i.isSetUp ? 'Unlock with your passcode${VaultStore.i.bioEnabled ? ' or fingerprint' : ''}' : 'Generic equipment logins, encrypted on this phone', icon: Icons.lock, color: AppColors.vault),
      Padding(
          padding: const EdgeInsets.all(Space.l),
          child: PrimaryButton(VaultStore.i.isSetUp ? 'Unlock vault' : 'Create passcode', key: const Key('vault_unlock'), icon: VaultStore.i.isSetUp ? Icons.lock_open : Icons.pin, onPressed: () async { if (await ensureVault(c)) after(); })),
    ]);

class VaultScreen extends StatefulWidget {
  const VaultScreen({super.key});
  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen> {
  String q = '';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && !VaultStore.i.unlocked) ensureVault(context); });
  }

  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: VaultStore.i,
      builder: (c, _) {
        final v = VaultStore.i;
        if (!v.unlocked) return Scaffold(appBar: bar('Vault'), body: _locked(c, () {}));
        final list = v.entries.where((e) => q.isEmpty || '${e.title} ${e.user} ${e.host} ${e.contentText}'.toLowerCase().contains(q)).toList();
        return SelectionHost<String>(builder: (c, sel) {
        sel.prune(v.entries.map((e) => e.id));
        List<VaultEntry> picked() => [for (final e in v.entries) if (sel.has(e.id)) e];
        final actions = <SelAction>[
          SelAction('share', 'Share', Icons.share, () async {
            final l = picked();
            final k = await pickOption(c, 'Share ${l.length} login${l.length == 1 ? '' : 's'}', const [Opt('share', 'Share login', Icons.share), Opt('backup', 'Back up items', Icons.save_alt)], color: AppColors.vault);
            if (k != null && c.mounted) await shareItem(c, ShareTarget('vault', l.length == 1 ? l.first.title : '${l.length} logins', vault: l), backup: k == 'backup');
          }),
          SelAction('delete', 'Delete', Icons.delete_outline, () {
            final l = picked();
            bulkDelete<String>(c, sel, noun: 'login', count: l.length,
                detail: 'Removed from the vault and unlinked from their machines. The vault is unlocked, so you can undo for a few seconds after.',
                run: () async {
                  final undo = await v.deleteMany(l);
                  return () async {
                    if (!v.unlocked && !await ensureVault(c)) return;
                    await undo();
                  };
                });
          }, danger: true),
        ];
        return Scaffold(
            bottomNavigationBar: sel.active ? SelectionActionBar(actions: actions) : null,
            appBar: sel.active ? selectionAppBar<String>(c, sel, all: () => [for (final e in list) e.id]) : bar('Vault', actions: [ShareBackupMenu(key: const Key('section_menu'), level: ShareLevel.section, section: 'vault', target: () => ShareTarget.section('vault')), IconButton(key: const Key('vault_lock'), tooltip: 'Lock now', icon: const Icon(Icons.lock), onPressed: v.lock)]),
            body: Listener(
                onPointerDown: (_) => v.touch(),
                child: ListView(padding: const EdgeInsets.only(bottom: Space.xl), children: [
                  Appear(0,
                      child: HeroHeader(section: true, 
                          eyebrow: 'Encrypted · unlocked',
                          title: 'Equipment logins',
                          subtitle: 'Generic, non-company-sensitive logins only',
                          icon: Icons.lock_open,
                          color: AppColors.vault,
                          stats: [HeroStat('entries', value: v.entries.length), HeroStat('machines', value: v.entries.expand((e) => e.assets).toSet().length), HeroStat('auto-lock', text: _fmtT(v.timeout))],
                          bottom: AppSearchField(hint: 'Search logins', onChanged: (s) => setState(() => q = s.toLowerCase())))),
                  Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.s), child: PrimaryButton('New login', key: const Key('vault_new'), icon: Icons.add, onPressed: () => newVaultEntry(c))),
                  if (list.isEmpty) EmptyState(v.entries.isEmpty ? 'No logins yet. Add HMI, PC or controller logins and link them to machines.' : 'No matches', icon: Icons.key_off),
                  for (final e in list) vaultTile(c, e, sel: sel),
                ])));
        });
      });
}

String fmtTimeout(int s) => _fmtT(s);
void openChangePin(BuildContext c) => Navigator.of(c, rootNavigator: true).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const _ChangePin()));
String _fmtT(int s) => s < 60 ? '$s s' : '${s ~/ 60} min';

Widget vaultTile(BuildContext c, VaultEntry e, {Widget? trailing, SelectionController<String>? sel}) => ListCard(
    selection: sel, selectionId: e.id,
    key: Key('vault_${e.id}'),
    leading: e.photos.isEmpty ? null : thumbOr(e.photos.first.thumb, Icons.key, AppColors.vault),
    icon: Icons.key,
    color: AppColors.vault,
    title: e.title.isEmpty ? 'Untitled login' : e.title,
    subtitle: [if (e.user.isNotEmpty) e.user, if (e.host.isNotEmpty) e.host, if (e.assets.isNotEmpty) '${e.assets.length} machine${e.assets.length == 1 ? '' : 's'}'].join(' · '),
    trailing: trailing,
    onTap: () => go(c, VaultEntryScreen(id: e.id)));

Future<VaultEntry?> newVaultEntry(BuildContext c, {String? assetId}) async {
  if (!await ensureVault(c) || !c.mounted) return null;
  return Navigator.push<VaultEntry>(c, MaterialPageRoute(builder: (_) => VaultForm(preAsset: assetId)));
}

/// Create / edit form.
class VaultForm extends StatefulWidget {
  final VaultEntry? entry;
  final String? preAsset;
  const VaultForm({super.key, this.entry, this.preAsset});
  @override
  State<VaultForm> createState() => _VaultFormState();
}

class _VaultFormState extends State<VaultForm> {
  late final e = widget.entry;
  late final title = TextEditingController(text: e?.title ?? ''), user = TextEditingController(text: e?.user ?? ''), pass = TextEditingController(text: e?.pass ?? ''), host = TextEditingController(text: e?.host ?? '');
  late final Set<String> machines = {...?e?.assets, if (widget.preAsset != null) widget.preAsset!};
  late final fields = [for (final f in e?.fields ?? <List<String>>[]) [TextEditingController(text: f[0]), TextEditingController(text: f.length > 1 ? f[1] : '')]];
  late bool show = !hidePasswords.value;

  @override
  void dispose() {
    for (final controller in [title, user, pass, host, ...fields.expand((f) => f)]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (title.text.trim().isEmpty) { snack(context, 'Give the login a title'); return; }
    if (!VaultStore.i.unlocked && !await ensureVault(context)) return;
    // Unlock reloads the entries, so an edit must update the current instance.
    final x = e == null ? VaultEntry(id: 'V${DateTime.now().microsecondsSinceEpoch}') : VaultStore.i.entries.where((x) => x.id == e!.id).firstOrNull;
    if (x == null) { if (mounted) snack(context, 'This login was deleted'); return; }
    x
      ..title = title.text.trim()
      ..user = user.text.trim()
      ..pass = pass.text
      ..host = host.text.trim();
    x.assets..clear()..addAll(machines);
    x.fields..clear()..addAll([for (final f in fields) if (f[0].text.trim().isNotEmpty) [f[0].text.trim(), f[1].text]]);
    await VaultStore.i.save(x);
    if (mounted) Navigator.pop(context, x);
  }

  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: VaultStore.i,
      builder: (c, _) {
        if (!VaultStore.i.unlocked) return Scaffold(appBar: bar('Edit login'), body: _locked(c, () {}));
        return Scaffold(
      appBar: bar(e == null ? 'New login' : 'Edit login'),
      body: Listener(
          onPointerDown: (_) => VaultStore.i.touch(),
          child: ListView(padding: const EdgeInsets.all(Space.l), children: [
            TextField(key: const Key('vf_title'), controller: title, autofocus: e == null, decoration: const InputDecoration(labelText: 'Title *', hintText: 'e.g. HMI service login', prefixIcon: Icon(Icons.key))),
            const SizedBox(height: Space.m),
            TextField(key: const Key('vf_user'), controller: user, decoration: const InputDecoration(labelText: 'Username', prefixIcon: Icon(Icons.person))),
            const SizedBox(height: Space.m),
            TextField(
                key: const Key('vf_pass'),
                controller: pass,
                obscureText: !show,
                autocorrect: false,
                enableSuggestions: false,
                style: AppText.mono,
                decoration: InputDecoration(labelText: 'Password / keycode', prefixIcon: const Icon(Icons.password), suffixIcon: IconButton(tooltip: show ? 'Hide' : 'Show', icon: Icon(show ? Icons.visibility_off : Icons.visibility), onPressed: () => setState(() => show = !show)))),
            const SizedBox(height: Space.m),
            TextField(key: const Key('vf_host'), controller: host, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'URL / host / IP', hintText: 'e.g. 192.168.0.10', prefixIcon: Icon(Icons.lan))),
            const SizedBox(height: Space.m),
            const SizedBox(height: Space.l),
            const SectionLabel('Linked machines', icon: Icons.precision_manufacturing, color: AppColors.assets),
            Padding(padding: const EdgeInsets.symmetric(vertical: Space.xs), child: machines.isEmpty ? const Text('None yet') : machineChips(c, machines)),
            Align(
                alignment: Alignment.centerLeft,
                child: SecondaryButton('Choose machines', expand: false, icon: Icons.link, onPressed: () async {
                  final s = await pickAssets(c, machines, title: 'Machines for this login');
                  if (s != null) setState(() => machines..clear()..addAll(s));
                })),
            const SizedBox(height: Space.l),
            const SectionLabel('Custom fields', icon: Icons.list_alt, color: AppColors.vault),
            for (final f in fields)
              Padding(
                  padding: const EdgeInsets.only(top: Space.s),
                  child: Row(children: [
                    Expanded(child: TextField(controller: f[0], decoration: const InputDecoration(labelText: 'Field', hintText: 'e.g. Port'))),
                    const SizedBox(width: Space.s),
                    Expanded(child: TextField(controller: f[1], decoration: const InputDecoration(labelText: 'Value'))),
                    IconButton(tooltip: 'Remove field', icon: const Icon(Icons.close), onPressed: () => setState(() => fields.remove(f))),
                  ])),
            Align(alignment: Alignment.centerLeft, child: TertiaryButton('Add field', icon: Icons.add, onPressed: () => setState(() => fields.add([TextEditingController(), TextEditingController()])))),
            const SizedBox(height: Space.xl),
          ])),
      bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.m), child: PrimaryButton('Save login', key: const Key('vf_save'), icon: Icons.check, onPressed: _save))));
      });
}

/// Entry page: Credentials, Linked machines, and the standard Add content section (encrypted).
class VaultEntryScreen extends StatefulWidget {
  final String id;
  const VaultEntryScreen({super.key, required this.id});
  @override
  State<VaultEntryScreen> createState() => _VaultEntryState();
}

class _VaultEntryState extends State<VaultEntryScreen> {
  bool reveal = false;
  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: Listenable.merge([VaultStore.i, hidePasswords]),
      builder: (c, _) {
        final v = VaultStore.i;
        if (!v.unlocked) return Scaffold(appBar: bar('Login'), body: _locked(c, () => setState(() {})));
        final e = v.entries.where((x) => x.id == widget.id).firstOrNull;
        if (e == null) return Scaffold(appBar: bar('Login'), body: const EmptyState('This login was deleted', icon: Icons.key_off));
        final masked = hidePasswords.value && !reveal;
        Widget row(IconData ic, String label, String value, {bool secret = false, bool mono = false}) => ListTile(
            leading: Icon(ic),
            title: SelectableText(value.isEmpty ? '—' : (secret && masked ? '••••••••' : value), key: Key('val_$label'), style: mono || secret ? AppText.mono.copyWith(fontSize: 18) : null),
            subtitle: Text(label),
            trailing: value.isEmpty
                ? null
                : Row(mainAxisSize: MainAxisSize.min, children: [
                    if (secret && hidePasswords.value) IconButton(key: const Key('reveal'), tooltip: reveal ? 'Hide' : 'Reveal', icon: Icon(reveal ? Icons.visibility_off : Icons.visibility), onPressed: () => setState(() => reveal = !reveal)),
                    IconButton(key: Key('copy_$label'), tooltip: 'Copy $label', icon: const Icon(Icons.copy), onPressed: () => copySecret(c, label, value)),
                  ]));
        const col = AppColors.vault;
        return Scaffold(
            appBar: bar(e.title, actions: [
              PopupMenuButton<String>(
                  key: const Key('vault_entry_menu'),
                  onSelected: (k) async {
                    if (k == 'share' || k == 'backup') {
                      await shareItem(c, ShareTarget('vault', e.title, vault: [e]), backup: k == 'backup');
                    } else if (k == 'edit') {
                      await Navigator.push(c, MaterialPageRoute(builder: (_) => VaultForm(entry: e)));
                    } else if (k == 'delete' && await confirm(c, 'Delete login?', '"${e.title}" will be removed from the vault and unlinked from its machines.', 'Delete')) {
                      await v.delete(e);
                      if (c.mounted) Navigator.pop(c);
                    }
                  },
                  itemBuilder: (_) => const [
                        PopupMenuItem(value: 'edit', child: ListTile(leading: Icon(Icons.edit), title: Text('Edit'))),
                        PopupMenuItem(value: 'share', child: ListTile(leading: Icon(Icons.share), title: Text('Share login'))),
                        PopupMenuItem(value: 'backup', child: ListTile(leading: Icon(Icons.save_alt), title: Text('Back up item'))),
                        PopupMenuItem(value: 'delete', child: ListTile(leading: Icon(Icons.delete_outline, color: AppColors.danger), title: Text('Delete'))),
                      ]),
            ]),
            body: Listener(
                onPointerDown: (_) => v.touch(),
                child: ListView(padding: const EdgeInsets.only(bottom: Space.xl), children: [
                  HeroHeader(eyebrow: 'Vault login', title: e.title, subtitle: e.host.isEmpty ? 'Updated ${fmtDate(e.updated)}' : e.host, icon: Icons.key, color: col, stats: [HeroStat('machines', value: e.assets.length), HeroStat('photos', value: e.content.where((x) => x.kind == ContentKind.photo).length), HeroStat('items', value: e.content.length)]),
                  SectionCard(key: const Key('sec_cred'), icon: Icons.password, title: 'Credentials', accent: col, children: [
                    row(Icons.person, 'Username', e.user),
                    row(Icons.password, 'Password', e.pass, secret: true),
                    row(Icons.lan, 'Host', e.host, mono: true),
                    for (final f in e.fields) row(Icons.label_outline, f[0], f.length > 1 ? f[1] : ''),
                  ]),
                  SectionCard(
                      icon: Icons.precision_manufacturing,
                      title: 'Linked machines',
                      accent: AppColors.assets,
                      action: AddButton('machines', text: 'Link', color: AppColors.assets, onPressed: () async {
                        final s = await pickAssets(c, Set.of(e.assets), title: 'Machines for this login');
                        if (s != null) { e.assets..clear()..addAll(s); await v.save(e); }
                      }),
                      children: [
                        if (e.assets.isEmpty) const EmptyState('Not linked to any machine', icon: Icons.link_off)
                        else Padding(
                            padding: const EdgeInsets.fromLTRB(Space.m, 0, Space.m, Space.s),
                            child: Wrap(spacing: Space.xs, runSpacing: Space.xs, children: [
                              for (final id in e.assets)
                                InputChip(
                                    avatar: const Icon(Icons.precision_manufacturing, size: 16),
                                    label: Text(assets.where((a) => a.id == id).map((a) => a.name).firstOrNull ?? id),
                                    deleteButtonTooltipMessage: 'Unlink',
                                    onDeleted: () async { e.assets.remove(id); await v.save(e); }),
                            ])),
                      ]),
                  AddContentSection(
                      items: e.content,
                      title: 'Information',
                      icon: Icons.attach_file,
                      accent: AppColors.section['Notes'],
                      sensitive: true,
                      footnote: 'Everything here is stored encrypted inside the vault and never saved to the phone gallery.',
                      onChanged: () => v.save(e)),
                ])));
      });
}

/// Pick an existing vault entry (vault must be unlocked).
Future<VaultEntry?> pickVaultEntry(BuildContext c, {Set<String> exclude = const {}}) => showAppSheet<VaultEntry>(
    context: c,
    size: PanelSize.full, title: 'Link existing login',
    builder: (x) {
      final list = VaultStore.i.entries.where((e) => !exclude.contains(e.id)).toList();
      return ListView(shrinkWrap: true, children: [
        if (list.isEmpty) const EmptyState('No other logins in the vault', icon: Icons.key_off),
        for (final e in list) ListCard(icon: Icons.key, color: AppColors.vault, title: e.title, subtitle: [e.user, e.host].where((s) => s.isNotEmpty).join(' · '), onTap: () => Navigator.pop(x, e)),
        const SizedBox(height: Space.l),
      ]);
    });

/// Asset page Logins section body (reactive).
class AssetLogins extends StatelessWidget {
  final String assetId;
  final Widget Function(int count, VoidCallback onAdd, List<Widget> items) section;
  const AssetLogins({super.key, required this.assetId, required this.section});
  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: VaultStore.i,
      builder: (c, _) {
        final v = VaultStore.i;
        final n = v.countFor(assetId);
        Future<void> add() async => newVaultEntry(c, assetId: assetId);
        if (!v.unlocked) {
          return section(n, add, [
            ListCard(key: const Key('logins_unlock'), icon: Icons.lock, color: AppColors.vault, title: n == 0 ? 'No logins linked' : '$n login${n == 1 ? '' : 's'} linked', subtitle: v.isSetUp ? 'Unlock the vault to view' : 'Set up the vault to add logins', onTap: () => ensureVault(c)),
          ]);
        }
        final mine = v.forAsset(assetId);
        return section(mine.length, add, [
          for (final e in mine)
            vaultTile(c, e, trailing: IconButton(tooltip: 'Unlink from this machine', icon: const Icon(Icons.link_off), onPressed: () async { e.assets.remove(assetId); await v.save(e); })),
          Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, Space.xs, Space.l, Space.s),
              child: Align(
                  alignment: Alignment.centerLeft,
                  child: TertiaryButton('Link existing login', key: const Key('link_login'), icon: Icons.link, onPressed: () async {
                    final e = await pickVaultEntry(c, exclude: {for (final x in mine) x.id});
                    if (e != null) { e.assets.add(assetId); await v.save(e); }
                  }))),
        ]);
      });
}

/// Vault settings tiles for the Settings screen.
class _ChangePin extends StatefulWidget {
  const _ChangePin();
  @override
  State<_ChangePin> createState() => _ChangePinState();
}

class _ChangePinState extends State<_ChangePin> {
  int step = 0;
  String old = '', a = '', b = '';
  String? err;
  @override
  Widget build(BuildContext c) {
    final val = [old, a, b][step];
    return Scaffold(
        appBar: bar('Change passcode'),
        body: ListView(children: [
          HeroHeader(eyebrow: 'Vault', title: ['Current passcode', 'New passcode', 'Confirm new passcode'][step], icon: Icons.pin, color: AppColors.vault),
          if (err != null) Banner2(err!, color: AppColors.danger, icon: Icons.error_outline),
          const SizedBox(height: Space.m),
          PinPad(
              value: val,
              doneLabel: step == 2 ? 'Change passcode' : 'Next',
              onChanged: (v) => setState(() { err = null; if (step == 0) { old = v; } else if (step == 1) { a = v; } else { b = v; } }),
              onDone: () async {
                if (step < 2) { setState(() => step++); return; }
                if (a != b) { setState(() { err = 'Passcodes don\'t match'; b = ''; }); return; }
                final e = await VaultStore.i.changePin(old, a);
                if (!mounted) return;
                if (e != null) { setState(() { err = e; step = 0; old = a = b = ''; }); return; }
                Navigator.pop(context);
                if (c.mounted) snack(c, 'Vault passcode changed');
              }),
        ]));
  }
}

// ---------- v2.10 FLAG_SECURE ----------
const _secureCh = MethodChannel('fixit/secure');
bool? _secureOn;
/// Called on every vault change: FLAG_SECURE (no screenshots, blank recent-apps preview) exactly while it's unlocked.
void syncSecureFlag() {
  final on = VaultStore.i.unlocked;
  if (on == _secureOn || kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  if (!on) {
    // Keep screenshot protection until the locked UI has replaced any secrets.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!VaultStore.i.unlocked && _secureOn != false) {
        _secureOn = false;
        _secureCh.invokeMethod('set', {'on': false}).catchError((_) => null);
      }
    });
    return;
  }
  _secureOn = on;
  _secureCh.invokeMethod('set', {'on': on}).catchError((_) => null);
}
