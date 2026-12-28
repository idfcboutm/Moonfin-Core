import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';

class ClassicLibraryHeading extends StatelessWidget {
  const ClassicLibraryHeading({
    super.key,
    required this.name,
    required this.count,
    required this.scale,
    required this.compact,
    this.search,
  });

  final String name;
  final int count;
  final double scale;
  final bool compact;
  final Widget? search;

  @override
  Widget build(BuildContext context) {
    final title = Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 26 * scale,
                fontWeight: FontWeight.w300,
                color: Colors.white,
              ),
            ),
          ),
          if (count > 0) ...[
            SizedBox(width: 12 * scale),
            Text(
              AppLocalizations.of(context).itemCountLabel(count),
              style: TextStyle(
                fontSize: 12 * scale,
                color: Colors.white.withAlpha(102),
              ),
            ),
          ],
        ],
      ),
    );
    if (search == null) return title;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final gap = 16 * scale;
        final titleWidth = MediaQuery.textScalerOf(context).scale(280 * scale);
        if (compact || width < titleWidth + gap + 160) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              title,
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: search,
              ),
            ],
          );
        }

        // Keep the title centered until the empty leading space is needed.
        final searchWidth = math.min(
          (320 * scale).clamp(160.0, 400.0),
          math.max(160.0, (width - titleWidth) / 2 - gap),
        );
        return Row(
          children: [
            SizedBox(
              width: math.min(
                searchWidth + gap,
                width - titleWidth - gap - searchWidth,
              ),
            ),
            Expanded(child: title),
            SizedBox(width: gap),
            SizedBox(width: searchWidth, child: search),
          ],
        );
      },
    );
  }
}
