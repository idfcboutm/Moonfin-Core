import 'package:flutter/material.dart';
import 'package:moonfin_design/moonfin_design.dart';

import '../../../l10n/app_localizations.dart';
import '../../../preference/home_section_config.dart';
import '../../util/category_labels.dart';
import '../settings/home_sections_screen.dart' show homeSectionTypeLabel;

String homeSectionName(HomeSectionConfig row, AppLocalizations l) {
  if (row.isBuiltin) return homeSectionTypeLabel(row.type, l);
  final title = row.pluginDisplayText?.trim();
  return title == null || title.isEmpty ? row.pluginSection ?? l.none : title;
}

String _title(AppLocalizations l) =>
    l.categoryText('Reihe hinzufügen', 'Add row');

/// An action outside the media rows. It never enters section caches, playback,
/// previews or the saved order.
class HomeAddRowButton extends StatelessWidget {
  const HomeAddRowButton({
    super.key,
    required this.node,
    required this.onPressed,
    required this.onKeyEvent,
    this.autofocus = false,
  });

  final FocusNode node;
  final bool autofocus;
  final VoidCallback onPressed;
  final FocusOnKeyEventCallback onKeyEvent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
      child: Center(
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: onKeyEvent,
          child: FilledButton.tonalIcon(
            key: const ValueKey('home-add-row'),
            focusNode: node,
            autofocus: autofocus,
            onPressed: onPressed,
            icon: const Icon(Icons.add_rounded, size: 26),
            label: Text(_title(AppLocalizations.of(context))),
            style: ButtonStyle(
              minimumSize: const WidgetStatePropertyAll(Size(0, 52)),
              padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              ),
              foregroundColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.focused)
                    ? AppColorScheme.background
                    : AppColorScheme.onSurface,
              ),
              backgroundColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.focused)
                    ? AppColorScheme.onSurface
                    : Color.alphaBlend(
                        AppColorScheme.onSurface.withValues(alpha: .13),
                        AppColorScheme.background,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<HomeSectionConfig?> pickHiddenHomeRow(
  BuildContext context,
  List<HomeSectionConfig> options,
) => showDialog<HomeSectionConfig>(
  context: context,
  builder: (context) {
    final l = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(_title(l)),
      contentPadding: const EdgeInsets.only(top: 12),
      content: SizedBox(
        width: 440,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 448),
          child: ListView.builder(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            itemCount: options.length,
            itemBuilder: (context, index) {
              final row = options[index];
              return TextButton(
                key: ValueKey(row.stableId),
                autofocus: index == 0,
                onPressed: () => Navigator.pop(context, row),
                style: ButtonStyle(
                  shape: const WidgetStatePropertyAll(RoundedRectangleBorder()),
                  minimumSize: const WidgetStatePropertyAll(Size(0, 56)),
                  padding: const WidgetStatePropertyAll(
                    EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  ),
                  textStyle: WidgetStatePropertyAll(
                    Theme.of(context).textTheme.titleMedium,
                  ),
                  foregroundColor: WidgetStateProperty.resolveWith(
                    (states) => states.contains(WidgetState.focused)
                        ? colors.surface
                        : colors.onSurface,
                  ),
                  backgroundColor: WidgetStateProperty.resolveWith(
                    (states) => states.contains(WidgetState.focused)
                        ? colors.onSurface
                        : Colors.transparent,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(child: Text(homeSectionName(row, l))),
                    const SizedBox(width: 12),
                    const Icon(Icons.add_rounded, size: 22),
                  ],
                ),
              );
            },
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
      ],
    );
  },
);
