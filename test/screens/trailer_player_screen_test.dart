import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/screens/trailer_player_screen.dart';

void main() {
  test('picks the highest-bandwidth HLS variant', () {
    const master = '''#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=400000,RESOLUTION=480x270
low/index.m3u8
#EXT-X-STREAM-INF:AVERAGE-BANDWIDTH=4000000,BANDWIDTH=5000000,RESOLUTION=1920x1080
hi/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=1500000,RESOLUTION=1280x720
mid/index.m3u8
''';
    final best = pickBestHlsVariant(master)!;
    expect(best.uri, 'hi/index.m3u8');
    expect(best.resolution, '1920x1080');
    expect(best.bandwidth, 5000000);
  });

  test('a media playlist has no variants', () {
    expect(pickBestHlsVariant('#EXTM3U\n#EXTINF:6.0,\nseg0.ts\n'), isNull);
  });
}
