import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fqapp/services/chapter_text_formatter.dart';
import 'package:fqapp/services/reader_preferences.dart';
import 'package:fqapp/widgets/reader/reader_chapter_layout.dart';
import 'package:fqapp/widgets/reader/reader_paged_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('boundary page timer', () {
    Future<ReaderPagedViewState> pumpPaged(
      WidgetTester tester, {
      required List<int> boundaries,
      required List<int> taps,
      bool hasNextChapter = true,
      VoidCallback? onBookEnd,
    }) async {
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final key = GlobalKey<ReaderPagedViewState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReaderPagedView(
              key: key,
              layout: _plainLayout(),
              pageIndex: 0,
              hasPreviousChapter: false,
              hasNextChapter: hasNextChapter,
              onPageChanged: (_) {},
              onBoundary: (direction) async => boundaries.add(direction),
              onDragStart: () {},
              turnStyle: ReaderPageTurnStyle.none,
              backgroundColor: Colors.white,
              onBookEnd: onBookEnd,
              endPage: Center(
                child: ElevatedButton(
                  key: const ValueKey('b10-end-marker'),
                  onPressed: () => taps.add(1),
                  child: const Text('本章完'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return key.currentState!;
    }

    testWidgets(
      'turning past the last page with a next chapter requests the boundary directly',
      (tester) async {
        final boundaries = <int>[];
        final taps = <int>[];
        final state = await pumpPaged(
          tester,
          boundaries: boundaries,
          taps: taps,
        );
        state.turnPage(1);
        await tester.pump();
        await tester.pump();
        // The end page is only a stop for the final chapter; with a next
        // chapter the turn crosses the boundary directly.
        expect(find.byKey(const ValueKey('b10-end-marker')), findsNothing);
        expect(boundaries, equals([1]));
        expect(taps, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets("the final chapter's end page is a stable stop", (
      tester,
    ) async {
      final boundaries = <int>[];
      final taps = <int>[];
      var bookEnded = 0;
      final state = await pumpPaged(
        tester,
        boundaries: boundaries,
        taps: taps,
        hasNextChapter: false,
        onBookEnd: () => bookEnded++,
      );
      state.turnPage(1);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('b10-end-marker')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('b10-end-marker')));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(taps, hasLength(1));
      expect(boundaries, isEmpty);
      expect(bookEnded, 1);
      expect(tester.takeException(), isNull);
    });
  });
}

ReaderChapterLayout _plainLayout() {
  const viewport = Size(400, 800);
  final spec = ReaderLayoutSpec(
    viewport: viewport,
    textScaler: TextScaler.noScaling,
    preferences: const ReaderPreferences(),
    fontFamily: null,
  );
  return ReaderChapterLayout(
    title: '第一章',
    content: ChapterContent(
      blocks: [const ChapterParagraph('第一段话。', paraIndex: 0)],
    ),
    spec: spec,
  );
}
