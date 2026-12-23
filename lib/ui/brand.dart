import 'package:flutter/material.dart';

/// The app's accent colours for the floating bottom bar: yellow and green for its edge,
/// orange for "this is the one you are on".
const kBrandYellow = Color(0xFFFFC21A);
const kBrandYellowSoft = Color(0xFFFFDB5C);
const kBrandGreen = Color(0xFF1FA35B);
const kBrandOrange = Color(0xFFF2711C);
const kBrandOrangeDark = Color(0xFFFF8A3D);

/// The Gensolar logo colours, sampled from the letterhead: the deep green of the lettering and the
/// yellow of the sun in the O.
const kLogoGreen = Color(0xFF00725C);
const kLogoGreenDeep = Color(0xFF004B3C);
const kLogoSun = Color(0xFFF7DA01);

/// The welcome card: the app's first design, orange running into blue (a deeper pair at night).
const kCardOrange = Color(0xFFEA580C);
const kCardBlue = Color(0xFF2563EB);
const kCardOrangeDark = Color(0xFF9A3412);
const kCardBlueDark = Color(0xFF1D4ED8);

/// The Indian flag colours for the welcome card (no white band): saffron, a notch deeper than the flag's own so the
/// white greeting stays readable, and the flag green. Deeper pair at night.
const kCardSaffron = Color(0xFFF2800F);
const kCardIndiaGreen = Color(0xFF138808);
const kCardSaffronDark = Color(0xFFB45309);
const kCardIndiaGreenDark = Color(0xFF0B5D05);

/// How many looks the welcome card has: 0 = orange into blue (the first design, the default),
/// 1 = flag colours as a plain diagonal, 2 = flag colours with a golden-lime middle, corner glow and a soft sheen.
const kCardStyles = 3;

/// Saffron to green by way of a golden lime, worked out in a hue-based colour space so the middle stays bright
/// instead of turning a dull olive.
const _kFlagMix = <Color>[
  Color(0xFFEE7C0E), Color(0xFFE48800), Color(0xFFD89400), Color(0xFFC9A000), Color(0xFFB8AA1B),
  Color(0xFF9AA200), Color(0xFF7A9900), Color(0xFF539100), Color(0xFF138808),
];

Color _night(Color c) => Color.lerp(c, const Color(0xFF000000), .32)!;

/// The base gradient of the welcome card for a look (0..2) in day or night.
LinearGradient welcomeCardGradient(int style, bool dark) {
  switch (style) {
    case 1:
      return LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: dark ? const [kCardSaffronDark, kCardIndiaGreenDark] : const [kCardSaffron, kCardIndiaGreen],
      );
    case 2:
      return LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [for (final c in _kFlagMix) dark ? _night(c) : c],
      );
    default:
      return LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: dark ? const [kCardOrangeDark, kCardBlueDark] : const [kCardOrange, kCardBlue],
      );
  }
}

/// The extra layers of look 2, drawn under the card's text: light from the top left (saffron) and the bottom
/// right (green), and a soft diagonal sheen.
class WelcomeCardGlow extends StatelessWidget {
  final bool dark;
  const WelcomeCardGlow({super.key, required this.dark});

  @override
  Widget build(BuildContext context) {
    final glowA = dark ? _night(const Color(0xFFF7931E)) : const Color(0xFFF7931E);
    final glowB = dark ? _night(const Color(0xFF0F8A06)) : const Color(0xFF0F8A06);
    return IgnorePointer(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Stack(fit: StackFit.expand, children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(center: Alignment.topLeft, radius: 1.3, colors: [glowA, glowA.withValues(alpha: 0)], stops: const [0, .62]),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(center: Alignment.bottomRight, radius: 1.3, colors: [glowB, glowB.withValues(alpha: 0)], stops: const [0, .62]),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: const Alignment(-1, -.45),
                end: const Alignment(1, .45),
                colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: dark ? .08 : .16), Colors.white.withValues(alpha: 0)],
                stops: const [.35, .5, .65],
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// The little three-way toggle on the welcome card: orange and blue, flag colours plain, flag colours with glow.
class CardStyleToggle extends StatelessWidget {
  final int style;
  final ValueChanged<int> onChanged;
  final Color ink;
  const CardStyleToggle({super.key, required this.style, required this.onChanged, required this.ink});

  static const _names = ['orange and blue', 'flag colours', 'flag colours with glow'];

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('card-style-toggle'),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: ink.withValues(alpha: .16), borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < kCardStyles; i++)
          Semantics(
            button: true,
            selected: i == style,
            label: 'Card colours: ${_names[i]}',
            child: GestureDetector(
              key: ValueKey('card-style-$i'),
              behavior: HitTestBehavior.opaque,
              onTap: () => onChanged(i),
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: welcomeCardGradient(i, false),
                    border: Border.all(color: i == style ? ink : ink.withValues(alpha: .0), width: 2),
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// Dark green-black that reads on the yellow (and on the lighter greens).
const kBrandInk = Color(0xFF14301F);

Color brandOrange(bool dark) => dark ? kBrandOrangeDark : kBrandOrange;
