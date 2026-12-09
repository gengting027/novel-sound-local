import 'package:material_ui/material_ui.dart';

import 'settings_page.dart';

/// 「我的」一级页：本地阅读器只保留与阅读相关的设置入口。
///
/// 统计内容已经从本页移到独立的「统计」tab，这里不再展示阅读概览、热力图
/// 与排行，避免与统计页重复。
class MinePage extends StatelessWidget {
  const MinePage({super.key});

  @override
  Widget build(BuildContext context) => const SettingsPage(embedded: true);
}
