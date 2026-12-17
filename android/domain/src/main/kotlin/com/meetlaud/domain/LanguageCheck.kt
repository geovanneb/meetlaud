package com.meetlaud.domain

/**
 * A rough check that a line of a summary is in the language it should be. Small models drift back to the language of
 * the transcript. It says a line is wrong only when it is fairly sure.
 */
object LanguageCheck {
    private val words: Map<String, Set<String>> = mapOf(
        "en" to setOf(
            "the", "and", "to", "of", "is", "are", "will", "for", "with", "that", "this", "by", "on", "it", "be",
            "we", "they", "should", "not", "was", "has", "have", "from", "about", "who", "what", "if", "or", "i", "yes",
        ),
        "pt" to setOf(
            "não", "é", "uma", "um", "com", "os", "da", "dos", "das", "em", "na", "nas", "vai", "vão", "ele", "ela",
            "isso", "mas", "até", "pelo", "pela", "ao", "também", "são", "foi", "e", "ou", "quem", "precisa", "você",
            "eles", "eu", "sim", "nós", "nisso", "agora", "ainda",
        ),
        "es" to setOf(
            "es", "una", "un", "con", "los", "las", "del", "el", "la", "en", "por", "lo", "va", "hasta", "pero", "más",
            "y", "fue", "también", "son", "si", "quién", "necesita", "ellos", "usted", "yo", "sí", "nosotros", "ahora",
            "todavía",
        ),
    )

    /** True only when the text is clearly in another language than `language`. */
    fun isWrong(text: String, language: String): Boolean {
        var kana = 0
        var han = 0
        var latin = 0
        text.codePoints().forEach { value ->
            when (value) {
                in 0x3040..0x30FF -> kana += 1
                in 0x3400..0x4DBF, in 0x4E00..0x9FFF -> han += 1
                in 0x41..0x5A, in 0x61..0x7A, in 0xC0..0x24F -> latin += 1
            }
        }
        if (language == "ja") {
            // Names and terms can stay in Latin letters, so a little of them is fine.
            return latin > 0 && (kana + han) * 3 < latin
        }
        // A name kept in kanji is fine inside a sentence, but a line mostly in Japanese script is not.
        if (kana + han >= 2 && (kana + han) * 2 > latin) return true
        val own = words[language] ?: return false
        val tokens = splitWords(text.lowercase())
        val ownCount = tokens.count { it in own }
        val otherCount = words.filter { it.key != language }.values.maxOfOrNull { set -> tokens.count { it in set } } ?: 0
        return otherCount >= 2 && otherCount > ownCount * 2
    }

    /**
     * The language Whisper saved for a transcript, unless its text says otherwise. Whisper names the language of a
     * meeting from its opening seconds, and once heard a quiet start as Russian before an hour of English, so the
     * summary came out in Russian. A label in a script the text does not use, or an English, Portuguese, or Spanish
     * label that the words contradict, gives way to what the text shows, or to null when the text does not say.
     */
    fun transcriptLanguage(saved: String?, text: String): String? {
        saved ?: return null
        val letters = Letters(text)
        // A few words are too few to overrule Whisper.
        if (letters.total < 50) return saved
        val contradicted = script(saved)?.let { letters.count(it) * 2 < letters.total } ?: false
        if (!contradicted && !(words[saved] != null && isWrong(text, saved))) return saved
        return likely(text, letters)
    }

    /** Japanese, English, Portuguese, or Spanish, when the text clearly is one of them. */
    private fun likely(text: String, letters: Letters): String? {
        if (letters.count(Script.JAPANESE) * 2 >= letters.total) return if (letters.kana > 0) "ja" else null
        if (letters.count(Script.LATIN) * 2 < letters.total) return null
        val tokens = splitWords(text.lowercase())
        val counts = words.map { (language, set) -> language to tokens.count { it in set } }.sortedByDescending { it.second }
        val best = counts.firstOrNull() ?: return null
        if (best.second < 5 || best.second <= (counts.getOrNull(1)?.second ?: 0) * 2) return null
        return best.first
    }

    internal enum class Script { LATIN, CYRILLIC, JAPANESE, CHINESE, HANGUL, ARABIC }

    /** The script a language is written in, for the languages people record in most. Null for any other. */
    internal fun script(language: String): Script? = when (language) {
        "en", "pt", "es", "fr", "de", "it", "nl", "pl", "sv", "da", "no", "nb", "fi", "tr", "ro", "cs", "hu",
        "ca", "id", "ms", "vi" -> Script.LATIN
        "ru", "uk", "bg", "be", "mk", "sr", "kk" -> Script.CYRILLIC
        "ja" -> Script.JAPANESE
        "zh", "yue" -> Script.CHINESE
        "ko" -> Script.HANGUL
        "ar", "fa", "ur" -> Script.ARABIC
        else -> null
    }

    /** How many letters of each script a text holds. */
    internal class Letters(text: String) {
        var latin = 0
        var cyrillic = 0
        var kana = 0
        var han = 0
        var hangul = 0
        var arabic = 0

        init {
            text.codePoints().forEach { value ->
                when (value) {
                    in 0x41..0x5A, in 0x61..0x7A, in 0xC0..0x24F, in 0x1E00..0x1EFF -> latin += 1
                    in 0x400..0x4FF -> cyrillic += 1
                    in 0x3040..0x30FF -> kana += 1
                    in 0x3400..0x4DBF, in 0x4E00..0x9FFF -> han += 1
                    in 0xAC00..0xD7AF -> hangul += 1
                    in 0x600..0x6FF -> arabic += 1
                }
            }
        }

        val total: Int get() = latin + cyrillic + kana + han + hangul + arabic

        fun count(script: Script): Int = when (script) {
            Script.LATIN -> latin
            Script.CYRILLIC -> cyrillic
            Script.JAPANESE -> kana + han
            Script.CHINESE -> han
            Script.HANGUL -> hangul
            Script.ARABIC -> arabic
        }
    }

    /** Runs of letters, as `split { !$0.isLetter }`. */
    internal fun splitWords(text: String): List<String> {
        val result = mutableListOf<String>()
        val current = StringBuilder()
        text.codePoints().forEach { codePoint ->
            if (Character.isLetter(codePoint)) {
                current.appendCodePoint(codePoint)
            } else if (current.isNotEmpty()) {
                result.add(current.toString())
                current.clear()
            }
        }
        if (current.isNotEmpty()) result.add(current.toString())
        return result
    }
}
