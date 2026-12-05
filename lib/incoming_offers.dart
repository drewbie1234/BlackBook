// v2.38.3: an offer from a team mate must reach the person. Before, an incoming file, video, save or backup showed only
// in a small "Files" card at the bottom of the Team Link screen and a small item only under Received: no prompt, no
// notification, nothing in the activity log. Now the phone asks on screen at once (Accept / No / Later), and when the
// app is in the background it posts a notification that opens the app and then asks. Nothing is ever accepted by itself.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'crew_drop.dart';
import 'ds.dart';
import 'file_share.dart';
import 'main.dart' show rootNavKey;
import 'team_link.dart' show TlPlatform;
import 'transfer_progress.dart';

class IncomingOffers {
  /// Tests turn the on-screen prompt off when they drive the transfer by hand.
  static bool enabled = true;
  /// Test seams.
  static bool Function() appActive = () {
    try { final s = WidgetsBinding.instance.lifecycleState; return s == null || s == AppLifecycleState.resumed; } catch (_) { return false; }
  };
  static BuildContext? Function() context = () => rootNavKey.currentContext;
  static Future<void> Function(String title, String text, int id) notify = (t, x, id) => TlPlatform.notify(t, x, id);
  static Future<void> Function(int id) cancelNotify = (id) => TlPlatform.cancelNotify(id);

  static bool _installed = false, _showing = false;
  /// Offers seen while the app was away (or while another prompt was open), asked again when it is back.
  static final _deferred = <Object>[];
  /// Everything ever notified about, so an offer is announced once.
  static final _announced = <String>{};
  static int _notifyId(String id) => 4300 + (id.hashCode & 0xFFF);

  static void install() {
    if (_installed) return;
    _installed = true;
    FileShare.i.onIncomingOffer = (t) => _arrive(t, _keyOf(t), t.peerName);
    CrewDrop.i.onIncoming = (x) => _arrive(x, 'drop:${x.id}', x.from);
    TransferNotifier.install();
    try { AppLifecycleListener(onResume: () => unawaited(_drain())); } catch (_) {}
  }

  /// Forget everything (tests).
  static void reset() { _deferred.clear(); _announced.clear(); _showing = false; _draining = false; }

  static String _title(Object o) => o is Transfer ? '${o.peerName.isEmpty ? 'A team mate' : o.peerName} wants to send you something' : '${(o as DropIn).from} wants to send you something';
  static String _text(Object o) {
    if (o is Transfer && o.meta['batch'] is String) { final b = FileShare.i.batchOf(o); return b == null ? o.name : '${b.name}: ${b.total} files (${_size(b.bytes)}). One Accept takes them all'; }
    if (o is Transfer) { final sz = o.size > 0 ? ' (${_size(o.size)})' : ''; return o.kind == 'invite' ? 'Invite: ${o.name}' : '${o.name}$sz'; }
    final d = o as DropIn; return d.name;
  }
  static String _size(int b) => b >= 1 << 20 ? '${(b / (1 << 20)).toStringAsFixed(1)} MB' : '${(b / 1024).ceil()} KB';
  /// One question per file, and one for a whole batch (its files are never asked about one by one).
  static String _keyOf(Transfer t) => t.meta['batch'] is String ? 'batch:${t.meta['batch']}' : 'file:${t.id}';
  static String _idOf(Object o) => o is Transfer ? o.id : (o as DropIn).id;

  static void _arrive(Object o, String key, String from) {
    if (!enabled || !_announced.add(key)) return;
    if (appActive() && context() != null) { unawaited(_ask(o)); return; }
    // in the background: a notification that opens the app; the prompt follows when it is open
    _deferred.add(o);
    unawaited(notify(_title(o), '${_text(o)}. Tap to accept or decline', _notifyId(_idOf(o))).catchError((_) {}));
  }

  static Future<void> _drain() async {
    if (!enabled) return;
    // also anything that arrived and was never put in front of the user
    // v2.39.2: only one drain at a time, and never while a question is already on screen. (Before, a second app resume while a prompt was
    // open put the offer back and looped forever without letting the screen draw: the app froze. A file of a batch that was
    // already accepted was also asked about again, one by one, on every resume.)
    if (_draining) return;
    _draining = true;
    try {
      for (final t in FileShare.i.transfers.values) { if (_stillOpen(t) && _announced.add(_keyOf(t))) _deferred.add(t); }
      for (final x in CrewDrop.i.pending) { if (_announced.add('drop:${x.id}')) _deferred.add(x); }
      while (_deferred.isNotEmpty && !_showing && appActive() && context() != null) {
        final o = _deferred.removeAt(0);
        await _ask(o);
      }
    } finally { _draining = false; }
  }
  static bool _draining = false;

  static bool _stillOpen(Object o) {
    if (o is! Transfer) return CrewDrop.i.pending.contains(o);
    if (!o.incoming || o.state != TState.offered || o.everAccepted) return false;
    final b = FileShare.i.batchOf(o);
    return b == null || (!b.accepted && !b.declined); // a batch that was accepted (or refused) is never asked about again
  }

  static Future<void> _ask(Object o) async {
    if (_showing) { if (!_deferred.contains(o)) _deferred.add(o); return; }
    final c = context();
    if (c == null || !c.mounted || !_stillOpen(o)) return;
    _showing = true;
    try {
      final r = await showPanel<String>(context: c, useRootNavigator: true, title: 'Incoming', builder: (d) => Padding(key: const Key('offer_prompt'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(_title(o), key: const Key('offer_title'), style: Theme.of(d).textTheme.titleMedium),
            const SizedBox(height: Space.xs),
            Text(_text(o), key: const Key('offer_what'), maxLines: 3, overflow: TextOverflow.ellipsis),
            const SizedBox(height: Space.xs),
            Text('Encrypted end to end. It only goes through if you accept.', style: Theme.of(d).textTheme.bodySmall),
            const SizedBox(height: Space.m),
            Row(children: [
              Expanded(child: TextButton(key: const Key('offer_no'), onPressed: () => Navigator.pop(d, 'no'), child: const Text('No'))),
              Expanded(child: TextButton(key: const Key('offer_later'), onPressed: () => Navigator.pop(d, 'later'), child: const Text('Later'))),
              Expanded(flex: 2, child: FilledButton(key: const Key('offer_accept'), onPressed: () => Navigator.pop(d, 'yes'), child: const Text('Accept'))),
            ]),
          ])));
      unawaited(cancelNotify(_notifyId(_idOf(o))).catchError((_) {}));
      if (r == 'no') {
        if (o is Transfer) { final b = FileShare.i.batchOf(o); if (b != null) { await FileShare.i.declineBatch(b); } else { await FileShare.i.decline(o); } } else { CrewDrop.i.decline(o as DropIn); }
      } else if (r == 'yes') {
        if (o is Transfer) {
          final c2 = context();
          if (c2 != null && c2.mounted) { await acceptTransfer(c2, o); } else { await FileShare.i.accept(o); }
        } else {
          final w = await CrewDrop.i.accept(o as DropIn, c: context());
          final c3 = context();
          if (c3 != null && c3.mounted) snack(c3, 'Saved to $w');
        }
      }
      // 'later' or dismissed: it stays in Team Link › Files and Team › Share › Received
    } finally { _showing = false; }
    if (_deferred.isNotEmpty) unawaited(_drain());
  }

  /// Ask for the notification permission once (Android 13+), without blocking anything. The prompt on screen works without it.
  static Future<void> askNotifyPermission() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (p.getBool('tl_notif_asked') == true) return;
      await p.setBool('tl_notif_asked', true);
      if ((await Permission.notification.status).isDenied) await Permission.notification.request().timeout(const Duration(seconds: 60));
    } catch (_) {}
  }
}
