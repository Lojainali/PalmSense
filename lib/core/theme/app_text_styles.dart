import 'package:flutter/material.dart';

class AppTextStyles {
  AppTextStyles._();

  static const String fontFamily = 'Roboto';

  static TextStyle heading(BuildContext context, {double size = 22}) {
    final colors = Theme.of(context).colorScheme;
    return TextStyle(
      fontSize: size,
      fontWeight: FontWeight.w700,
      color: colors.onSurface,
      height: 1.25,
    );
  }

  static TextStyle body(BuildContext context, {double size = 14}) {
    final colors = Theme.of(context).colorScheme;
    return TextStyle(
      fontSize: size,
      fontWeight: FontWeight.w400,
      color: colors.onSurface,
      height: 1.4,
    );
  }

  static TextStyle caption(BuildContext context, {double size = 12}) {
    final colors = Theme.of(context).colorScheme;
    return TextStyle(
      fontSize: size,
      fontWeight: FontWeight.w500,
      color: colors.onSurfaceVariant,
      height: 1.3,
    );
  }

  static TextStyle label(BuildContext context, {double size = 12}) {
    final colors = Theme.of(context).colorScheme;
    return TextStyle(
      fontSize: size,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.6,
      color: colors.onSurfaceVariant,
    );
  }
}
