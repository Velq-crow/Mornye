import 'dart:io';

import 'package:flutter/services.dart';
import 'package:mornye/services/romanization/kana.dart';
import 'package:mornye/services/romanization/text_romanizer.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/lyrics_parser.dart';

/// One part per original UTF-16 code unit, just like TextRomanizer. Repeated
/// lines reuse the reading but take their timing from each occurrence.
typedef JapaneseParts = Map<String, List<String>>;

String japaneseSource(LyricLine line) =>
    line.hasWordTiming ? line.words.map((word) => word.text).join() : line.text;

final _internalTsu = RegExp(r'^([^っッ]+)[っッ][^っッ]+$');

/// Share the same request between the player and previews.
/// Expando lets the dictionary results go when the song leaves memory.
class JapaneseReadingLoader {
  JapaneseReadingLoader({bool? enabled})
    : enabled = enabled ?? Platform.isAndroid;

  final bool enabled;
  static const _channel = MethodChannel('com.zarz.mornye/japanese_readings');
  final _requests = Expando<Future<JapaneseParts>>();
  final _results = Expando<JapaneseParts>();

  JapaneseParts? cached(ParsedLyrics lyrics) => _results[lyrics];

  Future<JapaneseParts> load(
    ParsedLyrics lyrics,
    Iterable<LyricLine> lines,
    TextRomanizer romanizer,
  ) => _requests[lyrics] ??= _read(lyrics, lines, romanizer);

  Future<JapaneseParts> _read(
    ParsedLyrics lyrics,
    Iterable<LyricLine> lines,
    TextRomanizer romanizer,
  ) async {
    final results = <String, List<String>>{};
    final texts = {
      for (final line in lines)
        if (writtenIn(line.text, const {LyricsScript.han, LyricsScript.kana}))
          japaneseSource(line),
    };
    try {
      if (texts.isNotEmpty) {
        final rows = await _channel.invokeMapMethod<String, Object?>(
          'read',
          texts.toList(),
        );
        for (final text in texts) {
          final row = rows?[text];
          if (row is! List<Object?>) continue;
          final parts = _parts(text, row.cast<String>(), romanizer);
          if (parts != null) results[text] = parts;
        }
      }
    } on Exception catch (error) {
      // Keep the local kana converter and any existing readings available.
      AppLogger(
        'JapaneseReadings',
      ).w('Dictionary unavailable: ${error.runtimeType}');
    }
    return _results[lyrics] = results;
  }

  // Convert joined readings so a small っ can double the consonant of the
  // next token. Then project back to the spans of the original Japanese.
  List<String>? _parts(
    String text,
    List<String> tokens,
    TextRomanizer romanizer,
  ) {
    if (tokens.isEmpty || tokens.length.isOdd) return null;
    final kana = StringBuffer();
    for (var i = 1; i < tokens.length; i += 2) {
      kana.write(tokens[i]);
    }
    final latin = romanizer.romanize(kana.toString());
    // Unknown kanji: never show a partial reading.
    if (latin == null) return null;
    final parts = List.filled(text.length, '');
    var source = 0;
    var offset = 0;
    for (var i = 0; i < tokens.length; i += 2) {
      final surface = tokens[i];
      final reading = tokens[i + 1];
      if (surface.isEmpty || !text.startsWith(surface, source)) return null;
      final end = offset + reading.length;
      // Preserve kana timing, including kana after a kanji stem (歌っ → ウタッ).
      // Keep compound readings together when there is no safe character split.
      final unchanged = reading.trimLeft() == surface;
      var tail = surface.length;
      var cut = end;
      // IPADIC can fold the honorific 様 into the preceding noun. Only
      // separate it when the dictionary confirms the suffix is read "sama".
      if (tail > 1 &&
          surface.endsWith('様') &&
          reading.endsWith('サマ') &&
          reading.trimLeft().length > 2) {
        tail--;
        cut -= 2;
        parts[source + tail] = latin.sublist(cut, end).join();
      }
      while (tail > 1 &&
          cut > offset + 1 &&
          (unchanged || isKana(surface.codeUnitAt(tail - 1)))) {
        tail--;
        cut--;
        parts[source + tail] = latin[cut];
      }
      // A unique internal small tsu marks the same break in both scripts
      // (引っ|越し → ヒッ|コシ). Leave ambiguous compounds together.
      if (tail >= 3) {
        final stem = reading.substring(0, cut - offset).trimLeft();
        final tsu = _internalTsu
            .firstMatch(surface.substring(0, tail))?[1]
            ?.length;
        final split = _internalTsu.firstMatch(stem)?[1]?.length;
        if (tsu != null && split != null) {
          final boundary = cut - stem.length + split;
          parts[source + tsu + 1] = latin.sublist(boundary + 1, cut).join();
          parts[source + tsu] = latin[boundary];
          cut = boundary;
        }
      }
      parts[source] = latin.sublist(offset, cut).join();
      source += surface.length;
      offset = end;
    }
    return source == text.length ? parts : null;
  }
}
