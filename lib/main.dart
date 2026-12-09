import 'dart:io' show Platform, stderr;

import 'services/tablet_preferences.dart';
import 'widgets/tablet_layout.dart';
import 'widgets/liquid_theme_reveal.dart';
import 'widgets/desktop_app_frame.dart';
import 'services/desktop_platform.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart'
    show LicenseRegistry, LicenseEntryWithLineBreaks;
import 'package:flutter/services.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';

import 'dart:async';


import 'services/linux_platform.dart';
import 'services/ios_platform.dart';

import 'pages/library_page.dart';
import 'pages/mine_page.dart';
import 'pages/reading_statistics_page.dart';
import 'pages/theme_page.dart';
import 'services/app_log.dart';
import 'services/frame_stats.dart';
import 'services/shell_visibility.dart';
import 'services/app_theme.dart';
import 'services/app_theme_style.dart';
import 'services/appearance_prewarm.dart';
import 'services/app_style_tokens.dart';
import 'services/sync/multi_device_sync_service.dart';
import 'services/legacy_encrypted_hive_migration.dart';
import 'services/fair_memory.dart';
import 'services/haptic_preferences.dart';
import 'services/library_store.dart';
import 'services/legacy_ui_notice.dart';
import 'services/shelf_group_store.dart';
import 'services/shelf_store.dart';
import 'services/shelf_view_store.dart';
import 'services/secure_key_provider.dart';
import 'services/startup_failure.dart';
import 'services/third_party_licenses.dart';
import 'widgets/lazy_indexed_stack.dart';
import 'widgets/app_ui/app_ui_scope.dart';
import 'widgets/dock_auto_hide.dart';
import 'widgets/shell_dock.dart';
import 'widgets/home/home_design.dart';
import 'widgets/home/home_skeleton.dart';
import 'widgets/home/classic_home_skeleton.dart';

Future<void> main() async {
  // 绑定初始化与 runApp 必须处在同一个 Zone：此前 `ensureInitialized` 在
  // Zone 外、`runApp` 在 `runZonedGuarded` 里，Flutter 每次冷启动都会断言
  // 「Zone mismatch」并把它当成框架异常抛出来（真机 app.log 每次启动一条
  // `[E] framework: Zone mismatch`，2026-10-25），把真正的异常淹没在启动
  // 噪声里。因此整条启动流程收进同一个受保护的 Zone。
  await runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    // 装配失败不许挡住界面：记一条错误后照常 runApp，各页面自行退化。
    try {
      await _prepareRuntime();
    } catch (error, stack) {
      AppLog.e('main', '启动装配失败，继续挂载界面', error: error, stack: stack);
    }
    // 首帧主题：本地数据还没读完就画骨架，会让「系统浅色 + 应用内强制深色 /
    // 墨水屏」的用户先闪一整屏浅色。外观偏好只有几个键，读它比整包本地数据
    // 快得多，所以先单独预热一次，再进 runApp。
    //
    // 但这条 I/O 走平台通道，不能无上限地挡住 runApp：超时就用默认值启动，
    // `_loadLocalData` 后面还会再读一次并纠正。
    await primeWithBudget(const Duration(milliseconds: 300));
    runApp(const ProviderScope(child: FqApp()));
    if (isMacOSDesktop && Platform.environment['FQAPP_MACOS_SMOKE'] == '1') {
      WidgetsBinding.instance.waitUntilFirstFrameRasterized
          .then((_) => stderr.writeln('fqapp: first frame rasterized'))
          .ignore();
    }
  }, (error, stack) => AppLog.e('zone', '未捕获异步异常', error: error, stack: stack));
}

/// `runApp` 之前的运行时装配：桌面窗口回调、应用内日志。
/// 这些都不决定界面能不能起来，所以失败只记日志（见 [main]）。
Future<void> _prepareRuntime() async {
  registerPortedUiLicenses();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'sync_storage',
    ], await rootBundle.loadString('assets/licenses/sync_storage.txt'));
  });
  if (isLinuxDesktop) await LinuxPlatform.install();
  if (isWindowsDesktop || isMacOSDesktop) {
    await DesktopPlatform.instance.initialize();
  }
  // iOS 的窗口/文件通路接到 Dart 侧实现（见 ios_platform.dart）。
  if (isIOSPlatform) await IosPlatform.install();
  // 应用内日志：接管 debugPrint 与 FlutterError.onError，未处理异步异常由
  // [main] 的 runZonedGuarded 捕获；文件持久化异步开启，失败只退回内存模式。
  AppLog.instance.install();
  unawaited(AppLog.instance.startPersistence());
  // 帧耗时采样（debug/profile）：真机上唯一能拿到 UI/raster 拆分的手段。
  // release 里 install() 直接返回，不产生任何开销。
  FrameStats.install();
  if (isMediaDesktop) {
    DesktopPlatform.instance.beforeClose = LinuxPlatform.beforeClose = () async {
      try {
        await FairMemoryService.instance.flushForExit();
        // 退出前把未落盘的进度推一次，避免「明明看完了却停在上次的位置」。
        await MultiDeviceSyncService.instance.shutdown();
      } finally {
        await Hive.close();
      }
    };
  }
}

Future<void> _initializeLocalData() {
  final initialization = _loadLocalData();
  if (isLinuxDesktop) LinuxPlatform.localDataInitialization = initialization;
  return initialization;
}

Future<void> _loadLocalData() async {
  await StartupFailure.run(StartupStage.hive, () => Hive.initFlutter());
  await StartupFailure.run(StartupStage.hive, LegacyEncryptedHiveMigration.run);
  // 以下初始化互相独立（各开各的 box / 各读各的配置），串行等只会把
  // 磁盘 I/O 叠加到冷启动里；并行发起，失败语义与串行时一致：必需项
  // （书架/历史）失败仍使启动失败，可选项各自吞错退化。
  Future<void> optional(Future<void> Function() run) async {
    try {
      await run();
    } catch (error, stack) {
      // 可选项失败时启动照常继续，但必须留下可检索的记录，否则一个永远
      // 打不开的可选 box 会以「某功能默默不生效」的形式表现出来。
      AppLog.w('startup', '可选本地数据初始化失败，已跳过', error: error, stack: stack);
    }
  }

  // SharedPreferences 与主题样式原本串在并行段之后：闸门要等它们依次返回，
  // 冷启动因此多出两轮顺序 I/O。并入并行段后，闸门时长从「两段串行」变成
  // 「取最慢的一段」——等待感来自最慢的那项，不是项数之和（#318）。
  final spFuture = StartupFailure.run(
    StartupStage.sharedPreferences,
    SharedPreferences.getInstance,
  );
  final themeStyleFuture = AppThemeStyleStore.instance.load();

  await Future.wait<void>([
    // Load before interactive pages mount, so a saved opt-out applies at launch.
    optional(HapticPreferences.instance.load),
    StartupFailure.run(StartupStage.history, LibraryStore.instance.init),
    StartupFailure.run(StartupStage.shelf, ShelfStore.instance.init),
    // 书架分组与视图偏好都在书架数据之后装配：页面首帧就能读到版式，
    // 分组只在就绪后参与筛选（未就绪时安全降级）。两者都是可选数据，
    // 打不开时页面退化为「全部 / 默认版式」而不是拖住启动。
    optional(ShelfGroupStore.instance.init),
    optional(ShelfViewStore.instance.load),
    // 主题样式与 SharedPreferences 一并并行：两者都是启动链上的必要项，
    // 不该排在并行段之后串行等。prefs 读失败即启动失败(失败页 + 重试);
    // 样式 store 是可选外观偏好,内部吞错,读失败只回落默认外观(#421)。
    spFuture,
    optional(() async => TabletPreferences.instance.load(await spFuture)),
    themeStyleFuture,
  ]);
  // Until the saved profile loads, retain history so a startup write cannot
  // turn old cloud records into deletions.
  LibraryStore.instance.keepHistoryForSync = true;
  // 多端同步的网络或安全存储故障不阻塞本机阅读。旧 WebDAV 配置由统一服务
  // 只读接管，绝不在这里启动云端覆盖流程。
  unawaited(
    optional(() async {
      final sync = MultiDeviceSyncService.instance;
      await sync.initialize();
    }),
  );
  // 小米澎湃 OS 公平运行内存：注册 TRIM/KILL 通道回调。必须在启动时构造，
  // 否则广播到达时 Dart 侧还没有处理函数，原生侧只能按“未处理”回。
  FairMemoryService.instance.init();
  final sp = await spFuture;
  await StartupFailure.run(StartupStage.sharedPreferences, () {
    // Note: Optional preference schemas cannot block local data startup; see
    // .agents/notes/implemented/bug-fix/2026-09-17-persistent-data-and-web-cancellation.md.
    final savedTheme = sp.get(themeModeKey);
    themeModeNotifier.value = themeModeFromName(
      savedTheme is String ? savedTheme : null,
    );
    // 墨水屏模式与深色模式同为可选偏好：读不到退化为关闭，不拖住启动。
    einkModeNotifier.value = sp.getBool(einkModeKey) ?? false;
    // OLED 纯黑与墨水屏互斥；两个旧值同时为 true 时墨水屏优先。
    oledModeNotifier.value = sp.getBool(oledModeKey) ?? false;
    themeTransitionEnabledNotifier.value =
        sp.get(themeTransitionEnabledKey) is bool
        ? sp.getBool(themeTransitionEnabledKey)!
        : true;
  });
}

class FqApp extends StatefulWidget {
  const FqApp({super.key, this.initializer, this.styleStore});

  /// Test seams for the real production tree. Production leaves them null:
  /// startup uses [_initializeLocalData] and appearance reads the
  /// device-wide [AppThemeStyleStore.instance].
  @visibleForTesting
  final Future<void> Function()? initializer;
  @visibleForTesting
  final AppThemeStyleStore? styleStore;

  @override
  State<FqApp> createState() => _FqAppState();
}

class _FqAppState extends State<FqApp> {
  AppThemeStyleStore get _styleStore =>
      widget.styleStore ?? AppThemeStyleStore.instance;
  final _desktopRoutes = DesktopRouteObserver();
  final _navigatorKey = isMediaDesktop
      ? DesktopPlatform.navigatorKey
      : GlobalKey<NavigatorState>();
  final _localDataReady = Completer<void>();
  bool _lastMaterialEink = einkModeNotifier.value;

  Future<void> _initializeData() async {
    await (widget.initializer ?? _initializeLocalData)();
    if (!_localDataReady.isCompleted) _localDataReady.complete();
  }

  @override
  void dispose() {
    if (!_localDataReady.isCompleted) _localDataReady.complete();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeModeNotifier,
      builder: (context, mode, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: einkModeNotifier,
          builder: (context, eink, _) {
            return ValueListenableBuilder<bool>(
              valueListenable: oledModeNotifier,
              builder: (context, oled, _) {
                // 墨水屏强制浅色纯黑白：深色反白在墨水屏上残影最重。
                final effectiveMode = eink ? ThemeMode.light : mode;
                return ListenableBuilder(
                  listenable: Listenable.merge([
                    _styleStore,
                    themeTransitionEnabledNotifier,
                  ]),
                  builder: (context, _) {
                    // E-ink also suppresses the transition when leaving it.
                    final suppressThemeTween =
                        eink ||
                        _lastMaterialEink ||
                        themeTransitionEnabledNotifier.value;
                    _lastMaterialEink = eink;
                    return MaterialApp(
                      navigatorKey: _navigatorKey,
                      navigatorObservers: [
                        if (isWindowsDesktop) _desktopRoutes,
                      ],
                      builder: (context, child) {
                        final palette = HomePalette.of(context);
                        final content = TabletLayout(
                          preference: TabletPreferences.instance.enabled,
                          child: child ?? const SizedBox.shrink(),
                        );
                        // One live presentation scope above the root Navigator,
                        // so pushed routes, nested Navigators and every Overlay
                        // entry read the same discrete style. It is installed in
                        // the builder (not in a page) on purpose; see
                        // [AppUiScope].
                        return LiquidThemeReveal(
                          brightness: Theme.of(context).brightness,
                          enabled: themeTransitionEnabledNotifier.value,
                          eink: eink,
                          child: AppUiScope(
                            store: _styleStore,
                            child: AnnotatedRegion<SystemUiOverlayStyle>(
                              // Routes without an AppBar need a live fallback above
                              // the Navigator; the covered root route cannot paint
                              // its style. Reader/video annotations still override
                              // this default.
                              value:
                                  (palette.dark
                                          ? SystemUiOverlayStyle.light
                                          : SystemUiOverlayStyle.dark)
                                      .copyWith(
                                        statusBarColor: palette.canvas,
                                        systemNavigationBarColor:
                                            palette.canvas,
                                        systemNavigationBarDividerColor:
                                            palette.canvas,
                                        systemNavigationBarIconBrightness:
                                            palette.dark
                                            ? Brightness.light
                                            : Brightness.dark,
                                      ),
                              child: isWindowsDesktop
                                  ? DesktopAppFrame(child: content)
                                  : content,
                            ),
                          ),
                        );
                      },
                      title: '什锦铺',
                      debugShowCheckedModeBanner: false,
                      // OLED 纯黑只在深色下生效（浅色时 createTheme 直接忽略）。
                      theme: _theme(
                        Brightness.light,
                        eink: eink,
                        oled: oled,
                        style: _styleStore.value,
                      ),
                      darkTheme: _theme(
                        Brightness.dark,
                        eink: eink,
                        oled: oled,
                        style: _styleStore.value,
                      ),
                      themeMode: effectiveMode,
                      // The old-theme snapshot owns the reveal. Never blend the
                      // live target underneath it; disabled keeps the old path.
                      themeAnimationDuration: suppressThemeTween
                          ? Duration.zero
                          : kThemeAnimationDuration,
                      // 全 App 文案是中文，系统文本菜单（复制/粘贴/全选）与 Material
                      // 内置文案也必须跟着中文：缺 delegates 时一律回退英文（#79）。
                      locale: const Locale('zh', 'CN'),
                      supportedLocales: const [
                        Locale('zh', 'CN'),
                        Locale('en'),
                      ],
                      localizationsDelegates:
                          GlobalMaterialLocalizations.delegates,
                      home: AppBootstrap(
                        initializer: _initializeData,
                        child: const RootShell(),
                      ),
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  ThemeData _theme(
    Brightness brightness, {
    bool eink = false,
    bool oled = false,
    AppThemeStyle style = AppThemeStyle.archive,
  }) => AppTheme.createTheme(
    brightness,
    einkMode: eink,
    oledMode: oled,
    style: style,
  );
}

/// Opens local data before any page can access LibraryStore's boxes. Failed
/// initialization is retryable without clearing or replacing the user's data.
/// See .agents/notes/implemented/bug-fix/2026-09-17-reviewed-runtime-boundaries.md.
class AppBootstrap extends StatefulWidget {
  final Widget child;
  final Future<void> Function()? initializer;

  const AppBootstrap({super.key, required this.child, this.initializer});

  @override
  State<AppBootstrap> createState() => _AppBootstrapState();
}

class _AppBootstrapState extends State<AppBootstrap> {
  bool _initializing = false;
  bool _ready = false;
  bool _failed = false;
  StartupStage? _failedStage;
  String _failureDiagnostics = '';

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    if (_initializing || _ready) return;
    setState(() {
      _initializing = true;
      _failed = false;
    });
    try {
      await (widget.initializer ?? _initializeLocalData)();
      if (mounted) setState(() => _ready = true);
    } catch (error, stack) {
      final failure = error is StartupFailure ? error : null;
      AppLog.e(
        'startup',
        '本地数据初始化失败，阶段：${failure?.stage.label ?? '未知'}',
        error: failure?.cause ?? error,
        stack: stack,
      );
      if (mounted) {
        setState(() {
          _failed = true;
          _failedStage = failure?.stage;
          _failureDiagnostics = formatLogLines(
            AppLog.instance.entries
                .where((entry) => entry.tag == 'startup' || entry.tag == 'keys')
                .toList()
                .reversed
                .take(20)
                .toList(),
          );
        });
      }
    } finally {
      _initializing = false;
    }
  }

  void _retry() {
    if (_initializing || _ready) return;
    SecureKeyProvider.instance.retryFailedLoads();
    _initialize();
  }

  Future<void> _copyDiagnostics() async {
    try {
      await Clipboard.setData(ClipboardData(text: _failureDiagnostics));
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已复制诊断，请粘贴到问题反馈中')));
    } on PlatformException {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('复制失败，请重试或长按下方日志复制')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) return widget.child;
    if (_failed) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.triangle_alert,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    const SizedBox(height: 16),
                    const Text('无法读取本地数据'),
                    const SizedBox(height: 8),
                    Text(
                      _failedStage?.hint ?? '本地数据初始化失败，请重试；若仍失败，请提供应用日志。',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 12,
                      alignment: WrapAlignment.center,
                      children: [
                        OutlinedButton(
                          onPressed: _retry,
                          child: const Text('重试'),
                        ),
                        TextButton(
                          onPressed: _copyDiagnostics,
                          child: const Text('复制诊断'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Text('诊断日志（可长按复制）'),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      height: 240,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: SingleChildScrollView(
                        primary: false,
                        child: SelectableText(
                          _failureDiagnostics,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    // 成功路径不再整屏「转圈 + 文案」：本地数据就绪前用首页骨架占住版式。
    // 骨架屏的价值正是让真卡片落位时不跳，而一句「正在读取本地数据…」配
    // 转圈只会让人读成应用卡住。提示语留给失败路径——那一屏必须说清
    // 「没读到」并给出重试（#318）。
    return Scaffold(
      body: SafeArea(
        child: Semantics(
          // 骨架是纯形状，读屏用户拿不到任何加载提示：旧实现有一句
          // 「正在读取本地数据…」，这里把它降级成无障碍标签——文案不再占屏，
          // 但状态仍然说得出。
          label: '正在读取本地数据…',
          liveRegion: true,
          child: ExcludeSemantics(
            child: CustomScrollView(
              // 滚动物理跟真实首页一致，否则骨架 → 首页时手感会变一次。
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                SliverToBoxAdapter(
                  // 骨架自带的脉动保留：它在说「还在加载」，而不是界面卡住。
                  //
                  // 代价是「本地数据未就绪」态没有静止的一帧——测试里不能靠
                  // `pumpAndSettle()` 等它停下来（会卡到超时），要用有界推进
                  // 推到目标出现为止（见 test/support/pump_until.dart 的
                  // pumpUntilFound）。
                  child: AppStyleTokens.of(context).isClassic
                      ? const ClassicHomeSkeleton()
                      : const HomeSkeleton(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class RootShell extends StatefulWidget {
  const RootShell({super.key});

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> with TickerProviderStateMixin {
  int _index = 0;
  bool _legacyNoticeScheduled = false;

  /// 页面滑动过渡动画：dock 点击 / 拖动松手 / 页面回调统一经 [_selectTab]
  /// 驱动。页面用 Stack + Transform.translate 按动画值平移（与 PageView
  /// 的滑动观感一致），但挂载时机完全可控——首次访问的目标页先在静止帧
  /// 挂载完，再启动滑动，页面构建不会冻住滑动中的 dock 高亮。
  late final AnimationController _pageMotion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  )..value = 1;

  /// 滑动动画的起点页码（可为小数：打断上一次动画时从当前显示位置继续）。
  double _pageFrom = 0;

  /// 首次访问延迟挂载的目标页：静止帧里先挂载（不 Offstage 但 Transform
  /// 放在屏外），挂载帧结束后清除并启动滑动。
  int? _premount;

  /// 预挂载世代令牌：每次实际切换自增，使待执行的预挂载 post-frame 回调
  /// 失效——同帧多次选择时只有最新一次生效，过期回调不得覆盖 _index。
  int _premountGeneration = 0;

  /// 已挂载过的 tab。未访问的页不进 Stack，避免跨多页切换把沿途页面
  /// （短剧视频流等）全部提前挂载。
  final Set<int> _visitedTabs = {0};

  /// 页面 widget 缓存：避免 AnimatedBuilder 每帧重建 widget 对象。
  /// State 由框架保活，缓存的 widget 只是配置描述，不影响主题等
  /// inherited 依赖的正常更新。
  final Map<int, Widget> _tabCache = {};

  /// 底栏滚动自动隐藏状态（对齐 PiliPlus）：body 的用户拖动驱动，
  /// bottomNavigationBar 经 [DockAutoHideSlide] 滑入滑出，切 tab 强制露出。
  ///
  /// 这套接线在 `331c58e0`（PR #429 整合）里整段丢失过，widget 与
  /// dock_auto_hide_test 一直留着、三条壳层用例却被改成了「底栏常驻」
  /// 守卫（#385/#386 也一直开着），于是按“合并事故”恢复。
  ///
  /// 短路探针：
  /// - 桌面平台：Flutter 会把 PointerScrollEvent 转成
  ///   UserScrollNotification，鼠标滚轮每格都让 dock 抖一下；PiliPlus 只有
  ///   Android/iOS，滚轮语义不同，直接禁用。
  /// - 墨水屏：局部刷新代价高，dock 显隐跳变会看到明显残影，完全禁用。
  final DockAutoHide _dockAutoHide = DockAutoHide(
    disabledProbe: () =>
        isWindowsDesktop || isLinuxDesktop || einkModeNotifier.value,
  );

  /// 盖在 RootShell 之上的路由的动画监听：子路由 pop 回 RootShell 时把
  /// dock 强制露出（对齐 PiliPlus 的 didPopNext）。
  /// 约定与 [VideoPlayerChrome] 一致：不引入全局 RouteObserver，而是订阅
  /// 本页的 secondaryAnimation，测试里裸 MaterialApp 也能生效。
  late final DockRouteReveal _dockReveal = DockRouteReveal(_dockAutoHide);

  /// 底部 tab 被选中。重复点当前 tab 时回到首页顶部。
  ///
  /// 官方把它放在底部栏而不是页内：`onBottomTabRepeatClick()` 转发到当前
  /// fragment，最终是 `scrollToPosition(0)`（BookshelfVideoTabFragment.java:247）。
  /// 首页头部是普通 sliver（不是折叠 AppBar），把 offset 归零即等价，吸顶的
  /// 分类栏会自己重新吸住。
  void _selectTab(int index) {
    // 切 tab 是「回到入口」的明确动作：dock 收起时用户够不到它，必须在
    // 这类操作里无条件露出（与 DockAutoHide.reveal 的约定一致）。
    _dockAutoHide.reveal();
    if (index != _index) {
      FrameStats.mark('shell tab $index');
      // 先广播可见性：页面据此暂停/恢复播放器与定时器，不靠 TickerMode 翻转
      // 触发整页重建。
      shellVisibleTab.value = index;
      // 任何实际切换都使待执行的预挂载回调失效，防止过期回调覆盖新选择。
      final generation = ++_premountGeneration;
      if (_visitedTabs.contains(index) ||
          einkModeNotifier.value ||
          MediaQuery.disableAnimationsOf(context)) {
        // 已访问过 / eink / 减弱动态效果：目标页已挂载（或不需要动画），
        // 直接切换，不走预挂载帧。
        final from = _currentPage();
        setState(() {
          _index = index;
          _premount = null;
          _visitedTabs.add(index);
        });
        _startPageMotion(from, index);
        return;
      }
      // 首次访问：先在静止帧把目标页挂载完（不 Offstage 但 Transform
      // 放在屏外，页面还停在旧 tab、dock 高亮未动），挂载帧结束后再
      // 同步启动页面滑动与 dock 弹簧。页面构建的开销发生在动画开始前
      // 而不是滑动中段，dock 高亮不会被冻结在中途项上再跳变。
      setState(() {
        _visitedTabs.add(index);
        _premount = index;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || generation != _premountGeneration) return;
        final from = _currentPage();
        setState(() {
          _index = index;
          _premount = null;
        });
        _startPageMotion(from, index);
      });
      return;
    }
  }

  /// 启动页面滑动：与 dock 高亮的弹簧滑动同帧开始、同起同终。
  /// [from] 必须在 setState 改变 [_index] 之前捕获（否则起点=终点，
  /// 动画无效）。eink / 系统减弱动态效果不做动画，直接落位。
  void _startPageMotion(double from, int index) {
    if (einkModeNotifier.value || MediaQuery.disableAnimationsOf(context)) {
      _pageMotion.value = 1;
      _pageFrom = index.toDouble();
      return;
    }
    _pageFrom = from;
    _pageMotion.forward(from: 0);
  }

  /// 当前显示的连续页码（动画中为小数，静止时等于 [_index]）。
  double _currentPage() =>
      _pageFrom +
      (_index - _pageFrom) * Curves.easeOutCubic.transform(_pageMotion.value);

  Widget _tabChild(int index) =>
      _tabCache.putIfAbsent(index, () => _buildTabChild(index));

  Widget _buildTabChild(int index) {
    switch (index) {
      case 0:
        return const LibraryPage(shellIndex: 0);
      case 1:
        return const ReadingStatisticsPage(asTab: true);
      default:
        return const MinePage();
    }
  }

  @override
  void initState() {
    super.initState();
    // 墨水屏切换后重建壳层:部分子组件据此降级动效。
    einkModeNotifier.addListener(_onEinkModeChanged);
    // 初始可见页：页面据此决定是否暂停定时器。
    shellVisibleTab.value = _index;
    _scheduleLegacyUiNotice();
  }

  void _onEinkModeChanged() {
    // 墨水屏开启时 dock 必须常驻（见 _dockAutoHide 的 disabledProbe）：
    // 切換前若正处于收起态，不主动 reveal 就会永远停在屏幕外。
    if (einkModeNotifier.value) _dockAutoHide.reveal();
    if (mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 子路由（详情页等）pop 回 RootShell 时把 dock 强制露出：离开前 dock
    // 可能已被滚动手势收起，但用户直觉上认为「回到入口页 dock 应该可见」。
    _dockReveal.attach(context);
  }

  /// 壳层 body 冒泡上来的用户拖动 → 底栏收起/露出。
  ///
  /// 横轴（频道 pager、卡片横排）由控制器忽略；平台与墨水屏的短路在
  /// disabledProbe 里。返回 false 让通知继续上冒，不影响既有消费者。
  bool _onShellUserScroll(UserScrollNotification notification) {
    _dockAutoHide.handleUserScroll(notification);
    return false;
  }

  void _scheduleLegacyUiNotice() {
    if (_legacyNoticeScheduled) return;
    _legacyNoticeScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_maybeShowLegacyUiNotice());
    });
  }

  Future<void> _maybeShowLegacyUiNotice() async {
    if (!mounted || !await LegacyUiNotice.shouldShow()) return;
    if (!mounted) return;
    // Mark before showing: if the process is killed while the dialog is on
    // screen, the next launch must not show it again.
    await LegacyUiNotice.markSeen();
    if (!mounted) return;
    final goToTheme = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('界面UI已升级'),
        content: const Text('新版默认使用档案界面。想继续使用经典界面，可以到「设置 → 主题」切换。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('知道了'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('去设置'),
          ),
        ],
      ),
    );
    if (!mounted || goToTheme != true) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const ThemePage()));
  }

  @override
  void dispose() {
    einkModeNotifier.removeListener(_onEinkModeChanged);
    _dockReveal.detach();
    _dockAutoHide.dispose();
    _pageMotion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (isWindowsDesktop) {
      return ValueListenableBuilder<int>(
        valueListenable: desktopTab,
        builder: (context, index, _) {
          return LazyIndexedStack(
            index: index.clamp(0, 2),
            children: const [
              LibraryPage(shellIndex: 0),
              ReadingStatisticsPage(asTab: true),
              MinePage(),
            ],
          );
        },
      );
    }
    final tablet = TabletLayout.activeOf(context);
    final palette = HomePalette.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // 系统导航栏（Android 底部系统自绘的那条）按当前画布取色。Flutter 的
    // light / dark 两套预设都把它写成纯黑底 + 白图标，浅色页面下会在最底部
    // 留一条突兀的黑带。
    final lightSystemIcons = isDark;
    return Scaffold(
      extendBody: true,
      // 状态栏图标亮度挂在壳层、按选中 tab 切换。样式放壳层而不是各页内部，
      // 是因为 IndexedStack 里未选中的页不参与绘制，页内 AnnotatedRegion
      // 切走后会残留上一个页的样式。
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value:
            (lightSystemIcons
                    ? SystemUiOverlayStyle.light
                    : SystemUiOverlayStyle.dark)
                .copyWith(
                  // 状态栏显式铺成画布色：透明状态栏在 Android 10+ 会被系统
                  // 叠一层对比度黑纱，奶白画布会被压成灰带。
                  statusBarColor: palette.canvas,
                  systemNavigationBarColor: !tablet && palette.isMinimal
                      ? palette.surface
                      : palette.canvas,
                  systemNavigationBarDividerColor: !tablet && palette.isMinimal
                      ? palette.surface
                      : palette.canvas,
                  systemNavigationBarIconBrightness: lightSystemIcons
                      ? Brightness.light
                      : Brightness.dark,
                ),
        // 底栏滚动自动隐藏（对齐 PiliPlus）：把用户拖动方向递送给控制器。
        // 弹层与上层路由不在本壳层子树、通知不会经过这里，不会被误触发。
        child: Row(
          children: [
            if (tablet)
              TabletNavigation(selected: _index, onSelected: _selectTab),
            Expanded(
              key: const ValueKey('root-tab-content'),
              child: ClipRect(
                child: NotificationListener<UserScrollNotification>(
                  onNotification: _onShellUserScroll,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final width = constraints.maxWidth;
                      return AnimatedBuilder(
                        animation: _pageMotion,
                        builder: (context, _) {
                          final page = _currentPage();
                          return Stack(
                            key: const ValueKey('root-page-stack'),
                            fit: StackFit.expand,
                            children: [
                              for (var i = 0; i < 3; i++)
                                if (_visitedTabs.contains(i))
                                  KeyedSubtree(
                                    key: ValueKey('root-tab-$i'),
                                    child: Offstage(
                                      key: ValueKey('root-tab-offstage-$i'),
                                      // 静止时只显示当前页；预挂载帧额外显示目标页
                                      // （Transform 放在屏外，完成 layout 但不显示）；
                                      // 动画中显示视口范围内的页（旧页滑出 + 新页滑入）。
                                      offstage:
                                          !(i == _index ||
                                              i == _premount ||
                                              (_pageMotion.isAnimating &&
                                                  (i - page).abs() < 1)),
                                      child: Transform.translate(
                                        offset: Offset((i - page) * width, 0),
                                        // RepaintBoundary 把页面内容缓存为独立图层：
                                        // 动画期间 Transform 只移动图层（GPU 合成），
                                        // 不触发页面内容的逐帧 repaint。
                                        child: RepaintBoundary(
                                          child: TickerMode(
                                            enabled: i == _index,
                                            child: _tabChild(i),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                            ],
                          );
                        },
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      // 上游 Wenku8 GlassDock：胶囊、拖动预览和液态玻璃选中区；短剧视频流
      // 与 OLED 纯黑下改用同色静态底板，不对每帧变化的画面做实时折射。
      //
      // DockAutoHideSlide 把底栏包成“下滚收起 / 上滑露出”（PiliPlus 同参：
      // 500ms 强调三段曲线）。收起只平移不改变槽位高度（extendBody 下内容
      // 本来就画在 dock 下方），滚动位置与安全区都不因它变化。
      bottomNavigationBar: tablet
          ? null
          : DockAutoHideSlide(
              hide: _dockAutoHide,
              // 墨水屏已通过 disabledProbe 完全禁用收起；此处只保证进入 eink 时
              // reveal 回正的过渡零帧落位，不跑 500ms 残影。
              reduceMotion: einkModeNotifier.value,
              child: ShellDock(
                selectedIndex: _index,
                onSelected: _selectTab,
                staticMaterial: shellDockStaticMaterial(overVideo: false),
              ),
            ),
    );
  }

}
