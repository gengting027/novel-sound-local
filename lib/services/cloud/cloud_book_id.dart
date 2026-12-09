import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// WebDAV 下载书的稳定 ID 前缀。
///
/// ID 来自文件内容哈希，而不是路径或导入时间：同一份文件在任何设备、任何
/// 网盘目录下载后都会得到同一个 ID，原有的多端同步（按书籍 ID 记录进度）
/// 因此可以跨设备续读；内容不同的文件 ID 不同，进度互不干扰。
const String cloudBookIdPrefix = 'webdav_';

final RegExp cloudBookIdPattern = RegExp(r'^webdav_[a-f0-9]{32}$');

bool isCloudBookId(String id) => cloudBookIdPattern.hasMatch(id);

/// 32 位十六进制内容摘要（SHA-256 前 128 位）。
String cloudBookId(Uint8List bytes) {
  final digest = sha256.convert(bytes).toString();
  return '$cloudBookIdPrefix${digest.substring(0, 32)}';
}

/// 阅读器只解析 TXT / EPUB；网盘里其它文件可以浏览，但不提供下载。
bool isNovelFileName(String name) {
  final lower = name.toLowerCase();
  return lower.endsWith('.txt') || lower.endsWith('.epub');
}
