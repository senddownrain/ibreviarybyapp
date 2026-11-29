import 'package:flutter/material.dart';
import 'package:mybrev_flutter/novena/novena_session.dart';

/// Quiet semantic colors shared by every novena tracker and the menu badge.
/// They do not depend on the liturgical season or replace the app palette.
class NovenaColors {
  const NovenaColors(this.scheme);

  final ColorScheme scheme;

  bool get _dark => scheme.brightness == Brightness.dark;

  Color get completed =>
      _dark ? const Color(0xFF8AB795) : const Color(0xFF426D4B);
  Color get today =>
      _dark ? const Color(0xFFD5B477) : const Color(0xFFDEC28D);
  Color get missed =>
      _dark ? const Color(0xFFD99791) : const Color(0xFFA6504C);
  Color get upcoming => scheme.surfaceContainerHighest;

  Color get badge =>
      _dark ? today : const Color(0xFF8A5B19);
  Color get badgeInk =>
      _dark ? const Color(0xFF392B18) : Colors.white;

  Color fill(NovenaDayState state) => switch (state) {
    NovenaDayState.completed => completed,
    NovenaDayState.today => today,
    NovenaDayState.missed => missed,
    NovenaDayState.upcoming => upcoming,
  };

  Color ink(NovenaDayState state) => switch (state) {
    NovenaDayState.today => const Color(0xFF392B18),
    NovenaDayState.completed || NovenaDayState.missed =>
      _dark ? const Color(0xFF20251F) : Colors.white,
    NovenaDayState.upcoming => scheme.onSurfaceVariant,
  };
}
