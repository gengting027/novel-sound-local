import 'fakes.dart';

/// History store that fails the next write on demand.
///
/// This used to live next to `ControlledNativePlayer` in `controlled_player.dart`.
/// The player half went away with the native playback stack, and of the store's
/// old knobs only fail-next-write still has a consumer (`reader_history_test.dart`
/// drives the retry-after-failed-insert path with it).
class ControlledReaderStore extends MemoryReaderStore {
  bool failNextWrite = false;

  ControlledReaderStore({super.entry});

  @override
  Future<void> addHistory(Map<String, dynamic> value) async {
    if (failNextWrite) {
      failNextWrite = false;
      throw StateError('History write failed');
    }
    await super.addHistory(value);
  }
}
