import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:moonfin_design/moonfin_design.dart';

import '../../../data/viewmodels/seerr_request_storage.dart';
import '../../../l10n/app_localizations.dart';

class SeerrRequestStorage extends StatelessWidget {
  const SeerrRequestStorage({super.key, required this.targets, this.scale = 1});

  final List<SeerrRequestSpace> targets;
  final double scale;

  @override
  Widget build(BuildContext context) {
    if (targets.isEmpty) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final label = TextStyle(
      fontSize: 14 * scale,
      color: AppColorScheme.onSurface.withValues(alpha: 0.75),
    );
    if (targets.every((target) => target.freeBytes == null)) {
      return Text(l.seerrStorageUnavailable, style: label);
    }
    return Wrap(
      spacing: 20 * scale,
      runSpacing: 6,
      children: [
        for (final target in targets)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                target.isTv ? Icons.tv_outlined : Icons.movie_outlined,
                size: 18 * scale,
                color: AppColorScheme.accent,
              ),
              SizedBox(width: 6 * scale),
              Flexible(
                child: Text.rich(
                  TextSpan(
                    text:
                        '${target.isTv ? l.series : l.movies}${target.is4k ? ' 4K' : ''}  ',
                    style: label,
                    children: [
                      TextSpan(
                        text: target.freeBytes == null
                            ? '—'
                            : l.seerrStorageFree(
                                _size(target.freeBytes!, l.localeName),
                              ),
                        style: TextStyle(
                          color: AppColorScheme.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }

  static String _size(int bytes, String locale) {
    const units = ['B', 'KB', 'MB', 'GB', 'TB', 'PB'];
    var amount = bytes.toDouble();
    var index = 0;
    while (amount >= 1024 && index < units.length - 1) {
      amount /= 1024;
      index++;
    }
    final number = NumberFormat(amount < 10 ? '0.##' : '0.#', locale);
    return '${number.format(amount)} ${units[index]}';
  }
}
