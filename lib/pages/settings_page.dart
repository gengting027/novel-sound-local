import '../services/tablet_preferences.dart';
import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/app_theme.dart';
import '../services/app_theme_style.dart';
import '../services/desktop_platform.dart';
import '../services/book_open_preferences.dart';
import '../services/library_store.dart';
import '../widgets/desktop_settings_body.dart';
import '../widgets/desktop_shell_scope.dart';
import '../widgets/liquid_theme_reveal.dart';
import '../widgets/home/home_design.dart';
import '../widgets/settings/settings_archive_rows.dart';
import '../widgets/settings/settings_widgets.dart';
import '../widgets/settings/settings_home_list.dart';
import '../widgets/settings/settings_presentation.dart';
import '../widgets/wenku/wenku_ui.dart';
import 'about_page.dart';
import 'library_backup_page.dart';
import 'multi_device_sync_page.dart';
import 'settings_category_page.dart';
import 'text_replacement_page.dart';
import 'theme_page.dart';
import 'reader_preferences_page.dart';

/// Application settings share one category inventory across both layouts.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, this.embedded = false});

  /// 作为「我的」一级 tab 常驻时为 true：不接管桌面壳层的设置态，
  /// 也不因为退出页面而切走壳层状态。
  final bool embedded;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _search = TextEditingController();

  void _searchChanged(String _) => setState(() {});

  void _clearSearch() {
    _search.clear();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    if (isWindowsDesktop && !widget.embedded) DesktopShellState.enterSettings();
  }

  @override
  void dispose() {
    if (isWindowsDesktop && !widget.embedded) DesktopShellState.exitSettings();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    unawaited(BookOpenPreferences.instance.load());
    return _buildContent(context);
  }

  Widget _buildContent(BuildContext context) {
    final categories = <SettingsCategory>[
      SettingsCategory(
        icon: SettingsCategoryIcons.appearance,
        title: '外观设置',
        subtitle: isMediaDesktop ? '主题模式、OLED 纯黑' : '主题模式、平板模式',
        // 用 builder 而不是固定 items：切到深色 / 切回浅色后，分类页重建
        // 时会重新判定，OLED 行不必退出重进就能出现或消失。
        // 播放页布局只在手机端有效（Windows/Linux 由桌面播放器承担）。
        itemsBuilder: (context) => [
          _themeModeItem(),
          SettingsItem(
            icon: CupertinoIcons.paintbrush,
            title: '主题风格',
            subtitle: '经典主题、档案主题、极简主题',
            trailingBuilder: (_) =>
                Text(AppThemeStyleStore.instance.value.label),
            onTap: (context, _) => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ThemePage()),
            ),
          ),
          _themeTransitionItem(),
          if (!isMediaDesktop) _tabletModeItem(),
          if (isDarkAppearance(
            systemBrightness: MediaQuery.platformBrightnessOf(context),
          ))
            _oledModeItem(),
        ],
      ),
      SettingsCategory(
        icon: SettingsCategoryIcons.reading,
        title: '阅读设置',
        subtitle: '阅读入口与正文替换',
        items: [
          SettingsItem(
            icon: LucideIcons.book_open_check,
            title: '小说阅读器',
            subtitle: '阅读背景、翻页、字体与版面',
            onTap: (context, _) => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ReaderPreferencesPage()),
            ),
          ),
          _shelfDirectReaderItem(),
          SettingsItem(
            icon: CupertinoIcons.textformat,
            title: '正文替换',
            subtitle: '自定义普通文本或正则替换规则',
            onTap: (context, _) => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const TextReplacementPage()),
            ),
          ),
        ],
      ),
      SettingsCategory(
        icon: SettingsCategoryIcons.data,
        title: '数据管理',
        subtitle: '备份、恢复与历史',
        group: SettingsCategoryGroup.dataAndNetwork,
        itemsBuilder: (context) => [
          SettingsItem(
            icon: CupertinoIcons.folder,
            title: '备份与导入',
            subtitle: '本机备份、恢复与番茄书架导入',
            onTap: (context, _) => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const LibraryBackupPage()),
            ),
          ),
          _clearHistItem(),
        ],
      ),
      SettingsCategory(
        icon: Icons.sync,
        title: '同步设置',
        subtitle: '多端同步',
        group: SettingsCategoryGroup.dataAndNetwork,
        items: [
          SettingsItem(
            icon: Icons.sync,
            title: '多端同步',
            subtitle: '仅同步番茄收藏、阅读播放记录和已看剧集',
            onTap: (context, _) => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const MultiDeviceSyncPage()),
            ),
          ),
        ],
      ),
      SettingsCategory(
        icon: SettingsCategoryIcons.about,
        title: '关于',
        subtitle: '版本与应用信息',
        group: SettingsCategoryGroup.system,
        pageBuilder: (_) => const AboutPage(),
        items: const [],
      ),
    ];

    final Widget body;
    if (isWindowsDesktop) {
      body = Scaffold(
        backgroundColor: HomePalette.of(context).canvas,
        body: DesktopSettingsBody(
          categories: categories,
          search: _search,
          onSearchChanged: _searchChanged,
        ),
      );
    } else {
      body = SettingsPresentation(
        child: SettingsScaffold(
          title: '应用设置',
          showBack: Navigator.of(context).canPop(),
          body: SettingsHomeList(
            categories: categories,
            search: _search,
            onSearchChanged: _searchChanged,
            onOpen: (category, itemTitle) =>
                _openCategory(context, category, itemTitle),
          ),
        ),
      );
    }
    return PopScope(
      canPop: _search.text.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _clearSearch();
      },
      child: body,
    );
  }

  Future<void> _openCategory(
    BuildContext context,
    SettingsCategory category,
    String? itemTitle,
  ) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder:
            category.pageBuilder ??
            (_) => SettingsCategoryPage(
              title: category.title,
              items: category.items,
              itemsBuilder: category.itemsBuilder,
              highlightedTitle: itemTitle,
            ),
      ),
    );
    if (mounted && _search.text.isNotEmpty) _clearSearch();
  }

  // ── 外观 ──────────────────────────────────────────────────────────────

  /// 主题模式（参考 legado 的 themeMode）：跟随系统 / 浅色 / 深色 / 墨水屏
  /// 四选一，墨水屏既然也是一种外观就并进这个入口，不再单列一个开关。
  SettingsItem _themeModeItem() => SettingsItem(
    icon: CupertinoIcons.moon_stars,
    title: '主题模式',
    rowBuilder: (context) => ListenableBuilder(
      listenable: Listenable.merge([themeModeNotifier, einkModeNotifier]),
      builder: (context, _) => GlassSettingMenu<_AppearanceChoice>(
        icon: CupertinoIcons.moon_stars,
        label: '主题模式',
        value: _appearance,
        options: {
          for (final choice in _AppearanceChoice.values) choice: choice.label,
        },
        reduceMotion: MediaQuery.disableAnimationsOf(context),
        onChanged: (choice) => _setAppearance(context, choice),
      ),
    ),
  );

  /// 当前外观：墨水屏优先级最高（深色反白在墨水屏上残影最重），
  /// 没有开墨水屏时再按深色模式取值。
  _AppearanceChoice get _appearance {
    if (einkModeNotifier.value) return _AppearanceChoice.eink;
    switch (themeModeNotifier.value) {
      case ThemeMode.light:
        return _AppearanceChoice.light;
      case ThemeMode.dark:
        return _AppearanceChoice.dark;
      case ThemeMode.system:
        return _AppearanceChoice.system;
    }
  }

  /// 主题模式落盘：浅色 / 深色 / 跟随系统写 theme_mode，墨水屏另存
  /// eink_mode。选墨水屏时保留原先的浅色 / 深色值，退出墨水屏能回到它。
  Future<void> _setAppearance(
    BuildContext context,
    _AppearanceChoice choice,
  ) async {
    LiquidThemeReveal.setOrigin(context);
    final eink = choice == _AppearanceChoice.eink;
    final mode = switch (choice) {
      _AppearanceChoice.system => ThemeMode.system,
      _AppearanceChoice.light => ThemeMode.light,
      _AppearanceChoice.dark => ThemeMode.dark,
      _AppearanceChoice.eink => themeModeNotifier.value,
    };
    try {
      await setAppAppearance(mode: mode, eink: eink);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('外观已更新，但未能保存')));
      }
    }
  }

  SettingsItem _themeTransitionItem() => SettingsItem(
    icon: Icons.water_drop_outlined,
    title: '主题切换动画',
    subtitle: einkModeNotifier.value ? '墨水屏模式下自动禁用' : '深浅色切换时以液体上涨揭示新主题',
    rowBuilder: (context) => ListenableBuilder(
      listenable: Listenable.merge([
        themeTransitionEnabledNotifier,
        einkModeNotifier,
      ]),
      builder: (context, _) {
        final eink = einkModeNotifier.value;
        return SettingsToggleRow(
          icon: Icons.water_drop_outlined,
          title: '主题切换动画',
          description: eink ? '墨水屏模式下自动禁用' : '深浅色切换时以液体上涨揭示新主题',
          value: !eink && themeTransitionEnabledNotifier.value,
          onChanged: eink
              ? null
              : (value) async {
                  themeTransitionEnabledNotifier.value = value;
                  try {
                    final sp = await SharedPreferences.getInstance();
                    if (!await sp.setBool(themeTransitionEnabledKey, value)) {
                      throw StateError('Theme animation preference not saved');
                    }
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('动画设置已更新，但未能保存')),
                      );
                    }
                  }
                },
        );
      },
    ),
  );

  SettingsItem _tabletModeItem() => SettingsItem(
    icon: Icons.tablet_mac_outlined,
    title: '平板模式',
    subtitle: '宽屏使用侧边导航和宽屏布局，窄窗口自动恢复紧凑布局',
    rowBuilder: (context) => ValueListenableBuilder<bool>(
      valueListenable: TabletPreferences.instance.enabled,
      builder: (context, enabled, _) => SettingsToggleRow(
        icon: Icons.tablet_mac_outlined,
        title: '平板模式',
        description: '宽屏使用侧边导航和宽屏布局，窄窗口自动恢复紧凑布局',
        optimistic: false,
        value: enabled,
        onChanged: (value) async {
          try {
            await TabletPreferences.instance.setEnabled(value);
          } catch (_) {
            if (context.mounted) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('平板模式保存失败，请重试')));
            }
          }
        },
      ),
    ),
  );

  SettingsItem _oledModeItem() => SettingsItem(
    icon: CupertinoIcons.device_phone_portrait,
    title: 'OLED 纯黑',
    subtitle: '大面积纯黑省电，仅在深色外观下生效',
    rowBuilder: (context) => ValueListenableBuilder<bool>(
      valueListenable: oledModeNotifier,
      builder: (context, value, _) => SettingsToggleRow(
        icon: CupertinoIcons.device_phone_portrait,
        title: 'OLED 纯黑',
        description: '大面积纯黑省电，仅在深色外观下生效',
        value: value,
        onChanged: (v) => _setOledMode(context, v),
      ),
    ),
  );

  Future<void> _setOledMode(BuildContext context, bool value) async {
    oledModeNotifier.value = value;
    try {
      final sp = await SharedPreferences.getInstance();
      if (!await sp.setBool(oledModeKey, value)) {
        throw StateError('OLED preference was not saved');
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('OLED 纯黑已更新，但未能保存')));
      }
    }
  }

  /// 播放页布局：沉浸式 / 横屏片源自动分屏 / 始终分屏。
  ///
  /// 只影响短剧播放页，Windows 隐藏（桌面已有 304dp 停靠选集面板）。
  // ── 阅读 ──────────────────────────────────────────────────────────────

  /// 默认关＝现有行为（先进详情页）。听书/短剧与加载失败时仍停留在详情页。
  ///
  /// 书架的「我的书」和发现入口分成两条（issue #103）：书架里的书点开多半是
  /// 接着读，首页/搜索里的书往往还要先看简介，一条全局开关会让两边互相干扰。
  SettingsItem _shelfDirectReaderItem() => SettingsItem(
    icon: CupertinoIcons.book,
    title: '书架点书直接进入阅读',
    subtitle: '在书架、阅读历史里点书时跳过详情页，接着上次进度读',
    rowBuilder: (context) => ValueListenableBuilder<bool>(
      valueListenable: BookOpenPreferences.instance.shelfDirectReader,
      builder: (context, value, _) => SettingsToggleRow(
        icon: CupertinoIcons.book,
        title: '书架点书直接进入阅读',
        description: '在书架、阅读历史里点书时跳过详情页，接着上次进度读',
        value: value,
        onChanged: (v) => BookOpenPreferences.instance.setShelfDirectReader(v),
      ),
    ),
  );

  // ── 数据 ──────────────────────────────────────────────────────────────

  SettingsItem _clearHistItem() => SettingsItem(
    icon: CupertinoIcons.trash,
    title: '清空历史',
    subtitle: '删除全部阅读/播放历史与累计时长',
    onTap: (context, setState) => _confirmClear(
      context,
      '清空历史',
      '确定清空全部阅读/播放历史与累计时长吗？',
      LibraryStore.instance.clearReadingData,
    ),
  );

  Future<void> _confirmClear(
    BuildContext context,
    String title,
    String message,
    Future<void> Function() action,
  ) async {
    final ok = await showSettingsConfirmDialog(
      context: context,
      title: title,
      message: message,
      confirmLabel: '清空',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    try {
      await action();
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('已清空')));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('清空失败，请重试')));
      }
    }
  }
}

/// 视频解码器选择行：先读出持久化值，选择后把行内值同步为新选择。
///
/// Kept stateful so a save that only updates the decoder cache rebuilds the
/// selector; the upstream `StateSetter` refresh pattern is not needed here.
class _VideoDecoderMenu extends StatefulWidget {
  const _VideoDecoderMenu();

  @override
  State<_VideoDecoderMenu> createState() => _VideoDecoderMenuState();
}

class _VideoDecoderMenuState extends State<_VideoDecoderMenu> {
  VideoDecoderPreference _value = DecoderPreferenceCache.current;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final value = await PlayerPreferences.loadVideoDecoder();
      if (mounted) setState(() => _value = value);
    } catch (_) {
      // Keep the in-memory default when disk cannot be read.
    }
  }

  Future<void> _save(BuildContext context, VideoDecoderPreference value) async {
    if (value == _value) return;
    try {
      await DecoderPreferenceCache.set(value);
      if (mounted) setState(() => _value = value);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('解码器设置未能保存')));
      }
    }
  }

  @override
  Widget build(BuildContext context) =>
      GlassSettingMenu<VideoDecoderPreference>(
        icon: CupertinoIcons.videocam,
        label: '视频解码器',
        value: _value,
        options: {
          for (final value in VideoDecoderPreference.values) value: value.label,
        },
        reduceMotion: MediaQuery.disableAnimationsOf(context),
        onChanged: (value) => _save(context, value),
      );
}

/// 主题模式的可选项：三种深浅色模式 + 墨水屏。墨水屏本不是 ThemeMode，
/// 但用户眼里它就是第四种外观，所以放进同一个选择器（同 legado）。
enum _AppearanceChoice {
  system('跟随系统'),
  light('浅色'),
  dark('深色'),
  eink('墨水屏');

  const _AppearanceChoice(this.label);

  final String label;
}
