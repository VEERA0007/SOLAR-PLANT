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

/// One bottom tab (a Tabler line icon and its label). [ring] marks the round tab (Estimator): it gets a ring
/// round its icon while it is picked.
class NavItem {
  final IconData icon;
  final String label;
  final bool ring;
  const NavItem(this.icon, this.label, {this.ring = false});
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

/// Floating bottom bar: a slim rounded capsule with a yellow-to-green edge that sits a fixed distance above the
/// bottom of the screen. Every tab is a line icon of the same size with its name under it; the tab you are on turns
/// orange (icon and name). The round Estimator tab gets a ring when it is picked: an orange-to-yellow circle round
/// its icon, with the icon in yellow and no fill.
///
/// Every tab, the round one included, is built on the same two lines: the icons sit on one line, and every
/// name starts on the line below, whether it takes one row or two ("Appliance" over "Analysis").
class AppNavBar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onTap;
  final List<NavItem> items;
  const AppNavBar({super.key, required this.index, required this.onTap, required this.items});

  /// Height of the capsule, the gap between it and the screen edges, and the width of its coloured edge.
  static const height = 56.0;
  static const sideGap = 18.0;
  static const narrowSideGap = 14.0; // phones narrower than 380 px
  static const bottomGap = 12.0;
  static const edge = 1.8;
  static const maxWidth = 380.0;
  static const iconSize = 20.0;
  static const ringSize = 32.0;
  static const ringBorder = 2.0;
  // the line the icons sit on: its middle is the middle of every icon and of the ring
  static const topPad = 2.0;
  static const iconRowH = ringSize;
  // room for two rows of name, so a two-word name sits on two rows and still starts on the same line
  static const labelH = 20.0;

  /// The yellow-to-green edge of the capsule.
  static const rim = [kBrandYellow, Color(0xFF84CC16), kBrandGreen];

  /// The ring round the picked Estimator icon.
  static const ringColors = [Color(0xFFF97316), Color(0xFFF59E0B), Color(0xFFFACC15)];

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final w = MediaQuery.sizeOf(context).width;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final gap = w < 380 ? narrowSideGap : sideGap;
    final radius = (height + edge * 2) / 2;
    return Padding(
      padding: EdgeInsets.fromLTRB(gap, 6, gap, bottomGap + bottom),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: maxWidth),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              gradient: const LinearGradient(colors: rim),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: dark ? .46 : .11), blurRadius: 18, offset: const Offset(0, 6))],
            ),
            child: Padding(
              padding: const EdgeInsets.all(edge),
              child: Container(
                height: height,
                decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(radius - edge)),
                child: LayoutBuilder(builder: (context, box) {
                  final slot = (box.maxWidth - 12) / items.length;
                  final fs = (slot / 8.2).clamp(8.5, 10.0).toDouble();
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Row(children: [
                      for (var i = 0; i < items.length; i++)
                        Expanded(child: _Item(item: items[i], selected: i == index, fontSize: fs, dark: dark, onTap: () => onTap(i))),
                    ]),
                  );
                }),
              ),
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

  Widget _icon(Color idle, Color orange) {
    if (!item.ring) {
      return TweenAnimationBuilder<double>(
        tween: Tween<double>(end: selected ? 1 : 0),
        duration: kTabAnim,
        curve: kTabCurve,
        builder: (context, v, _) => Icon(item.icon, size: AppNavBar.iconSize, color: Color.lerp(idle, orange, v)),
      );
    }
    // the round tab: a ring only while it is picked (orange running into yellow, no fill), the icon turns yellow
    return AnimatedContainer(
      duration: kTabAnim,
      curve: kTabCurve,
      width: AppNavBar.ringSize,
      height: AppNavBar.ringSize,
      padding: EdgeInsets.all(selected ? AppNavBar.ringBorder : 0),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: selected ? const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: AppNavBar.ringColors) : null,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(shape: BoxShape.circle, color: selected ? C.card : Colors.transparent),
        child: Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(end: selected ? 1 : 0),
            duration: kTabAnim,
            curve: kTabCurve,
            builder: (context, v, _) => Icon(item.icon, size: AppNavBar.iconSize, color: Color.lerp(idle, kBrandYellow, v)),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final idle = Theme.of(context).colorScheme.onSurface.withValues(alpha: .82);
    final orange = brandOrange(dark);
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppNavBar.height / 2),
        child: Column(children: [
          const SizedBox(height: AppNavBar.topPad),
          SizedBox(height: AppNavBar.iconRowH, child: Center(child: _icon(idle, orange))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: SizedBox(
              height: AppNavBar.labelH,
              child: Align(
                alignment: Alignment.topCenter,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 220),
                    // Built on the ambient style so the app's font carries through the animation.
                    style: DefaultTextStyle.of(context).style.copyWith(
                          fontSize: fontSize,
                          height: 1.05,
                          letterSpacing: -.1,
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                          color: selected ? orange : idle,
                        ),
                    textAlign: TextAlign.center,
                    // A name of two words goes on two rows: "Appliance" over "Analysis".
                    child: Text(navLabelRows(item.label), maxLines: 2, textAlign: TextAlign.center, textScaler: TextScaler.noScaling),
                  ),
                ),
              ),
            ),
          ),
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
