package com.zarz.mornye;

import com.atilika.kuromoji.ipadic.Token;
import com.atilika.kuromoji.ipadic.Tokenizer;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.StandardMethodCodec;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** Runs on the engine's serial background queue. The dictionary loads on first use. */
final class JapaneseReadings {
    private Tokenizer tokenizer;

    static void register(BinaryMessenger messenger) {
        JapaneseReadings reader = new JapaneseReadings();
        MethodChannel channel = new MethodChannel(messenger, "com.zarz.mornye/japanese_readings",
                StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue());
        channel.setMethodCallHandler((call, result) -> {
            if ("read".equals(call.method)) {
                result.success(reader.read(call.arguments()));
            } else {
                result.notImplemented();
            }
        });
    }

    Map<String, List<String>> read(List<String> lines) {
        Map<String, List<String>> result = new LinkedHashMap<>();
        for (String line : lines) {
            // Bound the tokenizer's working set for malformed or unbroken lyrics.
            if (line.length() > 2048) continue;
            if (tokenizer == null) tokenizer = new Tokenizer();
            result.put(line, tokens(line));
        }
        return result;
    }

    // Alternating original spans and kana readings. Spaces belong to the next
    // reading, never to the source span used by Mornye for karaoke timing.
    private List<String> tokens(String line) {
        List<Token> tokens = tokenizer.tokenize(line);
        List<String> result = new ArrayList<>(tokens.size() * 2);
        boolean previousWord = false;
        for (int i = 0; i < tokens.size(); i++) {
            Token token = tokens.get(i);
            String surface = token.getSurface();
            String reading = token.getReading();
            String pos = token.getPartOfSpeechLevel1();
            String kind = token.getPartOfSpeechLevel2();
            Token next = i + 1 < tokens.size() ? tokens.get(i + 1) : null;
            if (("一".equals(surface) || "二".equals(surface))
                    && next != null && "人".equals(next.getSurface())
                    && (i == 0 || !"数".equals(tokens.get(i - 1).getPartOfSpeechLevel2()))) {
                reading = "一".equals(surface) ? "ヒトリ" : "フタリ";
                surface += "人";
                i++;
            } else if ("何".equals(surface) && next != null
                    && "助動詞".equals(next.getPartOfSpeechLevel1())
                    && ("だ".equals(next.getBaseForm()) || "です".equals(next.getBaseForm()))) {
                // IPADIC gives 何 in isolation (nani), even before the copula (nan).
                reading = "ナン";
            } else if ("助詞".equals(pos) || "こんにちは".equals(surface)
                    || "こんばんは".equals(surface)) {
                reading = token.getPronunciation();
            }
            if (reading == null || reading.isEmpty() || "*".equals(reading)
                    || "記号".equals(pos)) reading = surface;

            boolean word = Character.isLetterOrDigit(surface.codePointAt(0));
            boolean separate = previousWord && word && !"助動詞".equals(pos)
                    && !reading.startsWith("ッ") && !reading.startsWith("っ")
                    && !"接尾".equals(kind) && !"非自立".equals(kind)
                    && !"接続助詞".equals(kind);
            result.add(surface);
            result.add(separate ? " " + reading : reading);
            previousWord = word && !reading.endsWith("ッ") && !reading.endsWith("っ")
                    && !"接頭詞".equals(pos);
        }
        return result;
    }
}
