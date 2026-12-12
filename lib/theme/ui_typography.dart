import 'package:flutter/material.dart';

/// System typography for interface controls, independent of the reader font.
abstract final class UiTypography {
  static TextStyle sectionTitle(BuildContext context) => Theme.of(context)
      .textTheme
      .titleMedium!
      .copyWith(fontSize: 20, height: 1.3, fontWeight: FontWeight.w600);

  static TextStyle title(BuildContext context) => Theme.of(
    context,
  ).textTheme.titleMedium!.copyWith(fontSize: 17, height: 1.33);

  static TextStyle pageTitle(BuildContext context) => Theme.of(context)
      .textTheme
      .headlineLarge!
      .copyWith(height: 1.18, fontWeight: FontWeight.w700);

  /// Dense controls and their headings need separate lines at large text.
  static bool usesLargeText(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(18) >= 27;

  static TextStyle body(BuildContext context) {
    final theme = Theme.of(context);
    return theme.textTheme.bodyLarge!.copyWith(
      fontSize: theme.platform == TargetPlatform.iOS ? 17 : 16,
      height: 1.5,
    );
  }

  static TextStyle metadata(BuildContext context) {
    final theme = Theme.of(context);
    return theme.textTheme.bodyMedium!.copyWith(
      fontSize: theme.platform == TargetPlatform.iOS ? 15 : 14,
      height: 1.42,
      color: theme.colorScheme.onSurfaceVariant,
    );
  }

  static TextStyle button(BuildContext context) {
    final theme = Theme.of(context);
    return theme.textTheme.labelLarge!.copyWith(
      fontSize: theme.platform == TargetPlatform.iOS ? 17 : 15,
    );
  }

  static TextStyle dockLabel(BuildContext context) => Theme.of(context)
      .textTheme
      .labelMedium!
      .copyWith(fontSize: 12, height: 1.2, fontWeight: FontWeight.w600);
}
