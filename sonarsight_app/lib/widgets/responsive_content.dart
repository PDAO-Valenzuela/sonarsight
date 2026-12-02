import 'package:flutter/material.dart';

/// Caps wide layouts (tablet) while keeping a full-width column on phones.
///
/// [Align] without an explicit width used to give children loose constraints,
/// so onboarding text, cards, and buttons shrank to different widths.
class ResponsiveContent extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  final double minHorizontalPadding;
  final double maxHorizontalPadding;

  const ResponsiveContent({
    super.key,
    required this.child,
    this.maxWidth = 680,
    this.minHorizontalPadding = 0,
    this.maxHorizontalPadding = 24,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : maxWidth;
        final horizontal = minHorizontalPadding > 0
            ? (available * 0.05)
                .clamp(minHorizontalPadding, maxHorizontalPadding)
                .toDouble()
            : 0.0;
        final innerWidth = (available - (horizontal * 2)).clamp(0.0, maxWidth);

        return Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: horizontal),
            child: SizedBox(
              width: innerWidth,
              child: child,
            ),
          ),
        );
      },
    );
  }
}
