import 'package:custom_tv_text_field/custom_tv_text_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:moonfin_design/moonfin_design.dart';
import 'package:server_core/server_core.dart';

import '../../../../l10n/app_localizations.dart';
import '../../../../util/focus/dpad_keys.dart';
import '../../../../util/platform_detection.dart';
import '../../../navigation/destinations.dart';
import '../admin_draft.dart';
import '../admin_nav.dart';
import '../admin_shell_screen.dart';
import '../widgets/admin_settings_search.dart';
import '../widgets/admin_unsaved_bar.dart';
import 'tv_admin_dialog.dart';

class TvAdminShell extends StatefulWidget {
  const TvAdminShell({super.key, required this.page, required this.child});
  final AdminPage? page;
  final Widget child;
  @override
  State<TvAdminShell> createState() => _TvAdminShellState();
}

class _TvAdminShellState extends State<TvAdminShell> {
  final _menu = FocusNode(debugLabel: 'Admin menu');
  FocusNode? _lastContent;
  final _actions = FocusScopeNode(debugLabel: 'Admin changes');
  final _content = FocusScopeNode(debugLabel: 'Admin content');
  final _header = FocusScopeNode(debugLabel: 'Admin toolbar');
  final _frame = GlobalKey();
  final _focus = ValueNotifier<Rect?>(null);
  bool _queued = false;
  bool _modal = false;
  NavigatorState? get _navigator => AdminShellScreen.navigatorKey.currentState;
  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_guardRemoteKey);
    FocusManager.instance.addListener(_scheduleRing);
    CustomTVTextField.isKeyboardVisibleNotifier.addListener(_scheduleRing);
    _scheduleRing();
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_guardRemoteKey);
    FocusManager.instance.removeListener(_scheduleRing);
    CustomTVTextField.isKeyboardVisibleNotifier.removeListener(_scheduleRing);
    _menu.dispose();
    _header.dispose();
    _content.dispose();
    _actions.dispose();
    _focus.dispose();
    AdminSettingAnchor.pending.value = null;
    super.dispose();
  }

  // Only intercept events inside this TV navigator. Let the app's Android
  // Back handler close the keyboard and suppress the following platform pop.
  // If the focused keyboard hides itself first, the app sees no keyboard
  // and Back also pops the underlying form.
  KeyEventResult _guardRemoteKey(KeyEvent event) {
    final key = event.logicalKey;
    final keyboard = CustomTVTextField.isKeyboardVisibleNotifier.value;
    final androidBack =
        keyboard &&
        key == LogicalKeyboardKey.goBack &&
        PlatformDetection.isAndroid &&
        event is KeyDownEvent;
    // Holding OK must never confirm the action that just opened.
    final repeat =
        event is KeyRepeatEvent &&
        (key.isBackKey ||
            (!keyboard && (key.isSelectKey || key.isContextMenuKey)));
    if (!androidBack && !repeat) return KeyEventResult.ignored;
    final active = FocusManager.instance.primaryFocus?.context;
    return active?.mounted == true &&
            active!.findAncestorStateOfType<_TvAdminShellState>() == this
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  // Fields nested inside a decorator can be registered after the switches
  // below them. Enter a page in visual reading order, independent of depth.
  FocusNode? _firstControl(FocusScopeNode scope) {
    FocusNode? target;
    for (final n in scope.traversalDescendants) {
      if (n is FocusScopeNode ||
          n.skipTraversal ||
          !n.canRequestFocus ||
          n.context?.mounted != true ||
          n.rect.isEmpty ||
          !n.rect.isFinite) {
        continue;
      }
      // Respect the field's preferred entry point even when the toolbar
      // already owned focus while the page was loading (e.g. Devices).
      if (n.context!.findAncestorWidgetOfExactType<InkWell>()?.autofocus ==
          true) {
        return n;
      }
      if (target == null ||
          n.rect.top < target.rect.top ||
          (n.rect.top == target.rect.top && n.rect.left < target.rect.left)) {
        target = n;
      }
    }
    return target;
  }

  // Draw one ring above Material controls (including dropdowns, list tiles
  // and dialogs), without rebuilding a page when a live row moves.
  void _scheduleRing() {
    if (_queued) return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      if (!mounted) return;
      if (CustomTVTextField.isKeyboardVisibleNotifier.value) {
        _focus.value = null;
        return;
      }
      final node = FocusManager.instance.primaryFocus;
      if (node is FocusScopeNode &&
          node.context?.mounted == true &&
          node.context!.findAncestorStateOfType<_TvAdminShellState>() == this) {
        final route = ModalRoute.of(node.context!);
        if (route?.isCurrent == true) {
          if (route is PopupRoute) {
            node.traversalDescendants
                .where((n) => n is! FocusScopeNode && !n.skipTraversal)
                .firstOrNull
                ?.requestFocus();
          } else if (widget.page?.route == Destinations.admin) {
            _menu.requestFocus();
          } else {
            final first = _firstControl(node);
            (first ?? _menu).requestFocus();
          }
        }
      }
      final box = node?.context?.findRenderObject();
      final frame = _frame.currentContext?.findRenderObject();
      if (frame is! RenderBox ||
          box is! RenderBox ||
          !box.attached ||
          !box.hasSize ||
          node is FocusScopeNode ||
          box.size.isEmpty ||
          node?.context?.findAncestorStateOfType<_TvAdminShellState>() !=
              this) {
        _focus.value = null;
        return;
      }
      if (_content.hasFocus &&
          node?.context != null &&
          ModalRoute.of(node!.context!) is PageRoute) {
        _lastContent = node;
      }
      final rect = MatrixUtils.transformRect(
        box.getTransformTo(frame),
        Offset.zero & box.size,
      );
      _focus.value = rect.isFinite && rect.height < frame.size.height * .95
          ? rect.intersect(Offset.zero & frame.size).deflate(1.5)
          : null;
    });
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else if (GoRouterState.of(context).uri.path != Destinations.admin) {
      context.go(Destinations.admin);
    } else {
      context.go(Destinations.home);
    }
  }

  Future<void> _open({bool search = false}) async {
    if (_modal || CustomTVTextField.isKeyboardVisibleNotifier.value) return;
    _modal = true;
    final previous = FocusManager.instance.primaryFocus;
    final destination = await showAdminDialog<AdminPage>(
      context: context,
      builder: (_) => _SectionDialog(selected: widget.page, search: search),
    );
    _modal = false;
    if (!mounted) return;
    if (destination == null ||
        destination.route == GoRouterState.of(context).uri.path) {
      if (previous?.context?.mounted == true && previous!.canRequestFocus) {
        previous.requestFocus();
      }
      return;
    }
    if (!await confirmAdminLeave(context, GoRouterState.of(context)) ||
        !mounted) {
      AdminSettingAnchor.pending.value = null;
      return;
    }
    // Keep at most one section over the dashboard. Pushed details retain
    // their own scroll controller and focus history until Back.
    if (destination.route == Destinations.admin) {
      context.go(Destinations.admin);
    } else if (GoRouterState.of(context).uri.path == Destinations.admin) {
      context.push(destination.route);
    } else {
      context.pushReplacement(destination.route);
    }
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (!event.isActionable ||
        CustomTVTextField.isKeyboardVisibleNotifier.value) {
      return KeyEventResult.ignored;
    }
    final k = event.logicalKey;
    final active = FocusManager.instance.primaryFocus;
    final route = active?.context == null
        ? null
        : ModalRoute.of(active!.context!);
    final popup = route is PopupRoute;
    if (k.isContextMenuKey && event is KeyDownEvent) {
      if (_modal) {
        _navigator?.maybePop();
      } else if (!popup) {
        _open();
      }
      return KeyEventResult.handled;
    }
    if (k.isBackKey && event is KeyDownEvent) {
      // Android follows its hardware Back with a platform popRoute. Let the
      // nested navigator consume that single pop, including for dialogs.
      if (k == LogicalKeyboardKey.goBack && PlatformDetection.isAndroid) {
        return KeyEventResult.ignored;
      }
      if (popup) {
        _navigator?.maybePop();
      } else {
        _back();
      }
      return KeyEventResult.handled;
    }
    if (active == null) return KeyEventResult.ignored;
    if (k.isDirectional && !popup) {
      if ((_header.hasFocus && k.isDownKey) ||
          (_actions.hasFocus && k.isUpKey)) {
        final last = _lastContent;
        final nodes = _content.traversalDescendants.where(
          (n) => n is! FocusScopeNode && !n.skipTraversal && n.canRequestFocus,
        );
        FocusNode? target;
        if (last != null && nodes.contains(last)) {
          target = last;
        } else if (widget.page?.route != Destinations.admin) {
          target = _firstControl(_content);
        } else {
          // Enter the column under the pressed toolbar key. In particular,
          // Down from Administration should reach the first playing session.
          final origin = active.rect.bottomCenter;
          double best = double.infinity;
          for (final node in nodes) {
            final rect = node.rect;
            if (rect.isEmpty || !rect.isFinite) continue;
            final dx = origin.dx.clamp(rect.left, rect.right) - origin.dx;
            final dy = rect.top - origin.dy;
            final score = dx * dx + dy * dy;
            if (score < best) {
              best = score;
              target = node;
            }
          }
        }
        target?.requestFocus();
        if (target?.context case final ctx?) {
          Scrollable.ensureVisible(
            ctx,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          );
        }
        return KeyEventResult.handled;
      }
      if (_content.hasFocus && (k.isUpKey || k.isDownKey)) {
        if (!active.focusInDirection(
          k.isUpKey ? TraversalDirection.up : TraversalDirection.down,
        )) {
          final ctx = active.context;
          final position = ctx == null
              ? null
              : Scrollable.maybeOf(ctx, axis: Axis.vertical)?.position;
          if (position != null &&
              (k.isDownKey ? position.extentAfter : position.extentBefore) >
                  1) {
            final target =
                position.pixels +
                (k.isUpKey ? -1 : 1) * position.viewportDimension * .55;
            position.animateTo(
              target.clamp(position.minScrollExtent, position.maxScrollExtent),
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOut,
            );
          } else if (k.isUpKey) {
            _menu.requestFocus();
          } else {
            _actions.traversalDescendants
                .where((n) => n is! FocusScopeNode && !n.skipTraversal)
                .firstOrNull
                ?.requestFocus();
          }
        }
        return KeyEventResult.handled;
      }
    }
    if (active is FocusScopeNode && (k.isDirectional || isActivateKey(event))) {
      if (!active.nextFocus() && !popup) _menu.requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final l = AppLocalizations.of(context);
    final page = widget.page;
    final size = MediaQuery.sizeOf(context);
    final scale = (size.width / 1120).clamp(1.0, 2.5);
    final logical = size / scale;
    final header = FocusScope(
      node: _header,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
        child: Row(
          children: [
            FilledButton.tonalIcon(
              focusNode: _menu,
              autofocus: true,
              onPressed: _open,
              icon: const Icon(Icons.menu_rounded),
              label: Text(l.tvAdministration),
            ),
            const SizedBox(width: 20),
            if (page != null &&
                page.title(l) != adminGroupOf(page).title(l)) ...[
              Text(
                adminGroupOf(page).title(l),
                style: theme.textTheme.titleMedium?.copyWith(
                  color: c.onSurfaceVariant,
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(Icons.chevron_right, size: 19),
              ),
            ],
            Expanded(
              child: Text(
                page?.title(l) ?? l.tvAdminMenu,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (logical.width > 1000)
              Text(
                l.tvAdminNavHint,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: c.onSurfaceVariant,
                ),
              ),
            const SizedBox(width: 8),
            IconButton(
              onPressed: () => _open(search: true),
              icon: const Icon(Icons.search),
              tooltip: l.search,
            ),
            const SizedBox(width: 8),
            IconButton(
              onPressed: _back,
              icon: const Icon(Icons.arrow_back_rounded),
              tooltip: l.back,
            ),
          ],
        ),
      ),
    );
    _scheduleRing();
    return FittedBox(
      fit: BoxFit.contain,
      child: SizedBox.fromSize(
        size: logical,
        child: MediaQuery(
          // A traditional Flutter Slider consumes all four arrows. TV users
          // need Up/Down to leave it, including in the nested dialog navigator.
          data: MediaQuery.of(
            context,
          ).copyWith(size: logical, navigationMode: NavigationMode.directional),
          child: Focus(
            canRequestFocus: false,
            onKeyEvent: _key,
            child: Shortcuts(
              shortcuts: const {
                SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
              },
              child: NotificationListener<SizeChangedLayoutNotification>(
                onNotification: (_) {
                  _scheduleRing();
                  return false;
                },
                child: NotificationListener<ScrollNotification>(
                  onNotification: (_) {
                    _scheduleRing();
                    return false;
                  },
                  child: Stack(
                    key: _frame,
                    fit: StackFit.expand,
                    children: [
                      Scaffold(
                        body: SafeArea(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              header,
                              Divider(
                                height: 1,
                                color: c.outlineVariant.withValues(alpha: .5),
                              ),
                              Expanded(
                                child: FocusScope(
                                  node: _content,
                                  child: widget.child,
                                ),
                              ),
                              FocusScope(
                                node: _actions,
                                child: const AdminUnsavedBar(),
                              ),
                            ],
                          ),
                        ),
                      ),
                      IgnorePointer(
                        child: ValueListenableBuilder<Rect?>(
                          valueListenable: _focus,
                          builder: (_, rect, _) => Stack(
                            children: [
                              if (rect != null && !rect.isEmpty)
                                Positioned.fromRect(
                                  rect: rect,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      border: Border.all(
                                        width: 2.5,
                                        color: c.onSurface,
                                      ),
                                      borderRadius: AppRadius.circular(12),
                                      boxShadow: [
                                        BoxShadow(
                                          color: c.primary.withValues(
                                            alpha: .14,
                                          ),
                                          blurRadius: 10,
                                          blurStyle: BlurStyle.outer,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionDialog extends StatefulWidget {
  const _SectionDialog({required this.selected, required this.search});
  final AdminPage? selected;
  final bool search;
  @override
  State<_SectionDialog> createState() => _SectionDialogState();
}

class _SectionDialogState extends State<_SectionDialog> {
  late AdminGroup group = widget.selected == null
      ? adminGroups.first
      : adminGroupOf(widget.selected!);
  final _groupNodes = {for (final g in adminGroups) g: FocusNode()};
  final _pages = FocusScopeNode();
  final _groups = FocusScopeNode();
  @override
  void dispose() {
    for (final n in _groupNodes.values) {
      n.dispose();
    }
    _groups.dispose();
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = AppLocalizations.of(context);
    final c = theme.colorScheme;
    final pages = group.pagesOn(ServerType.jellyfin);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 52, vertical: 30),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 840,
        height: 500,
        child: widget.search
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: AdminSettingsSearch(
                  expandResults: true,
                  onSelected: (page) => Navigator.pop(context, page),
                ),
              )
            : Row(
                children: [
                  SizedBox(
                    width: 252,
                    child: Material(
                      color: c.surfaceContainerHigh,
                      child: FocusScope(
                        node: _groups,
                        onKeyEvent: (_, event) {
                          if (event.isActionable &&
                              event.logicalKey.isRightKey) {
                            _pages.traversalDescendants
                                .where(
                                  (n) =>
                                      n is! FocusScopeNode && !n.skipTraversal,
                                )
                                .firstOrNull
                                ?.requestFocus();
                            return KeyEventResult.handled;
                          }
                          return KeyEventResult.ignored;
                        },
                        child: ListView(
                          padding: const EdgeInsets.all(12),
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 6, 8, 12),
                              child: Text(
                                l.tvAdminMenu,
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            for (final g in adminGroups)
                              ListTile(
                                selectedColor: c.onSurface,
                                shape: RoundedRectangleBorder(
                                  borderRadius: AppRadius.circular(12),
                                ),
                                focusNode: _groupNodes[g],
                                minTileHeight: 48,
                                selected: g == group,
                                selectedTileColor: c.primary.withValues(
                                  alpha: .13,
                                ),
                                leading: Icon(g.icon),
                                title: Text(g.title(l)),
                                onFocusChange: (focused) {
                                  if (focused && g != group) {
                                    setState(() => group = g);
                                  }
                                },
                                onTap: () {
                                  setState(() => group = g);
                                  WidgetsBinding.instance.addPostFrameCallback((
                                    _,
                                  ) {
                                    if (mounted) {
                                      _pages.traversalDescendants.firstOrNull
                                          ?.requestFocus();
                                    }
                                  });
                                },
                              ),
                            const Divider(height: 14),
                            ListTile(
                              minTileHeight: 46,
                              leading: const Icon(Icons.logout),
                              title: Text(
                                l.adminExitTooltip,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () {
                                Navigator.pop(context);
                                context.go(Destinations.home);
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: FocusScope(
                      node: _pages,
                      onKeyEvent: (_, event) {
                        if (event.isActionable && event.logicalKey.isLeftKey) {
                          _groupNodes[group]!.requestFocus();
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: SingleChildScrollView(
                        key: ValueKey(group.id),
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: [
                            for (final page in pages)
                              ListTile(
                                autofocus:
                                    page == (widget.selected ?? pages.first),
                                shape: RoundedRectangleBorder(
                                  borderRadius: AppRadius.circular(12),
                                ),
                                leading: page.buildIcon(
                                  25,
                                  page == widget.selected
                                      ? c.primary
                                      : c.onSurfaceVariant,
                                ),
                                selected: page == widget.selected,
                                title: Text(
                                  page.title(l),
                                  style: theme.textTheme.titleMedium,
                                ),
                                subtitle: Text(
                                  page.description(l),
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: c.onSurface,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => Navigator.pop(context, page),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
