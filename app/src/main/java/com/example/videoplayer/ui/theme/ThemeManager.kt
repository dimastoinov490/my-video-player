package com.example.videoplayer.ui.theme

import android.content.Context
import android.content.SharedPreferences
import android.util.Log
import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color

enum class PlayerControlStyle {
    CLASSIC_VLC,
    MODERN_FLOAT,
    MINIMAL_COMPACT,
    CINEMATIC_FULL
}

enum class ButtonSizeOption {
    COMPACT,
    STANDARD,
    LARGE
}

enum class PlayerButtonType {
    PLAY_PAUSE,
    SEEK_BACK,
    SEEK_FORWARD,
    ASPECT_RATIO,
    REPEAT_MODE,
    LOCK_CONTROLS,
    SPEED_MENU,
    AUDIO_TRACK,
    BOOKMARK
}

data class AppCustomTheme(
    val id: String,
    val name: String,
    val description: String,
    val primary: Color,
    val secondary: Color,
    val background: Color,
    val surface: Color,
    val cardBorder: Color,
    val glow: Color,
    val isDark: Boolean = true,
    val playerControlStyle: PlayerControlStyle = PlayerControlStyle.CLASSIC_VLC,
    val buttonSize: ButtonSizeOption = ButtonSizeOption.STANDARD,
    val cornerRadiusDp: Int = 16,
    val controlPanelBg: Color? = null,
    val buttonShape: String = "circle",
    val activeButtons: List<PlayerButtonType> = listOf(
        PlayerButtonType.SEEK_BACK,
        PlayerButtonType.PLAY_PAUSE,
        PlayerButtonType.SEEK_FORWARD,
        PlayerButtonType.ASPECT_RATIO,
        PlayerButtonType.REPEAT_MODE,
        PlayerButtonType.LOCK_CONTROLS
    )
)

object ThemePresets {
    val NexoraOriginalOrange = AppCustomTheme(
        id = "nexora_orange_original",
        name = "Оригинальная тема (Оранжевый неон)",
        description = "Фирменный оранжевый неон Nexora / VLC: янтарный акцент (#FF7A00), яркий оранжевый FAB и теплые контуры",
        primary = Color(0xFFFF7A00),
        secondary = Color(0xFFFF7A00),
        background = Color(0xFF0A0C10),
        surface = Color(0xFF141822),
        cardBorder = Color(0x55FF7A00),
        glow = Color(0x66FF7A00),
        playerControlStyle = PlayerControlStyle.MODERN_FLOAT,
        buttonSize = ButtonSizeOption.LARGE,
        cornerRadiusDp = 20,
        controlPanelBg = Color(0xFF121620)
    )

    val NexoraCyberScreenshot = AppCustomTheme(
        id = "nexora_neon_screenshot",
        name = "Моя тема Неон (со скриншота)",
        description = "Точный дизайн со скриншота: глубокий фон (#05050D), неоновый сиреневый (#9D00FF) и циан (#00E5FF), градиентный бар и луч",
        primary = Color(0xFF9D00FF),
        secondary = Color(0xFF00E5FF),
        background = Color(0xFF05050D),
        surface = Color(0xFF0E101A),
        cardBorder = Color(0x559D00FF),
        glow = Color(0x6600E5FF),
        playerControlStyle = PlayerControlStyle.MODERN_FLOAT,
        buttonSize = ButtonSizeOption.LARGE,
        cornerRadiusDp = 18,
        controlPanelBg = Color(0xFF05050D)
    )

    val NexoraScreenshot = NexoraCyberScreenshot
    val NexoraNeon = NexoraOriginalOrange

    val Cyberpunk = AppCustomTheme(
        id = "cyberpunk",
        name = "Cyberpunk Night City",
        description = "Футуристический стиль 2077 с неоновым цианом, неоновой фуксией и широкоформатным кино-плеером",
        primary = Color(0xFF00F0FF),
        secondary = Color(0xFFFF0055),
        background = Color(0xFF04060C),
        surface = Color(0xFF0B1220),
        cardBorder = Color(0x4400F0FF),
        glow = Color(0x6600F0FF),
        playerControlStyle = PlayerControlStyle.CINEMATIC_FULL,
        buttonSize = ButtonSizeOption.LARGE,
        cornerRadiusDp = 14,
        controlPanelBg = Color(0xFF080D1A)
    )

    val DeepOled = AppCustomTheme(
        id = "deep_oled",
        name = "AMOLED Абсолютный Черный",
        description = "Ультра-минималистичный чистый черный фон с акцентом электрик-циан для OLED экранов",
        primary = Color(0xFFFFFFFF),
        secondary = Color(0xFF00E5FF),
        background = Color(0xFF000000),
        surface = Color(0xFF111111),
        cardBorder = Color(0x33FFFFFF),
        glow = Color(0x44FFFFFF),
        playerControlStyle = PlayerControlStyle.MINIMAL_COMPACT,
        buttonSize = ButtonSizeOption.STANDARD,
        cornerRadiusDp = 24,
        controlPanelBg = Color(0xFF161616)
    )

    val TokyoSakura = AppCustomTheme(
        id = "tokyo_sakura",
        name = "Токио Сакура Аниме",
        description = "Нежный неоново-розовый стиль цветущей сакуры с плавающим интерфейсом и крупными кнопками",
        primary = Color(0xFFFF6584),
        secondary = Color(0xFFFFB3C6),
        background = Color(0xFF0D0712),
        surface = Color(0xFF1B1024),
        cardBorder = Color(0x44FF6584),
        glow = Color(0x66FF6584),
        playerControlStyle = PlayerControlStyle.MODERN_FLOAT,
        buttonSize = ButtonSizeOption.STANDARD,
        cornerRadiusDp = 26,
        controlPanelBg = Color(0xFF1E1228)
    )

    val Steampunk = AppCustomTheme(
        id = "steampunk",
        name = "Стимпанк Медь и Латунь",
        description = "Винтажный викторианский стиль с полированной медью, теплой латунью и классической панелью VLC",
        primary = Color(0xFFF4A261),
        secondary = Color(0xFFE76F51),
        background = Color(0xFF120E0A),
        surface = Color(0xFF221A14),
        cardBorder = Color(0x44F4A261),
        glow = Color(0x55F4A261),
        playerControlStyle = PlayerControlStyle.CLASSIC_VLC,
        buttonSize = ButtonSizeOption.STANDARD,
        cornerRadiusDp = 10,
        controlPanelBg = Color(0xFF1E1712)
    )

    val Synthwave = AppCustomTheme(
        id = "synthwave",
        name = "Синтвейв Outrun 1984",
        description = "Ностальгический неоновый закат: лазерный пурпур, ретро-маджента и яркая плавающая панель",
        primary = Color(0xFFFF2A85),
        secondary = Color(0xFF05D9E8),
        background = Color(0xFF0E041A),
        surface = Color(0xFF1C0933),
        cardBorder = Color(0x44FF2A85),
        glow = Color(0x66FF2A85),
        playerControlStyle = PlayerControlStyle.MODERN_FLOAT,
        buttonSize = ButtonSizeOption.LARGE,
        cornerRadiusDp = 20,
        controlPanelBg = Color(0xFF1F0A38)
    )

    val ArcticSapphire = AppCustomTheme(
        id = "arctic_sapphire",
        name = "Ледяной Сапфир Арктики",
        description = "Холодный кристальный аквамарин и глубокий океанский индиго с кинематографичным плеером",
        primary = Color(0xFF00D2FF),
        secondary = Color(0xFF3A7BD5),
        background = Color(0xFF040A14),
        surface = Color(0xFF0A162B),
        cardBorder = Color(0x4400D2FF),
        glow = Color(0x6600D2FF),
        playerControlStyle = PlayerControlStyle.CINEMATIC_FULL,
        buttonSize = ButtonSizeOption.LARGE,
        cornerRadiusDp = 20,
        controlPanelBg = Color(0xFF0D1D3A)
    )

    val Matrix = AppCustomTheme(
        id = "matrix",
        name = "Терминал Матрицы",
        description = "Кислотный фосфорный зеленый терминал хакера с классическим плотным управлением",
        primary = Color(0xFF00FF66),
        secondary = Color(0xFF39FF14),
        background = Color(0xFF020904),
        surface = Color(0xFF071B0B),
        cardBorder = Color(0x4400FF66),
        glow = Color(0x6600FF66),
        playerControlStyle = PlayerControlStyle.CLASSIC_VLC,
        buttonSize = ButtonSizeOption.COMPACT,
        cornerRadiusDp = 8,
        controlPanelBg = Color(0xFF051709)
    )

    val CrimsonDragon = AppCustomTheme(
        id = "crimson_dragon",
        name = "Красный Дракон (Рубин)",
        description = "Агрессивный огненный рубин и магматический оранжевый с контрастной плавающей панелью",
        primary = Color(0xFFFF1744),
        secondary = Color(0xFFFF5252),
        background = Color(0xFF120305),
        surface = Color(0xFF24070B),
        cardBorder = Color(0x44FF1744),
        glow = Color(0x66FF1744),
        playerControlStyle = PlayerControlStyle.MODERN_FLOAT,
        buttonSize = ButtonSizeOption.LARGE,
        cornerRadiusDp = 18,
        controlPanelBg = Color(0xFF2A090D)
    )

    val RoyalEmerald = AppCustomTheme(
        id = "royal_emerald",
        name = "Королевский Изумруд",
        description = "Благородный изумрудный нефрит с золотым тиснением и просторными скругленными карточками",
        primary = Color(0xFF00E676),
        secondary = Color(0xFFFFD700),
        background = Color(0xFF031208),
        surface = Color(0xFF082612),
        cardBorder = Color(0x4400E676),
        glow = Color(0x6600E676),
        playerControlStyle = PlayerControlStyle.MODERN_FLOAT,
        buttonSize = ButtonSizeOption.STANDARD,
        cornerRadiusDp = 24,
        controlPanelBg = Color(0xFF0A2E16)
    )

    val WarmMocha = AppCustomTheme(
        id = "warm_mocha",
        name = "Теплый Мокко и Карамель",
        description = "Уютные кофейно-карамельные тона с мягким минималистичным управлением",
        primary = Color(0xFFD4A373),
        secondary = Color(0xFFFAEDCD),
        background = Color(0xFF100C09),
        surface = Color(0xFF211914),
        cardBorder = Color(0x44D4A373),
        glow = Color(0x55D4A373),
        playerControlStyle = PlayerControlStyle.MINIMAL_COMPACT,
        buttonSize = ButtonSizeOption.STANDARD,
        cornerRadiusDp = 18,
        controlPanelBg = Color(0xFF1D1612)
    )

    val CosmicNebula = AppCustomTheme(
        id = "cosmic_nebula",
        name = "Космическая Туманность",
        description = "Глубокий межзвездный ультрафиолет и сияющий аметист с широкоэкранным кино-плеером",
        primary = Color(0xFFB388FF),
        secondary = Color(0xFF7C4DFF),
        background = Color(0xFF090514),
        surface = Color(0xFF140D2B),
        cardBorder = Color(0x44B388FF),
        glow = Color(0x66B388FF),
        playerControlStyle = PlayerControlStyle.CINEMATIC_FULL,
        buttonSize = ButtonSizeOption.LARGE,
        cornerRadiusDp = 22,
        controlPanelBg = Color(0xFF170F32)
    )

    val allPresets = listOf(
        NexoraOriginalOrange,
        NexoraCyberScreenshot,
        Cyberpunk,
        DeepOled,
        TokyoSakura,
        Steampunk,
        Synthwave,
        ArcticSapphire,
        Matrix,
        CrimsonDragon,
        RoyalEmerald,
        WarmMocha,
        CosmicNebula
    )
}

val LocalAppTheme = compositionLocalOf { ThemePresets.NexoraOriginalOrange }

object ThemeManager {
    private const val PREFS_NAME = "nexora_theme_prefs"
    private const val KEY_THEME_ID = "active_theme_id"

    var activeTheme by mutableStateOf<AppCustomTheme>(ThemePresets.NexoraOriginalOrange)
        private set

    fun colorToInt(color: Color): Int {
        val a = (color.alpha * 255.0f + 0.5f).toInt().coerceIn(0, 255)
        val r = (color.red * 255.0f + 0.5f).toInt().coerceIn(0, 255)
        val g = (color.green * 255.0f + 0.5f).toInt().coerceIn(0, 255)
        val b = (color.blue * 255.0f + 0.5f).toInt().coerceIn(0, 255)
        return (a shl 24) or (r shl 16) or (g shl 8) or b
    }

    fun colorFromInt(colorInt: Int): Color {
        val a = ((colorInt ushr 24) and 0xFF) / 255.0f
        val r = ((colorInt ushr 16) and 0xFF) / 255.0f
        val g = ((colorInt ushr 8) and 0xFF) / 255.0f
        val b = (colorInt and 0xFF) / 255.0f
        return Color(red = r, green = g, blue = b, alpha = if (a == 0f) 1.0f else a)
    }

    fun init(context: Context) {
        try {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val themeId = prefs.getString(KEY_THEME_ID, ThemePresets.NexoraOriginalOrange.id)
                ?: ThemePresets.NexoraOriginalOrange.id
            activeTheme = ThemePresets.allPresets.find { it.id == themeId } ?: ThemePresets.NexoraOriginalOrange
        } catch (e: Throwable) {
            Log.e("ThemeManager", "Error initializing theme, falling back to default orange theme", e)
            activeTheme = ThemePresets.NexoraOriginalOrange
        }
    }

    fun applyTheme(context: Context, theme: AppCustomTheme) {
        activeTheme = theme
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putString(KEY_THEME_ID, theme.id).apply()
    }

    fun resetToOriginalNeon(context: Context) {
        applyDefaultPreset(context, ThemePresets.NexoraOriginalOrange)
    }

    fun applyDefaultPreset(context: Context, theme: AppCustomTheme) {
        applyTheme(context, theme)
        when (theme.id) {
            "nexora_neon_screenshot", "nexora_screenshot" -> {
                ThemeConfigManager.applyConfig(DynamicPlayerConfig.screenshotPreset(), context)
            }
            "nexora_orange_original", "nexora_neon" -> {
                ThemeConfigManager.applyConfig(DynamicPlayerConfig.neonOrangePreset(), context)
            }
            "cyberpunk" -> {
                ThemeConfigManager.applyConfig(DynamicPlayerConfig.cyberpunkPreset(), context)
            }
            "deep_oled" -> {
                ThemeConfigManager.applyConfig(DynamicPlayerConfig.oledPreset(), context)
            }
            else -> {
                val hexPrimary = colorToHex(theme.primary)
                val hexSecondary = colorToHex(theme.secondary)
                val hexBg = colorToHex(theme.background)
                val hexSurface = colorToHex(theme.surface)
                ThemeConfigManager.applyConfig(
                    DynamicPlayerConfig(
                        backgroundHex = hexBg,
                        primaryAccentHex = hexPrimary,
                        secondaryAccentHex = hexSecondary,
                        surfaceHex = hexSurface,
                        progressBarStartHex = hexSecondary,
                        progressBarEndHex = hexPrimary
                    ),
                    context
                )
            }
        }
    }

    private fun colorToHex(color: Color): String {
        val r = (color.red * 255f).toInt().coerceIn(0, 255)
        val g = (color.green * 255f).toInt().coerceIn(0, 255)
        val b = (color.blue * 255f).toInt().coerceIn(0, 255)
        return String.format("#%02X%02X%02X", r, g, b)
    }
}
