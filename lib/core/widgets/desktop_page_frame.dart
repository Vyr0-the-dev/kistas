import 'package:flutter/material.dart';

class DesktopPageFrame extends StatelessWidget {
  const DesktopPageFrame({
    super.key,
    required this.child,
    this.maxWidth = 1120,
    this.desktopHorizontalPadding = 28,
    this.breakpoint = 900,
  });

  final Widget child;
  final double maxWidth;
  final double desktopHorizontalPadding;
  final double breakpoint;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    if (width < breakpoint) return child;
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: desktopHorizontalPadding),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: child,
        ),
      ),
    );
  }
}
