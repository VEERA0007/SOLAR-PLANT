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

/// The welcome card: the Indian flag colours, saffron running into green with no white band (a deeper pair at night).
/// The saffron is a notch deeper than the flag's own so the white greeting stays easy to read on it.
const kCardSaffron = Color(0xFFF2800F);
const kCardIndiaGreen = Color(0xFF138808);
const kCardSaffronDark = Color(0xFFB45309);
const kCardIndiaGreenDark = Color(0xFF0B5D05);

/// Saffron on the top left, green on the bottom right, with only a short blend between them so the middle
/// does not turn muddy.
LinearGradient welcomeCardGradient(bool dark) {
  final a = dark ? kCardSaffronDark : kCardSaffron;
  final b = dark ? kCardIndiaGreenDark : kCardIndiaGreen;
  return LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [a, a, b, b], stops: const [0, .4, .6, 1]);
}

/// Dark green-black that reads on the yellow (and on the lighter greens).
const kBrandInk = Color(0xFF14301F);

Color brandOrange(bool dark) => dark ? kBrandOrangeDark : kBrandOrange;
