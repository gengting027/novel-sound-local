import 'package:material_ui/material_ui.dart';

import '../models/media_item.dart';
import '../services/imported_book_store.dart';
import '../services/library_store.dart';
import '../services/reader_chapter_order.dart';
import '../services/reader_history.dart';
import 'reader_page.dart';

/// 打开书架里的本地书（含 WebDAV 下载到本地的书）。
///
/// 阅读器只允许「带自己的章节加载器」这一种本地打开方式：网盘下载与手动
/// 导入的书都把正文落在应用私有目录里，章节正文不再走任何网络请求。
///
/// 返回 false 表示这本书的本地文件已经不可用（被外部清理、导入中断等），
/// 调用方负责给出提示。
Future<bool> openLocalBook(
  BuildContext context,
  MediaItem item, {
  ReaderStore? readerStore,
}) async {
  final store = ImportedBookStore.instance;
  final book = await store.book(item.id);
  if (book == null || book.chapters.isEmpty) return false;

  final historyStore = readerStore ?? LibraryStore.instance;
  Map<String, dynamic>? saved;
  try {
    saved = await ReaderHistory(historyStore).load(book.id);
  } catch (_) {
    // 历史读不出来就从默认起始章开始，不拦着用户看书。
  }

  var startIndex = book.chapters.indexWhere(
    (chapter) => chapter.itemId == saved?['chapterId']?.toString(),
  );
  if (startIndex < 0) {
    await ReaderChapterOrder.instance.load();
    final episode = num.tryParse(saved?['episode']?.toString() ?? '');
    if (episode != null && episode.isFinite) {
      final clamped = episode.toInt().clamp(0, book.chapters.length - 1);
      startIndex =
          ReaderChapterOrder.instance.sourceIndexForOrderedIndex(
            book.id,
            book.chapters,
            clamped,
          ) ??
          clamped;
    } else {
      startIndex = ReaderChapterOrder.instance.defaultStartIndex(
        book.id,
        book.chapters,
      );
    }
  }

  if (!context.mounted) return true;
  await Navigator.push<void>(
    context,
    MaterialPageRoute<void>(
      builder: (_) => ReaderPage(
        bookId: book.id,
        title: book.title,
        chapters: book.chapters,
        startIndex: startIndex,
        localOnly: true,
        readerStore: historyStore,
        chapterLoader: (chapter) => store.chapterText(book.id, chapter.itemId),
      ),
    ),
  );
  return true;
}
