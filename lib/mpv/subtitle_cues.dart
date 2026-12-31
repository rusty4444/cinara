import 'package:flutter/foundation.dart';

/// One timed line of a text subtitle file.
@immutable
class SubtitleCue {
  const SubtitleCue(this.start, this.end, this.text);

  final Duration start;
  final Duration end;
  final String text;
}

final _timing = RegExp(r'((?:\d+:)?\d{1,2}:\d{2}[.,]\d{1,3})\s*-->\s*((?:\d+:)?\d{1,2}:\d{2}[.,]\d{1,3})');
final _markup = RegExp(r'<[^>]*>|\{\\[^}]*\}');
const _entities = {'&lt;': '<', '&gt;': '>', '&nbsp;': ' ', '&lrm;': '', '&rlm;': '', '&amp;': '&'};

/// Parses SRT, WebVTT and ASS/SSA text into cues sorted by start time.
///
/// Only the words are kept: ASS positioning and SRT/VTT tags are dropped, as
/// the caller draws every cue in the user's own subtitle style.
List<SubtitleCue> parseSubtitleCues(String source) {
  final text = source.replaceFirst('\uFEFF', '').replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final cues = text.contains(RegExp(r'^Dialogue:', multiLine: true)) ? _parseAss(text) : _parseTimed(text);
  return cues..sort((a, b) => a.start.compareTo(b.start));
}

List<SubtitleCue> _parseTimed(String text) {
  final cues = <SubtitleCue>[];
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final match = _timing.firstMatch(lines[i]);
    if (match == null) continue;
    final body = <String>[];
    while (i + 1 < lines.length && lines[i + 1].trim().isNotEmpty) {
      body.add(lines[++i]);
    }
    _add(cues, match[1]!, match[2]!, body.join('\n'));
  }
  return cues;
}

List<SubtitleCue> _parseAss(String text) {
  final cues = <SubtitleCue>[];
  for (final line in text.split('\n')) {
    if (!line.startsWith('Dialogue:')) continue;
    // Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
    final fields = line.substring('Dialogue:'.length).split(',');
    if (fields.length < 10) continue;
    final body = fields.sublist(9).join(',');
    // \p draws vector shapes whose text is a list of coordinates.
    if (body.contains(RegExp(r'\{[^}]*\\p[1-9]'))) continue;
    _add(cues, fields[1].trim(), fields[2].trim(), body.replaceAll(RegExp(r'\\[Nn]'), '\n').replaceAll(r'\h', ' '));
  }
  return cues;
}

void _add(List<SubtitleCue> cues, String start, String end, String body) {
  var text = body.replaceAll(_markup, '');
  _entities.forEach((entity, char) => text = text.replaceAll(entity, char));
  text = text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).join('\n');
  final from = _time(start);
  final to = _time(end);
  if (text.isNotEmpty && to > from) cues.add(SubtitleCue(from, to, text));
}

Duration _time(String value) {
  final parts = value.replaceAll(',', '.').split(':');
  var seconds = 0.0;
  for (final part in parts) {
    seconds = seconds * 60 + (double.tryParse(part) ?? 0);
  }
  return Duration(milliseconds: (seconds * 1000).round());
}

/// The text to show at [position]; overlapping cues are stacked.
String subtitleTextAt(List<SubtitleCue> cues, Duration position) {
  final lines = <String>[];
  for (final cue in cues) {
    if (cue.start > position) break;
    if (cue.end > position && !lines.contains(cue.text)) lines.add(cue.text);
  }
  return lines.join('\n');
}
