import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:fqapp/models/audio_extra.dart';

/// Regression tests for B13 (audio model parsing).
///
/// Covers the upstream `cover` field on related short-drama entries and the
/// numeric guards in [AudioTone].
void main() {
  group('RelatedWork cover parsing', () {
    test('uses video_data.cover when the other cover fields are absent', () {
      final works = RelatedWork.fromPayload({
        'data': {
          'cell_data': [
            {
              'cell_name': 'related works',
              'book_data': [
                {
                  'book_id': '1',
                  'book_name': 'novel',
                  'thumb_url': 'https://example.test/n.jpg',
                },
              ],
              'video_data': [
                {
                  'series_id': '2',
                  'title': 'drama',
                  'cover': 'https://example.test/v.jpg',
                  'horiz_cover': '',
                },
              ],
            },
          ],
        },
      });

      expect(works, hasLength(2));
      expect(works[0].cover, 'https://example.test/n.jpg');
      expect(works[1].cover, 'https://example.test/v.jpg');
    });
  });

  group('AudioTone numeric guards', () {
    test('non-finite tone_gender degrades to 0 instead of throwing', () {
      expect(
        () => AudioTone.fromRaw(<String, dynamic>{
          'id': '1',
          'title': 'tone',
          'tone_gender': double.infinity,
        }),
        returnsNormally,
      );
      final tone = AudioTone.fromRaw(<String, dynamic>{
        'id': '1',
        'title': 'tone',
        'tone_gender': double.infinity,
      });
      expect(tone, isNotNull);
      expect(tone!.gender, 0);
    });
  });
}
