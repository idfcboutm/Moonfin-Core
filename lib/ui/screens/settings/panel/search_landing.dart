part of '../settings_side_panel.dart';

/// Open a result on its real control. Long lists only mount the visible
/// sections. Walk their viewport once, stopping on input or a route change.
class _SearchLanding extends StatefulWidget {
  const _SearchLanding(this.result, this.child);
  final _SettingsSearchEntry result;
  final Widget child;

  @override
  State<_SearchLanding> createState() => _SearchLandingState();
}

class _SearchLandingState extends State<_SearchLanding> {
  bool _cancelled = false;

  @override
  void initState() {
    super.initState();
    // Let a screen's own RequestInitialFocus settle before targeting a leaf.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _cancelled) return;
      WidgetsBinding.instance.addPostFrameCallback((_) => _locate());
      WidgetsBinding.instance.scheduleFrame();
    });
  }

  void _locate([int page = 0]) {
    if (!mounted || _cancelled || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final leaf = widget.result.id.contains('.');
    ScrollPosition? scroll;
    Element? match;
    void visit(Element e) {
      if (match != null) return;
      final widgetHere = e.widget;
      if (e is StatefulElement && e.state is ScrollableState) {
        final position = (e.state as ScrollableState).position;
        if (position.axis == Axis.vertical && position.hasContentDimensions) {
          scroll ??= position;
        }
      }
      if (widgetHere is Text &&
          widgetHere.data == widget.result.title &&
          e.findAncestorWidgetOfExactType<SettingsPreviewReporter>() != null) {
        match = e;
        return;
      }
      e.visitChildren(visit);
    }

    if (leaf) context.visitChildElements(visit);
    final target = match;
    final position = scroll;
    if (target != null) {
      // A disabled ListTile wraps the title of a keyboard-driven slider
      // in an inert Focus. Walk up to its enclosing interactive control.
      var node = Focus.maybeOf(target);
      while (node != null && node is! FocusScopeNode && !node.canRequestFocus) {
        node = node.parent;
      }
      if (!PlatformDetection.useMobileUi &&
          node != null &&
          node is! FocusScopeNode &&
          node.canRequestFocus) {
        node.requestFocus();
        // Bring the whole control into view, including the track below
        // a slider's title. Allow the initial focus scroll to finish first.
        final control = node.context ?? target;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              !_cancelled &&
              control.mounted &&
              node?.hasFocus == true) {
            Scrollable.ensureVisible(control, alignment: .35);
          }
        });
        return;
      }
      if (PlatformDetection.useMobileUi) {
        Scrollable.ensureVisible(target, alignment: .35);
        return;
      }
    } else if (position != null &&
        page < 16 &&
        position.extentAfter > 1 &&
        position.viewportDimension > 0) {
      position.jumpTo(
        math.min(
          position.maxScrollExtent,
          position.pixels + position.viewportDimension * .85,
        ),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) => _locate(page + 1));
      return;
    }
    // A gated option can disappear between search and arrival. Keep the
    // parent usable and let its own focus policy choose the first control.
    if (position != null && page > 0) position.jumpTo(0);
    if (!PlatformDetection.useMobileUi) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            _cancelled ||
            ModalRoute.of(context)?.isCurrent != true) {
          return;
        }
        final scope = FocusScope.of(context);
        if (!scope.hasFocus ||
            FocusManager.instance.primaryFocus is FocusScopeNode) {
          scope.traversalDescendants.firstOrNull?.requestFocus();
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => _cancelled = true,
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent) _cancelled = true;
        return KeyEventResult.ignored;
      },
      child: widget.child,
    ),
  );
}
