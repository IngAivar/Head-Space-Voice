package ru.headspace.headspace_voice

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import android.provider.Settings
import android.util.Xml
import org.xmlpull.v1.XmlPullParser
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import kotlin.concurrent.thread

internal val bookExtensions = setOf("azw3", "mobi", "cbz", "cbr", "djvu", "djv", "docx", "rtf", "html", "htm", "mhtml", "mht", "epub", "fb2", "pdf", "doc", "txt")

/**
 * Connects Flutter to the Android picker, book storage and PDF processing.
 * (Связывает Flutter с выбором файлов, хранилищем книг и обработкой PDF в Android.)
 */
class MainActivity : FlutterActivity() {
    private val reader = java.util.concurrent.Executors.newSingleThreadExecutor()
    private var originalBrightness: Float? = null
    private var speech: SpeechReader? = null

    private fun adjustBrightness(delta: Double?) {
        val params = window.attributes
        if (delta == null) {
            params.screenBrightness = originalBrightness ?: return
            originalBrightness = null
        } else {
            if (originalBrightness == null) originalBrightness = params.screenBrightness
            val current = params.screenBrightness.takeIf { it >= 0f }
                ?: Settings.System.getInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS, 128) / 255f
            params.screenBrightness = (current + delta.toFloat()).coerceIn(0.01f, 1f)
        }
        window.attributes = params
    }

    private var notificationReply: MethodChannel.Result? = null

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code == 317) {
            val enabled = results.firstOrNull() == android.content.pm.PackageManager.PERMISSION_GRANTED
            positions.edit().putBoolean("reminder", enabled).apply()
            scheduleReading(this, enabled)
            notificationReply?.success(enabled)
            notificationReply = null
        }
    }

    override fun onDestroy() {
        speech?.close()
        draft?.file?.delete()
        reader.shutdownNow()
        super.onDestroy()
    }

    private val positions by lazy { getSharedPreferences("reading", MODE_PRIVATE) }
    private val descriptions by lazy { getSharedPreferences("descriptions", MODE_PRIVATE) }
    private fun coverFile(id: String) = File(filesDir, "cover-$id.jpg")
    private fun textEdits(id: String) = android.util.AtomicFile(File(filesDir, "edits-$id.json"))
    private val copies by lazy { BookCopies(library) }
    private var pending: MethodChannel.Result? = null
    private var selectedSource: Uri? = null

    private fun temporaryFiles(): List<File> {
        val imports = cacheDir.listFiles().orEmpty().filter {
            it.isFile && it != draft?.file && (it.name.startsWith("book") ||
                it.name.startsWith("PDFBox") || it.extension == "tmp")
        }
        return imports + listOf(filesDir to "cover", library to "copy").flatMap { (dir, prefix) ->
            dir.listFiles().orEmpty().filter { it.isFile && it.name.startsWith(prefix) && it.extension == "tmp" }
        }
    }

    private fun background(reply: MethodChannel.Result, message: String, work: () -> Any?) {
        reader.execute {
            try {
                val value = work()
                runOnUiThread { reply.success(value) }
            } catch (_: Exception) {
                runOnUiThread { reply.error("library", message, null) }
            }
        }
    }
    private val library get() = File(filesDir, "books").apply { check(isDirectory || mkdir()) }

    private var incoming: Intent? = null
    private var booksChannel: MethodChannel? = null

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action != Intent.ACTION_VIEW) return
        incoming = intent
        booksChannel?.invokeMethod("incoming", null)
    }

    private fun openIncoming(result: MethodChannel.Result) {
        val request = incoming ?: return result.success(null)
        incoming = null
        val uri = request.data
        if (uri?.scheme != "content" || uri.authority.isNullOrBlank()) {
            return result.error("uri", "Нет доступа к файлу. Выберите книгу из библиотеки.", null)
        }
        reader.execute {
            try {
                var id: String? = null
                val error = importBook(uri) { id = it }
                runOnUiThread {
                    if (error == null) result.success(id) else result.error("import", error, null)
                }
            } catch (_: Exception) {
                runOnUiThread {
                    result.error("read", "Не удалось открыть книгу. Проверьте файл и доступ к нему.", null)
                }
            }
        }
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        speech = SpeechReader(this, MethodChannel(engine.dartExecutor.binaryMessenger, "speech"))
        incoming = intent.takeIf {
            it.action == Intent.ACTION_VIEW && it.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0
        }
        if (incoming != null) setIntent(Intent(Intent.ACTION_MAIN))
        booksChannel = MethodChannel(engine.dartExecutor.binaryMessenger, "books")
        booksChannel!!.setMethodCallHandler { call, result ->
            when (call.method) {
                "firstLaunch" -> reader.execute {
                    // Earlier versions created this directory even for an empty library.
                    val welcome = try {
                        File(noBackupFilesDir, "welcome-shown").createNewFile() &&
                            !File(filesDir, "books").exists()
                    } catch (_: java.io.IOException) {
                        false
                    }
                    runOnUiThread { result.success(welcome) }
                }
                "incoming" -> openIncoming(result)
                "brightness" -> {
                    adjustBrightness(call.arguments as? Double)
                    result.success(window.attributes.screenBrightness.toDouble())
                }
                "preferences" -> {
                    val json = call.arguments as? String
                    if (json != null) positions.edit().putString("preferences", json).apply()
                    result.success(positions.getString("preferences", "{}"))
                }
                "settingsInfo" -> {
                    val stats = getSharedPreferences("readingStats", MODE_PRIVATE)
                    val enabled = getSystemService(android.app.NotificationManager::class.java).areNotificationsEnabled()
                    result.success(mapOf(
                        "version" to packageManager.getPackageInfo(packageName, 0).versionName,
                        "path" to library.path,
                        "reminder" to (enabled && positions.getBoolean("reminder", false)),
                        "goal" to stats.getInt("goal", 30),
                        "minutes" to stats.getInt("minutes", 30)
                    ))
                }
                "reminder" -> {
                    val enabled = call.arguments == true
                    if (enabled && android.os.Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
                        notificationReply = result
                        requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 317)
                    } else {
                        val allowed = enabled && getSystemService(android.app.NotificationManager::class.java).areNotificationsEnabled()
                        positions.edit().putBoolean("reminder", allowed).apply()
                        scheduleReading(this, allowed)
                        result.success(allowed)
                    }
                }
                "readingStats" -> {
                    val stats = getSharedPreferences("readingStats", MODE_PRIVATE)
                    val day = call.argument<String>("day")
                    val goal = call.argument<Int>("goal")
                    when {
                        day != null -> {
                            val id = requireNotNull(call.argument<String>("id"))
                            val entries = org.json.JSONObject(stats.getString(day, "{}")!!)
                            val entry = entries.optJSONObject(id) ?: org.json.JSONObject()
                            for (key in listOf("seconds", "pages")) {
                                entry.put(key, entry.optInt(key) + (call.argument<Int>(key) ?: 0))
                            }
                            if (call.argument<Boolean>("finished") == true) entry.put("finished", true)
                            entries.put(id, entry)
                            stats.edit().putString(day, entries.toString()).apply()
                            result.success(null)
                        }
                        goal != null -> {
                            stats.edit().putInt("goal", goal).putInt("minutes", call.argument<Int>("minutes")!!).apply()
                            result.success(null)
                        }
                        else -> result.success(stats.all)
                    }
                }
                "shareStats" -> {
                    val share = Intent(Intent.ACTION_SEND).apply {
                        type = "text/plain"
                        putExtra(Intent.EXTRA_TEXT, call.arguments as String)
                    }
                    startActivity(Intent.createChooser(share, "Статистика чтения"))
                    result.success(null)
                }
                "shelves" -> {
                    val names = positions.getStringSet("shelves", emptySet()).orEmpty().toMutableSet()
                    val name = call.arguments as? String
                    if (!name.isNullOrBlank() && names.add(name)) {
                        positions.edit().putStringSet("shelves", names).apply()
                    }
                    result.success(names.sorted())
                }
                "libraryInfo" -> reader.execute {
                    try {
                        val info = checkNotNull(library.listFiles()).filter { it.isDirectory }.associate { dir ->
                            val id = dir.name
                            id to listOf(
                                dir.listFiles()?.singleOrNull()?.length() ?: 0L,
                                dir.lastModified(),
                                positions.getLong("read:$id", if (positions.contains(id)) 1L else 0L),
                                positions.getInt("percent:$id", -1).toLong()
                            )
                        }
                        runOnUiThread { result.success(info) }
                    } catch (_: Exception) {
                        runOnUiThread { result.error("info", "Не удалось получить данные книг", null) }
                    }
                }
                "list" -> reader.execute {
                    try {
                        val entries = checkNotNull(library.listFiles()).filter { it.isDirectory }
                            .sortedByDescending { it.lastModified() }
                            .mapNotNull { dir ->
                                dir.listFiles()?.singleOrNull()?.let { dir.name + "/" + displayName(it) }
                            }
                        runOnUiThread { result.success(entries) }
                    } catch (_: Exception) {
                        runOnUiThread { result.error("read", "Не удалось открыть библиотеку", null) }
                    }
                }
                "fontSize" -> {
                    val size = call.arguments as? Int
                    if (size != null && size in 12..30) {
                        positions.edit().putInt("fontSize", size).apply()
                    }
                    result.success(positions.getInt("fontSize", 18))
                }
                "descriptions" -> result.success(descriptions.all)
                "saveShelves" -> {
                    val changes = call.arguments as Map<*, *>
                    reader.execute {
                        try {
                            val editor = descriptions.edit()
                            for ((id, json) in changes) {
                                require(id is String && id.matches(Regex("""[0-9a-f]{64}(-[0-9]+)?""")))
                                check(File(library, id).isDirectory)
                                editor.putString(id, json as String)
                            }
                            check(editor.commit())
                            runOnUiThread { result.success(null) }
                        } catch (_: Exception) {
                            runOnUiThread { result.error("save", "Не удалось сохранить полки", null) }
                        }
                    }
                }
                "saveDescription" -> {
                    val id = checkNotNull(call.argument<String>("id"))
                    require(id.matches(Regex("""[0-9a-f]{64}(-[0-9]+)?""")))
                    val json = checkNotNull(call.argument<String>("json"))
                    val bytes = call.argument<ByteArray>("cover")
                    reader.execute {
                        try {
                            check(File(library, id).isDirectory)
                            if (bytes != null) {
                                val temp = File.createTempFile("cover", ".tmp", filesDir)
                                try {
                                    temp.writeBytes(bytes)
                                    check(temp.renameTo(coverFile(id)))
                                } finally {
                                    temp.delete()
                                }
                            }
                            check(descriptions.edit().putString(id, json).commit())
                            runOnUiThread { result.success(null) }
                        } catch (_: Exception) {
                            runOnUiThread { result.error("save", "Не удалось сохранить данные", null) }
                        }
                    }
                }
                "customCover" -> {
                    val id = call.arguments as String
                    require(id.matches(Regex("""[0-9a-f]{64}(-[0-9]+)?""")))
                    reader.execute {
                        val bytes = runCatching { coverFile(id).readBytes() }.getOrNull()
                        runOnUiThread { result.success(bytes) }
                    }
                }
                "openReleases" -> try {
                    val releases = Uri.parse("https://github.com/IngAivar/Head-Space-Voice/releases/latest")
                    startActivity(Intent(Intent.ACTION_VIEW, releases))
                    result.success(null)
                } catch (_: android.content.ActivityNotFoundException) {
                    result.error("action", "Не удалось открыть GitHub", null)
                }
                "translate", "dictionary" -> try {
                    val text = checkNotNull(call.argument<String>("text"))
                    require(text.isNotBlank())
                    val intent = if (call.method == "translate") {
                        val share = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, text)
                        }
                        Intent.createChooser(share, "Перевести текст")
                    } else {
                        val url = Uri.parse("https://www.google.com/search").buildUpon()
                            .appendQueryParameter("q", "define:\"$text\"").build()
                        Intent(Intent.ACTION_VIEW, url)
                    }
                    startActivity(intent)
                    result.success(null)
                } catch (_: Exception) {
                    result.error("action", "Не удалось открыть приложение", null)
                }
                "quotes", "addQuote" -> try {
                    val id = checkNotNull(call.argument<String>("id"))
                    require(id.matches(Regex("""[0-9a-f]{64}(-[0-9]+)?""")))
                    val key = "quotes:$id"
                    val quotes = org.json.JSONArray(positions.getString(key, "[]"))
                    if (call.method == "addQuote") {
                        val text = checkNotNull(call.argument<String>("text"))
                        require(text.isNotBlank() && File(library, id).isDirectory)
                        quotes.put(text)
                        positions.edit().putString(key, quotes.toString()).apply()
                        result.success(null)
                    } else {
                        result.success(List(quotes.length()) { quotes.getString(it) })
                    }
                } catch (_: Exception) {
                    result.error("quotes", "Не удалось обработать цитаты", null)
                }
                "bookmarks" -> try {
                    val id = checkNotNull(call.argument<String>("id"))
                    require(id.matches(Regex("""[0-9a-f]{64}(-[0-9]+)?""")))
                    val key = "bookmarks:$id"
                    val points = call.argument<List<String>>("points")
                    if (points != null) {
                        check(File(library, id).isDirectory)
                        positions.edit().putStringSet(key, points.toSet()).apply()
                    }
                    result.success(positions.getStringSet(key, emptySet())?.toList())
                } catch (_: Exception) {
                    result.error("bookmarks", "Не удалось обновить закладки", null)
                }
                "position", "save", "progress" -> try {
                    val id = checkNotNull(call.argument<String>("id"))
                    require(id.matches(Regex("""[0-9a-f]{64}(-[0-9]+)?""")))
                    if (call.method == "progress") {
                        val percent = checkNotNull(call.argument<Int>("percent"))
                        positions.edit().putLong("read:$id", System.currentTimeMillis())
                            .putInt("percent:$id", percent).apply()
                        result.success(null)
                    } else if (call.method == "save") {
                        val point = checkNotNull(call.argument<String>("point"))
                        positions.edit().putString(id, point).apply()
                        result.success(null)
                    } else {
                        result.success(positions.getString(id, "0:0"))
                    }
                } catch (_: Exception) {
                    result.error("position", "Не удалось получить позицию", null)
                }
                "textEdits" -> {
                    val id = call.argument<String>("id")
                    val changes = call.argument<String>("changes")
                    reader.execute {
                        try {
                            require(id != null && id.matches(Regex("""[0-9a-f]{64}(-[0-9]+)?""")))
                            check(File(library, id).isDirectory)
                            val file = textEdits(id)
                            if (changes != null) {
                                val stream = file.startWrite()
                                try {
                                    stream.write(changes.toByteArray())
                                    file.finishWrite(stream)
                                } catch (e: Exception) {
                                    file.failWrite(stream)
                                    throw e
                                }
                            }
                            val saved = try {
                                file.readFully().decodeToString()
                            } catch (e: java.io.FileNotFoundException) {
                                if (changes != null || file.baseFile.exists()) throw e
                                "{}"
                            }
                            check(changes == null || changes == saved)
                            runOnUiThread { result.success(saved) }
                        } catch (_: Exception) {
                            runOnUiThread { result.error("textEdits", "Ошибка доступа к правкам книги", null) }
                        }
                    }
                }
                "open", "page", "pdfText" -> {
                    val id = call.argument<String>("id")
                    val page = call.argument<Int>("page")
                    val crop = call.argument<Boolean>("crop") == true
                    val detailed = call.argument<Boolean>("detailed") == true
                    reader.execute {
                        try {
                            require(id != null && id.matches(Regex("""[0-9a-f]{64}(-[0-9]+)?""")))
                            val file = checkNotNull(File(library, id).listFiles()).single()
                            val value = if (file.extension.lowercase() in imageFormats) {
                                imagePage(file, page, detailed)
                            } else if (file.extension.equals("pdf", true)) {
                                if (call.method == "pdfText") pdfText(applicationContext, file)
                                else pdfPage(file, page, crop, detailed)
                            } else if (file.extension.equals("docx", true)) {
                                mapOf("docx" to wordXml(file))
                            } else file.absolutePath
                            runOnUiThread { result.success(value) }
                        } catch (_: Exception) {
                            runOnUiThread { result.error("open", "Не удалось открыть файл", null) }
                        }
                    }
                }
                "delete" -> try {
                    val id = call.arguments as String
                    require(id.matches(Regex("""[0-9a-f]{64}(-[0-9]+)?""")))
                    val folder = File(library, id)
                    val book = checkNotNull(folder.listFiles()).single()
                    check(book.isFile && book.delete())
                    folder.delete()
                    textEdits(id).delete()
                    positions.edit().remove("read:$id").remove("percent:$id").apply()
                    positions.edit().remove(id).remove("bookmarks:$id").remove("quotes:$id").apply()
                    descriptions.edit().remove(id).apply()
                    coverFile(id).delete()
                    result.success(null)
                } catch (_: Exception) {
                    result.error("delete", "Не удалось удалить книгу", null)
                }
                "discardImport" -> {
                    if (draft?.file?.path == call.arguments) {
                        draft?.file?.delete()
                        draft = null
                    }
                    result.success(null)
                }
                "finishImport" -> {
                    val path = call.argument<String>("path")
                    val json = checkNotNull(call.argument<String>("json"))
                    val cover = call.argument<ByteArray>("cover")
                    reader.execute {
                        try {
                            synchronized(copies) {
                                val item = checkNotNull(draft)
                                check(item.file.path == path && item.file.exists())
                                val target = copies.nextFile(item.hash, item.name)
                                check(target == item.target)
                                val folder = checkNotNull(target.parentFile)
                                val id = folder.name
                                check(folder.mkdir() || folder.listFiles()?.isEmpty() == true)
                                try {
                                    if (cover != null) coverFile(id).writeBytes(cover)
                                    check(descriptions.edit().putString(id, json).commit())
                                    check(item.file.renameTo(target))
                                    draft = null
                                } catch (error: Exception) {
                                    descriptions.edit().remove(id).apply()
                                    coverFile(id).delete()
                                    folder.delete()
                                    throw error
                                }
                            }
                            runOnUiThread { result.success(null) }
                        } catch (_: Exception) {
                            runOnUiThread { result.error("import", "Не удалось добавить книгу", null) }
                        }
                    }
                }
                "libraryCache", "clearLibraryCache" -> background(result, "Не удалось очистить кэш") {
                    if (call.method == "clearLibraryCache") temporaryFiles().forEach { check(it.delete() || !it.exists()) }
                    temporaryFiles().sumOf { it.length() }
                }
                "deleteSource" -> {
                    val uri = selectedSource
                    selectedSource = null
                    val id = call.arguments as String
                    background(result, "Файл отличается от книги или Android запретил удаление. Книга сохранена.") {
                        require(uri != null && id.matches(Regex("[0-9a-f]{64}(-[0-9]+)?")))
                        val local = checkNotNull(File(library, id).listFiles()?.singleOrNull())
                        check(local.isFile)
                        val hash = checkNotNull(contentResolver.openInputStream(uri)).use { it.bookHash(limit = local.length()) }
                        require(hash == id.substringBefore('-'))
                        check(android.provider.DocumentsContract.deleteDocument(contentResolver, uri))
                        null
                    }
                }
                "exportLibrary", "importLibrary", "pickSource" -> {
                    if (pending != null) {
                        result.error("busy", "Уже открыт выбор файла", null)
                        return@setMethodCallHandler
                    }
                    val code = when (call.method) {
                        "exportLibrary" -> 107
                        "importLibrary" -> 108
                        else -> 109
                    }
                    val picker = Intent(if (code == 107) Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                        .setType(if (code == 107) "application/zip" else "*/*")
                    if (code == 107) picker.putExtra(Intent.EXTRA_TITLE, "Headspace-Voice.zip")
                    if (code == 109) {
                        selectedSource = null
                        picker.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                    }
                    pending = result
                    try {
                        startActivityForResult(picker, code)
                    } catch (_: Exception) {
                        pending = null
                        result.error("picker", "Не удалось открыть выбор файлов", null)
                    }
                }
                "add", "pickCover" -> {
                    val image = call.method == "pickCover"
                    pending = result
                    try {
                        // FB2 providers may report XML, text or a generic binary type.
                        startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT)
                            .addCategory(Intent.CATEGORY_OPENABLE).setType(if (image) "image/*" else "*/*"), if (image) 106 else 105)
                    } catch (_: Exception) {
                        pending = null
                        result.error("picker", "Не удалось открыть выбор файлов", null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode !in 105..109) return
        val reply = pending ?: return
        pending = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) return reply.success(null)
        if (requestCode == 109) {
            selectedSource = uri
            return background(reply, "Не удалось прочитать имя файла") {
                contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                    ?.use { if (it.moveToFirst()) it.getString(0) else null } ?: uri.toString()
            }
        }
        if (requestCode == 107 || requestCode == 108) {
            val export = requestCode == 107
            val message = if (export) "Не удалось сохранить копию. Проверьте свободное место."
                else "Не удалось восстановить библиотеку. Проверьте архив и свободное место."
            return background(reply, message) {
                val backup = LibraryBackup(library, positions, descriptions)
                if (export) checkNotNull(contentResolver.openOutputStream(uri, "wt")).use { backup.export(it) }
                else checkNotNull(contentResolver.openInputStream(uri)).use { backup.restore(it) }
            }
        }
        thread {
            if (requestCode == 106) {
                try {
                    val options = android.graphics.BitmapFactory.Options()
                    options.inJustDecodeBounds = true
                    contentResolver.openInputStream(uri).use {
                        android.graphics.BitmapFactory.decodeStream(it, null, options)
                    }
                    require(options.outWidth > 0 && options.outHeight > 0)
                    options.inJustDecodeBounds = false
                    options.inSampleSize = 1
                    while (maxOf(options.outWidth, options.outHeight) / options.inSampleSize > 1600) {
                        options.inSampleSize *= 2
                    }
                    val bitmap = contentResolver.openInputStream(uri).use {
                        checkNotNull(android.graphics.BitmapFactory.decodeStream(it, null, options))
                    }
                    val output = java.io.ByteArrayOutputStream()
                    check(bitmap.compress(android.graphics.Bitmap.CompressFormat.JPEG, 90, output))
                    bitmap.recycle()
                    runOnUiThread { reply.success(output.toByteArray()) }
                } catch (_: Exception) {
                    runOnUiThread { reply.error("image", "Не удалось открыть изображение", null) }
                }
                return@thread
            }
            val error = try { importBook(uri) } catch (_: Exception) {
                "Не удалось сохранить книгу. Проверьте файл и свободное место."
            }
            val item = draft
            val metadata = if (error == null && item != null && item.target.extension.equals("pdf", true)) {
                try { pdfMetadata(applicationContext, item.file) } catch (_: Exception) { emptyMap() }
            } else emptyMap()
            runOnUiThread {
                if (error != null) reply.error("import", error, null)
                else if (item == null || isDestroyed) item?.file?.delete()
                else reply.success(mapOf(
                    "path" to item.file.path, "name" to item.target.name,
                    "duplicate" to item.duplicate, "metadata" to metadata
                ))
            }
        }
    }

    /**
     * Holds the picked file outside the library until Flutter confirms the import.
     * (Хранит выбранный файл вне библиотеки до подтверждения импорта во Flutter.)
     */
    private class Draft(val file: File, val hash: String, val name: String, val target: File, val duplicate: Boolean)
    @Volatile private var draft: Draft? = null

    private fun wordXml(file: File): ByteArray = java.util.zip.ZipFile(file).use { zip ->
        require(zip.size() <= 4096)
        val entry = requireNotNull(zip.getEntry("word/document.xml"))
        require(entry.size in 1..8388608)
        zip.getInputStream(entry).use { stream ->
            val bytes = ByteArray(entry.size.toInt())
            java.io.DataInputStream(stream).readFully(bytes)
            require(stream.read() == -1)
            bytes
        }
    }

    private fun displayName(file: File): String {
        if (!file.extension.equals("fb2", ignoreCase = true)) return file.name
        val title = try {
            fb2Title(file)
        } catch (_: Exception) {
            null
        } ?: return file.name
        val copy = file.parentFile?.name?.substringAfter('-', "").orEmpty()
        val suffix = if (copy.isEmpty()) "" else " ($copy)"
        return "$title$suffix.${file.extension}"
    }

    // Stop at the title or the end of metadata, before the body and binary images.
    private fun fb2Title(file: File): String? = file.inputStream().buffered().use { input ->
        val xml = Xml.newPullParser()
        xml.setFeature(XmlPullParser.FEATURE_PROCESS_NAMESPACES, true)
        xml.setInput(input, null)
        val path = mutableListOf<String>()
        val target = listOf("FictionBook", "description", "title-info", "book-title")
        while (true) {
            when (xml.next()) {
                XmlPullParser.START_TAG -> {
                    if (xml.depth == 2 && xml.name == "body") break
                    path.add(xml.name)
                    if (path == target) {
                        return@use xml.nextText().replace(Regex("""\s+"""), " ").trim().ifBlank { null }
                    }
                }
                XmlPullParser.END_TAG -> {
                    if (xml.depth == 2 && xml.name == "description") break
                    path.removeAt(path.lastIndex)
                }
                XmlPullParser.END_DOCUMENT -> break
            }
        }
        null
    }

    private fun importBook(uri: Uri, external: ((String) -> Unit)? = null): String? {
        val name = contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null }
            ?: uri.lastPathSegment?.substringAfterLast('/') ?: ""
        if ('/' in name || name.substringBeforeLast('.').isBlank() ||
            name.substringAfterLast('.', "").lowercase() !in bookExtensions)
            return "Формат файла не поддерживается"

        val extension = name.substringAfterLast('.').lowercase()
        val limit = bookSizeLimit(extension, external != null)
        val temp = File.createTempFile("book", ".$extension", cacheDir)
        try {
            val digest = MessageDigest.getInstance("SHA-256")
            checkNotNull(contentResolver.openInputStream(uri)).use { input ->
                temp.outputStream().use { output ->
                    val buffer = ByteArray(65536)
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        if (output.channel.position() + count > limit) return "Файл слишком большой"
                        output.write(buffer, 0, count)
                        digest.update(buffer, 0, count)
                    }
                }
            }
            if (temp.length() == 0L) return "Файл пуст"
            if (external != null || extension !in setOf("pdf", "epub", "fb2")) {
                val header = temp.inputStream().use { input ->
                    val bytes = ByteArray(8192)
                    String(bytes, 0, input.read(bytes), Charsets.UTF_8)
                }
                val valid = when (extension) {
                    "azw3", "mobi" -> temp.inputStream().use {
                        val input = java.io.DataInputStream(it)
                        input.skipBytes(60)
                        if (input.readLong() != 0x424f4f4b4d4f4249L) return@use false
                        input.skipBytes(10)
                        val first = input.readInt()
                        if (first !in 86..(temp.length().toInt() - 40)) return@use false
                        it.channel.position(first + 12L)
                        if (input.readUnsignedShort() != 0) return "Книги с защитой DRM не поддерживаются"
                        true
                    }
                    "cbz" -> header.startsWith("PK")
                    "cbr" -> header.startsWith("Rar!\u001a\u0007")
                    "djvu", "djv" -> header.startsWith("AT&TFORM")
                    "docx" -> java.util.zip.ZipFile(temp).use {
                        it.size() <= 4096 && it.getEntry("word/document.xml") != null
                    }
                    "html", "htm" -> '<' in header && '\u0000' !in header
                    "mhtml", "mht" -> header.contains("multipart/", true)
                    "rtf" -> header.trimStart().startsWith("{\\rtf")
                    "doc" -> temp.inputStream().use { java.io.DataInputStream(it).readLong() == 0xD0CF11E0A1B11AE1UL.toLong() }
                    "txt" -> !header.contains('\u0000') && !header.startsWith("%PDF-")
                    "pdf" -> header.take(1024).contains("%PDF-")
                    "fb2" -> Regex("""<(\w+:)?FictionBook[\s>]""").containsMatchIn(header)
                    else -> java.util.zip.ZipFile(temp).use { it.getEntry("META-INF/container.xml") != null }
                }
                if (!valid) return "Файл повреждён или не соответствует формату книги"
            }
            val folder = File(library, digest.digest().joinToString("") { "%02x".format(it) })
            synchronized(copies) {
                val existing = copies.editions(folder.name).firstOrNull()
                if (external == null) {
                    draft?.file?.delete()
                    draft = Draft(temp, folder.name, name, copies.nextFile(folder.name, name), existing != null)
                    return null
                }
                if (existing != null) {
                    external(existing.name)
                    return null
                }
                check(folder.isDirectory || folder.mkdir())
                check(temp.renameTo(File(folder, name)))
                external(folder.name)
            }
            return null
        } finally {
            if (draft?.file != temp) temp.delete()
        }
    }
}
