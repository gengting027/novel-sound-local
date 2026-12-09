import 'package:material_ui/material_ui.dart';
import 'package:flutter_lucide/flutter_lucide.dart';

import '../../../services/linux_platform.dart';
import '../../../services/reader_preferences.dart';
import '../../app_ui/app_ui_scope.dart';
import '../reader_tap_zone_sheet.dart';
import '../reader_theme.dart';
import 'reader_settings_state.dart';
import 'reader_typography_settings.dart';
import 'reader_settings_widgets.dart';

/// Actions that close both settings sheets before opening their destination.
enum ReaderMoreSettingsResult { textReplacement, listeningSource }

enum ReaderBehaviorCategory { all, page, theme, turn, operations, listening }

/// 打开「更多设置」。
///
/// 单独一层约 75% 高的面板，而不是首屏内翻页：改动行距 / 字距时页面还露在
/// 上方，能直接看到实时预览；高度低于首屏，正文不会被完全盖住。
Future<ReaderMoreSettingsResult?> showReaderMoreSettings({
  required BuildContext context,
  required ReaderPreferences initialValue,
  required ValueChanged<ReaderPreferences> onChanged,
  required bool einkOverride,
  required bool oledOverride,
  required bool backgroundLocked,
  bool showListeningSource = false,
}) {
  return showModalBottomSheet<ReaderMoreSettingsResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: AppUiScope.isClassic(context) ? null : Colors.transparent,
    clipBehavior: Clip.antiAlias,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => ReaderMoreSettingsSheet(
      initialValue: initialValue,
      onChanged: onChanged,
      einkOverride: einkOverride,
      oledOverride: oledOverride,
      backgroundLocked: backgroundLocked,
      showListeningSource: showListeningSource,
    ),
  );
}

class ReaderMoreSettingsSheet extends StatefulWidget {
  const ReaderMoreSettingsSheet({
    super.key,
    required this.initialValue,
    required this.onChanged,
    this.einkOverride = false,
    this.oledOverride = false,
    this.backgroundLocked = false,
    this.showListeningSource = false,
    this.category = ReaderBehaviorCategory.all,
    this.embedded = false,
    this.onAction,
  });

  final ReaderPreferences initialValue;
  final ValueChanged<ReaderPreferences> onChanged;

  /// 全局墨水屏 / OLED 接管背景时，恢复默认不能悄悄改掉保存的预设。
  final bool einkOverride;
  final bool oledOverride;
  final bool backgroundLocked;
  final bool showListeningSource;
  final ReaderBehaviorCategory category;
  final bool embedded;
  final ValueChanged<ReaderMoreSettingsResult>? onAction;

  @override
  State<ReaderMoreSettingsSheet> createState() =>
      _ReaderMoreSettingsSheetState();
}

class _ReaderMoreSettingsSheetState
    extends ReaderSettingsState<ReaderMoreSettingsSheet> {
  @override
  ReaderPreferences get initialPreferences => widget.initialValue;

  @override
  ValueChanged<ReaderPreferences> get onPreferencesChanged => widget.onChanged;

  ReaderThemePreset get _displayPreset {
    if (widget.einkOverride) return ReaderThemePreset.eink;
    if (widget.oledOverride) return ReaderThemePreset.dark;
    return value.themePreset;
  }

  void _apply(ReaderPreferences Function(ReaderPreferences) change) =>
      commitPreferences(change(value));

  @override
  void commitPreferences(ReaderPreferences next) {
    if (!mounted) return;
    if (!widget.embedded) {
      super.commitPreferences(next);
      return;
    }
    // The category host owns the debounce and final flush. Do not leave a
    // second timer in a child that can disappear during navigation.
    adoptPreferences(next);
    widget.onChanged(next.normalized());
  }

  bool get _noAnimation =>
      value.pageTurnStyle == ReaderPageTurnStyle.none || value.instantSwipeTurn;

  void _setNoAnimation(bool enabled) {
    commitPreferences(
      value.copyWith(
        pageTurnStyle: enabled
            ? ReaderPageTurnStyle.none
            : ReaderPageTurnStyle.slide,
        instantSwipeTurn: enabled,
      ),
    );
  }

  /// 恢复默认排版：保留亮度与跟随系统；背景被全局模式接管时，也保留用户
  /// 已保存的预设，关闭全局模式后仍回到原来那套背景。
  Future<void> _editTapZones() async {
    flushPreferences();
    final zones = await showReaderTapZoneEditor(
      context: context,
      initialZones: value.tapZones,
      preset: _displayPreset,
    );
    if (zones != null && mounted) {
      _apply((current) => current.copyWith(tapZones: zones));
    }
  }

  @override
  void didUpdateWidget(ReaderMoreSettingsSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialValue != widget.initialValue) {
      adoptPreferences(widget.initialValue);
    }
  }

  void _action(ReaderMoreSettingsResult action) {
    flushPreferences();
    if (widget.onAction case final callback?) {
      callback(action);
    } else {
      Navigator.pop(context, action);
    }
  }

  bool _shows(ReaderBehaviorCategory category) =>
      widget.category == ReaderBehaviorCategory.all ||
      widget.category == category;

  bool get _compactForm =>
      AppUiScope.isClassic(context) &&
      widget.category == ReaderBehaviorCategory.all &&
      !widget.embedded;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[
      if (widget.category == ReaderBehaviorCategory.all) ...[
        if (!_compactForm) const ReaderSettingsSectionHeader(title: '排版'),
        ReaderTypographySettings(
          value: value,
          onChanged: commitPreferences,
          backgroundLocked: widget.backgroundLocked,
        ),
        const ReaderSettingsDivider(),
      ],
      if (_shows(ReaderBehaviorCategory.operations)) ...[
        const ReaderSettingsSectionHeader(title: '操作'),
        ReaderSettingsNavRow(label: '点击区域', onTap: _editTapZones),
        if (!isLinuxDesktop)
          ReaderSettingsSwitchRow(
            label: '音量键翻页',
            value: value.volumeKeyTurn,
            onChanged: (on) => _apply((p) => p.copyWith(volumeKeyTurn: on)),
          ),
      ],
      if (_shows(ReaderBehaviorCategory.turn) ||
          widget.category == ReaderBehaviorCategory.operations) ...[
        ReaderSettingsSwitchRow(
          label: '连续阅读',
          value: value.continuousReading,
          onChanged: (on) => _apply((p) => p.copyWith(continuousReading: on)),
        ),
        ReaderSettingsSwitchRow(
          label: '无动画翻页',
          value: _noAnimation,
          onChanged: _setNoAnimation,
        ),
      ],
      if (_shows(ReaderBehaviorCategory.page)) ...[
        if (_compactForm) const ReaderSettingsDivider(),
        const ReaderSettingsSectionHeader(title: '显示'),
        _columnModeRow(),
        _infoModeRow(),
        ReaderSettingsSwitchRow(
          label: '系统状态栏',
          value: value.showSystemStatusBar,
          onChanged: (on) => _apply((p) => p.copyWith(showSystemStatusBar: on)),
        ),
        ReaderSettingsSwitchRow(
          label: '底部导航栏',
          value: value.showSystemNavigationBar,
          onChanged: (on) =>
              _apply((p) => p.copyWith(showSystemNavigationBar: on)),
        ),
        ReaderSettingsSwitchRow(
          label: '段评气泡',
          value: value.showParagraphBubbles,
          onChanged: (on) =>
              _apply((p) => p.copyWith(showParagraphBubbles: on)),
        ),
        ReaderSettingsSwitchRow(
          key: const ValueKey('reader-dialogue-highlight'),
          label: '正文对话高亮',
          value: value.dialogueHighlight,
          onChanged: (on) => _apply((p) => p.copyWith(dialogueHighlight: on)),
        ),
        if (value.dialogueHighlight) _dialogueStyleRow(),
        ReaderSettingsSwitchRow(
          label: '屏幕常亮',
          value: value.keepScreenOn,
          onChanged: (on) => _apply((p) => p.copyWith(keepScreenOn: on)),
        ),
      ],
      if (_shows(ReaderBehaviorCategory.theme) &&
          (widget.einkOverride || value.themePreset == ReaderThemePreset.eink))
        _einkRefreshRow(),
      if (_shows(ReaderBehaviorCategory.operations)) ...[
        const ReaderSettingsDivider(),
        ReaderSettingsNavRow(
          label: '正文替换',
          icon: LucideIcons.replace,
          onTap: () => _action(ReaderMoreSettingsResult.textReplacement),
        ),
      ],
    ];
    if (widget.embedded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
    }
    return ReaderSettingsFormLayout(
      compact: _compactForm,
      child: ReaderSettingsSheetFrame(
        preset: _displayPreset,
        title: '更多设置',
        closeTooltip: '关闭更多设置',
        scrollKey: const ValueKey('reader-more-settings-scroll'),
        maxHeightFactor: 0.75,
        onClose: flushPreferences,
        children: children,
      ),
    );
  }

  Widget _dialogueStyleRow() => ReaderSettingsRow(
    label: '对话样式',
    child: ReaderSettingsChipRow(
      children: [
        for (final style in ReaderDialogueHighlightStyle.values)
          ReaderSettingsChip(
            key: ValueKey('reader-dialogue-style-${style.name}'),
            label: switch (style) {
              ReaderDialogueHighlightStyle.automatic => '自动',
              ReaderDialogueHighlightStyle.background => '背景',
              ReaderDialogueHighlightStyle.underline => '下划线',
            },
            selected: value.dialogueHighlightStyle == style,
            onTap: () => _apply(
              (current) => current.copyWith(dialogueHighlightStyle: style),
            ),
          ),
      ],
    ),
  );

  Widget _columnModeRow() => ReaderSettingsRow(
    label: '页面分栏',
    child: ReaderSettingsChipRow(
      children: [
        for (final mode in ReaderColumnMode.values)
          ReaderSettingsChip(
            key: ValueKey('reader-column-${mode.name}'),
            label: switch (mode) {
              ReaderColumnMode.auto => '自动',
              ReaderColumnMode.single => '单栏',
              ReaderColumnMode.dual => '双栏',
            },
            selected: value.columnMode == mode,
            onTap: () => _apply(
              (current) => current.copyWith(
                columnMode: mode,
                pageMode: mode == ReaderColumnMode.dual
                    ? ReaderPageMode.paged
                    : null,
              ),
            ),
          ),
      ],
    ),
  );

  Widget _infoModeRow() => ReaderSettingsRow(
    label: '阅读信息',
    child: ReaderSettingsChipRow(
      children: [
        for (final mode in ReaderInfoMode.values)
          ReaderSettingsChip(
            key: ValueKey('reader-info-${mode.name}'),
            label: switch (mode) {
              ReaderInfoMode.hidden => '关闭',
              ReaderInfoMode.compact => '简洁',
              ReaderInfoMode.detailed => '详细',
            },
            selected: value.readingInfoMode == mode,
            onTap: () =>
                _apply((current) => current.copyWith(readingInfoMode: mode)),
          ),
      ],
    ),
  );

  Widget _einkRefreshRow() => ReaderSettingsRow(
    label: '整屏刷新',
    child: ReaderSettingsStepper(
      key: const ValueKey('einkRefreshInterval'),
      value: value.einkRefreshInterval == 0
          ? '关闭'
          : '${value.einkRefreshInterval} 页',
      decreaseTooltip: '减小刷新间隔',
      increaseTooltip: '增大刷新间隔',
      onDecrease: value.einkRefreshInterval > 0
          ? () => _apply(
              (current) => current.copyWith(
                einkRefreshInterval: current.einkRefreshInterval - 1,
              ),
            )
          : null,
      onIncrease: value.einkRefreshInterval < 100
          ? () => _apply(
              (current) => current.copyWith(
                einkRefreshInterval: current.einkRefreshInterval + 1,
              ),
            )
          : null,
    ),
  );
}
