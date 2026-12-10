import 'package:flutter/material.dart';

/// The app's accent colours for the floating bottom bar and the welcome card:
/// yellow and green for the shapes, orange for "this is the one you are on".
const kBrandYellow = Color(0xFFFFC21A);
const kBrandYellowSoft = Color(0xFFFFDB5C);
const kBrandGreen = Color(0xFF1FA35B);
const kBrandOrange = Color(0xFFF2711C);
const kBrandOrangeDark = Color(0xFFFF8A3D);

/// Dark green-black that reads on the yellow (and on the lighter greens).
const kBrandInk = Color(0xFF14301F);

Color brandOrange(bool dark) => dark ? kBrandOrangeDark : kBrandOrange;
