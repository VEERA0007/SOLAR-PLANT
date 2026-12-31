import 'package:flutter/material.dart';

/// The colours of the ring round the profile photo on the welcome card.
const Color kOnlineGreen = Color(0xFF22C55E);
const Color kOfflineRed = Color(0xFFEF4444);

/// A ring drawn just outside the profile photo: green while the employee is checked in (online), red when
/// not checked in or after check-out (offline).
///
/// The ring is painted outside the photo's own box and takes no room, so the welcome card keeps exactly the same
/// layout and the photo keeps its size. A thin white line round the ring keeps it clear on the orange, blue and
/// green looks of the card.
class OnlineRing extends StatelessWidget {
  final bool online;
  final Widget child;
  const OnlineRing({super.key, required this.online, required this.child});

  static const double gap = 2.5; // between the photo and the ring
  static const double width = 3.5; // the coloured ring
  static const double halo = 1.5; // the white line outside it

  @override
  Widget build(BuildContext context) {
    final color = online ? kOnlineGreen : kOfflineRed;
    const reach = gap + width + halo;
    return Semantics(
      label: online ? 'Online. Checked in.' : 'Offline. Not checked in.',
      child: Stack(clipBehavior: Clip.none, children: [
        child,
        Positioned(
          left: -reach,
          top: -reach,
          right: -reach,
          bottom: -reach,
          child: IgnorePointer(
            child: DecoratedBox(
              key: ValueKey(online ? 'online-ring-green' : 'online-ring-red'),
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white.withValues(alpha: .92), width: halo)),
              child: Padding(
                padding: const EdgeInsets.all(halo),
                child: DecoratedBox(
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: color, width: width)),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
