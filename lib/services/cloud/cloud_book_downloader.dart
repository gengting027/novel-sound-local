import 'dart:typed_data';

import '../../models/media_item.dart';
import '../imported_book_store.dart';
import '../shelf_store.dart';
import 'cloud_book_id.dart';
import 'webdav_book_client.dart';

/// 把网盘文件以内容哈希 ID 幂等导入书架。
///
/// 同一份文件重复下载只会更新同一本书（ID 相同），不会在书架上出现多份；
/// 因为 ID 稳定，多端同步的阅读进度也自然对齐。
class CloudBookDownloader {
  CloudBookDownloader({
    required this.client,
    ImportedBookStore? books,
    ShelfStore? shelf,
  }) : _books = books ?? ImportedBookStore.instance,
       _shelf = shelf ?? ShelfStore.instance;

  final WebDavBookClient client;
  final ImportedBookStore _books;
  final ShelfStore _shelf;

  Future<MediaItem> download(WebDavBrowseEntry entry) async {
    final bytes = await client.downloadAt(entry.path);
    return _import(bytes, entry.name);
  }

  Future<MediaItem> _import(Uint8List bytes, String fileName) async {
    final id = cloudBookId(bytes);

    var book = await _books.book(id);
    book ??= await _books.importBytes(
      fileName: fileName,
      bytes: bytes,
      id: id,
    );

    final item = book.toMediaItem().copyWith(badge: 'WebDAV');
    if (!_shelf.containsItem(item)) await _shelf.add(item);
    return item;
  }
}
