package com.zarz.mornye;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;

import java.util.List;
import org.junit.Test;

public class JapaneseReadingsTest {
    private static final JapaneseReadings reader = new JapaneseReadings();

    private static List<String> read(String line) {
        return reader.read(List.of(line)).get(line);
    }

    @Test public void dictionaryReturnsOriginalSpansAndReadings() {
        assertEquals(List.of("君", "キミ", "の", " ノ", "名前", " ナマエ"), read("君の名前"));
        assertEquals(List.of("わたし", "ワタシ", "は", " ワ", "きみ", " キミ", "へ", " エ"),
                read("わたしはきみへ"));
        assertEquals(List.of("学校", "ガッコウ", "へ", " エ", "行く", " イク"), read("学校へ行く"));
        assertEquals(List.of("歌っ", "ウタッ", "て", "テ", "いる", "イル"), read("歌っている"));
    }

    @Test public void commonCountersAndGreetings() {
        assertEquals(List.of("一人", "ヒトリ"), read("一人"));
        assertEquals(List.of("二人", "フタリ"), read("二人"));
        assertEquals(List.of("こんにちは", "コンニチワ"), read("こんにちは"));
        assertFalse(read("十二人").contains("フタリ"));
    }

    @Test public void readsNanBeforeCopulasAndKeepsSmallTsuAttached() {
        assertEquals(List.of("何", "ナン", "だ", "ダ", "っけ", "ッケ"), read("何だっけ"));
        assertEquals("ナン", read("何でしょう").get(1));
        assertEquals("ナン", read("何だったの").get(1));
        assertEquals("ナニ", read("何が").get(1));
        assertEquals("ナニ", read("何を").get(1));
    }

    @Test public void mixedLyricsKeepSpacesPunctuationAndLatinText() {
        assertEquals(List.of("君", "キミ", "と", " ト", " ", " ", "Hello", "Hello", "！", "！"),
                read("君と Hello！"));
    }
}
