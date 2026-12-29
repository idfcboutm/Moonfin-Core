import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/auth/models/user.dart';
import 'package:moonfin/auth/repositories/user_repository.dart';
import 'package:moonfin/data/models/aggregated_item.dart';
import 'package:moonfin/data/repositories/offline_repository.dart';
import 'package:moonfin/data/repositories/seerr_repository.dart';
import 'package:moonfin/data/services/plugin_sync_service.dart';
import 'package:moonfin/data/services/seerr/seerr_api_models.dart';
import 'package:moonfin/data/viewmodels/item_detail_view_model.dart';
import 'package:moonfin/data/viewmodels/seerr_media_detail_view_model.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/preference/seerr_preferences.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/ui/screens/detail/item_detail_screen.dart';
import 'package:moonfin/ui/widgets/settings/arrange_list.dart';
import 'package:moonfin/util/platform_detection.dart';
import 'package:playback_core/playback_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ViewModel extends Mock implements ItemDetailViewModel {}

class _Sync extends Mock implements PluginSyncService {}

class _SeerrPrefs extends Mock implements SeerrPreferences {}

class _Seerr extends Mock implements SeerrRepository {}

class _Users extends Mock implements UserRepository {}

class _Offline extends Mock implements OfflineRepository {}

class _Playback extends Mock implements PlaybackManager {}

class _Queue extends Mock implements QueueService {}

AggregatedItem _movie({required bool played, Duration? position}) =>
    AggregatedItem(
      id: 'movie-1',
      serverId: 'server-1',
      rawData: {
        'Id': 'movie-1',
        'Name': 'Movie',
        'Type': 'Movie',
        'RunTimeTicks': const Duration(minutes: 90).inMicroseconds * 10,
        'UserData': {
          'Played': played,
          'IsFavorite': false,
          'PlaybackPositionTicks':
              (position ?? Duration.zero).inMicroseconds * 10,
        },
      },
    );

// Marking a title watched clears its resume point, which takes Restart out of
// the row. The button after Watched used to slide under the focus, so the next
// OK on the remote toggled Favorite instead of Watched.
void main() {
  setUp(() async {
    await GetIt.instance.reset();
    SharedPreferences.setMockInitialValues({});
    final store = PreferenceStore();
    await store.init();
    GetIt.instance.registerSingleton<PreferenceStore>(store);
    GetIt.instance.registerSingleton<UserPreferences>(UserPreferences(store));

    final sync = _Sync();
    when(() => sync.seerrAvailable).thenReturn(false);
    GetIt.instance.registerSingleton<PluginSyncService>(sync);

    final seerrPrefs = _SeerrPrefs();
    when(() => seerrPrefs.showRequestStatus).thenReturn(false);
    GetIt.instance.registerSingleton<SeerrPreferences>(seerrPrefs);

    final users = _Users();
    when(() => users.currentUserStream).thenAnswer((_) => const Stream.empty());
    GetIt.instance.registerSingleton<UserRepository>(users);

    final offline = _Offline();
    when(() => offline.getItem(any())).thenAnswer((_) async => null);
    GetIt.instance.registerSingleton<OfflineRepository>(offline);

    final queue = _Queue();
    final playback = _Playback();
    when(() => playback.queueService).thenReturn(queue);
    GetIt.instance.registerSingleton<PlaybackManager>(playback);
  });

  tearDown(() async {
    PlatformDetection.setInterfaceLayout(InterfaceLayout.automatic);
    await GetIt.instance.reset();
  });

  Future<void> run(
    WidgetTester tester, {
    bool modernStyle = false,
    bool nouveauStyle = false,
    int? buttonLimit,
    bool hostNodes = false,
    double? rowWidth,
    SeerrMediaDetailViewModel? suggestion,
    Future<void> Function()? checkEditor,
  }) async {
    // The Modern page hands in its own nodes for the row's right end and the
    // first button of the second line.
    final rightNode = FocusNode(debugLabel: 'actionRowRight');
    final extraFirstNode = FocusNode(debugLabel: 'extraFirstBtn');
    addTearDown(rightNode.dispose);
    addTearDown(extraFirstNode.dispose);
    PlatformDetection.setInterfaceLayout(InterfaceLayout.tv);
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    if (buttonLimit != null) {
      await GetIt.instance<UserPreferences>().set(
        UserPreferences.detailButtonsMaxVisible,
        buttonLimit,
      );
    }

    // Nouveau's Play pill is width capped and also shows the time left, which
    // the test font is too wide to fit unless little time is left.
    var item = _movie(
      played: false,
      position: Duration(minutes: nouveauStyle ? 88 : 20),
    );
    if (suggestion != null) {
      final type = suggestion.state.isMovie ? 'Movie' : 'Series';
      item = AggregatedItem(
        id: 'tmdb:42',
        serverId: 'seerr',
        rawData: {'Id': 'tmdb:42', 'Name': 'Suggestion', 'Type': type},
      );
    }
    final vm = _ViewModel();
    when(() => vm.item).thenAnswer((_) => item);
    when(() => vm.isSeerrOnly).thenReturn(suggestion != null);
    when(() => vm.seerr).thenReturn(suggestion);
    when(() => vm.actionsSettled).thenReturn(true);
    when(() => vm.supportsPersonalRating).thenReturn(false);
    when(() => vm.searchesYouTubeForTrailer).thenReturn(false);
    when(() => vm.features).thenReturn(const []);
    when(() => vm.toggleFavorite()).thenAnswer((_) async {});
    when(() => vm.togglePlayed()).thenAnswer((_) async {
      item = item.isPlayed ? _movie(played: false) : _movie(played: true);
    });

    Widget actions() => DetailActionButtons(
      viewModel: vm,
      itemId: item.id,
      onSelectedMediaSourceChanged: (_) {},
      modernStyle: modernStyle,
      nouveauStyle: nouveauStyle,
      actionRowRightFocusNode: hostNodes ? rightNode : null,
      extraFirstFocusNode: hostNodes ? extraFirstNode : null,
    );

    Widget app() => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: const [Locale('en')],
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: rowWidth,
            child: suggestion == null
                ? actions()
                : ListenableBuilder(
                    listenable: suggestion,
                    builder: (_, _) => actions(),
                  ),
          ),
        ),
      ),
    );

    final focusedButton = find.byElementPredicate(
      (e) => identical(e, FocusManager.instance.primaryFocus?.context),
    );
    Finder inFocus(Finder matching) =>
        find.descendant(of: focusedButton, matching: matching);

    // A scrolling row animates to the focused button over a few frames.
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    void expectFocusedInView() {
      final viewport = tester.getRect(
        find.descendant(
          of: find.byType(DetailActionButtons),
          matching: find.byType(SingleChildScrollView),
        ),
      );
      // The pill's border leaves the viewport a hair narrower than a button,
      // so the button's middle is what has to be in view.
      final button = tester.getRect(focusedButton);
      expect(
        viewport.left <= button.center.dx && button.center.dx <= viewport.right,
        isTrue,
        reason: 'the focused button is outside the scrolling row',
      );
    }

    await tester.pumpWidget(app());
    // Let the page hand its initial focus to Play first.
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    if (checkEditor != null) {
      await checkEditor();
      return;
    }
    expect(find.byIcon(Icons.restart_alt), findsOneWidget);
    // A short row folds Watched into the second line behind More.
    expect(
      find.byIcon(Icons.expand_more),
      buttonLimit == 2 ? findsOneWidget : findsNothing,
    );
    if (buttonLimit == 2) {
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pump();
    }

    final watched = find.byIcon(Icons.check_circle_outline);
    expect(watched, findsOneWidget);
    Focus.of(tester.element(watched)).requestFocus();
    await settle();
    expect(inFocus(watched), findsOneWidget);
    if (rowWidth != null) expectFocusedInView();

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    verify(() => vm.togglePlayed()).called(1);
    // The view model notifies the page, which rebuilds the row.
    await tester.pumpWidget(app());
    await settle();
    expect(find.byIcon(Icons.restart_alt), findsNothing);
    expect(inFocus(find.byIcon(Icons.check_circle)), findsOneWidget);
    if (rowWidth != null) expectFocusedInView();

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    verify(() => vm.togglePlayed()).called(1);
    verifyNever(() => vm.toggleFavorite());

    // Restart's node outlives its button, so Left has to skip it and land on
    // Play, and Right comes back to Watched.
    await tester.pumpWidget(app());
    await tester.pump();
    final watchedNode = FocusManager.instance.primaryFocus;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(inFocus(find.byIcon(Icons.play_arrow)), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, same(watchedNode));
  }

  Future<SeerrMediaDetailViewModel> loadSuggestion(
    _Seerr repo,
    String mediaType, {
    bool canRequest = true,
  }) async {
    final sync = GetIt.instance<PluginSyncService>();
    when(() => sync.seerrAvailable).thenReturn(true);
    when(() => sync.arrQueueAvailable).thenReturn(false);
    when(() => repo.ensureInitialized()).thenAnswer((_) async {});
    when(() => repo.getPublicSettings()).thenAnswer((_) async => {});
    when(() => repo.getCurrentUser()).thenAnswer(
      (_) async => SeerrUser(
        id: 2,
        permissions: canRequest ? SeerrPermission.request : 0,
      ),
    );
    const trailers = [SeerrVideo(type: 'Trailer', site: 'YouTube', key: 'id')];
    when(() => repo.getTvDetailsWithWatchlist(42)).thenAnswer(
      (_) async => (
        const SeerrTvDetails(
          id: 42,
          numberOfSeasons: 1,
          relatedVideos: trailers,
        ),
        false,
      ),
    );
    when(() => repo.getMovieDetailsWithWatchlist(42)).thenAnswer(
      (_) async => (const SeerrMovieDetails(id: 42, title: 'Movie'), false),
    );
    final vm = SeerrMediaDetailViewModel(
      repo,
      GetIt.instance<SeerrPreferences>(),
    );
    addTearDown(vm.dispose);
    await vm.load('42', mediaType);
    return vm;
  }

  Future<void> focusEditorRow(WidgetTester tester, String id) async {
    final row = find.byKey(ValueKey(id));
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    tester.widget<TvArrangeRow>(row).focusNode!.requestFocus();
    await tester.pumpAndSettle();
  }

  testWidgets(
    'TV suggestion gear edits only applicable actions and restores focus',
    (tester) async {
      final prefs = GetIt.instance<UserPreferences>();
      await prefs.set(
        UserPreferences.hiddenDetailButtonsTv,
        'seerrWatchlist,admin',
      );
      final suggestion = await loadSuggestion(_Seerr(), 'tv');
      await run(
        tester,
        suggestion: suggestion,
        checkEditor: () async {
          final gear = find.byIcon(Icons.settings);
          final bookmark = find.byIcon(Icons.bookmark_border);
          expect(find.byIcon(Icons.add), findsOneWidget);
          expect(bookmark, findsOneWidget);
          expect(find.byIcon(Icons.movie_outlined), findsOneWidget);
          await tester.tap(gear);
          await tester.pumpAndSettle();
          expect(find.text('Suggestions'), findsOneWidget);
          expect(
            tester
                .widgetList<TvArrangeRow>(find.byType(TvArrangeRow))
                .map((row) => row.title),
            ['Watchlist', 'Trailer'],
          );
          await focusEditorRow(tester, 'seerrWatchlist');
          await tester.sendKeyEvent(LogicalKeyboardKey.select);
          await tester.pumpAndSettle();
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(find.text('Suggestions'), findsNothing);
          expect(bookmark, findsNothing);
          expect(Focus.of(tester.element(gear)).hasFocus, isTrue);
          expect(
            prefs.get(UserPreferences.hiddenDetailButtonsTv),
            'seerrWatchlist,admin',
          );
          expect(
            prefs.get(UserPreferences.hiddenSuggestionButtonsTv),
            'seerrWatchlist',
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.select);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Arrange Rows'));
          await tester.pumpAndSettle();
          await focusEditorRow(tester, 'seerrWatchlist');
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
          await tester.pumpAndSettle();
          await tester.sendKeyEvent(LogicalKeyboardKey.select);
          await tester.pumpAndSettle();
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(bookmark, findsOneWidget);
          expect(
            tester.getCenter(bookmark).dx,
            greaterThan(tester.getCenter(find.byIcon(Icons.movie_outlined)).dx),
          );
          expect(Focus.of(tester.element(gear)).hasFocus, isTrue);
        },
      );
    },
  );

  for (final type in ['movie', 'tv']) {
    testWidgets('a $type suggestion can be bookmarked without a request', (
      tester,
    ) async {
      final repo = _Seerr();
      final suggestion = await loadSuggestion(repo, type, canRequest: false);
      when(() => repo.addToWatchlist(tmdbId: 42, mediaType: type))
          .thenAnswer((_) async {});
      when(() => repo.removeFromWatchlist(tmdbId: 42, mediaType: type))
          .thenAnswer((_) async {});
      await run(
        tester,
        suggestion: suggestion,
        checkEditor: () async {
          expect(find.byIcon(Icons.add), findsNothing);
          await tester.tap(find.byIcon(Icons.bookmark_border));
          await tester.pumpAndSettle();
          verify(() => repo.addToWatchlist(tmdbId: 42, mediaType: type))
              .called(1);
          await tester.tap(find.byIcon(Icons.bookmark));
          await tester.pumpAndSettle();
          verify(() => repo.removeFromWatchlist(tmdbId: 42, mediaType: type))
              .called(1);
          expect(find.byIcon(Icons.bookmark_border), findsOneWidget);
        },
      );
    });
  }

  testWidgets(
    'the gear stays reachable when every secondary action is hidden',
    (tester) async {
      final prefs = GetIt.instance<UserPreferences>();
      await prefs.set(
        UserPreferences.hiddenSuggestionButtonsTv,
        'seerrWatchlist',
      );
      final suggestion = await loadSuggestion(
        _Seerr(),
        'movie',
        canRequest: false,
      );
      await run(
        tester,
        suggestion: suggestion,
        modernStyle: true,
        checkEditor: () async {
          expect(find.byIcon(Icons.bookmark_border), findsNothing);
          final gear = find.byIcon(Icons.settings);
          Focus.of(tester.element(gear)).requestFocus();
          await tester.pumpAndSettle();
          await tester.sendKeyEvent(LogicalKeyboardKey.select);
          await tester.pumpAndSettle();
          await focusEditorRow(tester, 'seerrWatchlist');
          await tester.sendKeyEvent(LogicalKeyboardKey.select);
          await tester.pumpAndSettle();
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(find.byIcon(Icons.bookmark_border), findsOneWidget);
          expect(Focus.of(tester.element(gear)).hasFocus, isTrue);
        },
      );
    },
  );

  testWidgets(
    'watchlist failure restores the bookmark and explains the failure',
    (tester) async {
      final repo = _Seerr();
      final suggestion = await loadSuggestion(repo, 'movie');
      when(() => repo.addToWatchlist(tmdbId: 42, mediaType: 'movie'))
          .thenThrow(Exception('server unavailable'));
      await run(
        tester,
        suggestion: suggestion,
        checkEditor: () async {
          await tester.tap(find.byIcon(Icons.bookmark_border));
          await tester.pumpAndSettle();
          expect(find.byIcon(Icons.bookmark_border), findsOneWidget);
          expect(find.text("Couldn't update watchlist"), findsOneWidget);
        },
      );
    },
  );

  testWidgets('Kids Mode offers neither the suggestion editor nor a bookmark', (
    tester,
  ) async {
    await GetIt.instance<UserPreferences>().set(
      UserPreferences.kidsModeEnabled,
      true,
    );
    final suggestion = await loadSuggestion(_Seerr(), 'tv');
    await run(
      tester,
      suggestion: suggestion,
      checkEditor: () async {
        expect(find.byIcon(Icons.settings), findsNothing);
        expect(find.byIcon(Icons.bookmark_border), findsNothing);
      },
    );
  });

  testWidgets('TV admin edits the row limit and navigates extra rows', (
    tester,
  ) async {
    final users = GetIt.instance<UserRepository>();
    when(() => users.currentUser).thenReturn(
      PrivateUser(
        id: 'admin',
        name: 'Admin',
        serverId: 'server-1',
        accessToken: '',
        lastUsed: DateTime(2026),
        isAdministrator: true,
      ),
    );
    final prefs = GetIt.instance<UserPreferences>();
    await run(
      tester,
      modernStyle: true,
      checkEditor: () async {
        await tester.tap(find.byIcon(Icons.settings));
        await tester.pumpAndSettle();
        expect(find.text('Edit · Action Buttons'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Buttons per row'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('2').last);
        await tester.pumpAndSettle();
        expect(prefs.get(UserPreferences.detailButtonsPerRowTv), 2);
        final restartLabel = find.text('Restart');
        await focusEditorRow(tester, 'restart');
        final position = tester.getCenter(restartLabel);
        final focus = FocusManager.instance.primaryFocus;
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        await tester.pumpAndSettle();
        expect(
          prefs.get(UserPreferences.hiddenDetailButtonsTv),
          contains('restart'),
        );
        expect(tester.getCenter(restartLabel), position);
        expect(FocusManager.instance.primaryFocus, same(focus));
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        await tester.pumpAndSettle();
        expect(
          prefs.get(UserPreferences.hiddenDetailButtonsTv),
          isNot(contains('restart')),
        );
        expect(tester.getCenter(restartLabel), position);
        expect(FocusManager.instance.primaryFocus, same(focus));
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Buttons per row'), findsNothing);
        await tester.tap(find.byIcon(Icons.expand_more));
        await tester.pumpAndSettle();
        final restart = find.byIcon(Icons.restart_alt);
        final watched = find.byIcon(Icons.check_circle_outline);
        final admin = find.byIcon(Icons.settings);
        expect(tester.getCenter(restart).dy, tester.getCenter(watched).dy);
        expect(
          tester.getCenter(admin).dy,
          greaterThan(tester.getCenter(watched).dy),
        );
        Focus.of(tester.element(restart)).requestFocus();
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(Focus.of(tester.element(restart)).hasFocus, isFalse);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pumpAndSettle();
        expect(Focus.of(tester.element(restart)).hasFocus, isTrue);
      },
    );
  });

  testWidgets('a hidden Restart stays off even with playback progress', (
    tester,
  ) async {
    PlatformDetection.setInterfaceLayout(InterfaceLayout.tv);
    await GetIt.instance<UserPreferences>().set(
      UserPreferences.hiddenDetailButtonsTv,
      'restart',
    );
    await run(
      tester,
      modernStyle: true,
      checkEditor: () async {
        expect(find.byIcon(Icons.restart_alt), findsNothing);
        expect(find.byIcon(Icons.play_arrow), findsOneWidget);
      },
    );
  });

  testWidgets('focus stays on Watched when Restart leaves the row', (
    tester,
  ) async {
    await run(tester);
  });

  testWidgets('focus stays on Watched in the modern row', (tester) async {
    await run(tester, modernStyle: true);
  });

  testWidgets('focus stays on Watched in the scrolling row', (tester) async {
    await run(tester, buttonLimit: -1);
  });

  testWidgets('a scrolling row keeps Watched in view when Restart leaves', (
    tester,
  ) async {
    // One button wide, so Watched is the only one showing when it's pressed.
    await run(tester, buttonLimit: -1, rowWidth: 200);
  });

  testWidgets('focus stays on Watched in the second line', (tester) async {
    await run(tester, buttonLimit: 2);
  });

  testWidgets('focus stays on Watched with the modern page nodes', (
    tester,
  ) async {
    await run(tester, modernStyle: true, hostNodes: true);
  });

  testWidgets('focus stays on Watched in the nouveau row', (tester) async {
    await run(tester, nouveauStyle: true);
  });

  testWidgets(
    'focus follows Watched out of the second line with the modern page nodes',
    (tester) async {
      await run(tester, modernStyle: true, buttonLimit: 2, hostNodes: true);
    },
  );
}
