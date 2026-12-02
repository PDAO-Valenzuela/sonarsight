import 'package:flutter/material.dart';

/// Scrolls only when the child is taller than the viewport.
///
/// When content already fits, overscroll is locked so the page does not
/// bounce or feel "scrolly". Keyboard open / text growth remeasures.
class FitOrScroll extends StatefulWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final ScrollController? controller;

  const FitOrScroll({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.controller,
  });

  @override
  State<FitOrScroll> createState() => _FitOrScrollState();
}

class _FitOrScrollState extends State<FitOrScroll> {
  final _contentKey = GlobalKey();
  bool _overflows = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void didUpdateWidget(FitOrScroll oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  void _measure() {
    if (!mounted) return;
    final contentBox =
        _contentKey.currentContext?.findRenderObject() as RenderBox?;
    final viewportBox = context.findRenderObject() as RenderBox?;
    if (contentBox == null ||
        viewportBox == null ||
        !contentBox.hasSize ||
        !viewportBox.hasSize) {
      return;
    }
    final padding = widget.padding.resolve(Directionality.of(context));
    final needed = contentBox.size.height + padding.vertical;
    final overflows = needed > viewportBox.size.height + 0.5;
    if (overflows != _overflows) {
      setState(() => _overflows = overflows);
    }
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
        return true;
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
          return SingleChildScrollView(
            controller: widget.controller,
            physics: _overflows
                ? const ClampingScrollPhysics()
                : const NeverScrollableScrollPhysics(),
            padding: widget.padding,
            child: SizeChangedLayoutNotifier(
              child: KeyedSubtree(
                key: _contentKey,
                child: widget.child,
              ),
            ),
          );
        },
      ),
    );
  }
}
