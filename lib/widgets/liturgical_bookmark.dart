import 'package:flutter/material.dart';

/// The notched end of the ribbon marks the liturgical colour for the day.
class LiturgicalBookmark extends StatelessWidget {
  const LiturgicalBookmark({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => ClipPath(
    clipper: const _BookmarkClipper(),
    child: SizedBox(width: 8, height: 52, child: ColoredBox(color: color)),
  );
}

class _BookmarkClipper extends CustomClipper<Path> {
  const _BookmarkClipper();

  @override
  Path getClip(Size size) => Path()
    ..lineTo(size.width, 0)
    ..lineTo(size.width, size.height)
    ..lineTo(size.width / 2, size.height - 4)
    ..lineTo(0, size.height)
    ..close();

  @override
  bool shouldReclip(_BookmarkClipper oldClipper) => false;
}
