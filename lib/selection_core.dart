// v2.39: the one multi-select state every list uses (long-press a row to start, tap to toggle, Back or X to leave).
import 'package:flutter/foundation.dart';

class SelectionController<T> extends ChangeNotifier {
  /// Controllers that are in selection mode right now (newest last). The root shell asks these first on Back.
  static final _live = <SelectionController>[];

  /// Back button: leaves the newest selection mode. Returns true when it did (the Back press is used up).
  static bool exitTop() {
    if (_live.isEmpty) return false;
    _live.last.exit();
    return true;
  }

  /// Switching tab leaves every selection mode.
  static void exitAll() { for (final c in List.of(_live)) { c.exit(); } }

  final _sel = <T>{};
  bool _active = false;

  bool get active => _active;
  int get count => _sel.length;
  List<T> get items => List.unmodifiable(_sel);
  bool has(T id) => _sel.contains(id);

  /// Long-press: selection mode starts with the pressed item selected.
  void enter(T id) {
    _sel..clear()..add(id);
    if (!_active) { _active = true; _live.add(this); }
    notifyListeners();
  }

  /// Tap in selection mode. Taking away the last tick leaves selection mode (as Gmail and Files do).
  void toggle(T id) {
    if (!_active) return;
    if (!_sel.remove(id)) _sel.add(id);
    if (_sel.isEmpty) { _leave(); }
    notifyListeners();
  }

  void selectAll(Iterable<T> ids) {
    if (!_active) return;
    _sel..clear()..addAll(ids);
    if (_sel.isEmpty) _leave();
    notifyListeners();
  }

  void invert(Iterable<T> ids) {
    if (!_active) return;
    final all = ids.toSet();
    final now = {...all}..removeAll(_sel);
    _sel..clear()..addAll(now);
    if (_sel.isEmpty) _leave();
    notifyListeners();
  }

  /// Keep only ids that still exist (after a delete, a filter or a search).
  void prune(Iterable<T> existing) {
    if (!_active) return;
    final e = existing.toSet();
    final before = _sel.length;
    _sel.removeWhere((x) => !e.contains(x));
    if (_sel.isEmpty) { _leave(); notifyListeners(); } else if (_sel.length != before) { notifyListeners(); }
  }

  void exit() {
    if (!_active) return;
    _sel.clear();
    _leave();
    notifyListeners();
  }

  void _leave() { _active = false; _live.remove(this); }

  @override
  void dispose() { _live.remove(this); super.dispose(); }
}
