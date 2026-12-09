import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:material_ui/material_ui.dart';

import '../services/cloud/cloud_book_downloader.dart';
import '../services/cloud/webdav_book_client.dart';
import '../services/cloud/webdav_book_config.dart';
import '../services/sync/multi_device_sync_service.dart';
import '../widgets/settings/settings_widgets.dart';

/// 从 WebDAV 网盘挑小说下载到书架。
///
/// 浏览范围是整个网盘：从多端同步配置的目录出发，可以一路「上一级」回到网盘
/// 根目录，再进入任意子目录；也可以直接输入同域 HTTPS 地址或绝对路径跳转。
/// 只有 TXT / EPUB 能下载，其它文件打开「显示全部文件」后只是可见。
class WebDavBooksPage extends StatefulWidget {
  const WebDavBooksPage({super.key});

  @override
  State<WebDavBooksPage> createState() => _WebDavBooksPageState();
}

class _WebDavBooksPageState extends State<WebDavBooksPage> {
  WebDavBookClient? _client;
  String _currentPath = '/';
  List<WebDavBrowseEntry> _entries = const [];
  final Set<String> _downloading = <String>{};
  bool _loading = true;
  bool _showAllFiles = false;
  String? _error;
  String? _missingConfig;

  @override
  void initState() {
    super.initState();
    _configure();
  }

  void _configure() {
    final config = resolveWebDavBookConfig(MultiDeviceSyncService.instance);
    if (config.isEmpty || (config['endpoint'] ?? '').isEmpty) {
      setState(() {
        _loading = false;
        _missingConfig = '还没有可用的 WebDAV 配置。请先到「我的 → 多端同步」里完成地址与账号设置。';
      });
      return;
    }
    try {
      final client = WebDavBookClient(config);
      _client = client;
      _currentPath = client.startPath;
    } on WebDavBookException catch (error) {
      setState(() {
        _loading = false;
        _missingConfig = error.message;
      });
      return;
    }
    _load();
  }

  @override
  void dispose() {
    _client?.close();
    super.dispose();
  }

  Future<void> _load() async {
    final client = _client;
    if (client == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final entries = await client.listDirectory(_currentPath);
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _loading = false;
      });
    } on WebDavBookException catch (error) {
      if (!mounted) return;
      setState(() {
        _entries = const [];
        _error = error.message;
        _loading = false;
      });
    }
  }

  Future<void> _openDirectory(String path) async {
    setState(() => _currentPath = path);
    await _load();
  }

  Future<void> _goUp() async {
    final parent = WebDavBookClient.parentOf(_currentPath);
    if (parent == null) return;
    await _openDirectory(parent);
  }

  Future<void> _promptPath() async {
    final controller = TextEditingController(text: _currentPath);
    final input = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('输入网盘路径'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '/归档/小说 或 https://dav.example.com/dav/',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('前往'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (input == null) return;
    final client = _client;
    if (client == null) return;
    final path = client.normalizeDirectory(input);
    if (path == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('只支持同一域名下的 https 地址或 / 开头的绝对路径')),
        );
      }
      return;
    }
    await _openDirectory(path);
  }

  Future<void> _download(WebDavBrowseEntry entry) async {
    final client = _client;
    if (client == null || _downloading.contains(entry.path)) return;
    setState(() => _downloading.add(entry.path));
    try {
      final item = await CloudBookDownloader(client: client).download(entry);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已加入书架：${item.title}')),
      );
    } on WebDavBookException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    } on FormatException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    } finally {
      if (mounted) setState(() => _downloading.remove(entry.path));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsScaffold(
      title: 'WebDAV 小说',
      actions: [
        IconButton(
          tooltip: '刷新',
          onPressed: _loading ? null : _load,
          icon: const Icon(LucideIcons.refresh_cw),
        ),
      ],
      body: SafeArea(child: _body(context)),
    );
  }

  Widget _body(BuildContext context) {
    if (_missingConfig case final message?) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(message, textAlign: TextAlign.center),
        ),
      );
    }
    return Column(
      children: [
        _locationCard(context),
        Expanded(child: _list(context)),
      ],
    );
  }

  Widget _locationCard(BuildContext context) {
    final client = _client;
    final parent = WebDavBookClient.parentOf(_currentPath);
    final start = client?.startPath;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: SettingsGroupCard(
        children: [
          SettingsRow(
            title: '当前目录',
            subtitle: _currentPath,
            icon: LucideIcons.folder,
            iconTile: true,
          ),
          SettingsRow(
            title: '显示全部文件',
            subtitle: '关闭时只显示文件夹与 TXT / EPUB',
            icon: LucideIcons.eye,
            iconTile: true,
            trailing: SettingsSwitch(
              value: _showAllFiles,
              semanticLabel: '显示全部文件',
              onChanged: (value) => setState(() => _showAllFiles = value),
            ),
          ),
          SettingsRow(
            title: '上一级',
            icon: LucideIcons.arrow_up,
            iconTile: true,
            onTap: parent == null ? null : _goUp,
          ),
          SettingsRow(
            title: '网盘根目录',
            icon: LucideIcons.database,
            iconTile: true,
            onTap: _currentPath == '/' ? null : () => _openDirectory('/'),
          ),
          if (start != null && start.isNotEmpty)
            SettingsRow(
              title: '回到同步目录',
              subtitle: start,
              icon: LucideIcons.rotate_ccw,
              iconTile: true,
              onTap: _currentPath == start ? null : () => _openDirectory(start),
            ),
          SettingsRow(
            title: '输入路径',
            subtitle: '同域 https 地址或绝对路径',
            icon: LucideIcons.keyboard,
            iconTile: true,
            onTap: _promptPath,
          ),
        ],
      ),
    );
  }

  Widget _list(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error case final message?) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              TextButton(onPressed: _load, child: const Text('重试')),
            ],
          ),
        ),
      );
    }
    final visible = _entries
        .where((entry) => entry.isDirectory || entry.isNovel || _showAllFiles)
        .toList();
    if (visible.isEmpty) {
      return const Center(child: Text('这个目录里没有可显示的文件'));
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: visible.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (context, index) {
        final entry = visible[index];
        return _entryTile(context, entry);
      },
    );
  }

  Widget _entryTile(BuildContext context, WebDavBrowseEntry entry) {
    final scheme = Theme.of(context).colorScheme;
    final downloading = _downloading.contains(entry.path);
    return Material(
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: entry.isDirectory
            ? () => _openDirectory(entry.path)
            : entry.isNovel
            ? () => _download(entry)
            : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(
                entry.isDirectory
                    ? LucideIcons.folder
                    : entry.isNovel
                    ? LucideIcons.book_open
                    : LucideIcons.file_text,
                size: 20,
                color: entry.isNovel
                    ? scheme.primary
                    : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      entry.isDirectory
                          ? '文件夹'
                          : entry.isNovel
                          ? _sizeLabel(entry.size)
                          : '仅支持 TXT / EPUB',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (entry.isNovel)
                downloading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : IconButton(
                        tooltip: '下载到书架',
                        onPressed: () => _download(entry),
                        icon: const Icon(LucideIcons.download, size: 19),
                      )
              else if (entry.isDirectory)
                Icon(
                  LucideIcons.chevron_right,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
            ],
          ),
        ),
      ),
    );
  }

  static String _sizeLabel(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }
}
