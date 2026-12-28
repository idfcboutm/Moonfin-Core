import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:moonfin_design/moonfin_design.dart';

import '../../../data/models/aggregated_item.dart';
import '../../../data/services/seerr/seerr_api_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../../preference/home_rows.dart';
import '../../util/category_labels.dart';
import '../../widgets/offline_aware_image.dart';
import '../../widgets/seerr/seerr_status_pill.dart';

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
    this.detailsFocus,
    this.onAll,
    this.onSettings,
    this.onDown,
    this.onDetails,
    this.onPlay,
    this.onRequest,
    this.busy = false,
  });
  final String name;
  final CategoryLayout layout;
  final AggregatedItem? item;
  final String? logo;
  final FocusNode? allFocus, detailsFocus;
  final VoidCallback? onAll, onSettings, onDown, onDetails, onPlay, onRequest;
  final bool busy;

  static double extent(Size size, CategoryLayout layout, double scale) {
    final bar = 52.0 * scale.clamp(1.0, 1.35);
    if (!layout.enabled(CategoryOption.hero) || size.height < 420) return bar;
    return (size.height * .32).clamp(156.0, 267.0);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final card = item;
    final ink = AppColorScheme.onSurface;
    final brand = logo;
    final meta = <String>[
      if (card?.productionYear case final year?) '$year',
      if (layout.enabled(CategoryOption.ratings) &&
          card?.communityRating != null)
        '★ ${card!.communityRating!.toStringAsFixed(1).replaceFirst('.', l.categoryText(',', '.'))}',
      if (card != null && layout.enabled(CategoryOption.status))
        seerrMediaStatusLabel(
          card.seerrStatus ?? SeerrMediaStatus.available,
          l,
        ),
    ].join('   ·   ');
    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.arrowDown) {
          if (allFocus?.hasFocus == true && detailsFocus?.context != null) {
            detailsFocus!.requestFocus();
          } else {
            onDown?.call();
          }
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: LayoutBuilder(
        builder: (context, box) {
          final compact = box.maxWidth < 600;
          final hero =
              box.maxHeight >= 144 &&
              card != null &&
              layout.enabled(CategoryOption.hero);
          final description = card?.overview?.trim() ?? '';
          final title = Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: ink,
              fontWeight: FontWeight.w700,
              fontSize: compact ? 16 : 21,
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
                    TextButton.icon(
                      focusNode: allFocus,
                      onPressed: onAll,
                      icon: const Icon(Icons.grid_view_rounded, size: 18),
                      label: Text(l.allCategoryItems, maxLines: 1),
                    ),
                    IconButton(
                      onPressed: onSettings,
                      tooltip: l.categoryViews,
                      icon: const Icon(Icons.tune_rounded),
                    ),
                  ],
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
              if (hero)
                SizedBox(
                  height: 48,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (onPlay != null)
                          FilledButton.icon(
                            onPressed: onPlay,
                            icon: const Icon(Icons.play_arrow_rounded),
                            label: Text(
                              (card.playbackPositionTicks ?? 0) > 0
                                  ? l.resume
                                  : l.play,
                            ),
                          ),
                        if (onRequest != null)
                          FilledButton.icon(
                            onPressed: busy ? null : onRequest,
                            icon: busy
                                ? const SizedBox.square(
                                    dimension: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.add_rounded),
                            label: Text(l.request),
                          ),
                        if (onPlay != null || onRequest != null)
                          const SizedBox(width: 10),
                        FilledButton.tonalIcon(
                          focusNode: detailsFocus,
                          onPressed: onDetails,
                          icon: const Icon(Icons.info_outline, size: 18),
                          label: Text(l.details),
                        ),
                      ],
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
