import 'dart:async';

import 'fakes.dart';

/// History store that can block, fail, or record individual writes.
///
/// This used to live next to `ControlledNativePlayer` in `controlled_player.dart`;
/// the player half went away with the native playback stack, the store half is
/// still what the reader-history tests need.
class ControlledReaderStore extends MemoryReaderStore {
  Completer<void>? writeGate;
  bool failNextWrite = false;
  bool failReadTime = false;
  final writes = <Map<String, dynamic>>[];

  ControlledReaderStore({super.entry});

  @override
  Future<void> addHistory(Map<String, dynamic> value) async {
    final snapshot = Map<String, dynamic>.from(value);
    await writeGate?.future;
    if (failNextWrite) {
      failNextWrite = false;
      throw StateError('History write failed');
    }
    writes.add(snapshot);
    await super.addHistory(snapshot);
  }

  @override
  Future<void> accumulateReadTime(
    String bookId,
    String kind,
    double seconds, {
    DateTime? at,
  }) async {
    if (failReadTime) throw StateError('Read time write failed');
    await super.accumulateReadTime(bookId, kind, seconds, at: at);
  }
}
