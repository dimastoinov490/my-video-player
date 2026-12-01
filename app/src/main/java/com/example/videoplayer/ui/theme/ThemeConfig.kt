package com.example.videoplayer.ui.theme

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import org.json.JSONObject

/**
 * Конфигурация отдельной кнопки плеера.
 */
data class ButtonConfig(
    val visible: Boolean = true,
    val sizeDp: Int = 40,
    val paddingDp: Int = 4
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("visible", visible)
        put("sizeDp", sizeDp)
        put("paddingDp", paddingDp)
    }

    companion object {
        fun fromJson(json: JSONObject?): ButtonConfig {
            if (json == null) return ButtonConfig()
            return ButtonConfig(
                visible = json.optBoolean("visible", true),
                sizeDp = json.optInt("sizeDp", 40),
                paddingDp = json.optInt("paddingDp", 4)
            )
        }
    }
}

/**
 * Полная динамическая конфигурация UI видеоплеера,
 * сериализуемая в JSON и мгновенно применяемая без пересборки APK.
 */
data class DynamicPlayerConfig(
    // 1. Цветовая палитра: классический тёмный фон (#020306 / #0D0F14) и фирменный оранжевый неон (#FF7A00)
    val backgroundHex: String = "#0A0C10",
    val primaryAccentHex: String = "#FF7A00",
    val secondaryAccentHex: String = "#FFAA00",
    val surfaceHex: String = "#141822",
    val controlPanelBgHex: String = "#121620",
    val progressBarStartHex: String = "#FF7A00",
    val progressBarEndHex: String = "#FFD600",
    val textColorHex: String = "#FFFFFF",

    // 2. Геометрия и стиль
    val buttonShape: String = "circle", // "circle", "rounded", "square", "pill"
    val cornerRadiusDp: Int = 20,
    val controlPanelPaddingDp: Int = 12,
    val glowEnabled: Boolean = false,
    val centerPlayBorderWidthDp: Int = 2,
    val spotlightBeamEnabled: Boolean = false,

    // 3. Top Bar Buttons
    val logo: ButtonConfig = ButtonConfig(visible = true, sizeDp = 28, paddingDp = 2),
    val title: ButtonConfig = ButtonConfig(visible = true, sizeDp = 0, paddingDp = 4),
    val castButton: ButtonConfig = ButtonConfig(visible = true, sizeDp = 40, paddingDp = 4),
    val overflowMenu: ButtonConfig = ButtonConfig(visible = true, sizeDp = 40, paddingDp = 4),

    // 4. Center Controls
    val bigPlayButton: ButtonConfig = ButtonConfig(visible = true, sizeDp = 72, paddingDp = 0),

    // 5. Bottom Bar Buttons (все кнопки со скриншота)
    val subtitlesListButton: ButtonConfig = ButtonConfig(visible = true, sizeDp = 40, paddingDp = 4),
    val repeatButton: ButtonConfig = ButtonConfig(visible = true, sizeDp = 40, paddingDp = 4),
    val prevButton: ButtonConfig = ButtonConfig(visible = true, sizeDp = 44, paddingDp = 4),
    val playPauseButton: ButtonConfig = ButtonConfig(visible = true, sizeDp = 56, paddingDp = 2),
    val nextButton: ButtonConfig = ButtonConfig(visible = true, sizeDp = 44, paddingDp = 4),
    val pipButton: ButtonConfig = ButtonConfig(visible = true, sizeDp = 40, paddingDp = 4),
    val moreMenuButton: ButtonConfig = ButtonConfig(visible = true, sizeDp = 40, paddingDp = 4)
) {
    // Helper color getters for Compose
    val backgroundColor: Color get() = parseHex(backgroundHex, Color(0xFF0A0C10))
    val primaryAccentColor: Color get() = parseHex(primaryAccentHex, Color(0xFFFF7A00))
    val secondaryAccentColor: Color get() = parseHex(secondaryAccentHex, Color(0xFFFFAA00))
    val surfaceColor: Color get() = parseHex(surfaceHex, Color(0xFF141822))
    val controlPanelBgColor: Color get() = parseHex(controlPanelBgHex, Color(0xFF121620))
    val progressBarStartColor: Color get() = parseHex(progressBarStartHex, Color(0xFFFF7A00))
    val progressBarEndColor: Color get() = parseHex(progressBarEndHex, Color(0xFFFFD600))
    val textColor: Color get() = parseHex(textColorHex, Color.White)

    fun toJson(indent: Int = 2): String {
        val root = JSONObject().apply {
            put("backgroundHex", backgroundHex)
            put("primaryAccentHex", primaryAccentHex)
            put("secondaryAccentHex", secondaryAccentHex)
            put("surfaceHex", surfaceHex)
            put("controlPanelBgHex", controlPanelBgHex)
            put("progressBarStartHex", progressBarStartHex)
            put("progressBarEndHex", progressBarEndHex)
            put("textColorHex", textColorHex)

            put("buttonShape", buttonShape)
            put("cornerRadiusDp", cornerRadiusDp)
            put("controlPanelPaddingDp", controlPanelPaddingDp)
            put("glowEnabled", glowEnabled)
            put("centerPlayBorderWidthDp", centerPlayBorderWidthDp)
            put("spotlightBeamEnabled", spotlightBeamEnabled)

            val topBarJson = JSONObject().apply {
                put("logo", logo.toJson())
                put("title", title.toJson())
                put("castButton", castButton.toJson())
                put("overflowMenu", overflowMenu.toJson())
            }
            put("topBar", topBarJson)

            val centerJson = JSONObject().apply {
                put("bigPlayButton", bigPlayButton.toJson())
            }
            put("center", centerJson)

            val bottomBarJson = JSONObject().apply {
                put("subtitlesListButton", subtitlesListButton.toJson())
                put("repeatButton", repeatButton.toJson())
                put("prevButton", prevButton.toJson())
                put("playPauseButton", playPauseButton.toJson())
                put("nextButton", nextButton.toJson())
                put("pipButton", pipButton.toJson())
                put("moreMenuButton", moreMenuButton.toJson())
            }
            put("bottomBar", bottomBarJson)
        }
        return root.toString(indent)
    }

    companion object {
        fun defaultNeon(): DynamicPlayerConfig = neonOrangePreset()

        fun screenshotPreset(): DynamicPlayerConfig = DynamicPlayerConfig(
            backgroundHex = "#05050D",
            primaryAccentHex = "#9D00FF",
            secondaryAccentHex = "#00E5FF",
            surfaceHex = "#0E101A",
            controlPanelBgHex = "#05050D",
            progressBarStartHex = "#00E5FF",
            progressBarEndHex = "#9D00FF",
            textColorHex = "#FFFFFF",
            buttonShape = "circle",
            cornerRadiusDp = 18,
            controlPanelPaddingDp = 12,
            glowEnabled = false,
            centerPlayBorderWidthDp = 2,
            spotlightBeamEnabled = true
        )

        fun neonOrangePreset(): DynamicPlayerConfig = DynamicPlayerConfig(
            backgroundHex = "#0A0C10",
            primaryAccentHex = "#FF7A00",
            secondaryAccentHex = "#FFAA00",
            surfaceHex = "#141822",
            controlPanelBgHex = "#121620",
            progressBarStartHex = "#FF7A00",
            progressBarEndHex = "#FFD600",
            textColorHex = "#FFFFFF",
            buttonShape = "circle",
            cornerRadiusDp = 20,
            controlPanelPaddingDp = 12,
            glowEnabled = false,
            centerPlayBorderWidthDp = 2,
            spotlightBeamEnabled = false
        )

        fun cyberpunkPreset(): DynamicPlayerConfig = DynamicPlayerConfig(
            backgroundHex = "#04060C",
            primaryAccentHex = "#FF0055",
            secondaryAccentHex = "#00F0FF",
            surfaceHex = "#0B1220",
            controlPanelBgHex = "#080D1A",
            progressBarStartHex = "#00F0FF",
            progressBarEndHex = "#FF0055",
            textColorHex = "#FFFFFF",
            buttonShape = "rounded",
            cornerRadiusDp = 14,
            controlPanelPaddingDp = 10,
            glowEnabled = false,
            centerPlayBorderWidthDp = 2,
            spotlightBeamEnabled = true
        )

        fun oledPreset(): DynamicPlayerConfig = DynamicPlayerConfig(
            backgroundHex = "#000000",
            primaryAccentHex = "#E0E0E0",
            secondaryAccentHex = "#90CAF9",
            surfaceHex = "#0A0A0A",
            controlPanelBgHex = "#000000",
            progressBarStartHex = "#90CAF9",
            progressBarEndHex = "#E0E0E0",
            textColorHex = "#FFFFFF",
            buttonShape = "circle",
            cornerRadiusDp = 12,
            controlPanelPaddingDp = 10,
            glowEnabled = false,
            centerPlayBorderWidthDp = 1,
            spotlightBeamEnabled = false
        )

        fun fromJson(jsonStr: String): DynamicPlayerConfig {
            val root = JSONObject(jsonStr)
            val topBar = root.optJSONObject("topBar")
            val center = root.optJSONObject("center")
            val bottomBar = root.optJSONObject("bottomBar")

            return DynamicPlayerConfig(
                backgroundHex = root.optString("backgroundHex", "#0A0C10"),
                primaryAccentHex = root.optString("primaryAccentHex", "#FF7A00"),
                secondaryAccentHex = root.optString("secondaryAccentHex", "#FFAA00"),
                surfaceHex = root.optString("surfaceHex", "#141822"),
                controlPanelBgHex = root.optString("controlPanelBgHex", "#121620"),
                progressBarStartHex = root.optString("progressBarStartHex", "#FF7A00"),
                progressBarEndHex = root.optString("progressBarEndHex", "#FFD600"),
                textColorHex = root.optString("textColorHex", "#FFFFFF"),

                buttonShape = root.optString("buttonShape", "circle"),
                cornerRadiusDp = root.optInt("cornerRadiusDp", 20),
                controlPanelPaddingDp = root.optInt("controlPanelPaddingDp", 12),
                glowEnabled = root.optBoolean("glowEnabled", false),
                centerPlayBorderWidthDp = root.optInt("centerPlayBorderWidthDp", 2),
                spotlightBeamEnabled = root.optBoolean("spotlightBeamEnabled", false),

                logo = ButtonConfig.fromJson(topBar?.optJSONObject("logo")),
                title = ButtonConfig.fromJson(topBar?.optJSONObject("title")),
                castButton = ButtonConfig.fromJson(topBar?.optJSONObject("castButton")),
                overflowMenu = ButtonConfig.fromJson(topBar?.optJSONObject("overflowMenu")),

                bigPlayButton = ButtonConfig.fromJson(center?.optJSONObject("bigPlayButton")),

                subtitlesListButton = ButtonConfig.fromJson(bottomBar?.optJSONObject("subtitlesListButton")),
                repeatButton = ButtonConfig.fromJson(bottomBar?.optJSONObject("repeatButton")),
                prevButton = ButtonConfig.fromJson(bottomBar?.optJSONObject("prevButton")),
                playPauseButton = ButtonConfig.fromJson(bottomBar?.optJSONObject("playPauseButton")),
                nextButton = ButtonConfig.fromJson(bottomBar?.optJSONObject("nextButton")),
                pipButton = ButtonConfig.fromJson(bottomBar?.optJSONObject("pipButton")),
                moreMenuButton = ButtonConfig.fromJson(bottomBar?.optJSONObject("moreMenuButton"))
            )
        }

        private fun parseHex(hex: String, fallback: Color): Color {
            return try {
                val clean = hex.removePrefix("#").trim()
                val colorInt = if (clean.length == 6) {
                    ("FF$clean").toLong(16).toInt()
                } else if (clean.length == 8) {
                    clean.toLong(16).toInt()
                } else {
                    return fallback
                }
                Color(colorInt)
            } catch (_: Exception) {
                fallback
            }
        }
    }
}

/**
 * Глобальный реактивный менеджер конфигурации плеера.
 */
object ThemeConfigManager {
    private const val PREFS_NAME = "dynamic_player_theme_config"
    private const val KEY_CONFIG_JSON = "saved_dynamic_json_config"

    var currentConfig by mutableStateOf(DynamicPlayerConfig.defaultNeon())
        private set

    fun init(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val savedJson = prefs.getString(KEY_CONFIG_JSON, null)
        if (!savedJson.isNullOrBlank()) {
            try {
                currentConfig = DynamicPlayerConfig.fromJson(savedJson)
            } catch (_: Exception) {
                currentConfig = DynamicPlayerConfig.defaultNeon()
            }
        }
    }

    fun applyConfig(config: DynamicPlayerConfig, context: Context? = null) {
        currentConfig = config
        context?.let { ctx ->
            ctx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .putString(KEY_CONFIG_JSON, config.toJson(indent = 0))
                .apply()
        }
    }

    fun applyJson(jsonString: String, context: Context? = null): Result<DynamicPlayerConfig> {
        return try {
            val config = DynamicPlayerConfig.fromJson(jsonString)
            applyConfig(config, context)
            Result.success(config)
        } catch (e: Exception) {
            Result.failure(e)
        }
    }

    fun resetToNeon(context: Context? = null) {
        applyConfig(DynamicPlayerConfig.defaultNeon(), context)
    }
}
