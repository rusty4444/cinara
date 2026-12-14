import '../i18n/strings.g.dart';

/// Seconds for a sync offset label: at least one decimal, at most two, so the
/// 10 ms audio steps stay visible ("0.01") while round values read cleanly
/// ("0.3", "1.2", "2.0").
String formatSyncOffsetSeconds(double offsetMs) {
  final hundredths = (offsetMs.abs() / 10).round();
  final whole = hundredths ~/ 100;
  final fraction = hundredths % 100;
  if (fraction % 10 == 0) return '$whole.${fraction ~/ 10}';
  return '$whole.${fraction.toString().padLeft(2, '0')}';
}

/// Describes an audio or subtitle delay by direction instead of a signed
/// number: "0.3 s later", "1.2 s earlier", or "In sync".
///
/// Positive values match mpv's `audio-delay`/`sub-delay` (and the Tizen
/// player's equivalents): the audio or subtitles play later than the picture.
/// Offsets that round to 0.00 s read as in sync.
String formatSyncOffsetDirection(double offsetMs) {
  if ((offsetMs.abs() / 10).round() == 0) return t.videoSettings.syncInSync;
  final seconds = formatSyncOffsetSeconds(offsetMs);
  return offsetMs > 0 ? t.videoSettings.syncLater(seconds: seconds) : t.videoSettings.syncEarlier(seconds: seconds);
}
