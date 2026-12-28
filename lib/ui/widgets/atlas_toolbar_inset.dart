import 'package:flutter/widgets.dart';

/// Space occupied by the Atlas bar inside the page's safe area. Only foreground
/// content consumes this, so artwork can still fill the whole viewport.
class AtlasToolbarInset extends InheritedWidget {
  const AtlasToolbarInset({
    super.key,
    required this.height,
    required super.child,
  });

  final double? height;

  static double? heightOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AtlasToolbarInset>()?.height;

  static double? contentTop(BuildContext context) {
    final bar = heightOf(context);
    return bar == null ? null : bar + 8;
  }

  @override
  bool updateShouldNotify(AtlasToolbarInset oldWidget) =>
      height != oldWidget.height;
}
