import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Clean editorial Atölye Kâğıdı card surface.
/// Single elevation level: crisp 1px hairline border, zero drop shadows.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = const BorderRadius.all(Radius.circular(18)),
    this.color,
    this.borderColor,
  });

  final Widget child;
  final EdgeInsets padding;
  final BorderRadius radius;
  final Color? color;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? colors.surface,
        borderRadius: radius,
        border: Border.all(color: borderColor ?? colors.border, width: 1),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: child,
      ),
    );
  }
}
