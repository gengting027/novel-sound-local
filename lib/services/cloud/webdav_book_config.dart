import '../sync/sync_settings_store.dart';

bool isWebDavProviderId(String provider) =>
    provider == 'webdav' || provider == 'webdav-compat';

/// 从多端同步配置里取出可用于下载小说的 WebDAV 账号。
///
/// 当前生效配置是 WebDAV 时优先用它；否则依次回退到「兼容模式」和标准
/// WebDAV 的已保存配置。两种模式只是同步元数据的兼容策略不同，网盘地址、
/// 账号和应用密码完全一致。
Map<String, String> resolveWebDavBookConfig(SyncSettingsStore store) {
  final active = store.config;
  final provider = active['provider'] ?? '';
  if (isWebDavProviderId(provider) && (active['endpoint'] ?? '').isNotEmpty) {
    return active;
  }
  for (final candidate in const ['webdav-compat', 'webdav']) {
    final saved = store.configFor(candidate);
    if ((saved['endpoint'] ?? '').isNotEmpty) return saved;
  }
  return const <String, String>{};
}
