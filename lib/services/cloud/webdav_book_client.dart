import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import 'cloud_book_id.dart';

/// 面向「网盘小说」的 WebDAV 错误：消息直接给用户看。
class WebDavBookException implements Exception {
  const WebDavBookException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// 单层目录里的一个条目。
///
/// [path] 是 percent-decoded 的绝对路径（如 `/归档/2024/三 体.txt`），目录以
/// `/` 结尾。请求 URI 一律由这个路径重新编码生成，避免中文和空格被二次编码。
class WebDavBrowseEntry {
  const WebDavBrowseEntry({
    required this.path,
    required this.name,
    required this.isDirectory,
    required this.size,
    required this.modified,
  });

  final String path;
  final String name;
  final bool isDirectory;
  final int size;
  final int modified;

  bool get isNovel => !isDirectory && isNovelFileName(name);
}

/// WebDAV 网盘浏览器：单层 PROPFIND 列目录 + GET 下载任意路径的文件。
///
/// 只做 `Depth: 1` 单层列举，不递归扫描：目录多大都只发一次请求，避开坚果云
/// 等服务的请求配额与 750 项上限。浏览范围是整个网盘（`/` 为根），不是多端
/// 同步配置的那一个目录。
class WebDavBookClient {
  WebDavBookClient(
    Map<String, String> config, {
    http.Client? client,
    this.maxBytes = 32 * 1024 * 1024,
    this.timeout = const Duration(seconds: 25),
  }) : _base = _endpointOf(config['endpoint'] ?? ''),
       _username = config['username'] ?? '',
       _password = config['password'] ?? '',
       _client = client ?? http.Client();

  final Uri _base;
  final String _username;
  final String _password;
  final http.Client _client;
  final int maxBytes;
  final Duration timeout;

  /// 多端同步配置里的目录，作为浏览起点。
  String get startPath =>
      _base.path.endsWith('/') ? _base.path : '${_base.path}/';

  /// 网盘根目录。
  String get rootPath => '/';

  static const _propfindBody =
      '<?xml version="1.0" encoding="utf-8"?>'
      '<d:propfind xmlns:d="DAV:"><d:prop>'
      '<d:displayname/><d:resourcetype/><d:getcontentlength/>'
      '<d:getlastmodified/>'
      '</d:prop></d:propfind>';

  static Uri _endpointOf(String raw) {
    final value = raw.trim();
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const WebDavBookException('请先在「多端同步」里配置 HTTPS WebDAV 地址');
    }
    return uri.replace(
      path: uri.path.endsWith('/') ? uri.path : '${uri.path}/',
    );
  }

  Map<String, String> get _headers => {
    'Authorization':
        'Basic ${base64Encode(utf8.encode('$_username:$_password'))}',
    'User-Agent': 'novel-sound-local',
  };

  /// 列出 [directory] 的直接子项（文件夹 + 文件）。
  Future<List<WebDavBrowseEntry>> listDirectory(String directory) async {
    final normalized = _asDirectory(directory);
    final request = http.Request('PROPFIND', _uriFor(normalized))
      ..headers.addAll(_headers)
      ..headers['Depth'] = '1'
      ..headers['Content-Type'] = 'application/xml; charset=utf-8'
      ..body = _propfindBody;
    final http.Response response;
    try {
      final streamed = await _client.send(request).timeout(timeout);
      response = await http.Response.fromStream(streamed);
    } on TimeoutException {
      throw const WebDavBookException('连接超时，请检查网络或 WebDAV 地址');
    } on http.ClientException catch (error) {
      throw WebDavBookException('无法连接网盘：${error.message}');
    }
    if (response.statusCode != 207 && response.statusCode != 200) {
      throw WebDavBookException(_messageFor(response.statusCode));
    }
    return _parseMultiStatus(response.body, normalized);
  }

  /// 下载任意绝对路径的文件，超过 [maxBytes] 直接拒绝。
  Future<Uint8List> downloadAt(String absolutePath) async {
    final request = http.Request('GET', _uriFor(absolutePath))
      ..headers.addAll(_headers);
    final http.StreamedResponse streamed;
    try {
      streamed = await _client.send(request).timeout(timeout);
    } on TimeoutException {
      throw const WebDavBookException('连接超时，请稍后重试');
    } on http.ClientException catch (error) {
      throw WebDavBookException('无法连接网盘：${error.message}');
    }
    if (streamed.statusCode != 200) {
      throw WebDavBookException(_messageFor(streamed.statusCode));
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in streamed.stream) {
      builder.add(chunk);
      if (builder.length > maxBytes) {
        throw const WebDavBookException('文件超过 32 MB，暂不支持下载到书架');
      }
    }
    return builder.takeBytes();
  }

  /// 手动输入的路径/地址规范化：只接受同域 HTTPS 绝对地址或绝对路径。
  ///
  /// 拒绝其它域名、`http://`、相对路径、`..`、query 与 fragment，避免把 Basic
  /// 账号密码发到别处。
  String? normalizeDirectory(String input) {
    final value = input.trim();
    if (value.isEmpty) return null;
    if (value.split('/').any((part) => part == '.' || part == '..')) {
      return null;
    }
    final Uri? parsed;
    if (value.startsWith('https://') || value.startsWith('http://')) {
      parsed = Uri.tryParse(value);
      if (parsed == null ||
          parsed.scheme != 'https' ||
          parsed.host.toLowerCase() != _base.host.toLowerCase() ||
          parsed.userInfo.isNotEmpty ||
          parsed.hasQuery ||
          parsed.hasFragment) {
        return null;
      }
    } else {
      if (!value.startsWith('/')) return null;
      parsed = Uri.tryParse(value);
      if (parsed == null || parsed.hasQuery || parsed.hasFragment) return null;
    }
    final segments = parsed.pathSegments.where((part) => part.isNotEmpty);
    return _asDirectory('/${segments.join('/')}');
  }

  /// 父目录；根目录返回 null。
  static String? parentOf(String path) {
    if (path.isEmpty || path == '/') return null;
    final segments = path.split('/').where((part) => part.isNotEmpty).toList();
    if (segments.isEmpty) return null;
    segments.removeLast();
    return segments.isEmpty ? '/' : '/${segments.join('/')}/';
  }

  static String _asDirectory(String path) {
    if (path.isEmpty || path == '/') return '/';
    return path.endsWith('/') ? path : '$path/';
  }

  Uri _uriFor(String decodedAbsolutePath) {
    final isDirectory = decodedAbsolutePath.endsWith('/');
    final segments = decodedAbsolutePath
        .split('/')
        .where((part) => part.isNotEmpty)
        .map(Uri.encodeComponent)
        .toList();
    if (segments.isEmpty) return _base.replace(path: '/');
    final path = '/${segments.join('/')}${isDirectory ? '/' : ''}';
    return _base.replace(path: path);
  }

  List<WebDavBrowseEntry> _parseMultiStatus(String body, String directory) {
    final XmlDocument document;
    try {
      document = XmlDocument.parse(body);
    } on XmlException {
      throw const WebDavBookException('网盘返回了无法解析的目录内容');
    }
    final entries = <WebDavBrowseEntry>[];
    for (final response in _descendants(document, 'response')) {
      final href = _firstChildText(response, 'href');
      if (href == null || href.isEmpty) continue;
      final prop = _okProp(response);
      if (prop == null) continue;
      final resourceType = _firstChild(prop, 'resourcetype');
      final hasCollection =
          resourceType != null &&
          _children(resourceType, 'collection').isNotEmpty;
      final absolute = _absoluteOf(href, hasCollection);
      if (absolute == null) continue;
      final isDirectory = hasCollection || absolute.endsWith('/');
      final path = isDirectory ? _asDirectory(absolute) : absolute;
      if (path == directory) continue;
      final name = _nameOf(path);
      if (name.isEmpty) continue;
      entries.add(
        WebDavBrowseEntry(
          path: path,
          name: name,
          isDirectory: isDirectory,
          size:
              int.tryParse(_firstChildText(prop, 'getcontentlength') ?? '') ??
              0,
          modified:
              DateTime.tryParse(
                _firstChildText(prop, 'getlastmodified') ?? '',
              )?.millisecondsSinceEpoch ??
              0,
        ),
      );
    }
    entries.sort((a, b) {
      if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return entries;
  }

  /// href 可能是绝对 URL、绝对路径或相对路径；只保留同域结果。
  String? _absoluteOf(String href, bool isDirectory) {
    final uri = Uri.tryParse(href);
    if (uri == null) return null;
    final resolved = uri.hasScheme ? uri : _base.resolve(href);
    if (resolved.host.toLowerCase() != _base.host.toLowerCase()) return null;
    final segments = resolved.pathSegments.where((part) => part.isNotEmpty);
    final path = '/${segments.join('/')}';
    return isDirectory ? _asDirectory(path) : path;
  }

  static String _nameOf(String path) {
    final segments = path.split('/').where((part) => part.isNotEmpty).toList();
    return segments.isEmpty ? '' : segments.last;
  }

  XmlElement? _okProp(XmlElement response) {
    for (final propstat in _children(response, 'propstat')) {
      final status = _firstChildText(propstat, 'status') ?? '';
      if (!status.contains(' 200 ')) continue;
      return _firstChild(propstat, 'prop');
    }
    return null;
  }

  static Iterable<XmlElement> _children(XmlElement parent, String local) =>
      parent.childElements.where((element) => element.name.local == local);

  static Iterable<XmlElement> _descendants(XmlNode node, String local) => node
      .descendants
      .whereType<XmlElement>()
      .where((element) => element.name.local == local);

  static XmlElement? _firstChild(XmlElement parent, String local) {
    for (final element in parent.childElements) {
      if (element.name.local == local) return element;
    }
    return null;
  }

  static String? _firstChildText(XmlElement parent, String local) =>
      _firstChild(parent, local)?.innerText.trim();

  static String _messageFor(int status) => switch (status) {
    401 || 403 => '账号或密码不正确，或没有该目录的访问权限',
    404 => '路径不存在，请返回上级或手动输入目录',
    405 => '该地址不允许列出目录，请返回同步目录或手动输入挂载路径（如 /dav/）',
    429 => '请求过于频繁，网盘限流，请稍后再试',
    507 => '网盘空间不足',
    _ => 'WebDAV 请求失败（HTTP $status）',
  };

  void close() => _client.close();
}
