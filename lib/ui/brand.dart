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

/// Dark green-black that reads on the yellow (and on the lighter greens).
const kBrandInk = Color(0xFF14301F);

Color brandOrange(bool dark) => dark ? kBrandOrangeDark : kBrandOrange;
