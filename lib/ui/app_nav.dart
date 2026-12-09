import 'package:flutter/material.dart';

/// One timing for everything that happens when a tab is picked, so the screen, the highlight and
/// the icon all move together.
const kTabAnim = Duration(milliseconds: 280);
const kTabCurve = Curves.easeOutCubic;

/// Size of the soft highlight under the picked tab (the Material 3 proportions).
const kNavPillW = 64.0;
const kNavPillH = 32.0;

/// One bottom tab. The icon is a Material Symbols glyph; the picked tab fills it in and makes the
/// stroke a little heavier (the font is variable, so the change is a smooth morph, not a swap).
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

/// Bottom tabs. A soft tint slides under the picked tab as the screen changes, the picked icon
/// switches to its filled form, and every label is a single centred line that shrinks to fit its
/// slot, so nothing wraps or drifts out of alignment.
class AppNavBar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onTap;
  final List<NavItem> items;
  const AppNavBar({super.key, required this.index, required this.onTap, required this.items});

  static const _height = 68.0;
  static const _gap = 3.0;
  static const _labelH = 16.0;
  static const _top = (_height - (kNavPillH + _gap + _labelH)) / 2;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: Theme.of(context).navigationBarTheme.backgroundColor ?? cs.surfaceContainer,
      elevation: 0,
      child: DecoratedBox(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: cs.outlineVariant.withValues(alpha: .6)))),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: _height,
            child: LayoutBuilder(builder: (context, box) {
              final slot = box.maxWidth / items.length;
              final fs = (slot / 9.6).clamp(8.8, 12.5).toDouble();
              return Stack(children: [
                AnimatedPositioned(
                  duration: kTabAnim,
                  curve: kTabCurve,
                  left: slot * index + (slot - kNavPillW) / 2,
                  top: _top,
                  width: kNavPillW,
                  height: kNavPillH,
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: cs.primary.withValues(alpha: .13), borderRadius: BorderRadius.circular(16)),
                  ),
                ),
                Row(children: [
                  for (var i = 0; i < items.length; i++)
                    Expanded(child: _Item(item: items[i], selected: i == index, fontSize: fs, onTap: () => onTap(i))),
                ]),
              ]);
            }),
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
  final VoidCallback onTap;
  const _Item({required this.item, required this.selected, required this.fontSize, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = selected ? cs.primary : cs.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          SizedBox(
            width: kNavPillW,
            height: kNavPillH,
            child: Center(
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(end: selected ? 1 : 0),
                duration: kTabAnim,
                curve: kTabCurve,
                builder: (context, v, _) => Icon(
                  item.icon,
                  size: 26,
                  fill: v,
                  weight: 400 + 100 * v,
                  opticalSize: 24,
                  color: Color.lerp(cs.onSurfaceVariant, cs.primary, v),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppNavBar._gap),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: SizedBox(
              height: AppNavBar._labelH,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 220),
                  // Built on the ambient style so the app's font carries through the animation.
                  style: DefaultTextStyle.of(context).style.copyWith(fontSize: fontSize, fontWeight: selected ? FontWeight.w800 : FontWeight.w600, color: color),
                  child: Text(item.label, maxLines: 1, textScaler: TextScaler.noScaling),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
