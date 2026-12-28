import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:moonfin_design/moonfin_design.dart';

import '../../../data/models/aggregated_item.dart';
import '../../../data/models/home_row.dart';
import '../../../data/viewmodels/category_home_view_model.dart';
import '../../../l10n/app_localizations.dart';
import '../../../preference/home_rows.dart';
import '../../../preference/preference_constants.dart';
import '../../../preference/user_preferences.dart';
import '../../util/category_labels.dart';
import '../../widgets/focus/request_initial_focus.dart';
import '../../widgets/media_card.dart';
import 'home_row_card_image.dart';

/// The row has its own continuation and no control that can remove its scope.
class CategoryRowGrid extends StatefulWidget {
  const CategoryRowGrid({
    super.key,
    required this.row,
    required this.cursor,
    required this.onOpen,
  });
  final HomeRow row;
  final CategoryCursor cursor;
  final Future<void> Function(AggregatedItem) onOpen;
  @override
  State<CategoryRowGrid> createState() => _CategoryRowGridState();
}

class _CategoryRowGridState extends State<CategoryRowGrid> {
  final _scroll = ScrollController();
  bool _busy = false;
  bool _manual = false;
  @override
  void initState() {
    super.initState();
    _scroll.addListener(_nearEnd);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _nearEnd();
    });
  }

  void _nearEnd() {
    if (!_manual && _scroll.hasClients && _scroll.position.extentAfter < 400) {
      _more();
    }
  }

  Future<void> _more() async {
    final cursor = widget.cursor;
    if (_busy || !cursor.more || !cursor.catalog.current) return;
    final count = cursor.items.length;
    setState(() => _busy = true);
    await cursor.read();
    if (!mounted) return;
    setState(() {
      _manual = count == cursor.items.length || cursor.failed;
      _busy = false;
    });
  }

  @override
  void dispose() {
    widget.cursor.releaseGrid();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final cursor = widget.cursor;
    final prefs = GetIt.instance<UserPreferences>();
    final items = cursor.items;
    final layout = widget.row.categoryLayout!;
    final width =
        prefs.get(UserPreferences.posterSize).portraitHeight *
        2 /
        3 *
        (layout.size ?? 100) /
        100;
    return Scaffold(
      backgroundColor: AppColorScheme.background,
      appBar: AppBar(title: Text(widget.row.title)),
      body: SafeArea(
        child: RequestInitialFocus(
          child: LayoutBuilder(
            builder: (context, box) {
              final count = ((box.maxWidth - 24) / (width + 16)).floor().clamp(
                2,
                12,
              );
              final actual = (box.maxWidth - 48 - (count - 1) * 16) / count;
              return GridView.builder(
                controller: _scroll,
                padding: const EdgeInsets.all(24),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: count,
                  crossAxisSpacing: 16,
                  mainAxisSpacing: 18,
                  mainAxisExtent:
                      actual * 1.5 + MediaQuery.textScalerOf(context).scale(30),
                ),
                itemCount: items.length + (cursor.more ? 1 : 0),
                itemBuilder: (context, index) {
                  if (index == items.length) {
                    return Center(
                      child: _busy
                          ? const CircularProgressIndicator()
                          : TextButton(
                              onPressed: _more,
                              child: Text(
                                cursor.failed
                                    ? l.retry
                                    : l.categoryText('Mehr laden', 'Load more'),
                              ),
                            ),
                    );
                  }
                  final item = items[index];
                  return MediaCard(
                    title: item.name,
                    width: actual,
                    aspectRatio: 2 / 3,
                    imageUrl: resolveRowImageUrl(
                      item,
                      cursor.catalog.client.imageApi,
                      actual * 1.5,
                      ImageType.poster,
                      false,
                      MediaQuery.devicePixelRatioOf(context).clamp(1.0, 2.0),
                    ),
                    focusColor: Color(
                      prefs.get(UserPreferences.focusColor).colorValue,
                    ),
                    cardFocusExpansion: prefs.get(
                      UserPreferences.cardFocusExpansion,
                    ),
                    isFavorite: item.isFavorite,
                    isPlayed: item.isPlayed,
                    playedPercentage: item.playedPercentage,
                    seerrStatus: layout.enabled(CategoryOption.status)
                        ? item.seerrStatus
                        : null,
                    onFocus: () {
                      if (!_manual && index >= items.length - 6) _more();
                    },
                    onTap: () async {
                      await widget.onOpen(item);
                      if (mounted) setState(() {});
                    },
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
