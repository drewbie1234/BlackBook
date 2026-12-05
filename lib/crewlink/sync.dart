// The 'sync' channel: swaps crew profiles, scores and trackers when two crew phones link.
// Both sides send everything they may share; each merges by id + updated time (+ tombstones), so the order,
// repeats and partial runs never matter. Large crews are fine: the session chunks messages.
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import '../team.dart';
import 'link.dart';

class SyncChannel extends LinkChannel {
  final TeamStore store;
  /// (peer name, changes merged)
  final void Function(String peer, int changes)? onSynced;
  SyncChannel(this.store, {this.onSynced});
  @override
  String get name => 'sync';

  @override
  Future<void> onOpen(LinkSession s) => s.send(name, 'offer', {'v': 1, ...store.shareable()});

  @override
  Future<void> onMessage(LinkSession s, LinkMessage m) async {
    if (m.type == 'offer') {
      final n = store.applyRemote(m.body);
      s.hub.note('synced', 'Synced with ${s.peerName}: $n update${n == 1 ? '' : 's'}');
      onSynced?.call(s.peerName, n);
      await s.send(name, 'ack', {'n': n});
    }
  }
}

/// The app's Crew Link: Nearby + local Wi-Fi, identity from the Team store, sync registered.
class CrewLinkService {
  static CrewLink? current;
  static AppLifecycleListener? _life;
  static CrewLink build({required List<LinkTransport> transports, required TeamStore store, required Future<bool> Function(LinkSession, String) confirm, void Function(String, int)? onSynced}) {
    final l = CrewLink(
        transports: transports,
        identity: () => CrewIdentity(crewId: store.linkCrewId, key: store.linkKey, me: store.selfId, myName: store.me.name, sec: store.sec),
        confirmCode: confirm);
    l.register(SyncChannel(store, onSynced: onSynced));
    store.pushLog = l.pushLog;
    // Finishing an invitation keeps its team tag but changes discover-only to ordinary team membership.
    var tag = l.identity().tag;
    var joining = store.joining != null;
    store.addListener(() {
      final t = l.identity().tag, j = store.joining != null;
      if (t != tag || j != joining) { tag = t; joining = j; l.refreshIdentity(); }
    });
    _life?.dispose();
    try { _life = AppLifecycleListener(onPause: () => l.nap(), onHide: () => l.nap(), onResume: () => l.wake()); } catch (_) {}
    return l;
  }
  static bool get supported => !kIsWeb;
}
