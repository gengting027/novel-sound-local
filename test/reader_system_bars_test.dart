import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/pages/reader_page.dart';
import 'package:fqapp/widgets/wenku/wenku_segments.dart';
import 'package:fqapp/services/app_theme.dart';
import 'package:fqapp/services/reader_preferences.dart';
import 'package:fqapp/widgets/reader/reader_paged_view.dart';
import 'support/fakes.dart';
import 'support/reader_settings_nav.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('fqapp/reader');
  final calls = <MethodCall>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    calls.clear();
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  List<bool> immersiveRequests() => calls
      .where((call) => call.method == 'setImmersive')
      .map((call) => call.arguments['enabled'] as bool)
      .toList();

  testWidgets('status bar switch applies and persists both choices', (
    tester,
  ) async {
    // 默认显示状态栏：先关再开。
    for (final visible in [false, true]) {
      await pumpReaderWidget(tester, MaterialApp(home: _reader()));
      await pumpReaderAndSettle(tester);
      await tester.tapAt(tester.getRect(_surface).center);
      await pumpReaderAndSettle(tester);
      await tester.tap(find.byKey(const ValueKey('reader-settings')));
      await pumpReaderAndSettle(tester);
      // 状态栏/导航栏开关在「屏幕」分类里。
      await openReaderSettingsCategory(tester, 'page');
      final row = find
          .ancestor(of: find.text('系统状态栏'), matching: find.byType(Row))
          .first;
      final toggle = find.descendant(
        of: row,
        matching: find.byType(AppGlassSwitch),
      );
      await tester.ensureVisible(toggle);
      expect(tester.widget<AppGlassSwitch>(toggle).value, !visible);
      await tester.tap(toggle);
      await pumpReaderAndSettle(tester);
      expect(tester.widget<AppGlassSwitch>(toggle).value, visible);
      await closeReaderSettingsSheet(tester);
      final request = calls.lastWhere((call) => call.method == 'setImmersive');
      expect(request.arguments['enabled'], isTrue);
      expect(request.arguments['showStatusBar'], visible);
      expect((await ReaderPreferences.load()).showSystemStatusBar, visible);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpReaderAndSettle(tester);
    }
  });

  testWidgets(
    'saved system status bar stays visible after resume and navigation',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'reader_show_system_status_bar': true,
      });
      final navigator = GlobalKey<NavigatorState>();
      await pumpReaderWidget(
        tester,
        MaterialApp(navigatorKey: navigator, home: _reader()),
      );
      await pumpReaderAndSettle(tester);

      void expectStatusBarVisible() {
        final request = calls.lastWhere(
          (call) => call.method == 'setImmersive',
        );
        expect(request.arguments['enabled'], isTrue);
        expect(request.arguments['showStatusBar'], isTrue);
      }

      expectStatusBarVisible();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await pumpReaderAndSettle(tester);
      expectStatusBarVisible();
      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const Scaffold()),
      );
      await pumpReaderAndSettle(tester);
      expect(immersiveRequests().last, isFalse);
      navigator.currentState!.pop();
      await pumpReaderAndSettle(tester);
      expectStatusBarVisible();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('system bars follow reader route and foreground ownership', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    await pumpReaderWidget(
      tester,
      MaterialApp(navigatorKey: navigator, home: const Scaffold()),
    );
    navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => _reader()),
    );
    await pumpReaderAndSettle(tester);
    expect(immersiveRequests(), [true]);
    final viewport = tester.getRect(_surface);
    final layout = tester
        .widget<ReaderPagedView>(find.byType(ReaderPagedView))
        .layout;
    for (var i = 0; i < 2; i++) {
      await tester.tapAt(viewport.center);
      await pumpReaderAndSettle(tester);
      expect(tester.getRect(_surface), viewport);
      expect(
        tester.widget<ReaderPagedView>(find.byType(ReaderPagedView)).layout,
        same(layout),
      );
    }
    expect(immersiveRequests(), [true]);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(calls.any((call) => call.method == 'suspend'), isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pumpReaderAndSettle(tester);
    expect(immersiveRequests().last, isTrue);

    navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Other page')),
      ),
    );
    await pumpReaderAndSettle(tester);
    expect(immersiveRequests().last, isFalse);
    calls.clear();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pumpReaderAndSettle(tester);
    expect(immersiveRequests(), isNot(contains(true)));
    navigator.currentState!.pop();
    await pumpReaderAndSettle(tester);
    expect(immersiveRequests().last, isTrue);
    navigator.currentState!.pop();
    await pumpReaderAndSettle(tester);
    expect(calls.any((call) => call.method == 'stop'), isTrue);
    final count = immersiveRequests().length;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pumpReaderAndSettle(tester);
    expect(immersiveRequests(), hasLength(count));
  });

  testWidgets('empty reader does not hide system navigation', (tester) async {
    await pumpReaderWidget(tester, MaterialApp(home: _reader(empty: true)));
    await pumpReaderAndSettle(tester);
    expect(find.text('暂无可阅读章节'), findsOneWidget);
    expect(immersiveRequests(), isNot(contains(true)));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final mode in ['paged', 'scroll']) {
    testWidgets(
      '$mode paints full background but keeps content below a cutout',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'reader_page_mode': mode,
          'reader_show_reading_info': false,
          'reader_show_system_status_bar': true,
        });
        await tester.binding.setSurfaceSize(const Size(390, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await pumpReaderWidget(
          tester,
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                padding: EdgeInsets.zero,
                viewPadding: EdgeInsets.zero,
                displayFeatures: const [
                  ui.DisplayFeature(
                    bounds: Rect.fromLTWH(170, 8, 50, 32),
                    type: ui.DisplayFeatureType.cutout,
                    state: ui.DisplayFeatureState.unknown,
                  ),
                ],
              ),
              child: child!,
            ),
            home: _reader(),
          ),
        );
        await pumpReaderAndSettle(tester);
        expect(
          tester.getRect(find.byType(Scaffold)),
          const Rect.fromLTWH(0, 0, 390, 800),
        );
        final viewport = tester.getRect(_surface);
        expect(viewport.top, greaterThanOrEqualTo(40));
        await tester.tapAt(viewport.center);
        await pumpReaderAndSettle(tester);
        expect(
          tester.getRect(find.byTooltip('返回书籍')).top,
          greaterThanOrEqualTo(40),
        );
        expect(tester.getRect(_surface), viewport);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  for (final bottom in [24.0, 48.0]) {
    for (final mode in ['paged', 'scroll']) {
      testWidgets('$mode keeps content and controls above a $bottom inset', (
        tester,
      ) async {
        SharedPreferences.setMockInitialValues({
          'reader_page_mode': mode,
          'reader_show_reading_info': false,
        });
        await tester.binding.setSurfaceSize(const Size(390, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final padding = EdgeInsets.only(top: 32, bottom: bottom);
        await pumpReaderWidget(
          tester,
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(padding: padding, viewPadding: padding),
              child: child!,
            ),
            home: _reader(),
          ),
        );
        await pumpReaderAndSettle(tester);
        final viewport = tester.getRect(_surface);
        expect(viewport.top, greaterThanOrEqualTo(32));
        expect(viewport.bottom, lessThanOrEqualTo(800 - bottom));
        await tester.tapAt(viewport.center);
        await pumpReaderAndSettle(tester);
        final settings = tester.getRect(
          find.byKey(const ValueKey('reader-settings')),
        );
        expect(settings.bottom, lessThanOrEqualTo(800 - bottom));
        expect(tester.getRect(_surface), viewport);
        // 新版顶栏没有收起钮：点正文区即可收起菜单。
        await tester.tapAt(viewport.center);
        await pumpReaderAndSettle(tester);
        expect(tester.getRect(_surface), viewport);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}

final _surface = find.byKey(const ValueKey('reader-page-surface'));

ReaderPage _reader({bool empty = false}) => ReaderPage(
  bookId: 'system-bars-test',
  title: '安全区测试',
  chapters: empty ? [] : [Chapter(itemId: 'c1', title: '第一章', volumeName: '')],
  startIndex: 0,
  readerStore: MemoryReaderStore(),
  chapterCache: MemoryChapterCache(),
  chapterLoader: (_) async =>
      List.generate(45, (index) => '第 $index 段阅读正文。').join('\n\n'),
);
