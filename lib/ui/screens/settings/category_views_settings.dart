part of 'home_row_settings_screen.dart';

class CategoryViewsSettings extends StatelessWidget {
  const CategoryViewsSettings({super.key, this.categoryKey, this.name});
  final String? categoryKey;
  final String? name;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final text = l.categoryText;
    return Scaffold(
      backgroundColor: AppColorScheme.background,
      appBar: buildSettingsAppBar(context, Text(name ?? l.categoryViews)),
      body: _rowsBuilder(
        builder: (context, rows) {
          final views = rows.categories ?? const CategoryViews();
          final layout = views.forKey(categoryKey);
          final own = categoryKey == null
              ? views.defaults
              : views.individual[categoryKey] ?? const CategoryLayout();
          HomeRowsSettings change(String field, Object? value) {
            final data = own.toJson();
            if (value == null) {
              data.remove(field);
            } else {
              data[field] = value;
            }
            return rows.withCategories(
              views.update(categoryKey, CategoryLayout.parse(data)),
            );
          }

          String key(String option) => homeRowsPreviewKey(
            null,
            'category:${categoryKey ?? 'default'}:$option',
          );
          Widget toggle(
            CategoryOption option,
            IconData icon,
            String label,
            String hint,
          ) => _SwitchTile(
            previewKey: key(option.name),
            title: label,
            description: hint,
            icon: icon,
            value: layout.enabled(option),
            onChanged: (v) => _save(change(option.name, v)),
            autofocus: option == CategoryOption.grid,
          );
          final order = layout.order ?? CategoryRail.values;
          final hidden = layout.hidden ?? const <CategoryRail>{};
          final canMove = text(
            'Mit Links und Rechts verschieben. Mit OK ein- oder ausblenden.',
            'Move with Left and Right. Press Select to show or hide.',
          );
          void move(int index, int offset) {
            final target = index + offset;
            if (target < 0 || target >= order.length) return;
            final next = order.toList();
            next.insert(target, next.removeAt(index));
            unawaited(_save(change('order', next.map((r) => r.name).toList())));
          }

          return ListView(
            children: [
              SettingsSectionHeader(
                name == null
                    ? l.categoryViews
                    : text('Nur für $name', 'Only for $name'),
              ),
              adaptiveListSection(
                children: [
                  toggle(
                    CategoryOption.grid,
                    Icons.grid_view_rounded,
                    text('Raster als Standard', 'Default to grid'),
                    text(
                      'Ausgeschaltet öffnen Kategorien mit dynamischen Reihen.',
                      'Turn off to open categories with dynamic rows.',
                    ),
                  ),
                  toggle(
                    CategoryOption.hero,
                    Icons.panorama_outlined,
                    text('Hero-Bereich', 'Hero'),
                    text(
                      'Ausgewählten Titel und Aktionen oben anzeigen.',
                      'Feature the selected title and actions at the top.',
                    ),
                  ),
                  toggle(
                    CategoryOption.logo,
                    Icons.branding_watermark_outlined,
                    text('Anbieterlogo', 'Provider logo'),
                    text(
                      'Bei fehlendem Logo bleibt der Name sichtbar.',
                      'Keep the name visible if artwork is missing.',
                    ),
                  ),
                  toggle(
                    CategoryOption.background,
                    Icons.wallpaper,
                    text('Dynamische Hintergrundbilder', 'Dynamic backdrops'),
                    text(
                      'Das Hintergrundbild folgt dem Fokus.',
                      'Follow the focused card.',
                    ),
                  ),
                  toggle(
                    CategoryOption.personalized,
                    Icons.auto_awesome_outlined,
                    text(
                      'Personalisierte Empfehlungen',
                      'Personalized recommendations',
                    ),
                    text(
                      'Nur passende Vorschläge aus Tasterr.',
                      'Only matching suggestions from Tasterr.',
                    ),
                  ),
                  toggle(
                    CategoryOption.information,
                    Icons.info_outline,
                    text('Informationsbereich', 'Information panel'),
                    text(
                      'Beschreibung und Details des Titels.',
                      'Show the overview and title details.',
                    ),
                  ),
                  toggle(
                    CategoryOption.ratings,
                    Icons.star_outline,
                    l.ratings,
                    text(
                      'Bewertungen im Fokus anzeigen.',
                      'Show ratings for the focused title.',
                    ),
                  ),
                  toggle(
                    CategoryOption.status,
                    Icons.check_circle_outline,
                    text('Statussymbole', 'Status indicators'),
                    text(
                      'Verfügbarkeit und Anfragen anzeigen.',
                      'Show availability and requests.',
                    ),
                  ),
                ],
              ),
              SettingsSectionHeader(l.rowOptions),
              adaptiveListSection(
                children: [
                  _PickerTile<String>(
                    previewKey: key('type'),
                    title: l.rowsType,
                    icon: Icons.view_carousel,
                    description: l.homeRowsAllRowsTypeDescription,
                    values: ['', for (final k in HomeRowKind.values) k.name],
                    current: layout.kind?.name ?? '',
                    labelOf: (v) => v.isEmpty
                        ? text('Theme übernehmen', 'Follow theme')
                        : homeRowKindLabel(HomeRowKind.values.byName(v), l),
                    settingsFor: (v) => change('kind', v.isEmpty ? null : v),
                  ),
                  _PickerTile<int>(
                    previewKey: key('size'),
                    title: text('Kartengröße', 'Card size'),
                    icon: Icons.photo_size_select_large,
                    description: text(
                      'Relativ zur Kartengröße der Startseite.',
                      'Relative to the Home card size.',
                    ),
                    values: HomeRowEntry.tileSizes,
                    current:
                        layout.size ??
                        (layout.kind == HomeRowKind.compact ? 80 : 100),
                    labelOf: (v) => '$v %',
                    settingsFor: (v) => change('size', v),
                  ),
                  _PickerTile<int>(
                    previewKey: key('limit'),
                    title: text('Maximale Anzahl an Reihen', 'Maximum rows'),
                    icon: Icons.format_list_numbered,
                    description: text(
                      'Leere Reihen zählen nicht mit.',
                      'Empty rows do not count.',
                    ),
                    values: List.generate(
                      CategoryRail.values.length,
                      (i) => i + 1,
                    ),
                    current: layout.limit ?? CategoryRail.values.length,
                    labelOf: (v) => '$v',
                    settingsFor: (v) => change('limit', v),
                  ),
                ],
              ),
              SettingsSectionHeader(l.settingsBrowseRows),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 8,
                ),
                child: Text(canMove),
              ),
              adaptiveListSection(
                children: [
                  for (final (index, rail) in order.indexed)
                    Focus(
                      key: ValueKey(rail),
                      canRequestFocus: false,
                      onKeyEvent: (_, event) {
                        if (event is! KeyDownEvent) {
                          return KeyEventResult.ignored;
                        }
                        final k = event.logicalKey;
                        if (k != LogicalKeyboardKey.arrowLeft &&
                            k != LogicalKeyboardKey.arrowRight) {
                          return KeyEventResult.ignored;
                        }
                        move(index, k == LogicalKeyboardKey.arrowLeft ? -1 : 1);
                        return KeyEventResult.handled;
                      },
                      child: TvFocusHighlight(
                        builder: (context, focused) => ListTile(
                          leading: Icon(
                            hidden.contains(rail)
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                          ),
                          title: Text(l.railTitle(rail)),
                          onTap: () {
                            final next = {...hidden};
                            if (!next.remove(rail)) next.add(rail);
                            unawaited(
                              _save(
                                change(
                                  'hidden',
                                  next.map((r) => r.name).toList(),
                                ),
                              ),
                            );
                          },
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: text('Nach oben', 'Move up'),
                                icon: const Icon(Icons.arrow_upward),
                                onPressed: index == 0
                                    ? null
                                    : () => move(index, -1),
                              ),
                              IconButton(
                                tooltip: text('Nach unten', 'Move down'),
                                icon: const Icon(Icons.arrow_downward),
                                onPressed: index == order.length - 1
                                    ? null
                                    : () => move(index, 1),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              ListTile(
                leading: const Icon(Icons.restore),
                title: Text(
                  categoryKey == null
                      ? l.reset
                      : text(
                          'Globale Einstellungen übernehmen',
                          'Use global settings',
                        ),
                ),
                onTap: () =>
                    _save(rows.withCategories(views.update(categoryKey, null))),
              ),
              if (categoryKey == null) ...[
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    text(
                      'Einzelne Kategorien über das Zahnrad in der jeweiligen Ansicht anpassen.',
                      'Use the settings button in any category to override these defaults.',
                    ),
                  ),
                ),
                if (views.individual.isNotEmpty)
                  ListTile(
                    leading: const Icon(Icons.layers_clear_outlined),
                    title: Text(
                      text(
                        'Individuelle Einstellungen zurücksetzen',
                        'Reset individual settings',
                      ),
                    ),
                    onTap: () async {
                      final reset = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: Text(l.reset),
                          content: Text(
                            text(
                              'Alle Kategorien auf die globalen Einstellungen zurücksetzen?',
                              'Reset all categories to global settings?',
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              child: Text(l.cancel),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, true),
                              child: Text(l.reset),
                            ),
                          ],
                        ),
                      );
                      if (reset == true) {
                        await _save(
                          rows.withCategories(
                            CategoryViews(defaults: views.defaults),
                          ),
                        );
                      }
                    },
                  ),
              ],
              const SizedBox(height: 40),
            ],
          );
        },
      ),
    );
  }
}
