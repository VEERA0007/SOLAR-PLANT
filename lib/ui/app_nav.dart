import 'package:flutter/material.dart';
import 'brand.dart';
import 'theme.dart';

/// One timing for everything that happens when a tab is picked, so the screen, the highlight and
/// the icon all move together.
const kTabAnim = Duration(milliseconds: 280);
const kTabCurve = Curves.easeOutCubic;

/// A tab name written on two rows when it is two words ("Appliance Analysis" becomes "Appliance" over
/// "Analysis"); a one-word name stays on one row.
String navLabelRows(String label) {
  final t = label.trim();
  final i = t.indexOf(' ');
  return i < 0 ? t : '${t.substring(0, i)}\n${t.substring(i + 1).trim()}';
}

/// One bottom tab (a Tabler line icon and its label).
class NavItem {
  final IconData icon;
  final String label;
  const NavItem(this.icon, this.label);
}

/// Keeps every tab alive (so a half-filled form is still there when you come back) but shows one at
/// a time. Switching fades the old screen out and the new one in while it drifts a few pixels in the
/// direction of the tab you picked, the same direction the bottom highlight travels.
class TabStack extends StatefulWidget {
  final int index;
  final List<Widget> children;
  const TabStack({super.key, required this.index, required this.children});

  @override
  State<TabStack> createState() => _TabStackState();
}

class _TabStackState extends State<TabStack> with SingleTickerProviderStateMixin {
  static const _drift = 28.0;
  late final AnimationController _c = AnimationController(vsync: this, duration: kTabAnim, value: 1);
  int _from = 0;
  int _dir = 1;

  @override
  void didUpdateWidget(TabStack old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) {
      _from = old.index;
      _dir = widget.index > old.index ? 1 : -1;
      if (MediaQuery.disableAnimationsOf(context)) {
        _c.value = 1;
      } else {
        _c.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _slot(int i, double t, bool moving) {
    final isTo = i == widget.index;
    final isFrom = moving && !isTo && i == _from;
    final o = isTo ? t : (isFrom ? 1 - t : 0.0);
    final dx = isTo ? _dir * (1 - t) * _drift : (isFrom ? -_dir * t * _drift : 0.0);
    return Offstage(
      key: ValueKey(i),
      offstage: !(isTo || isFrom),
      child: IgnorePointer(
        ignoring: !isTo,
        child: Opacity(
          opacity: o.clamp(0.0, 1.0),
          child: Transform.translate(offset: Offset(dx, 0), child: widget.children[i]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = kTabCurve.transform(_c.value);
        final moving = _c.value < 1;
        return Stack(children: [for (var i = 0; i < widget.children.length; i++) _slot(i, t, moving)]);
      },
    );
  }
}

/// Floating bottom bar, in the style of a payments app: a rounded capsule with a yellow-to-green
/// edge that sits a fixed distance above the bottom of the screen. The middle tab is a round yellow
/// button; the other tabs are line icons, and the tab you are on gets a soft grey highlight, an orange
/// icon and an orange label. The highlight slides between tabs.
///
/// Every tab, the round button included, is built on the same two lines: the icons (and the middle of the
/// round button) sit on one line, and every label starts on the line below.
class AppNavBar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onTap;
  final List<NavItem> items;
  const AppNavBar({super.key, required this.index, required this.onTap, required this.items});

  /// Height of the capsule, the gap between it and the screen edges, and the width of its coloured edge.
  static const height = 74.0;
  static const sideGap = 12.0;
  static const bottomGap = 12.0;
  static const edge = 2.0;
  static const centreSlotW = 68.0;
  static const centreSize = 38.0;
  static const pillH = 64.0;
  static const _icon = 25.0;
  // the line the icons sit on: its middle is the middle of every icon and of the round button
  static const topPad = 5.0;
  static const iconRowH = 38.0;
  static const _labelGap = 0.0;
  // room for two lines of label, so a two-word name (Appliance / Analysis) sits on two rows
  static const _labelH = 27.0;

  /// The tab that becomes the round button: the middle one when there is an odd number of tabs.
  static int? centreOf(int count) => count >= 3 && count.isOdd ? count ~/ 2 : null;

  /// Width of an ordinary tab's slot for a bar [inner] pixels wide.
  static double slotWidth(double inner, int count) {
    final c = centreOf(count);
    return c == null ? inner / count : (inner - centreSlotW) / (count - 1);
  }

  /// Width of the highlight behind the picked tab.
  static double pillWidth(double slot) => (slot - 6).clamp(40.0, 88.0).toDouble();

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final centre = centreOf(items.length);
    final radius = (height + edge * 2) / 2;
    return Padding(
      padding: EdgeInsets.fromLTRB(sideGap, 6, sideGap, bottomGap + bottom),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              gradient: const LinearGradient(colors: [kBrandYellow, kBrandGreen]),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: dark ? .45 : .16), blurRadius: 18, offset: const Offset(0, 6))],
            ),
            child: Padding(
              padding: const EdgeInsets.all(edge),
              child: Container(
                height: height,
                decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(radius - edge)),
                child: LayoutBuilder(builder: (context, box) {
                  final slot = slotWidth(box.maxWidth, items.length);
                  final fs = (slot / 8.4).clamp(9.5, 12.0).toDouble();
                  final lefts = <double>[];
                  var x = 0.0;
                  for (var i = 0; i < items.length; i++) {
                    lefts.add(x);
                    x += i == centre ? centreSlotW : slot;
                  }
                  final pw = pillWidth(slot);
                  final onCentre = index == centre;
                  final pillLeft = lefts[index.clamp(0, items.length - 1)] + (slot - pw) / 2;
                  return Stack(children: [
                    AnimatedPositioned(
                      duration: kTabAnim,
                      curve: kTabCurve,
                      left: pillLeft,
                      top: (height - pillH) / 2,
                      width: pw,
                      height: pillH,
                      child: AnimatedOpacity(
                        duration: kTabAnim,
                        opacity: onCentre ? 0 : 1,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: dark ? Colors.white.withValues(alpha: .10) : const Color(0xFFF1F1F1),
                            borderRadius: BorderRadius.circular(pillH / 2),
                          ),
                        ),
                      ),
                    ),
                    for (var i = 0; i < items.length; i++)
                      Positioned(
                        left: lefts[i],
                        top: 0,
                        bottom: 0,
                        width: i == centre ? centreSlotW : slot,
                        child: i == centre
                            ? _CentreItem(item: items[i], selected: i == index, fontSize: fs, onTap: () => onTap(i))
                            : _Item(item: items[i], selected: i == index, fontSize: fs, dark: dark, onTap: () => onTap(i)),
                      ),
                  ]);
                }),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The round yellow button in the middle. The tab you are on gets an orange ring and grows a little.
/// It sits on the same icon line as the other tabs, with its label on the same label line.
class _CentreItem extends StatelessWidget {
  final NavItem item;
  final bool selected;
  final double fontSize;
  final VoidCallback onTap;
  const _CentreItem({required this.item, required this.selected, required this.fontSize, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      child: Tooltip(
        message: item.label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Column(children: [
            const SizedBox(height: AppNavBar.topPad),
            SizedBox(
              height: AppNavBar.iconRowH,
              child: Center(
                child: AnimatedScale(
                  scale: selected ? 1.07 : 1,
                  duration: kTabAnim,
                  curve: kTabCurve,
                  child: AnimatedContainer(
                    duration: kTabAnim,
                    curve: kTabCurve,
                    width: AppNavBar.centreSize,
                    height: AppNavBar.centreSize,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [kBrandYellowSoft, kBrandYellow]),
                      border: Border.all(color: selected ? brandOrange(dark) : Colors.transparent, width: 2.5),
                      boxShadow: [BoxShadow(color: kBrandYellow.withValues(alpha: .45), blurRadius: 8, offset: const Offset(0, 2))],
                    ),
                    child: Icon(item.icon, size: 21, color: kBrandInk),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppNavBar._labelGap),
            _NavLabel(label: item.label, selected: selected, fontSize: fontSize, dark: dark),
          ]),
        ),
      ),
    );
  }
}

/// A tab name under its icon: always the same box, so one row and two rows start on the same line.
class _NavLabel extends StatelessWidget {
  final String label;
  final bool selected;
  final double fontSize;
  final bool dark;
  const _NavLabel({required this.label, required this.selected, required this.fontSize, required this.dark});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final idle = cs.onSurface.withValues(alpha: .82);
    final orange = brandOrange(dark);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: SizedBox(
        height: AppNavBar._labelH,
        child: Align(
          alignment: Alignment.topCenter,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 220),
              // Built on the ambient style so the app's font carries through the animation.
              style: DefaultTextStyle.of(context).style.copyWith(fontSize: fontSize, height: 1.1, fontWeight: selected ? FontWeight.w800 : FontWeight.w600, color: selected ? orange : idle),
              textAlign: TextAlign.center,
              // A name of two words goes on two rows: "Appliance" over "Analysis".
              child: Text(navLabelRows(label), maxLines: 2, textAlign: TextAlign.center, textScaler: TextScaler.noScaling),
            ),
          ),
        ),
      ),
    );
  }
}

class _Item extends StatelessWidget {
  final NavItem item;
  final bool selected;
  final double fontSize;
  final bool dark;
  final VoidCallback onTap;
  const _Item({required this.item, required this.selected, required this.fontSize, required this.dark, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final idle = cs.onSurface.withValues(alpha: .82);
    final orange = brandOrange(dark);
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppNavBar.pillH / 2),
        child: Column(children: [
          const SizedBox(height: AppNavBar.topPad),
          SizedBox(
            height: AppNavBar.iconRowH,
            child: Center(
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(end: selected ? 1 : 0),
                duration: kTabAnim,
                curve: kTabCurve,
                builder: (context, v, _) => Icon(item.icon, size: AppNavBar._icon, color: Color.lerp(idle, orange, v)),
              ),
            ),
          ),
          const SizedBox(height: AppNavBar._labelGap),
          _NavLabel(label: item.label, selected: selected, fontSize: fontSize, dark: dark),
        ]),
      ),
    );
  }
}

/// Slides the bottom bar out of the way while the keyboard is open or the page is being scrolled down,
/// and brings it back as soon as the page is scrolled up (or the keyboard closes). [child] is the bar.
class AutoHideBar extends StatelessWidget {
  final bool visible;
  final Widget child;
  const AutoHideBar({super.key, required this.visible, required this.child});

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final show = visible && !keyboard;
    return ClipRect(
      child: AnimatedAlign(
        alignment: Alignment.topCenter,
        heightFactor: show ? 1.0 : 0.0,
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : kTabAnim,
        curve: kTabCurve,
        child: child,
      ),
    );
  }
}
