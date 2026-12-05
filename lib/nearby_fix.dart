// v2.38.2: the one-tap "fix Nearby" sheet. Shown (once per start) when Team Link cannot start Nearby because a
// permission is missing, including one that was refused for good (Android then no longer asks, so the only way
// is the app's settings page). It lists exactly what is missing, asks for it, and takes the user to the right
// Settings page when asking no longer works. It re-checks by itself when the user comes back from Settings.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;
import 'crew_join.dart' show PermLine, crewPermCheck, permsReady;
import 'crewlink/nearby_status.dart';
import 'ds.dart';
import 'emu_link.dart' show CableLink;
import 'team_link.dart' show TlPlatform;

/// The exact Settings path for each missing line, in plain words.
String nearbyFixPath(PermLine p) {
  switch (p.key) {
    case 'perm_location': return 'Settings › Apps › Black Book › Permissions › Location › Allow (Approximate is fine)';
    case 'perm_nearby':
    case 'perm_wifi': return 'Settings › Apps › Black Book › Permissions › Nearby devices › Allow';
    case 'perm_loc_on': return 'Swipe down and turn Location on (or Settings › Location)';
    case 'perm_bt_on': return 'Swipe down and turn Bluetooth on';
    default: return p.fix;
  }
}

bool _open = false;
/// True while the sheet is on screen.
bool get nearbyFixOpen => _open;

/// Show the sheet. Returns true when everything Nearby needs is now allowed. [detail] is the decoded Nearby status
/// that made Team Link come here ("8034 MISSING_PERMISSION_ACCESS_COARSE_LOCATION"), shown small under the title.
Future<bool> showNearbyFix(BuildContext context, {String? detail}) async {
  if (_open || !context.mounted) return false;
  _open = true;
  try {
    final ok = await showPanel<bool>(context: context, useRootNavigator: true, size: PanelSize.half, title: 'Allow Nearby', builder: (d) => _NearbyFix(detail: detail));
    return ok == true;
  } finally { _open = false; }
}

class _NearbyFix extends StatefulWidget {
  final String? detail;
  const _NearbyFix({this.detail});
  @override
  State<_NearbyFix> createState() => _NearbyFixState();
}

class _NearbyFixState extends State<_NearbyFix> with WidgetsBindingObserver {
  List<PermLine>? lines;
  bool asked = false, busy = false;

  @override
  void initState() { super.initState(); WidgetsBinding.instance.addObserver(this); _check(ask: false); }
  @override
  void dispose() { WidgetsBinding.instance.removeObserver(this); super.dispose(); }
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) { if (s == AppLifecycleState.resumed) _check(ask: false); }

  Future<void> _check({required bool ask}) async {
    if (busy) return;
    setState(() => busy = true);
    List<PermLine> l;
    try { l = await crewPermCheck(ask: ask); } catch (_) { l = const []; }
    if (!mounted) return;
    setState(() { lines = l; busy = false; if (ask) asked = true; });
    if (permsReady(l)) {
      // Everything is allowed: start Nearby on the running link and close.
      final h = CableLink.i.hub;
      if (h != null && h.running) unawaited(h.retryNow());
      if (mounted) Navigator.of(context, rootNavigator: true).pop(true);
    }
  }

  @override
  Widget build(BuildContext c) {
    final bad = [for (final p in lines ?? const <PermLine>[]) if (p.required && !p.ok && p.key != 'perm_wifi_on') p];
    // The text scrolls; the buttons stay put at the bottom, so the one tap is always on screen (Fold cover included).
    return Padding(key: const Key('nearby_fix'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Team Link needs these to find the other phone. Nothing is tracked and nothing goes online.', key: Key('nearby_fix_intro')),
        if (widget.detail != null) Padding(padding: const EdgeInsets.only(top: Space.xs), child: Text('Android said: ${widget.detail}', key: const Key('nearby_fix_detail'), style: Theme.of(c).textTheme.bodySmall)),
        const SizedBox(height: Space.s),
        if (lines == null) const Center(child: CircularProgressIndicator()),
        for (final p in bad)
          ListTile(key: Key('nearby_fix_${p.key}'), contentPadding: EdgeInsets.zero, dense: true, leading: const Icon(Icons.error, color: AppColors.danger), title: Text(p.label), subtitle: Text(asked || p.action != 'settings' ? nearbyFixPath(p) : p.why)),
        if (lines != null && bad.isEmpty) const ListTile(key: Key('nearby_fix_done'), contentPadding: EdgeInsets.zero, leading: Icon(Icons.check_circle, color: Color(0xFF81C784)), title: Text('All allowed')),
        if (asked && bad.any((p) => p.action == 'settings')) const Padding(padding: EdgeInsets.only(top: Space.xs), child: Text('Android will not ask again for this one. Open the settings page and switch it on. Coming back here checks again by itself.', key: Key('nearby_fix_hint'))),
      ]))),
      const SizedBox(height: Space.s),
      if (asked && bad.any((p) => p.action == 'settings'))
        PrimaryButton('Open app settings', key: const Key('nearby_fix_settings'), icon: Icons.settings, onPressed: () => openAppSettings())
      else
        PrimaryButton(bad.isEmpty ? 'Check again' : 'Allow', key: const Key('nearby_fix_allow'), icon: Icons.verified_user, onPressed: busy ? null : () => _check(ask: true)),
      TextButton(key: const Key('nearby_fix_later'), onPressed: () => Navigator.of(c, rootNavigator: true).pop(false), child: const Text('Not now')),
    ]));
  }
}

/// True when the Nearby start failed because a permission or the Location switch is missing.
bool nearbyFailureNeedsFix(String? failure) => failure != null && (nearbyNeedsLocation(failure) || nearbyNeedsNearbyDevices(failure) || failure.toLowerCase().contains('permission'));

/// The shared "tell the user" helper used after a start: returns the decoded status for the sheet.
String? nearbyFailureDetail(String? failure) => failure == null ? null : nearbyStatusLabel(failure);

// kept so tests can fake the platform
Future<Map<String, bool>> nearbyFixNative() => TlPlatform.perms();
