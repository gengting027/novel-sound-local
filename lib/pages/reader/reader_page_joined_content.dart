part of '../reader_page.dart';

extension _ReaderJoinedContent on _ReaderPageState {
  bool get _joined =>
      !_paged &&
      _preferences.scrollChapterMode == ReaderScrollChapterMode.joined;
  double _joinedScrollRemainder(ReaderLayoutSpec spec) {
    final previous = _chapterLayout;
    final position = _joinedKey.currentState?.position;
    if (!_joined || previous?.spec != spec || position?.index != _index) {
      return 0;
    }
    return position!.scroll - previous!.scrollForTextOffset(_textOffset);
  }

  void _scheduleJoinedRefresh() {
    if (!_joined) return;
    if (_nativeEpub) {
      _epubPreparedChapters.clear();
      _epubProjectionLayout = null;
      return;
    }
    _joinedRefreshTimer?.cancel();
    _joinedRefreshTimer = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      final state = _joinedKey.currentState;
      if (state != null) unawaited(state.refreshChapters());
    });
  }

  void _jumpScroll(double offset) {
    if (_joined && _joinedKey.currentState != null) {
      _joinedKey.currentState!.jumpToChapterOffset(_index, offset);
    } else if (_scrollController.hasClients) {
      _scrollController.jumpTo(
        offset.clamp(0, _scrollController.position.maxScrollExtent),
      );
    }
  }

  Future<JoinedReaderChapter> _loadJoinedChapter(
    int index,
    ReaderLayoutSpec spec,
  ) async {
    final chapter = _chapters[index];
    final ideasFuture = _joinedIdeas(chapter);
    final marksFuture = _joinedMarks(chapter);
    final loaded = await _chapterText(chapter);
    final content = ChapterContent.fromCacheText(loaded.text);
    if (!_nativeEpub && content.withoutLeadingTitle(chapter.title).isEmpty) {
      throw const ReaderLoadException('正文为空');
    }
    final replacement = await _joinedReplacement(content, chapter.title);
    final ideas = await ideasFuture;
    final marks = await marksFuture;
    if (!mounted) throw StateError('Reader disposed');
    final layout = ReaderChapterLayout(
      title: chapter.title,
      content: content,
      replacement: replacement,
      spec: spec,
      illustrationScope: _illustrationScopeFor(chapter),
      paragraphBubbles: _preferences.showParagraphBubbles
          ? ideas.bubbleCounts
          : const {},
      paragraphBubbleVariants: _preferences.showParagraphBubbles
          ? ideas.bubbleVariants
          : const {},
      underlinedParagraphs: marks.ids,
      bubbleBuilder: (paraIndex, count, variant) => ReaderParagraphBubble(
        count: count,
        metrics: ReaderBubbleMetrics.forFontSize(
          spec.textScaler.scale(spec.bodyStyle.fontSize!),
          variant: variant,
        ),
        preset: _effectivePreset,
        textColor: spec.bodyStyle.color,
        onTap: () => unawaited(
          _showIdeas(
            focusParaIndex: paraIndex,
            sourceChapter: chapter,
            sourceIdeas: ideas,
          ),
        ),
      ),
    );
    return JoinedReaderChapter(
      loaded.text,
      content,
      replacement,
      layout,
      ideas: ideas,
      underlines: marks.ids,
      rangeUnderlines: marks.ranges,
    );
  }

  /// 合页窗口会同时装载相邻章节，所以不能复用 [_replaceContent]：那个入口会
  /// 取消当前章节正在跑的替换任务。这里只跑一次纯粹的规则替换。
  Future<TextReplacementResult> _joinedReplacement(
    ChapterContent content,
    String title,
  ) async {
    await _replacementStore.load();
    final storedSnapshot = _replacementStore.snapshot;
    final bookConfig = ReaderStyleStore.instance.book(widget.bookId);
    final snapshot = bookConfig.flag('useReplaceRule', true)
        ? storedSnapshot
        : TextReplacementSnapshot(
            enabled: false,
            rules: storedSnapshot.rules,
            revision: storedSnapshot.revision,
          );
    final engine = widget.replacementEngine ?? TextReplacementEngine.instance;
    final result = await engine.transform(
      source: content,
      chapterTitle: title,
      snapshot: snapshot,
    );
    return ReaderContentConfig.transformReplacement(
      result,
      ReaderStyleStore.instance.book(widget.bookId),
    );
  }

  Future<ChapterIdeas> _joinedIdeas(Chapter chapter) async {
    if (widget.localOnly ||
        widget.ideasLoader == null && widget.chapterCache != null) {
      return ChapterIdeas.empty;
    }
    try {
      return await (widget.ideasLoader ?? _defaultIdeas)(chapter.itemId);
    } catch (_) {
      return ChapterIdeas.empty;
    }
  }

  Future<({Set<int> ids, List<ReaderRangeUnderline> ranges})> _joinedMarks(
    Chapter chapter,
  ) async {
    if (widget.underlineStore == null && !ReaderUnderlineStore.hiveReady) {
      return (ids: <int>{}, ranges: <ReaderRangeUnderline>[]);
    }
    final store = widget.underlineStore ?? ReaderUnderlineStore.instance;
    try {
      final saved = await store.load(widget.bookId, chapter.itemId);
      final ranges = await store.loadRanges(widget.bookId, chapter.itemId);
      return (ids: {for (final mark in saved.values) mark.id}, ranges: ranges);
    } catch (_) {
      return (ids: <int>{}, ranges: <ReaderRangeUnderline>[]);
    }
  }

  void _onJoinedPosition(JoinedReaderPosition position, {int? sourceOffset}) {
    if (!mounted || !_joined || !_progressReady || _changingChapter) return;
    final changed = position.index != _index;
    if (position.index != _index) {
      _resetAutoRead();
      _settleReadTime();
      _closeSelectionBar(clearSelection: true);
      _clearLocationHighlight();
      _replacementCancellation?.cancel();
      final chapter = position.chapter;
      _setState(() {
        _index = position.index;
        ++_loadGeneration;
        _content = chapter.text;
        _chapterContent = chapter.content;
        _replacement = chapter.replacement;
        _keepChapterEndAnchor = false;
        _chapterLayout = chapter.layout;
        _ideas = chapter.ideas;
        _underlines = chapter.underlines;
        _rangeUnderlines = chapter.rangeUnderlines;
        _layoutIdeasRevision = ++_ideasRevision;
        _layoutUnderlineRevision = ++_underlineRevision;
      });
      _saveTimer?.cancel();
    }
    _lastPosition = position.scroll;
    _lastMaxScroll = position.chapter.layout.maxScroll;
    if (_settingsPreviewSourceOffset == null) {
      _textOffset = sourceOffset == null
          ? position.chapter.layout.textOffsetAtScroll(position.scroll)
          : position.chapter.layout.displayOffsetForSource(sourceOffset);
    }
    if (changed && sourceOffset == null) unawaited(_persistProgress());
  }

  Widget _buildJoinedContent(
    ReaderChapterLayout layout,
    ReaderSelectionScope scope,
  ) {
    final adjacentScopes = <ReaderChapterLayout, ReaderSelectionScope>{};
    return ReaderJoinedScroll(
      key: _joinedKey,
      controller: _scrollController,
      index: _index,
      chapter: JoinedReaderChapter(
        _content,
        _chapterContent,
        _replacement,
        layout,
        ideas: _ideas,
        underlines: _underlines,
        rangeUnderlines: _rangeUnderlines,
      ),
      chapterCount: _chapters.length,
      showParagraphBubbles: _preferences.showParagraphBubbles,
      loader: _loadJoinedChapter,
      onChapterComments: (index, chapter) => unawaited(
        _showIdeas(
          focusParaIndex: chapter.ideas.paragraphs.last.paraIndex,
          sourceChapter: _chapters[index],
          sourceIdeas: chapter.ideas,
        ),
      ),
      onPosition: _onJoinedPosition,
      onDragStart: () {
        _closeSelectionBar(clearSelection: true);
        _hideControlsOnDrag();
      },
      blockBuilder: (index, chapterLayout, block) {
        final active = index == _index;
        return ReaderBlockContent(
          block: block,
          spec: chapterLayout.spec,
          imageProviderFactory: widget.imageProviderFactory,
          // Adjacent chapters need dialogue marks too, but must not register
          // their paragraph indices in the active chapter's selection map.
          selectionScope: active
              ? scope
              : _preferences.dialogueHighlight
              ? adjacentScopes.putIfAbsent(
                  chapterLayout,
                  () => _marksScopeFor(
                    _effectivePreset,
                    chapterLayout,
                    active: false,
                  ),
                )
              : null,
          selection: active ? _paintedSelection : null,
          rangeUnderlines: active ? _displayRangeUnderlines : const [],
          narrationRange: null,
          onParagraphLongPress: (block, global) {
            if (!active) {
              final state = _joinedKey.currentState;
              final chapter = state?.chapterAt(index);
              if (state == null || chapter == null) return;
              _onJoinedPosition(
                JoinedReaderPosition(
                  index,
                  chapter,
                  (_scrollController.offset - state.chapterStart(index)).clamp(
                    0,
                    double.infinity,
                  ),
                  state.chapterStart(index),
                ),
              );
              if (_index != index) return;
            }
            unawaited(_onParagraphLongPress(block, global));
          },
          onParagraphLongPressMoveUpdate: active
              ? _onParagraphLongPressMoveUpdate
              : null,
          onParagraphLongPressEnd: active ? _onParagraphLongPressEnd : null,
        );
      },
    );
  }
}
