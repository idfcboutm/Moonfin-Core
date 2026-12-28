import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/data/models/aggregated_item.dart';
import 'package:moonfin/data/services/background_service.dart';
import 'package:moonfin/ui/screens/home/home_row_selection.dart';

class _Backgrounds extends Mock implements BackgroundService {}

void main() {
  const card = AggregatedItem(id: '1', serverId: 's', rawData: {});
  late _Backgrounds backgrounds;

  setUpAll(() => registerFallbackValue(BlurContext.browsing));

  setUp(() {
    backgrounds = _Backgrounds();
    when(() => backgrounds.backgroundStream)
        .thenAnswer((_) => const Stream.empty());
    GetIt.instance.registerSingleton<BackgroundService>(backgrounds);
  });

  tearDown(() => GetIt.instance.reset());

  testWidgets('a restored backdrop leaves the current item metadata untouched', (tester) async {
    var visible = false;
    final selection = HomeRowSelection(isOnTop: () => visible);
    addTearDown(selection.dispose);
    selection.item.value = card;
    selection.restoreBackground();
    verifyNever(() => backgrounds.setBackground(any(), context: any(named: 'context')));
    visible = true;
    selection.restoreBackground();
    const updated = AggregatedItem(id: '1', serverId: 's', rawData: {'SeerrStatus': 2});
    selection.item.value = updated;
    await tester.pump(const Duration(milliseconds: 400));
    expect(selection.item.value, same(updated));
    verify(() => backgrounds.setBackground(card, context: BlurContext.browsing)).called(1);
  });

  // Closing the shuffle dialog on More info selects the row's card again, and
  // the details page is open before that card's backdrop is due.
  testWidgets('a page opened over the rows keeps its own backdrop', (
    tester,
  ) async {
    var onTop = true;
    final selection = HomeRowSelection(isOnTop: () => onTop);
    addTearDown(selection.dispose);

    selection.select(card);
    await tester.pump(const Duration(milliseconds: 150));
    onTop = false;
    await tester.pump(const Duration(milliseconds: 200));
    verifyNever(
      () => backgrounds.setBackground(any(), context: any(named: 'context')),
    );

    onTop = true;
    selection.select(card);
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 200));
    verify(() => backgrounds.setBackground(card, context: BlurContext.browsing))
        .called(1);
  });
}
