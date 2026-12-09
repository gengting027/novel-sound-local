import '../widgets/tablet_layout.dart';
import 'package:flutter/gestures.dart';

import '../services/desktop_platform.dart';
import '../services/audio_floating_routes.dart';
import '../widgets/desktop_chapter_sidebar.dart';
import '../widgets/desktop_shell_scope.dart';

import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' show ColorFilter, ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_lucide/flutter_lucide.dart';

import '../models/book_comment.dart';
import '../models/chapter_ideas.dart';
import '../models/comment_reply.dart';
import '../models/media_item.dart';
import '../models/book_detail.dart';
import '../services/backend_transport.dart' show BackendRequest;
import '../services/api_client.dart';
import '../services/app_theme.dart';
import '../services/app_links.dart';
import '../services/chapter_cache_store.dart';
import '../services/reader_load_exception.dart';
import '../services/ai_reading/ai_controller.dart';
import '../services/ai_reading/ai_coordinator.dart';
import '../services/ai_reading/ai_models.dart';
import '../services/chapter_text_formatter.dart';
import '../services/text_replacement_engine.dart';
import '../services/text_replacement_store.dart';
import '../services/imported_book_store.dart';
import '../services/library_store.dart';
import '../services/reader_device.dart';
import '../services/reader_background_store.dart';
import '../widgets/reader/eink_reading.dart';
import '../widgets/reader/reader_sync_pill.dart';
import '../services/eink_refresh.dart';
import '../services/fair_memory.dart';
import '../services/haptic_preferences.dart';
import '../services/volume_key.dart';
import '../services/reader_bookmark_store.dart';
import '../services/reader_full_search.dart';
import '../services/reader_history.dart';
import '../services/reader_chapter_order.dart';
import '../services/reader_preferences.dart';
import '../services/reader_menu_settings.dart';
import '../services/reader_style_store.dart';
import '../services/reader_highlight_rules.dart';
import '../services/reader_content_config.dart';
import '../services/reader_characters.dart';
import '../services/reader_ai_features.dart';
import '../services/reader_config_values.dart';
import '../services/reader_epub_document.dart';
import '../services/reader_epub_projection.dart';
import '../widgets/reader/reader_epub_surface.dart';
import '../widgets/reader/reader_character_sheet.dart';
import '../widgets/reader/reader_ai_features_sheet.dart';
import '../models/text_replacement_rule.dart';
import '../widgets/reader/reader_presets_sheet.dart';
import '../widgets/reader/reader_advanced_style_sheet.dart';
import '../widgets/reader/reader_configurable_tips.dart';
import '../widgets/reader/reader_more_config_sheet.dart';
import '../widgets/reader/reader_menu_settings_sheet.dart';
import '../widgets/reader/reader_floating_rail.dart';
import '../widgets/reader/reader_content_settings_sheet.dart';
import '../widgets/reader/settings/reader_turn_settings.dart';
import '../services/reader_auto_read.dart';
import '../services/reader_tap_zones.dart';
import '../services/reader_underline_store.dart';
import '../services/shelf_store.dart';
import '../services/shelf_toggle.dart';
import '../widgets/app_ui/app_ui_scope.dart';
import '../widgets/chapter_cache_sheet.dart';
import '../widgets/reader/reader_appearance_sheet.dart';
import '../widgets/reader/reader_bubble.dart';
import '../widgets/reader/reader_chapter_layout.dart';
import '../widgets/reader/reader_joined_scroll.dart';
import '../widgets/reader/reader_bookmarks_panel.dart';
import '../widgets/reader/reader_book_notes.dart';
import '../widgets/reader/reader_chrome.dart';
import '../widgets/reader/reader_classic_chrome.dart';
import '../widgets/reader/reader_classic_more_sheet.dart';
import '../widgets/reader/reader_toast.dart';
import '../widgets/reader/reader_bookmark_ribbon.dart';
import '../widgets/reader/reader_bookmark_pull.dart';
import '../widgets/reader/reader_full_search_panel.dart';
import '../widgets/reader/reader_find_panel.dart';
import '../widgets/reader/reader_controls.dart';
import '../widgets/reader/reader_cutout_insets.dart';
import '../widgets/reader/reader_directory_sheet.dart';
import '../widgets/reader/reader_illustration.dart';
import '../widgets/reader/reader_rule_rendering.dart';
import '../widgets/reader/reader_ideas_panel.dart';
import '../widgets/reader/reader_ideas_sheet.dart';
import '../widgets/reader/reader_paged_view.dart';
import '../widgets/reader/reader_auto_read_sheet.dart';
import '../services/reader_auto_read_speed.dart';
import '../widgets/reader/reader_paragraph_menu.dart';
import 'ai_reading/ai_edit_detail_sheet.dart';
import 'ai_reading/feedback/ai_missed_sheet.dart';
import 'ai_reading/ai_reader_sheet.dart';
import '../widgets/ai_reading/ai_ui.dart';
import '../widgets/reader/reader_status_bar.dart';
import '../widgets/reader/reader_text_selection.dart';
import '../widgets/reader/reader_theme.dart';
import '../widgets/reader/reader_custom_background.dart';
import '../widgets/reader/settings/reader_settings_widgets.dart';
import '../widgets/wenku/wenku_ui.dart';
import 'audio_page.dart';
import 'text_replacement_page.dart';

part 'reader/reader_page_fields.dart';
part 'reader/reader_page_toc.dart';
part 'reader/reader_page_auto_read.dart';
part 'reader/reader_page_selection.dart';
part 'reader/reader_page_selection_overlay.dart';
part 'reader/reader_page_chapter_loading.dart';
part 'reader/reader_page_ideas.dart';
part 'reader/reader_page_preferences.dart';
part 'reader/reader_page_configuration.dart';
part 'reader/reader_page_epub.dart';
part 'reader/reader_page_navigation.dart';
part 'reader/reader_page_book_panel.dart';
part 'reader/reader_page_full_search.dart';
part 'reader/reader_page_progress.dart';
part 'reader/reader_page_build.dart';
part 'reader/reader_page_content.dart';
part 'reader/reader_page_joined_content.dart';

typedef ChapterTextLoader = Future<String> Function(Chapter chapter);
typedef _LoadedChapter = ({String text, bool fetched});

/// Loads a chapter's paragraph ideas (段评).
typedef ChapterIdeasLoader = Future<ChapterIdeas> Function(String itemId);

/// Resolves the comment bodies for one paragraph's idea bucket. [cursor] is
/// the previous page's offset while paging, null on the first request.
typedef ParagraphCommentResolver =
    Future<BookCommentPage> Function(
      String itemId,
      ParagraphIdeas paragraph,
      String? cursor,
    );

/// 朗读句高亮的底色要不要画。
///
/// 用户要求单独验证「双击 / 中键跳到那一段」这件事，先把暖黄底色关掉：
/// 底色会盖住正文，也容易让人把"跳转生效"误认成"高亮亮了"。关掉之后
/// 跳转链路（字幕 → 时间 → seek）完全不变，见 `_seekToTappedSentence`。
const bool kReaderHighlightWash = false;

class ReaderPage extends StatefulWidget {
  final String bookId;
  final String title;
  final String cover;
  final List<Chapter> chapters;
  final int startIndex;

  /// Disable Fanqie-specific online reader actions (comments, listening/video,
  /// manual downloads and share). This is not a source identifier or a blanket
  /// disk-cache switch: imported files stay local, while Shuqi uses its own
  /// loader and source-scoped encrypted automatic cache.
  final bool localOnly;
  final ChapterTextLoader? chapterLoader;
  final ReaderStore? readerStore;
  final ReaderBookmarkStore? bookmarkStore;
  final ChapterCache? chapterCache;
  final ReaderDevice? readerDevice;
  final ReaderImageProviderFactory? imageProviderFactory;

  /// Local 划线 storage. Defaults to the device-wide box.
  final ReaderUnderlineStore? underlineStore;
  final TextReplacementStore? replacementStore;
  final TextReplacementEngine? replacementEngine;

  /// Paragraph ideas for the current chapter. When both this and
  /// [commentResolver] are null the reader fetches them itself, unless a
  /// [chapterCache] was injected (an injected cache marks the caller as
  /// driving its own data).
  final ChapterIdeasLoader? ideasLoader;

  /// Resolves one paragraph's comment bodies. See [ParagraphCommentResolver].
  final ParagraphCommentResolver? commentResolver;

  /// 加入书架时用的条目（issue #103）。详情页传入原 `MediaItem`，书架卡片因此
  /// 保留作者/徽标等字段；其他入口省略，按 [bookId]/[title]/[cover] 兜底成小说。
  final MediaItem? shelfItem;
  final BookDetail? bookDetail;
  final Future<BookDetail> Function()? bookDetailLoader;

  const ReaderPage({
    super.key,
    required this.bookId,
    required this.title,
    this.cover = '',
    required this.chapters,
    required this.startIndex,
    this.localOnly = false,
    this.chapterLoader,
    this.readerStore,
    this.bookmarkStore,
    this.chapterCache,
    this.readerDevice,
    this.imageProviderFactory,
    this.ideasLoader,
    this.commentResolver,
    this.shelfItem,
    this.bookDetail,
    this.bookDetailLoader,
    this.underlineStore,
    this.replacementStore,
    this.replacementEngine,
  });

  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

// Note: 菜单覆盖层与正文布局分离；见
// .agents/notes/implemented/feature/2026-09-10-reader-interface.md
class _ReaderPageState extends State<ReaderPage>
    with TickerProviderStateMixin, WidgetsBindingObserver, _ReaderPageFields {
  /// Calls [setState] on behalf of the logic split into the `reader/` parts.
  ///
  /// Those extensions are methods of this State at runtime, but the analyzer
  /// does not model that and rejects `setState` inside them as a protected
  /// member use, so they call through here instead.
  void _setState(VoidCallback fn) => setState(fn);

  @visibleForTesting
  ReaderPreferences get debugPreferences => _preferences;

  @visibleForTesting
  bool get debugPreferencesReady => _preferencesReady;

  @visibleForTesting
  ReaderPreferences get debugDisplayPreferences => _displayPreferences;

  @visibleForTesting
  Color get debugEffectiveBackgroundColor => _effectiveBackgroundColor;

  bool _autoReadDisposed = false;
  late final VoidCallback _autoReadChangedListener = _onAutoReadChanged;
  late final VoidCallback _ruleConfigurationChangedListener =
      _onRuleConfigurationChanged;
  late final VoidCallback _readerAiFeaturesChangedListener =
      _onReaderAiFeaturesChanged;

  late final ReaderAutoReadEngine _autoRead = ReaderAutoReadEngine(
    vsync: this,
    viewportHeight: _autoReadViewportHeight,
    canAdvance: _canAutoReadAdvance,
    onAdvance: _advanceAutoRead,
    onDiscretePage: _autoReadDiscretePage,
  )..addListener(_autoReadChangedListener);

  Future<void> _onReplacementChanged() async {
    if (!mounted || _loading || _error != null) return;
    final generation = ++_replacementGeneration;
    final loadGeneration = _loadGeneration;
    final chapter = _chapter;
    _captureScrollProgress();
    final text = _chapterCache[chapter.itemId] ?? _content;
    final content = text == _content
        ? _chapterContent
        : ChapterContent.fromCacheText(text);
    final legacyRefresh = text != _content && !_chapterContent.hasImages;
    final position = _needsRestore
        ? _savedPosition
        : <String, dynamic>{
            'chapterId': chapter.itemId,
            'positionVersion': legacyRefresh ? 1 : 2,
            'textOffset': legacyRefresh
                ? _chapterLayout?.legacyOffsetForText(_textOffset) ??
                      _textOffset
                : _chapterLayout?.sourceOffsetForDisplay(_textOffset) ??
                      _textOffset,
          };
    final result = await _replaceContent(content, chapter.title);
    if (!mounted ||
        generation != _replacementGeneration ||
        loadGeneration != _loadGeneration) {
      return;
    }
    setState(() {
      _content = text;
      _chapterContent = content;
      _replacement = result;
      _savedPosition = position;
      _locationHighlight = null;
      _selection = null;
      _selectionBarOpen = false;
      _chapterLayout = null;
      _needsRestore = true;
      _progressReady = false;
    });
    if (result.error != null) _showMessage('本章替换失败，已显示原文：${result.error}');
  }

  /// Height of the reader's own bottom toolbar (目录/夜间/听书/设置) as measured
  /// on device, including its safe-area inset. The paragraph action bar keeps
  /// clear of it so a long press near the page foot flips above the line
  /// instead of landing on top of the controls.
  static const _bottomBarHeight = 74.0;

  /// Gap between the selection's last line bottom and the bar's arrow tip:
  /// the end caret's dot protrudes 6dp, plus 4dp of air.
  static const _barSelectionClearance = 10.0;

  @override
  void initState() {
    super.initState();
    _chapters = widget.chapters;
    _index = _chapters.isEmpty
        ? 0
        : widget.startIndex.clamp(0, _chapters.length - 1);
    _chrome = AnimationController(
      vsync: this,
      duration: WenkuMotion.enter,
      reverseDuration: WenkuMotion.exit,
    );
    VolumeKeyService.instance.setOnVolumeKey(_onVolumeKey);
    _syncVolumeKeyEnabled();
    _replacementStore.changes.addListener(_onReplacementChanged);
    AiReadingController.instance.addListener(_onAiChanged);
    WidgetsBinding.instance.addObserver(this);
    // 小米公平运行内存：KILL 广播到达时刷一次阅读进度，避免被杀丢进度。
    _unregisterFairMemoryFlush = FairMemoryService.instance
        .registerFlushHandler(_persistProgress);
    _appActive =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _lastEinkRefreshChapterId = _chapters.isEmpty ? null : _chapter.itemId;
    EinkRefreshService.instance.flashRequest.addListener(_onEinkFlashRequest);
    _scrollController.addListener(_onScroll);
    _bookmarkStore.changes.addListener(_refreshPageBookmarks);
    unawaited(_refreshPageBookmarks());
    _preferencesFuture = _loadPreferences();
    if (widget.chapters.isEmpty) {
      _loading = false;
      _error = '暂无可阅读章节';
    } else {
      if (isWindowsDesktop) _syncDesktopShell();
      if (_usesChapterDiskCache) {
        unawaited(_ensureCatalog().catchError((_) {}));
      }
      unawaited(_initializeChapterOrder());
    }
  }

  @override
  void didUpdateWidget(covariant ReaderPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bookId != widget.bookId) {
      _stopAutoTurn();
      _tocWordCounts.clear();
    }
    if (identical(oldWidget.chapters, widget.chapters) ||
        widget.chapters.isEmpty ||
        oldWidget.chapters.isEmpty) {
      return;
    }
    _catalogFuture = null;
    _tocCachedIdsFuture = null;
    _tocAiStatusesFuture = null;
    _tocWordCounts.clear();
    if (_usesChapterDiskCache) unawaited(_ensureCatalog().catchError((_) {}));
    unawaited(_applyChapterOrder());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    AudioFloatingRouteScope.configure(context, hidden: true);
    _reduceReaderMotion =
        _effectivePreset.isEink ||
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context) ||
        !PerformanceScope.of(context).motion;
    if (_reduceReaderMotion) _chrome.value = _controlsVisible ? 1 : 0;
    final classic = AppUiScope.isClassic(context);
    if (_readerNoticeClassic != null && _readerNoticeClassic != classic) {
      _dismissReaderNotice();
    }
    final current = ModalRoute.isCurrentOf(context) ?? true;
    if (_routeCurrent != current) {
      _routeCurrent = current;
      if (!current) {
        _pauseAutoTurn();
        _dismissReaderNotice();
      }
      // The ideas sheet (#57) holds immersive while it is open. Once this
      // route is current again the sheet is gone, so the hold is released
      // here — the sheet's own finally runs before this notification lands
      // (the sheet route is still present until its close animation ends),
      // and releasing there would briefly show the status bar (one flash).
      if (current) {
        _ideasSheetOpen = false;
        _readerPanelOpen = false;
        _resumeAutoReadAfterMenu();
      }
      _syncSystemBars();
      _syncVolumeKeyEnabled();
    }
    _syncDesktopShell();
  }

  @override
  void dispose() {
    _keepLightTimer?.cancel();
    ReaderHighlightRuleStore.instance.removeListener(
      _ruleConfigurationChangedListener,
    );
    ReaderCharacterStore.instance.removeListener(
      _ruleConfigurationChangedListener,
    );
    ReaderAiFeaturesStore.instance.removeListener(
      _readerAiFeaturesChangedListener,
    );
    ReaderCharacterStore.instance.setActiveWork(null);
    _unsubscribeChapterOrder?.call();
    _autoReadDisposed = true;
    _autoRead.removeListener(_autoReadChangedListener);
    if (isWindowsDesktop) {
      DesktopShellState.clearReaderChrome(_desktopShellOwner);
      if (DesktopPlatform.miniWindowMode.value ==
          DesktopMiniWindowMode.reader) {
        unawaited(DesktopPlatform.instance.exitMiniWindow());
      }
    }
    _desktopFocusNode.dispose();
    _bookmarkStore.changes.removeListener(_refreshPageBookmarks);
    _pageBookmarksGeneration++;
    _readerToastTimer?.cancel();
    _chrome.dispose();
    _locationHighlightTimer?.cancel();
    _progressPreviewActive = false;
    _pendingChapterPreview = null;
    _controlsVisibility.dispose();
    VolumeKeyService.instance.setOnVolumeKey(null);
    unawaited(VolumeKeyService.instance.setEnabled(false));
    _replacementStore.changes.removeListener(_onReplacementChanged);
    AiReadingController.instance.removeListener(_onAiChanged);
    _aiRefreshTimer?.cancel();
    _aiDeferTimer?.cancel();
    _joinedAiRefreshTimer?.cancel();
    _replacementCancellation?.cancel();
    ++_replacementGeneration;
    _unregisterFairMemoryFlush?.call();
    _unregisterFairMemoryFlush = null;
    _autoRead.dispose();
    _autoReadProgress.dispose();
    WidgetsBinding.instance.removeObserver(this);
    ++_deviceGeneration;
    unawaited(_deviceSubscription?.cancel());
    // The save must not re-apply keepScreenOn after the explicit clear below,
    // or the screen would stay awake after leaving the reader.
    unawaited(_savePreferences(applyKeepScreenOn: false));
    unawaited(_device.keepScreenOn(false));
    unawaited(_device.close());
    _saveTimer?.cancel();
    _settleReadTime();
    _sessionActive = false;
    unawaited(_persistProgress());
    EinkRefreshService.instance.flashRequest.removeListener(
      _onEinkFlashRequest,
    );
    _einkFlashTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    // Keyboard and orientation changes invalidate a transient notice's margin.
    _dismissReaderNotice();
    _resetAutoRead();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 桌面端窗口失焦报的是 inactive，但窗口还在、内容还在跑。拿它当「退到
    // 后台」会让鼠标一点别的窗口听书跟随就停摆（见 desktopInactiveStillVisible）。
    if (state == AppLifecycleState.inactive &&
        desktopInactiveStillVisible(state)) {
      return;
    }
    final resumed = state == AppLifecycleState.resumed;
    if (!resumed && _appActive) {
      _finishChapterPreview();
      _stopAutoTurn();
      ++_deviceGeneration;
      unawaited(_device.suspend());
      _settleReadTime();
      _sessionActive = false;
      _appActive = false;
      unawaited(_persistProgress());
    } else if (resumed && !_appActive) {
      _appActive = true;
      _syncSystemBars();
      unawaited(_refreshDevice());
      if (!_loading && _content.isNotEmpty) {
        _readStart = DateTime.now();
        _sessionActive = true;
        if (_chapterContent.needsRefresh()) {
          unawaited(_refreshCachedChapter(_chapter));
        }
      }
    }
    // 前台/后台切换不影响原生层音量键拦截（在 Activity 层，与 Flutter 生命周期
    // 无关），故此处无需重挂监听；仅同步一次状态即可。
    _syncVolumeKeyEnabled();
  }

  /// 软件白闪：盖一张全屏白帧 150ms 再撤掉。白帧本身就是一次可见闪烁，
  /// 墨水屏上这正是全刷的观感；连续请求进来时重计时，不叠加多闪。
  void _onEinkFlashRequest() {
    if (!mounted) return;
    _einkFlashTimer?.cancel();
    if (!_einkFlashVisible) setState(() => _einkFlashVisible = true);
    _einkFlashTimer = Timer(const Duration(milliseconds: 150), () {
      if (!mounted) return;
      setState(() => _einkFlashVisible = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.chapters.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: _errorView(),
      );
    }
    final reader = MediaQuery(
      data: readerMediaQueryWithCutoutInsets(MediaQuery.of(context)),
      child: Builder(builder: _buildReader),
    );
    if (!isMediaDesktop) return reader;
    // Windows handles desktop shortcuts (including find, sidebar, fullscreen,
    // mini-window and space/arrow/page paging) inside _buildReader so the
    // FocusNode stays synced with sidebar/fullscreen/mini-window state.
    if (isWindowsDesktop) return reader;
    return Focus(
      focusNode: _desktopFocusNode,
      autofocus: true,
      onKeyEvent: (node, event) => _handleDesktopKeyEvent(
        node,
        event,
        canDockSidebar: false,
        fullscreen: DesktopPlatform.fullscreen.value,
        miniWindow: false,
      ),
      child: reader,
    );
  }
}
