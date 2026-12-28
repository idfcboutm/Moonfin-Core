import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/ui/screens/settings/settings_search_terms.dart';

void main() {
  test(
    'exact, partial, alias, breadcrumb and description have stable priority',
    () {
      final entries = [
        SettingsSearchTerms(title: 'A', description: 'Ton'),
        SettingsSearchTerms(title: 'B', path: ['Ton']),
        SettingsSearchTerms(title: 'C', aliases: ['Ton']),
        SettingsSearchTerms(title: 'Tonspur'),
        SettingsSearchTerms(title: 'Ton'),
      ];
      expect(
        rankedSettings(entries, (e) => e, ' TON '),
        entries.reversed.toList(),
      );
    },
  );
  test('matches umlauts, alternatives and multiple terms across fields', () {
    final entries = List.generate(
      42,
      (_) => SettingsSearchTerms(
        title: 'Überspringen',
        path: ['Wiedergabe'],
        aliases: ['Abspann'],
      ),
    );
    for (final q in ['ÜBERSPRINGEN', 'ueberspringen', 'wiedergabe abspann']) {
      expect(rankedSettings(entries, (e) => e, q), entries);
    }
    expect(rankedSettings(entries, (e) => e, 'Abspann Schrift'), isEmpty);
    expect(rankedSettings(entries, (e) => e, '  '), isEmpty);
  });
}
