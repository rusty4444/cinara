import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/utils/sync_offset_labels.dart';

void main() {
  setUpAll(() => LocaleSettings.setLocaleSync(AppLocale.en));

  group('formatSyncOffsetDirection', () {
    test('zero reads as in sync', () {
      expect(formatSyncOffsetDirection(0), 'In sync');
      expect(formatSyncOffsetDirection(-0.0), 'In sync');
      expect(formatSyncOffsetDirection(4), 'In sync');
    });

    test('positive delays play later', () {
      expect(formatSyncOffsetDirection(300), '0.3 s later');
      expect(formatSyncOffsetDirection(2000), '2.0 s later');
      expect(formatSyncOffsetDirection(15100), '15.1 s later');
    });

    test('negative delays play earlier', () {
      expect(formatSyncOffsetDirection(-1200), '1.2 s earlier');
      expect(formatSyncOffsetDirection(-50), '0.05 s earlier');
    });

    test('10 ms audio steps stay visible', () {
      expect(formatSyncOffsetDirection(10), '0.01 s later');
      expect(formatSyncOffsetDirection(-150), '0.15 s earlier');
      expect(formatSyncOffsetDirection(1250), '1.25 s later');
    });
  });

  test('formatSyncOffsetSeconds keeps one to two decimals', () {
    expect(formatSyncOffsetSeconds(100), '0.1');
    expect(formatSyncOffsetSeconds(1000), '1.0');
    expect(formatSyncOffsetSeconds(-990), '0.99');
    expect(formatSyncOffsetSeconds(99999), '100.0');
  });
}
