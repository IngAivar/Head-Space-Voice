package ru.headspace.headspace_voice

import android.app.Activity
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import android.view.WindowManager
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/**
 * Runs one system utterance at a time and reports progress to the Flutter reader.
 * (Озвучивает по одному фрагменту системным движком и передаёт прогресс читалке Flutter.)
 */
internal class SpeechReader(private val activity: Activity, private val channel: MethodChannel) {
    private val main = Handler(Looper.getMainLooper())
    private val audio = activity.getSystemService(AudioManager::class.java)
    private var engine: TextToSpeech? = null
    private var ready = false
    private var serial = 0L
    private var reply: MethodChannel.Result? = null
    private var text = ""
    private var language = ""
    private var selected = ""
    private val preferences = activity.getSharedPreferences("speechVoices", 0)
    private var catalog: MethodChannel.Result? = null
    private var preview: String? = null
    private var speed = 1f
    private var offset = 0
    private var focused = false
    private val focus = AudioManager.OnAudioFocusChangeListener { change ->
        if (change < 0) main.post { interrupt() }
    }

    private val listener = object : UtteranceProgressListener() {
        override fun onStart(id: String) = Unit
        override fun onRangeStart(id: String, start: Int, end: Int, frame: Int) {
            main.post { if (id == serial.toString()) offset = start }
        }
        override fun onDone(id: String) {
            main.post {
                if (id == serial.toString()) {
                    val result = reply
                    reply = null
                    if (preview != null) interrupt()
                    result?.success(-1)
                }
            }
        }
        override fun onError(id: String) {
            main.post { if (id == serial.toString()) fail("Движок не смог озвучить текст.") }
        }
        override fun onStop(id: String, interrupted: Boolean) {
            main.post { if (id == serial.toString() && reply != null) interrupt() }
        }
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "voices" -> {
                    release()
                    language = call.argument<String>("language").orEmpty()
                    catalog = result
                    initialize()
                }
                "choose" -> {
                    interrupt()
                    val name = call.argument<String>("name")
                    val tts = engine
                    if (tts == null || !ready || (name != null && !canSelect(tts, name))) {
                        result.error("voice", "Голос недоступен. Обновите список.", null)
                    } else {
                        preferences.edit().putString(key(tts), name).apply()
                        selected = ""
                        result.success(null)
                    }
                }
                "install" -> {
                    interrupt()
                    val intent = Intent(TextToSpeech.Engine.ACTION_INSTALL_TTS_DATA)
                        .setPackage(engine?.defaultEngine)
                    try {
                        activity.startActivity(intent)
                        result.success(null)
                    } catch (_: Exception) {
                        openSettings(result)
                    }
                }
                "speak", "preview" -> {
                    if (reply != null) interrupt()
                    preview = call.argument<String>("name")
                    serial++
                    offset = 0
                    reply = result
                    text = call.argument<String>("text").orEmpty()
                    language = call.argument<String>("language").orEmpty()
                    speed = call.argument<Double>("speed")?.toFloat() ?: 1f
                    if (ready) play() else if (engine == null) initialize()
                }
                "pause", "stop" -> {
                    val position = offset
                    interrupt()
                    if (call.method == "stop") release()
                    result.success(position)
                }
                "settings" -> openSettings(result)
                else -> result.notImplemented()
            }
        }
    }

    private fun openSettings(result: MethodChannel.Result) {
        try {
            activity.startActivity(Intent("com.android.settings.TTS_SETTINGS"))
            result.success(null)
        } catch (_: Exception) {
            result.error("settings", "Откройте настройки синтеза речи Android.", null)
        }
    }

    private fun Voice.installed() = !isNetworkConnectionRequired &&
        TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED !in features.orEmpty()

    private fun canSelect(tts: TextToSpeech, name: String) = runCatching {
        tts.voices.orEmpty().any { it.name == name && it.installed() }
    }.getOrDefault(false)

    private fun Voice.label(): String {
        val prefix = locale.toLanguageTag().lowercase()
        val id = name.lowercase()
        return when {
            id == "$prefix-language" -> "Основной голос"
            id.startsWith("$prefix-x-") && id.endsWith("-local") ->
                "Вариант " + id.removePrefix("$prefix-x-").removeSuffix("-local").uppercase()
            else -> name
        }
    }

    private fun bookLocale() = if (language.isBlank()) Locale.getDefault() else Locale.forLanguageTag(language)
    private fun key(tts: TextToSpeech) = "${tts.defaultEngine}:${bookLocale().language}"

    private fun sendCatalog(tts: TextToSpeech) {
        val result = catalog ?: return
        catalog = null
        try {
            val ru = Locale.forLanguageTag("ru")
            val saved = preferences.getString(key(tts), null)
            val rows = tts.voices.orEmpty().filter { !it.isNetworkConnectionRequired }
                .sortedWith(compareBy({ it.locale.language != bookLocale().language },
                    { it.locale.getDisplayName(ru) }, { it.name }))
                .map { voice ->
                    val tokens = voice.features.orEmpty() + voice.name.lowercase().split('-', '_')
                    val gender = when {
                        "female" in tokens -> "Женский"
                        "male" in tokens -> "Мужской"
                        else -> ""
                    }
                    mapOf("name" to voice.name, "label" to voice.label(),
                        "group" to voice.locale.getDisplayName(ru),
                        "gender" to gender, "installed" to voice.installed(),
                        "chosen" to (voice.installed() && saved == voice.name))
                }
            result.success(rows)
        } catch (_: Exception) {
            result.error("voices", "Не удалось получить список голосов.", null)
        }
    }

    private fun initialize() {
        try {
            var pending: TextToSpeech? = null
            pending = TextToSpeech(activity.applicationContext) { status ->
                main.post {
                    if (engine !== pending) return@post
                    if (status != TextToSpeech.SUCCESS) {
                        fail("Системный синтез речи недоступен.")
                        return@post
                    }
                    engine?.setOnUtteranceProgressListener(listener)
                    engine?.setAudioAttributes(AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
                    ready = true
                    engine?.let { sendCatalog(it) }
                    if (reply != null) play()
                }
            }
            engine = pending
            main.postDelayed({
                if (engine === pending && !ready) fail("Системный синтез речи не отвечает.")
            }, 12000)
        } catch (_: Exception) {
            fail("Не удалось запустить синтез речи.")
        }
    }

    @Suppress("DEPRECATION")
    private fun play() {
        val tts = engine ?: return
        try {
            if (preview != null || selected != language || selected.isEmpty()) {
                val locale = bookLocale()
                val installed = tts.voices.orEmpty().filter { it.installed() }
                val available = installed.filter { it.locale.language == locale.language }
                val default = tts.defaultVoice
                val name = preview ?: preferences.getString(key(tts), null)
                val voice = installed.firstOrNull { it.name == name } ?: if (preview == null) {
                    available.firstOrNull { it == default }
                        ?: available.maxByOrNull { it.quality + if (it.locale.country == locale.country) 1000 else 0 }
                } else null
                if (voice == null || tts.setVoice(voice) != TextToSpeech.SUCCESS) {
                    fail("Нет локального голоса для языка «${locale.getDisplayLanguage(Locale.forLanguageTag("ru"))}». Проверьте настройки синтеза речи Android.")
                    return
                }
                selected = if (preview == null) language else ""
            }
            if (!focused) {
                focused = audio.requestAudioFocus(focus, AudioManager.STREAM_MUSIC,
                    AudioManager.AUDIOFOCUS_GAIN) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
            }
            if (!focused || tts.setSpeechRate(speed) != TextToSpeech.SUCCESS ||
                tts.speak(text, TextToSpeech.QUEUE_FLUSH, null, serial.toString()) != TextToSpeech.SUCCESS) {
                fail("Не удалось начать озвучку.")
            } else {
                activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
        } catch (_: Exception) {
            fail("Ошибка системного синтеза речи.")
        }
    }

    @Suppress("DEPRECATION")
    private fun interrupt() {
        activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        serial++
        val result = reply
        reply = null
        engine?.stop()
        if (focused) audio.abandonAudioFocus(focus)
        focused = false
        result?.success(offset)
    }

    private fun fail(message: String) {
        catalog?.error("speech", message, null)
        catalog = null
        reply?.error("speech", message, null)
        reply = null
        release()
    }

    private fun release() {
        catalog?.error("cancelled", "Запрос отменён.", null)
        catalog = null
        if (reply != null || focused) interrupt()
        engine?.shutdown()
        engine = null
        ready = false
        selected = ""
        text = ""
    }

    fun close() {
        channel.setMethodCallHandler(null)
        release()
    }
}
