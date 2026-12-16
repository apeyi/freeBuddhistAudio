package com.dharmachakra.fba_android.domain

/**
 * The "Talk languages" setting: which languages' talks appear in New on FBA, Popular, the
 * other site lists and search results. Pure rules; the choice is stored by AppSettings and
 * sent to FBA as the `languages` parameter. No language ticked means every language.
 */
object TalkLanguages {
    val DEFAULT: Set<String> = setOf("en")

    /** The order the design lists them in; anything FBA adds later follows, A to Z. */
    val ORDER = listOf("en", "hi", "de", "es", "fr", "nl", "no", "pl", "pt", "ru", "fi", "sv")

    private val FILTERED_LISTS = setOf("latest", "popular", "introductions", "meditation", "remastered")

    /** The site lists FBA filters by language (on any other list the parameter is an error). */
    fun appliesTo(listType: String): Boolean = listType.lowercase().replace("_", "") in FILTERED_LISTS

    /** The choice for someone updating from the old English only switch. */
    fun fromLegacy(englishOnly: Boolean?): Set<String> = if (englishOnly == false) emptySet() else DEFAULT

    fun toggle(selected: Set<String>, code: String): Set<String> =
        if (code in selected) selected - code else selected + code

    fun isEnglishOnly(selected: Set<String>): Boolean = selected == DEFAULT

    /**
     * What to send as `languages`, or null for every language. Codes FBA no longer lists are
     * dropped (an unknown code is an error there); [known] empty means the list is not loaded.
     */
    fun param(selected: Set<String>, known: Set<String> = emptySet()): List<String>? {
        val clean = selected.map { it.trim().lowercase() }.filter { it.length in 2..3 }.distinct()
        val usable = if (known.isEmpty()) clean else clean.filter { it in known }
        return sort(usable).takeIf { it.isNotEmpty() }
    }

    /** Codes in the design's order. */
    fun sort(codes: Collection<String>): List<String> =
        codes.sortedWith(compareBy({ ORDER.indexOf(it).let { i -> if (i < 0) ORDER.size else i } }, { it }))

    /** A language's row label: its own name, with the English name added for Hindi as designed. */
    fun label(code: String, name: String, nativeName: String): String {
        val native = nativeName.ifBlank { name }
        return if (code == "hi" && name.isNotBlank() && !native.equals(name, ignoreCase = true)) "$native ($name)" else native
    }

    /** The value shown on the Settings row: "English", "English, Deutsch", "3 languages", "All languages". */
    fun summary(selected: Set<String>, names: Map<String, String>): String {
        val codes = sort(selected)
        return when {
            codes.isEmpty() -> "All languages"
            codes.size <= 2 -> codes.joinToString(", ") { names[it] ?: if (it == "en") "English" else it.uppercase() }
            else -> "${codes.size} languages"
        }
    }
}
