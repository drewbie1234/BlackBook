// Design system: page hero header and hero stats (split out of ds.dart in v2.9-clean).
import 'package:flutter/material.dart';
import 'photos.dart';
import 'data.dart' show Photo;
import 'ds.dart';

/// One stat in a hero: value counts up when it is numeric.
class HeroStat {
  final String label;
  final num? value;
  final String? text;
  final String suffix;
  final Key? valueKey;
  const HeroStat(this.label, {this.value, this.text, this.suffix = '', this.valueKey});
}

/// v2.15 key action on a section hero: a low-key pill, colour-matched to the section.
class HeroQuick {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final Key? key;
  /// v2.33.1 a small status light before the icon (e.g. Crew Link off / searching / connected).
  final Color? dot;
  const HeroQuick(this.label, this.icon, this.onTap, {this.key, this.dot});
}

/// A single scrollable row of [HeroQuick] pills (never wraps, never overflows).
class HeroActions extends StatelessWidget {
  final List<HeroQuick> actions;
  final Color color;
  const HeroActions(this.actions, {super.key, required this.color});
  @override
  Widget build(BuildContext c) {
    final tint = Color.lerp(color, Colors.white, .45)!;
    return SingleChildScrollView(
        key: const Key('hero_actions'),
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final a in actions)
            Padding(
                padding: const EdgeInsets.only(right: Space.xs),
                child: Material(
                    color: Colors.black.withValues(alpha: .28),
                    shape: StadiumBorder(side: BorderSide(color: color.withValues(alpha: .6))),
                    child: InkWell(
                        key: a.key,
                        customBorder: const StadiumBorder(),
                        onTap: a.onTap,
                        child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 36),
                            child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                child: Row(mainAxisSize: MainAxisSize.min, children: [
                                  if (a.dot != null) Container(key: a.key == null ? null : Key('${(a.key as ValueKey).value}_dot'), width: 9, height: 9, margin: const EdgeInsets.only(right: 6), decoration: BoxDecoration(shape: BoxShape.circle, color: a.dot, boxShadow: [BoxShadow(color: a.dot!.withValues(alpha: .6), blurRadius: 4)])),
                                  Icon(a.icon, size: 16, color: tint),
                                  const SizedBox(width: 6),
                                  Text(a.label, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
                                ])))))),
        ]));
  }
}

/// v2.18: compact, low-profile stat row used on every hero.
class HeroStatLine extends StatelessWidget {
  final List<HeroStat> stats;
  final Color color;
  const HeroStatLine(this.stats, {super.key, required this.color});
  @override
  Widget build(BuildContext c) {
    const fg = Colors.white;
    final items = <Widget>[];
    for (var i = 0; i < stats.length; i++) {
      final s = stats[i];
      if (i > 0) items.add(Container(width: 1, height: 14, margin: const EdgeInsets.symmetric(horizontal: 10), color: fg.withValues(alpha: .25)));
      items.add(Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
        s.value != null
            ? CountUp(s.value!.toDouble(), fmt: (v) => '${s.value is int ? v.round() : v.toStringAsFixed(1)}${s.suffix}', style: const TextStyle(color: fg, fontSize: 15, fontWeight: FontWeight.w900, fontFeatures: AppText.tabular))
            : Text(s.text ?? '', key: s.valueKey, style: const TextStyle(color: fg, fontSize: 15, fontWeight: FontWeight.w900, fontFeatures: AppText.tabular)),
        const SizedBox(width: 4),
        Text(s.label, style: TextStyle(color: fg.withValues(alpha: .7), fontSize: 11, fontWeight: FontWeight.w600)),
      ]));
    }
    return SizedBox(width: double.infinity, height: MediaQuery.textScalerOf(c).scale(20), child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Row(key: const Key('hero_stat_line'), children: items)));
  }
}

/// Tinted hero header used at the top of every main screen.
class HeroHeader extends StatelessWidget {
  final String title;
  final String? subtitle, eyebrow;
  final IconData icon;
  final Color color;
  final List<HeroStat> stats;
  final ImageProvider? image;
  final Widget? bottom;
  final List<Widget> actions;
  const HeroHeader({super.key, required this.title, this.subtitle, this.eyebrow, required this.icon, required this.color, this.stats = const [], this.image, this.bottom, this.actions = const [], this.section = false, this.thumb, this.onThumb, this.thumbPhotos, this.backdrop, this.mark, this.quick = const [], this.onTap, this.statsKey, this.heroKey, this.head});
  /// v2.17.1: replaces the icon/eyebrow/title/blurb row with a custom compact block (Home's shift line + 14-day strip).
  final Widget? head;
  /// v2.16: whole-hero tap (Home → Shift), a key for the stats row, and an override for the hero's own key.
  final VoidCallback? onTap;
  final Key? statsKey, heroKey;
  /// v2.15: key actions shown as low-key pills under the stats/search.
  final List<HeroQuick> quick;
  /// v2.13: a painted background layer (e.g. the Black Book cover) and a custom mark in place of the round icon.
  final Widget? backdrop, mark;
  /// v2.8: a photo shown as a framed thumbnail (not a backdrop). Used where the photo is arbitrary user content
  /// (job step photos can be screenshots etc., which looked like a 'ghost' page drawn behind the hero).
  final ImageProvider? thumb;
  final VoidCallback? onThumb;
  /// v2.9.1: hero photo through the shared PhotoThumb (single tap enlarges in place, double tap full screen).
  final List<Photo>? thumbPhotos;
  /// Section (tab) hero: one-line title and an exactly-2-line blurb so every tab's hero is the same height.
  final bool section;
  @override
  Widget build(BuildContext c) => section ? ValueListenableBuilder<int>(valueListenable: heroDraft, builder: (_, _, _) => _build(c)) : _build(c);

  Widget _build(BuildContext c) {
    const fg = Colors.white;
    final banner = section && draftBanner; // v2.15 draft: edge to edge under the header
    final merged = section && heroDraft.value == 3; // draft C: the hero melts into the page
    // v2.17.2: the standard head row. A custom [head] is laid over an invisible copy, so section heroes are exactly the same height.
    final Widget std = Row(children: [
                        if (thumbPhotos != null)
                          Flexible(
                              child: Container(
                                  key: const Key('hero_thumb'),
                                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(Radii.m), border: Border.all(color: color.withValues(alpha: 0.8), width: 2)),
                                  child: PhotoThumb(thumbPhotos!, 0, size: 52)))
                        else if (thumb != null)
                          InkWell(
                              key: const Key('hero_thumb'),
                              onTap: onThumb,
                              borderRadius: BorderRadius.circular(Radii.m),
                              child: Container(
                                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(Radii.m), border: Border.all(color: color.withValues(alpha: 0.8), width: 2)),
                                  child: ClipRRect(borderRadius: BorderRadius.circular(Radii.m - 2), child: Image(image: thumb!, width: 56, height: 56, fit: BoxFit.cover))))
                        else if (mark != null)
                          mark!
                        else
                          Container(padding: const EdgeInsets.all(9), decoration: BoxDecoration(color: Colors.black38, shape: BoxShape.circle, border: Border.all(color: color.withValues(alpha: 0.7))), child: Icon(icon, color: fg, size: 22)),
                        const SizedBox(width: Space.m),
                        Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          if (eyebrow != null) Text(eyebrow!.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg.withValues(alpha: 0.75), fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
                          Text(title, maxLines: section ? 1 : 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: fg, fontSize: 22, fontWeight: FontWeight.w900, height: 1.15, letterSpacing: -0.3)),
                          // Blurb always takes exactly 2 lines so every hero has the same height (no jump between tabs).
                          if (subtitle != null && section) SizedBox(height: MediaQuery.textScalerOf(c).scale(13) * 1.3 * 2, child: Text(subtitle!, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg.withValues(alpha: 0.82), fontSize: 13, height: 1.3)))
                          else if (subtitle != null) Text(subtitle!, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg.withValues(alpha: 0.82), fontSize: 13)),
                        ])),
                        for (final a in actions) Padding(padding: const EdgeInsets.only(left: Space.xs), child: a),
                      ]);
    return Appear(0,
        child: Padding(
            padding: banner ? const EdgeInsets.only(bottom: Space.s) : const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.s),
            child: Material(
                key: heroKey ?? Key('hero_$title'),
                borderRadius: merged ? BorderRadius.zero : banner ? const BorderRadius.vertical(bottom: Radius.circular(Radii.hero)) : BorderRadius.circular(Radii.hero),
                color: merged ? Colors.transparent : null,
                clipBehavior: Clip.antiAlias,
                elevation: banner ? 0 : 6,
                shadowColor: color.withValues(alpha: 0.45),
                child: InkWell(onTap: onTap, child: Container(
                    decoration: BoxDecoration(
                        image: image == null ? null : DecorationImage(image: image!, fit: BoxFit.cover, colorFilter: ColorFilter.mode(Colors.black.withValues(alpha: 0.62), BlendMode.darken)),
                        gradient: image != null || backdrop != null ? null : merged ? LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.lerp(color, Colors.black, 0.3)!, Color.lerp(color, Colors.black, 0.45)!.withValues(alpha: 0.0)]) : LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(color, Colors.black, 0.35)!, Color.lerp(color, const Color(0xFF101010), 0.82)!]),
                        border: merged ? null : banner ? Border(bottom: BorderSide(color: color.withValues(alpha: 0.55))) : Border.all(color: color.withValues(alpha: 0.55))),
                    padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.l),
                    child: Stack(clipBehavior: Clip.none, children: [
                      if (backdrop != null) Positioned(left: -Space.l, top: -Space.l, right: -Space.l, bottom: -Space.l, child: backdrop!),
                      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (head == null) std else if (!section) head! else Stack(children: [Visibility(visible: false, maintainSize: true, maintainAnimation: true, maintainState: true, child: std), Positioned.fill(child: head!)]),
                      // v2.18: one slim line of inline stats (number + tiny label), thin dividers, max 4.
                      if (stats.isNotEmpty) ...[
                        const SizedBox(height: Space.s),
                        HeroStatLine(stats.take(4).toList(), color: color, key: statsKey),
                      ],
                      if (bottom != null) ...[const SizedBox(height: Space.m), section && bottom is! AppSearchField ? Stack(children: [const Visibility(visible: false, maintainSize: true, maintainAnimation: true, maintainState: true, child: AppSearchField(hint: '')), Positioned.fill(child: Align(alignment: Alignment.centerLeft, child: bottom!))]) : bottom!],
                      if (quick.isNotEmpty) ...[const SizedBox(height: Space.s), HeroActions(quick, color: color)],
                    ])]))))));
  }
}
