package com.retropeter.goodslist

/**
 * The first emoji anywhere in an item text becomes the item's picture, exactly
 * like on the server (server/app/emojis.py, split_emoji). Applied here too, so
 * a picked or typed emoji shows as the picture at once: offline, while the
 * change waits to be sent, and in lists kept only on this phone.
 */
internal object EmojiText {
    // Code points that start an emoji: symbols & pictographs, dingbats,
    // misc symbols/technical, arrows block (same ranges as the server).
    private val starts = listOf(0x1F000..0x1FAFF, 0x2600..0x27BF, 0x2300..0x23FF, 0x2B00..0x2BFF)
    private val regional = 0x1F1E6..0x1F1FF // two of them form a flag
    private val skinTone = 0x1F3FB..0x1F3FF
    private const val VS16 = 0xFE0F
    private const val ZWJ = 0x200D
    private val spaces = Regex("\\s+")

    private fun isStart(cp: Int) = starts.any { cp in it }

    /** (emoji, text without it); (null, text) when there is none. Further emojis stay in the text. */
    fun split(text: String): Pair<String?, String> {
        val cps = text.codePoints().toArray()
        var i = 0
        while (i < cps.size) {
            val cp = cps[i]
            val end = when {
                cp in regional -> if (i + 1 < cps.size && cps[i + 1] in regional) i + 2 else i + 1
                isStart(cp) -> {
                    var e = i + 1
                    while (e < cps.size) {
                        val next = cps[e]
                        e = when {
                            next == VS16 || next in skinTone -> e + 1
                            next == ZWJ && e + 1 < cps.size && isStart(cps[e + 1]) -> e + 2
                            else -> break
                        }
                    }
                    e
                }
                else -> {
                    i++
                    continue
                }
            }
            val rest = String(cps, 0, i) + " " + String(cps, end, cps.size - end)
            return String(cps, i, end - i) to rest.replace(spaces, " ").trim()
        }
        return null to text
    }
}
