import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/preference/home_rows.dart';
import 'package:moonfin/preference/home_section_config.dart';
import 'package:moonfin/preference/preference_constants.dart';

void main() {
  const modern = HomeRowsSettings(
    allType: HomeRowKind.modern,
    allDetails: true,
  );

  test('Compact is available for discovery and logo rows only', () {
    for (final type in HomeSectionType.values) {
      final section = HomeSectionConfig(type: type);
      final supported = type.seerrRowType != null ||
          homeRowsWideArtworkSections.contains(type);
      expect(modern.kindFor(section, compactTheme: true),
          supported ? HomeRowKind.compact : HomeRowKind.modern, reason: type.name);
      expect(modern.kindFor(section), HomeRowKind.modern);
    }
    final slider = HomeSectionConfig.pluginDynamic(
      serverId: 'server',
      pluginSection: '23',
      pluginSource: HomeSectionPluginSource.seerr,
    );
    expect(modern.kindFor(slider, compactTheme: true), HomeRowKind.compact);
    expect(HomeRowKind.global, isNot(contains(HomeRowKind.compact)));
    expect(HomeRowsSettings.decode('{"all":{"type":"compact"}}'), isNull);
  });

  test('Compact has a reversible size, independent of the regular tiles', () {
    const section = HomeSectionConfig(type: HomeSectionType.seerrStudios);
    const original = HomeRowEntry(tileSizePercent: 80);
    final small = original.withSize(section.type, HomeRowKind.compact, 50);
    final settings = modern.withRow(section, small).withAll(imageType: ImageType.banner);
    final saved = HomeRowsSettings.decode(settings.encode())!;
    final entry = saved.entryFor(section);
    expect(entry.sizeFor(section.type, saved.kindFor(section)), 80);
    expect(entry.sizeFor(section.type, saved.kindFor(section, compactTheme: true)), 50);
    expect(entry.withSize(section.type, HomeRowKind.compact, 65), original);
    expect(HomeRowEntry.fromJson({'compactSizePercent': 0}).isEmpty, isTrue);
    expect(HomeRowEntry.compactDefault(HomeSectionType.tasterrMovies), 80);
  });

  test('tile sizes survive image and style changes and old profiles default to full size', () {
    const section = HomeSectionConfig(type: HomeSectionType.seerrNetworks);
    final rows = modern
        .withRow(section, const HomeRowEntry(tileSizePercent: 65))
        .withAll(imageType: ImageType.banner);
    expect(HomeRowsSettings.decode(rows.encode()), rows);
    expect(rows.entryFor(section).tileSizePercent, 65);
    expect(rows.followsAll(section), isTrue);
    expect(rows.withRow(section, const HomeRowEntry()).rows, isEmpty);
    for (final value in [null, 0, '65', 400]) {
      final entry = HomeRowEntry.fromJson({'tileSizePercent': value});
      expect(entry.tileSizePercent, 100);
      expect(entry.isEmpty, isTrue);
    }
    expect(modern.encode(), isNot(contains('tileSizePercent')));
  });

  test('a plugin row keeps a type of its own', () {
    final pixar = HomeSectionConfig.pluginDynamic(
      serverId: 'http://server',
      pluginSection: 'collection',
      pluginAdditionalData: 'pixar',
    );
    final marvel = HomeSectionConfig.pluginDynamic(
      serverId: 'http://server',
      pluginSection: 'collection',
      pluginAdditionalData: 'marvel',
    );
    final rows = HomeRowsSettings.decode(
      modern
          .withRow(pixar, const HomeRowEntry(type: HomeRowKind.classic))
          .encode(),
    )!;

    expect(rows.kindFor(pixar), HomeRowKind.classic);
    expect(rows.kindFor(marvel), HomeRowKind.modern);
  });

  test('built-in rows are kept under their stable ids', () {
    const resume = HomeSectionConfig(type: HomeSectionType.resume);
    final rows = modern.withRow(
      resume,
      const HomeRowEntry(type: HomeRowKind.carousel),
    );

    expect(rows.rows.keys, ['builtin:resume']);
  });

  test("rows this app doesn't know survive a save", () {
    final rows = HomeRowsSettings.decode(
      '{"all":{"type":"modern","details":true},'
      '"future:row":{"type":"classic"}}',
    )!;

    expect(
      HomeRowsSettings.decode(rows.encode())!.rows.keys,
      contains('future:row'),
    );
  });

  test('a Home mixes spacing when a row is spaced unlike All rows', () {
    const resume = HomeSectionConfig(type: HomeSectionType.resume);
    const myMedia = HomeSectionConfig(type: HomeSectionType.libraryTilesSmall);
    const classic = HomeRowEntry(type: HomeRowKind.classic);
    final sections = [resume, myMedia];

    expect(modern.mixesSpacing(sections), isFalse);
    expect(modern.withRow(resume, classic).mixesSpacing(sections), isTrue);
    // My Media set to Classic keeps Modern spacing on a Modern Home.
    expect(modern.withRow(myMedia, classic).mixesSpacing(sections), isFalse);

    const allClassic = HomeRowsSettings(
      allType: HomeRowKind.classic,
      allDetails: true,
    );
    expect(allClassic.mixesSpacing(sections), isFalse);
    expect(
      allClassic
          .withRow(resume, const HomeRowEntry(type: HomeRowKind.carousel))
          .mixesSpacing(sections),
      isTrue,
    );
  });
}
