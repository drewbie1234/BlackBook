// v2.17.2: today's dot in the Home hero's 14-day strip, drawn as a tiny clock face.
// Five looks; the default is [kTodayDotStyle]. Change it in one line, or pick one in Settings › Appearance.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A 12-hour clock · B 24-hour dial (default) · C Shift only · D Ring · E Hand.
const kTodayDotStyle = 1;
const todayDotNames = ['12-hour clock', '24-hour dial', 'Shift only', 'Ring', 'Clock hand'];
const todayDotHints = [
  'Two laps a day: light in the morning, shift colour after noon; shift times as a faint wedge',
  'One turn a day: half a turn is 12 hours; shift times as a faint wedge, filled in as they pass',
  'Fills over your shift only; empty when you are off',
  'Outer ring shows the day so far; the centre is your shift colour',
  '24-hour dial with a hand for now and the shift as a wedge',
];
final todayDotStyle = ValueNotifier<int>(kTodayDotStyle);
const _k = 'fixit_today_dot';
Future<void> loadTodayDot() async { try { todayDotStyle.value = ((await SharedPreferences.getInstance()).getInt(_k) ?? kTodayDotStyle).clamp(0, 4); } catch (_) {} }
Future<void> setTodayDot(int v) async { todayDotStyle.value = v; try { await (await SharedPreferences.getInstance()).setInt(_k, v); } catch (_) {} }

/// Today's position and shift window as fractions of the day (0 = midnight). [end] can go past 1 for a night shift.
class DayClock {
  final double now, start, end;
  final bool hasShift;
  const DayClock(this.now, {this.start = 0, this.end = 0, this.hasShift = false});
  factory DayClock.of(DateTime now, (DateTime, DateTime)? span) {
    final mid = DateTime(now.year, now.month, now.day);
    double f(DateTime x) => DateTime(x.year, x.month, x.day, x.hour, x.minute, x.second).difference(mid).inSeconds / 86400;
    final n = f(now);
    if (span == null) return DayClock(n);
    return DayClock(n, start: f(span.$1), end: f(span.$2), hasShift: true);
  }
  bool get onShift => hasShift && now >= start && now < end;
  double get shiftFrac => !hasShift || end <= start ? 0 : ((now - start) / (end - start)).clamp(0.0, 1.0);
}

class ClockDot extends StatelessWidget {
  final DayClock clock;
  final Color color;
  final double size;
  final int? style;
  const ClockDot({super.key, required this.clock, required this.color, this.size = 15, this.style});
  factory ClockDot.forDay({Key? key, required DateTime now, (DateTime, DateTime)? span, required Color color, double size = 15}) =>
      ClockDot(key: key, clock: DayClock.of(now, span), color: color, size: size);
  @override
  Widget build(BuildContext c) => ValueListenableBuilder<int>(
      valueListenable: todayDotStyle,
      builder: (_, st, _) => TweenAnimationBuilder<double>(
          key: const Key('clock_dot'),
          tween: Tween(end: clock.now),
          duration: MediaQuery.maybeDisableAnimationsOf(c) == true ? Duration.zero : const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          builder: (_, v, _) => CustomPaint(size: Size.square(size), painter: ClockPainter(DayClock(v, start: clock.start, end: clock.end, hasShift: clock.hasShift), color, style ?? st))));
}

class ClockPainter extends CustomPainter {
  final DayClock k;
  final Color color;
  final int style;
  ClockPainter(this.k, this.color, this.style);
  static const top = -math.pi / 2, turn = 2 * math.pi;

  @override
  void paint(Canvas cv, Size s) {
    final c = s.center(Offset.zero), r = s.width / 2;
    final rect = Rect.fromCircle(center: c, radius: r - 1);
    Paint fill(Color x) => Paint()..color = x..isAntiAlias = true;
    void wedge(double from, double sweep, Paint p, {Rect? rr}) { if (sweep > 0) cv.drawArc(rr ?? rect, top + from * turn, math.min(sweep, 1) * turn, true, p); }
    cv.drawCircle(c, r, fill(Colors.black45));
    switch (style) {
      case 0: // 12-hour clock: AM lap light, PM lap in the shift colour; shift window as a faint wedge
        final am = k.now < .5;
        final lap = (k.now * 2) % 1;
        if (k.hasShift) { final ws = (k.start * 2) % 1; wedge(ws, (k.end - k.start) * 2, fill(color.withValues(alpha: .28))); }
        if (!am) wedge(0, 1, fill(Colors.white.withValues(alpha: .22)));
        wedge(0, lap, fill(am ? Colors.white.withValues(alpha: .75) : color));
      case 2: // shift only
        if (k.onShift) {
          wedge(0, k.shiftFrac, fill(color));
        } else if (k.hasShift && k.now < k.start) {
          cv.drawLine(Offset(c.dx, c.dy - r + 1), Offset(c.dx, c.dy - r * .35), Paint()..color = color..strokeWidth = math.max(1.2, r * .16)..strokeCap = StrokeCap.round);
        }
      case 3: // ring: day progress around the outside, shift colour in the middle
        cv.drawCircle(c, r * .52, fill(k.hasShift ? color : Colors.transparent));
        final ring = Paint()..style = PaintingStyle.stroke..strokeWidth = r * .32..strokeCap = StrokeCap.butt..color = Colors.white.withValues(alpha: .18);
        final rr = Rect.fromCircle(center: c, radius: r * .80);
        cv.drawArc(rr, 0, turn, false, ring);
        cv.drawArc(rr, top, k.now * turn, false, ring..color = k.onShift ? color : Colors.white.withValues(alpha: .85));
      case 4: // hand: 24h dial, shift wedge, a hand for now
        if (k.hasShift) wedge(k.start, k.end - k.start, fill(color.withValues(alpha: .55)));
        final a = top + k.now * turn;
        cv.drawLine(c, c + Offset(math.cos(a), math.sin(a)) * (r - 1.5), Paint()..color = Colors.white..strokeWidth = math.max(1.3, r * .17)..strokeCap = StrokeCap.round);
        cv.drawCircle(c, math.max(1.2, r * .16), fill(Colors.white));
      default: // 1: 24-hour dial: faint shift wedge, elapsed time light, elapsed shift solid
        if (k.hasShift) wedge(k.start, k.end - k.start, fill(color.withValues(alpha: .32)));
        wedge(0, k.now, fill(Colors.white.withValues(alpha: .38)));
        if (k.hasShift && k.now > k.start) wedge(k.start, math.min(k.now, k.end) - k.start, fill(color));
    }
    cv.drawCircle(c, r - .8, Paint()..style = PaintingStyle.stroke..strokeWidth = math.max(1.2, r * .11)..color = Colors.white);
  }

  @override
  bool shouldRepaint(ClockPainter o) => o.k.now != k.now || o.color != color || o.style != style || o.k.start != k.start;
}
