package de.retropeter.goodslist

/** The optional amount of an item ("2 kg"): quick-select units and the rules the server applies too. */
object Amount {
    const val MAX_LENGTH = 20

    /** Chip order; German or English by the app language. */
    val unitsDe = listOf("Stück", "g", "kg", "ml", "l", "Pck.", "Glas", "Flasche")
    val unitsEn = listOf("pcs", "g", "kg", "ml", "l", "pack", "jar", "bottle")

    // Units of both languages, longest first so "kg" wins over "g"; only
    // after a digit or a space, so "1 Bündel" keeps its "l".
    private val trailingUnit = Regex(
        "(^|[\\d\\s])\\s*(" + (unitsDe + unitsEn).distinct().sortedByDescending { it.length }.joinToString("|") { Regex.escape(it) } + ")$",
        RegexOption.IGNORE_CASE,
    )

    /** "2" + kg → "2 kg"; "2 kg" + l → "2 l" (a second unit replaces the first). */
    fun withUnit(amount: String, unit: String): String {
        val number = amount.trim().replace(trailingUnit, "$1").trim()
        return (if (number.isEmpty()) unit else "$number $unit").take(MAX_LENGTH)
    }

    /** Like the server: whitespace collapsed; null for no amount. */
    fun normalize(amount: String): String? =
        amount.trim().replace(Regex("\\s+"), " ").take(MAX_LENGTH).ifEmpty { null }

    /** For an edit: null = unchanged, "" = removed, else the new amount. */
    fun change(amount: String, old: String?): String? {
        val new = normalize(amount)
        return if (new == old) null else new.orEmpty()
    }
}
