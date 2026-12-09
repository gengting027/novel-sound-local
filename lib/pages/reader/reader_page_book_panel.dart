part of '../reader_page.dart';

extension _ReaderBookPanel on _ReaderPageState {
  bool get _readerBookIsImported =>
      ImportedBookStore.isLocalBookId(widget.bookId) ||
      ImportedBookStore.isLocalBookId(_shelfEntry.id);

  /// 阅读器里只有本地书，详情直接取书架条目上的字段，不再请求书籍接口。
  Future<BookDetail> _loadReaderBookDetail() async {
    final supplied = widget.bookDetail;
    if (supplied != null) return supplied;
    final book = _shelfEntry;
    return BookDetail(
      bookId: book.id,
      title: book.title,
      cover: book.cover,
      author: BookAuthor(name: book.author),
      abstract: book.intro,
      tags: book.categories,
      creationStatus: book.creationStatus,
      wordNumber: book.wordNumber,
      source: book.source,
    );
  }

  Future<void> _refreshPageBookmarks() async {
    final generation = ++_pageBookmarksGeneration;
    try {
      final records = await _bookmarkStore.loadBook(widget.bookId);
      if (mounted && generation == _pageBookmarksGeneration) {
        _setState(() => _pageBookmarks = records);
      }
    } catch (_) {
      // The notes panel exposes retryable storage errors; a decorative ribbon
      // must not fabricate an empty state or interrupt reading.
    }
  }

  Set<int> _bookmarkedPagesFor(ReaderChapterLayout layout) => {
    for (final mark in _pageBookmarks)
      if (mark.chapterId == _chapter.itemId)
        layout.pageForOffset(layout.displayOffsetForSource(mark.sourceOffset)),
  };

  List<ReaderBookmark> get _visiblePageBookmarks {
    final layout = _chapterLayout;
    if (layout == null || !_progressReady || _loading) return const [];
    return _pageBookmarks
        .where((mark) {
          if (mark.chapterId != _chapter.itemId) return false;
          if (_nativeEpub) {
            final position = _epubPosition;
            return position != null &&
                mark.sourceOffset >= position.textOffset &&
                mark.sourceOffset <
                    math.max(position.endOffset, position.textOffset + 1);
          }
          final offset = layout.displayOffsetForSource(mark.sourceOffset);
          if (_paged) return layout.pageForOffset(offset) == _pageIndex;
          final block = layout.blockAtOffset(offset);
          if (block == null) return false;
          final current =
              _joinedKey.currentState?.position?.scroll ??
              (_scrollController.hasClients ? _scrollController.offset : 0.0);
          final local = offset - block.start;
          ReaderTextLine? line;
          for (final candidate in block.lines) {
            if (candidate.start > local) break;
            line = candidate;
          }
          final top =
              layout.spec.verticalPadding + block.top + (line?.top ?? 0);
          final bottom = top + (line?.height ?? block.height);
          return bottom > current &&
              top < current + layout.spec.viewport.height;
        })
        .toList(growable: false);
  }

  bool get _currentPageBookmarked => _visiblePageBookmarks.isNotEmpty;

  Future<void> _removeVisiblePageBookmarks() async {
    // Capture the exact records before any await. A later page turn cannot
    // redirect deletion to a different page or erase that chapter's bookmarks.
    final records = _visiblePageBookmarks;
    if (records.isEmpty) return;
    final chapterId = _chapter.itemId;
    try {
      for (final record in records) {
        await _bookmarkStore.remove(record.key);
      }
      await _refreshPageBookmarks();
      if (mounted && chapterId == _chapter.itemId) _showMessage('删除书签成功');
    } catch (_) {
      await _refreshPageBookmarks();
      if (mounted) _showMessage('书签删除失败，请重试');
    }
  }

  Future<void> _runBookNoteNavigation(
    String chapterId,
    int generation,
    Future<void> Function() land,
  ) async {
    final previous = _bookmarkNavigationTask;
    final task = () async {
      try {
        await previous;
      } catch (_) {}
      if (!mounted || generation != _readerNavigationGeneration) return;
      final target = _chapters.indexWhere((c) => c.itemId == chapterId);
      if (target < 0) {
        _showMessage('目录中已找不到这条记录的章节');
        return;
      }
      if (target != _index) {
        await _jumpToChapter(target, navigationGeneration: generation);
      }
      await WidgetsBinding.instance.endOfFrame;
      if (_nativeEpub && !await _awaitEpubReady(chapterId)) return;
      if (!mounted ||
          generation != _readerNavigationGeneration ||
          _chapter.itemId != chapterId ||
          _error != null) {
        return;
      }
      await land();
    }();
    _bookmarkNavigationTask = task;
    try {
      await task;
    } catch (_) {
      if (mounted && generation == _readerNavigationGeneration) {
        _showMessage('记录暂时无法打开，请重试');
      }
    } finally {
      if (identical(task, _bookmarkNavigationTask)) {
        _bookmarkNavigationTask = null;
      }
    }
  }
}
