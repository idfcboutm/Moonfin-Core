import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:moonfin_design/moonfin_design.dart';

import '../../../data/models/aggregated_item.dart';
import '../../../data/services/seerr/seerr_api_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../../preference/home_rows.dart';
import '../../../util/focus/dpad_keys.dart';
import '../../util/category_labels.dart';
import '../../widgets/offline_aware_image.dart';
import '../../widgets/seerr/seerr_status_pill.dart';

WidgetStateProperty<BorderSide> _focusBorder(Color ink) =>
    WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.focused)
          ? BorderSide(color: ink, width: 2)
          : BorderSide.none,
    );

/// Also used by the settings preview. Keep the catalogue and settings
/// controls reachable even before the first recommendation arrives.
class CategoryHeader extends StatelessWidget {
  const CategoryHeader({
    super.key,
    required this.name,
    required this.layout,
    required this.item,
    this.logo,
    this.allFocus,
    this.onAll,
    this.onSettings,
    this.onDown,
    this.onPlay,
    required this.mediaSelector,
  });
  final String name;
  final CategoryLayout layout;
  final AggregatedItem? item;
  final String? logo;
  final FocusNode? allFocus;
  final VoidCallback? onAll, onSettings, onDown, onPlay;
  final Widget mediaSelector;

  static double extent(Size size, CategoryLayout layout, double scale) {
    final bar = (size.width < 600 ? 100.0 : 52.0) * scale.clamp(1.0, 1.35);
    if (!layout.enabled(CategoryOption.hero) || size.height < 420) return bar;
    return (size.height * .32).clamp(156.0, 267.0);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final card = item;
    final compact = MediaQuery.sizeOf(context).width < 600;
    final ink = AppColorScheme.onSurface;
    final brand = logo;
    final meta = <String>[
      if (card?.productionYear case final year?) '$year',
      if (layout.enabled(CategoryOption.ratings) &&
          card?.communityRating != null)
        '★ ${card!.communityRating!.toStringAsFixed(1).replaceFirst('.', l.categoryText(',', '.'))}',
      if (card != null &&
          card.type != 'CategoryBrand' &&
          layout.enabled(CategoryOption.status))
        seerrMediaStatusLabel(
          card.seerrStatus ?? SeerrMediaStatus.available,
          l,
        ),
    ].join('   ·   ');
    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) {
        if (!compact && event is KeyDownEvent && event.logicalKey.isDownKey) {
          onDown?.call();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: LayoutBuilder(
        builder: (context, box) {
          final play = onPlay == null
              ? null
              : IconButton(
                  tooltip: (card?.playbackPositionTicks ?? 0) > 0
                      ? l.resume
                      : l.play,
                  onPressed: onPlay,
                  icon: const Icon(Icons.play_arrow_rounded),
                );
          final hero =
              box.maxHeight >= 144 &&
              card != null &&
              layout.enabled(CategoryOption.hero);
          final description = card?.overview?.trim() ?? '';
          final title = Text(
            name,
            maxLines: compact ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: ink,
              fontWeight: FontWeight.w700,
              fontSize: compact ? 16 : 21,
              height: 1.15,
            ),
          );
          final hasLogo = layout.enabled(CategoryOption.logo) && brand != null;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 48,
                child: Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: hasLogo
                            ? ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 152,
                                  maxHeight: 38,
                                ),
                                child: Semantics(
                                  label: name,
                                  child: OfflineAwareImage(
                                    imageUrl: brand,
                                    fit: BoxFit.contain,
                                    errorWidget: (_, _, _) => title,
                                  ),
                                ),
                              )
                            : title,
                      ),
                    ),
                    if (!compact) ...[
                      ?play,
                      mediaSelector,
                      const SizedBox(width: 14),
                    ],
                    TextButton.icon(
                      style: ButtonStyle(side: _focusBorder(ink)),
                      focusNode: allFocus,
                      onPressed: onAll,
                      icon: const Icon(Icons.grid_view_rounded, size: 18),
                      label: Text(l.allCategoryItems, maxLines: 1),
                    ),
                    IconButton(
                      style: ButtonStyle(side: _focusBorder(ink)),
                      onPressed: onSettings,
                      tooltip: l.categoryViews,
                      icon: const Icon(Icons.tune_rounded),
                    ),
                  ],
                ),
              ),
              if (compact)
                SizedBox(
                  height: 48,
                  child: Focus(
                    canRequestFocus: false,
                    onKeyEvent: (_, event) {
                      if (event is! KeyDownEvent) return KeyEventResult.ignored;
                      if (event.logicalKey.isUpKey) {
                        allFocus?.requestFocus();
                      } else if (event.logicalKey.isDownKey) {
                        onDown?.call();
                      } else {
                        return KeyEventResult.ignored;
                      }
                      return KeyEventResult.handled;
                    },
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [?play, mediaSelector],
                      ),
                    ),
                  ),
                ),
              if (hero)
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: SizedBox(
                      width: compact ? box.maxWidth : box.maxWidth * .68,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: SizedBox(
                          width: compact ? box.maxWidth : box.maxWidth * .68,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                card.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineMedium
                                    ?.copyWith(
                                      fontSize: compact
                                          ? 24
                                          : box.maxHeight > 210
                                          ? 36
                                          : 28,
                                      color: ink,
                                      fontWeight: FontWeight.w800,
                                    ),
                              ),
                              if (meta.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 3),
                                  child: Text(
                                    meta,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: ink.withValues(alpha: .9),
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                              if (layout.enabled(CategoryOption.information) &&
                                  description.isNotEmpty &&
                                  box.maxHeight >= 190)
                                Padding(
                                  padding: const EdgeInsets.only(top: 7),
                                  child: Text(
                                    description,
                                    maxLines: box.maxHeight > 212 ? 2 : 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: ink.withValues(alpha: .84),
                                      height: 1.28,
                                      fontSize: 15,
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
            ],
          );
        },
      ),
    );
  }
}

/// Check marks describe the active catalogue. A separate outline shows the
/// remote's focus even when it rests on the other medium.
class CategoryMediaSelector extends StatelessWidget {
  const CategoryMediaSelector({
    super.key,
    required this.selected,
    required this.onChanged,
    this.showAll = false,
    this.pending,
  });
  final String selected;
  final bool showAll;
  final String? pending;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final ink = AppColorScheme.onSurface;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (type, text) in [
          if (showAll) ('both', l.all),
          ('movie', l.movies),
          ('tv', l.series),
        ])
          Semantics(
            selected: type == selected,
            child: TextButton(
              key: ValueKey('category-type-$type'),
              onPressed: () => onChanged(type),
              style: ButtonStyle(
                foregroundColor: WidgetStatePropertyAll(ink),
                backgroundColor: WidgetStatePropertyAll(
                  ink.withValues(alpha: type == selected ? .18 : .04),
                ),
                side: _focusBorder(ink),
                padding: const WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 12),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (type == pending || type == selected) ...[
                    if (type == pending)
                      const SizedBox.square(
                        dimension: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else
                      const Icon(Icons.check_rounded, size: 16),
                    const SizedBox(width: 4),
                  ],
                  Text(text, maxLines: 1),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
