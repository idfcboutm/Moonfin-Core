part of '../settings_side_panel.dart';

/// The library keeps ownership of its results, filters and saved choices.
/// Only the three values being tried can differ inside the preview.
typedef LibraryDisplayPreview = ({
  LibraryBrowseViewModel source,
  LibraryScrollDirection direction,
  ImageType imageType,
  PosterSize posterSize,
});

class LibraryDisplayScreen extends StatelessWidget {
  const LibraryDisplayScreen({
    super.key,
    required this.vm,
    required this.name,
    required this.preview,
    this.onCategoryViews,
  });

  final LibraryBrowseViewModel vm;
  final String name;
  final Widget Function(LibraryDisplayPreview) preview;
  final VoidCallback? onCategoryViews;

  static const pageKey = 'libraryDisplay:page';
  static const _direction = 'libraryDisplay:direction';
  static const _image = 'libraryDisplay:image';
  static const _size = 'libraryDisplay:size';

  Widget buildPreview(BuildContext context) {
    final controller = SettingsPreviewScope.maybeOf(context)!;
    return ListenableBuilder(
      listenable: vm,
      builder: (context, _) => preview((
        source: vm,
        direction:
            controller.tryingValue(_direction) as LibraryScrollDirection? ??
            vm.scrollDirection,
        imageType: controller.tryingValue(_image) as ImageType? ?? vm.imageType,
        posterSize:
            controller.tryingValue(_size) as PosterSize? ?? vm.posterSize,
      )),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: buildSettingsAppBar(context, Text(name)),
      body: ListenableBuilder(
        listenable: vm,
        builder: (context, _) => ListView(
          children: [
            if (PlatformDetection.useMobileUi) _SectionHeader(name),
            adaptiveListSection(
              children: [
                _choice(
                  key: _direction,
                  title: l.scrollDirection,
                  icon: Icons.swap_vert,
                  values: LibraryScrollDirection.values,
                  read: () => vm.scrollDirection,
                  save: vm.setScrollDirection,
                  label: (value) => switch (value) {
                    LibraryScrollDirection.vertical =>
                      l.scrollDirectionVertical,
                    LibraryScrollDirection.horizontal =>
                      l.scrollDirectionHorizontal,
                  },
                ),
                if (!vm.isPlaylistBrowse)
                  _choice(
                    key: _image,
                    title: l.imageType,
                    icon: Icons.photo_size_select_large_outlined,
                    values: ImageType.values,
                    read: () => vm.imageType,
                    save: vm.setImageType,
                    label: (value) => switch (value) {
                      ImageType.poster => l.imageTypePoster,
                      ImageType.thumb => l.imageTypeThumbnail,
                      ImageType.banner => l.imageTypeBanner,
                    },
                  ),
                if (vm.imageType != ImageType.banner)
                  _choice(
                    key: _size,
                    title: l.posterSize,
                    icon: Icons.photo_size_select_actual_outlined,
                    values: PosterSize.gridValues,
                    read: () => vm.posterSize,
                    save: vm.setPosterSize,
                    label: (value) => switch (value) {
                      PosterSize.small => l.small,
                      PosterSize.medium => l.medium,
                      PosterSize.large => l.large,
                      PosterSize.extraLarge ||
                      PosterSize.grandparents => l.extraLarge,
                    },
                  ),
                if (onCategoryViews case final openViews?)
                  _TvSettingsListTile(
                    leading: const Icon(Icons.dashboard_customize_outlined),
                    title: Text(l.categoryViews),
                    onTap: () {
                      Navigator.of(context, rootNavigator: true).pop();
                      openViews();
                    },
                  ),
              ],
            ),
            if (vm.isPlaylistBrowse) ...[
              _SectionHeader(l.grouping),
              _toggle(
                l.groupByType,
                vm.groupByType,
                () => vm.setGroupByType(!vm.groupByType),
              ),
              _SectionHeader(l.playlistTypes),
              for (final (type, label) in [
                ('Video', l.playlistTypeVideo),
                ('MusicVideo', l.playlistTypeMusicVideo),
                ('Audio', l.playlistTypeAudio),
                ('AudioBook', l.playlistTypeAudiobook),
                ('Book', l.playlistTypeBook),
                ('Photo', l.playlistTypePhoto),
                ('Mixed', l.playlistTypeMixed),
              ])
                _toggle(
                  label,
                  vm.playlistTypeFilters.contains(type),
                  () => vm.togglePlaylistTypeFilter(type),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _toggle(String label, bool checked, VoidCallback toggle) => Semantics(
    checked: checked,
    child: _TvSettingsListTile(
      title: Text(label),
      previewKey: pageKey,
      trailing: Icon(checked ? Icons.check_box : Icons.check_box_outline_blank),
      onTap: toggle,
    ),
  );

  Widget _choice<T extends Enum>({
    required String key,
    required String title,
    required IconData icon,
    required List<T> values,
    required T Function() read,
    required Future<void> Function(T) save,
    required String Function(T) label,
  }) => SettingsPreviewReporter(
    key: ValueKey(key),
    describe: () => SettingsPreviewEntry(
      prefKey: key,
      title: title,
      icon: icon,
      options: values.map(label).toList(),
      currentIndex: () => values.indexOf(read()),
    ),
    child: TvFocusHighlight(
      builder: (context, focused) => ListTile(
        leading: buildSettingsLeadingIconShell(
          context,
          icon: Icon(icon),
          focused: focused,
          iconColor: focused && settingsTileInvertsOnFocus
              ? settingsFocusInk
              : AppColorScheme.onSurface.withValues(alpha: .78),
        ),
        title: Text(title),
        trailing: buildSettingsSelectionBubble(context, label(read()), focused),
        onTap: () async {
          final controller = SettingsPreviewScope.maybeOf(context)!;
          final value = await showSettingsPicker<T>(
            context,
            title: title,
            values: values,
            current: read(),
            labelOf: label,
            onTry: (value, index) =>
                controller.tryValue(key, value, index: index),
          );
          if (!context.mounted) return;
          controller.clearTry(key);
          if (value != null && value != read()) await save(value);
        },
      ),
    ),
  );
}
