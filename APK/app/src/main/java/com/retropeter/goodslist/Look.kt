package com.retropeter.goodslist

import android.content.Context
import android.content.res.Configuration
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.edit
import java.util.Locale

enum class Appearance { SYSTEM, LIGHT, DARK }

/** App languages; null in the settings = the phone's language. */
enum class Language(val tag: String) { DE("de"), EN("en") }

/** Light/dark look and app language, chosen on the welcome and settings screens. */
class Look(context: Context) {
    private val prefs = context.getSharedPreferences("goodslist", Context.MODE_PRIVATE)

    private var current by mutableStateOf(
        Appearance.entries.firstOrNull { it.name == prefs.getString(APPEARANCE, null) } ?: Appearance.SYSTEM,
    )

    /** Observable: the theme switches as soon as it changes. */
    var appearance: Appearance
        get() = current
        set(value) {
            current = value
            prefs.edit { putString(APPEARANCE, value.name) }
        }

    /** The language the app shows: the chosen one, else German for a German phone. */
    fun language(context: Context): Language =
        chosen() ?: if (systemLocale(context).language == "de") Language.DE else Language.EN

    /** Saves [value]; the caller recreates the activity so the strings follow. */
    fun setLanguage(value: Language) = prefs.edit(commit = true) { putString(LANGUAGE, value.tag) }

    /** [base] with the chosen language; unchanged while none is chosen. */
    fun wrap(base: Context): Context {
        val language = chosen() ?: return base
        val config = Configuration(base.resources.configuration)
        config.setLocale(Locale.forLanguageTag(language.tag))
        return base.createConfigurationContext(config)
    }

    private fun chosen(): Language? = Language.entries.firstOrNull { it.tag == prefs.getString(LANGUAGE, null) }

    private fun systemLocale(context: Context): Locale =
        context.applicationContext.resources.configuration.locales[0]

    private companion object {
        const val APPEARANCE = "appearance"
        const val LANGUAGE = "language"
    }
}
