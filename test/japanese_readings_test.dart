import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/lyrics_romanization.dart';
import 'package:mornye/services/romanization/japanese.dart';
import 'package:mornye/services/romanization/text_romanizer.dart';
import 'package:mornye/utils/lyrics_parser.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.zarz.mornye/japanese_readings');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late JapaneseReadingLoader loader;
  setUp(() {
    loader = JapaneseReadingLoader(enabled: true);
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => {
        '君の名前': ['君', 'キミ', 'の', ' ノ', '名前', ' ナマエ'],
        '歌っている': ['歌っ', 'ウタッ', 'て', 'テ', 'いる', 'イル'],
        '一人': ['一人', 'ヒトリ'],
        'お客様へ': ['お客様', 'オキャクサマ', 'へ', ' エ'],
        '君の引っ越し': ['君', 'キミ', 'の', ' ノ', '引っ越し', ' ヒッコシ'],
        '君と Hello！': [
          '君',
          'キミ',
          'と',
          ' ト',
          ' ',
          ' ',
          'Hello',
          'Hello',
          '！',
          '！',
        ],
        '謎の': ['謎', '謎', 'の', ' ノ'],
      },
    );
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  LyricLine timed(int start, List<String> words) => LyricLine(
    time: Duration(seconds: start),
    text: words.join(),
    words: [
      for (var i = 0; i < words.length; i++)
        LyricWord(
          text: words[i],
          time: Duration(seconds: start + i),
          end: Duration(seconds: start + i + 1),
        ),
    ],
  );

  ParsedLyrics song(List<LyricLine> lines) => ParsedLyrics(
    synced: true,
    wordSynced: lines.any((line) => line.hasWordTiming),
    lines: lines,
    plainText: lines.map((line) => line.text).join('\n'),
  );

  test(
    'each repeated reading follows its own words and compound duration',
    () async {
      final lyrics = song([
        timed(1, ['君', 'の', '名前']),
        timed(10, ['君', 'の', '名', '前']),
        timed(20, ['歌', 'っ', 'て', 'いる']),
        timed(30, ['一', '人']),
      ]);
      final parts = await loadJapaneseReadings(loader, lyrics, const {});
      final shown = lyricsWithOfflineRomanization(lyrics, japanese: parts!);
      final lines = shown.lines;
      expect(lines.first.romanizationWords.map((w) => w.text), [
        'kimi',
        ' no',
        ' namae',
      ]);
      expect(lines[1].romanizationWords.last.time.inSeconds, 12);
      expect(lines[1].romanizationWords.last.end!.inSeconds, 14);
      expect(lines[2].romanization, 'utatteiru');
      expect(lines[2].romanizationWords.map((w) => w.text), [
        'uta',
        't',
        'te',
        'iru',
      ]);
      expect(lines[3].romanizationWords.single.text, 'hitori');
      expect(lines[3].romanizationWords.single.end!.inSeconds, 32);
      expect(
        lyricsWithRomanizedMainLines(shown).lines[1].text,
        'kimi no namae',
      );
    },
  );

  test(
    'uses Japanese timestamps even when embedded romaji disagrees',
    () async {
      final lyrics = LyricsParser.parse(
        '[x-romanized:1000:An unrelated reading]\n'
        '[00:01.000]v1:<00:01.000>君<00:01.300><00:01.500>の<00:01.700>'
        '<00:01.700>名前<00:02.300>',
      );
      final original = lyrics.lines.single;
      expect(original.romanizationWords, isEmpty);
      final parts = await loadJapaneseReadings(loader, lyrics, const {});
      final shown = lyricsWithOfflineRomanization(lyrics, japanese: parts!);
      final line = shown.lines.single;
      expect(original.romanization, 'An unrelated reading');
      expect(line.romanization, 'kimi no namae');
      expect(line.words, same(original.words));
      expect(line.romanizationWords.map((w) => w.text), [
        'kimi',
        ' no',
        ' namae',
      ]);
      expect(
        line.romanizationWords.map((w) => (w.time, w.end)),
        original.words.map((w) => (w.time, w.end)),
      );
      expect(
        lyricsWithRomanizedMainLines(shown).lines.single.text,
        'kimi no namae',
      );
    },
  );

  test('splits a compound at a matching small tsu for karaoke', () async {
    final line = timed(1, [
      '君の',
      '引っ',
      '越し',
    ]).withTranslation(null, romanization: 'Kimi no hikkoshi!');
    final lyrics = song([line]);
    final parts = await loadJapaneseReadings(loader, lyrics, const {});
    final shown = lyricsWithOfflineRomanization(lyrics, japanese: parts!);
    final words = shown.lines.single.romanizationWords;
    expect(words.map((w) => w.text), ['kimi no', ' hik', 'koshi']);
    expect(
      words.map((w) => (w.time, w.end)),
      line.words.map((w) => (w.time, w.end)),
    );
  });

  test('uses local readings even when supplied romaji has timings', () async {
    final source = timed(1, ['君', 'の', '名前']);
    const old = [
      LyricWord(time: Duration(milliseconds: 1250), text: 'alternate'),
    ];
    final lyrics = song([
      source.withTranslation(
        'Your name',
        romanization: 'alternate',
        romanizationWords: old,
      ),
    ]);
    final parts = await loadJapaneseReadings(loader, lyrics, const {});
    final shown = lyricsWithOfflineRomanization(lyrics, japanese: parts!);
    final line = shown.lines.single;
    expect(line.translation, 'Your name');
    expect(line.romanization, 'kimi no namae');
    expect(
      line.romanizationWords.map((w) => (w.time, w.end)),
      source.words.map((w) => (w.time, w.end)),
    );
    expect(lyrics.lines.single.romanizationWords, same(old));
    expect(lyrics.lines.single.romanization, 'alternate');
  });

  test(
    'preserves a separately timed honorific inside a dictionary token',
    () async {
      final lyrics = song([
        timed(3, [
          'お客',
          '様',
          'へ',
        ]).withTranslation(null, romanization: 'okyakusama e'),
      ]);
      final parts = await loadJapaneseReadings(loader, lyrics, const {});
      final shown = lyricsWithOfflineRomanization(lyrics, japanese: parts!);
      expect(shown.lines.single.romanizationWords.map((w) => w.text), [
        'okyaku',
        'sama',
        ' e',
      ]);
    },
  );

  test(
    'uses local readings for untimed lines and keeps unreadable lines local',
    () async {
      final lyrics = song(const [
        LyricLine(time: Duration.zero, text: '君と Hello！'),
        LyricLine(time: Duration.zero, text: '一人', romanization: 'solo'),
        LyricLine(time: Duration.zero, text: '謎の'),
        LyricLine(time: Duration.zero, text: '謎の', romanization: 'saved'),
      ]);
      final parts = await loadJapaneseReadings(loader, lyrics, const {});
      final shown = lyricsWithOfflineRomanization(lyrics, japanese: parts!);
      expect(shown.lines.map((line) => line.romanization), [
        'kimi to Hello!',
        'hitori',
        null,
        'saved',
      ]);
      expect(linesNeedingAiRomanization(lyrics, localJapanese: true), isEmpty);
    },
  );

  test('skips other languages, Japanese readers and unsupported platforms', () {
    final chinese = song([
      timed(0, ['我爱你']),
    ]);
    final lyrics = song([
      timed(0, ['君の名前']),
    ]);
    expect(loadJapaneseReadings(loader, chinese, const {}), isNull);
    expect(loadJapaneseReadings(loader, lyrics, scriptsReadIn('ja')), isNull);
    expect(
      loadJapaneseReadings(
        JapaneseReadingLoader(enabled: false),
        lyrics,
        const {},
      ),
      isNull,
    );
  });

  test(
    'missing dictionary still uses offline kana without asking AI',
    () async {
      messenger.setMockMethodCallHandler(channel, null);
      final lyrics = song([
        timed(0, ['君の名前']),
        timed(4, ['ちょっと']),
      ]);
      final parts = await loadJapaneseReadings(loader, lyrics, const {});
      expect(parts, isEmpty);
      expect(
        lyricsWithOfflineRomanization(
          lyrics,
          japanese: parts!,
        ).lines.last.romanization,
        'chotto',
      );
      expect(linesNeedingAiRomanization(lyrics, localJapanese: true), isEmpty);
    },
  );
}
