package ru.headspace.headspace_voice

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import kotlin.concurrent.thread

/**
 * Connects Flutter to the Android picker, book storage and PDF processing.
 * (Связывает Flutter с выбором файлов, хранилищем книг и обработкой PDF в Android.)
 */
class MainActivity : FlutterActivity() {
    private val reader = java.util.concurrent.Executors.newSingleThreadExecutor()

    override fun onDestroy() {
        reader.shutdownNow()
        super.onDestroy()
    }

    private val positions by lazy { getSharedPreferences("reading", MODE_PRIVATE) }
    private val copies by lazy { BookCopies(library) }
    private var pending: MethodChannel.Result? = null
    private val library get() = File(filesDir, "books").apply { check(isDirectory || mkdir()) }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "books").setMethodCallHandler { call, result ->
            when (call.method) {
                "list" -> try {
                    result.success(checkNotNull(library.listFiles()).filter { it.isDirectory }
                        .sortedByDescending { it.lastModified() }
                        .mapNotNull { dir -> dir.listFiles()?.singleOrNull()?.let { dir.name + "/" + it.name } })
                } catch (_: Exception) {
                    result.error("read", "Не удалось открыть библиотеку", null)
                }
                "fontSize" -> {
                    val size = call.arguments as? Int
                    if (size != null && size in 12..30) {
                        positions.edit().putInt("fontSize", size).apply()
                    }
                    result.success(positions.getInt("fontSize", 18))
                }
                "position", "save" -> try {
                    val id = checkNotNull(call.argument<String>("id"))
                    require(id.matches(Regex("""[0-9a-f]{64}(-[0-9]+)?""")))
                    if (call.method == "save") {
                        val point = checkNotNull(call.argument<String>("point"))
                        positions.edit().putString(id, point).apply()
                        result.success(null)
                    } else {
                        result.success(positions.getString(id, "0:0"))
                    }
                } catch (_: Exception) {
                    result.error("position", "Не удалось получить позицию", null)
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
                            val value = if (file.extension.equals("pdf", true)) {
                                if (call.method == "pdfText") pdfText(applicationContext, file)
                                else pdfPage(file, page, crop, detailed)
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
                    positions.edit().remove(id).apply()
                    result.success(null)
                } catch (_: Exception) {
                    result.error("delete", "Не удалось удалить книгу", null)
                }
                "copy" -> {
                    val hash = call.arguments as? String
                    thread {
                        try {
                            require(hash != null && hash.matches(Regex("[0-9a-f]{64}")))
                            copies.copyBook(hash)
                            runOnUiThread { result.success(null) }
                        } catch (_: Exception) {
                            runOnUiThread { result.error("copy", "Не удалось сохранить копию", null) }
                        }
                    }
                }
                "add" -> {
                    pending = result
                    try {
                        // FB2 providers may report XML, text or a generic binary type.
                        startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT)
                            .addCategory(Intent.CATEGORY_OPENABLE).setType("*/*"), 105)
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
        if (requestCode != 105) return
        val reply = pending ?: return
        pending = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) return reply.success(null)
        thread {
            val error = try { importBook(uri) } catch (duplicate: Duplicate) {
                runOnUiThread { reply.success(duplicate.hash) }
                return@thread
            } catch (_: Exception) {
                "Не удалось сохранить книгу. Проверьте файл и свободное место."
            }
            runOnUiThread {
                if (error == null) reply.success(null) else reply.error("import", error, null)
            }
        }
    }

    /**
     * Passes the matching book ID to Flutter for copy confirmation.
     * (Передаёт идентификатор совпавшей книги для подтверждения копирования во Flutter.)
     */
    private class Duplicate(val hash: String) : Exception()

    private fun importBook(uri: Uri): String? {
        val name = contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null } ?: ""
        if ('/' in name || name.substringBeforeLast('.').isBlank() ||
            name.substringAfterLast('.', "").lowercase() !in setOf("epub","fb2","pdf"))
            return "Выберите книгу EPUB, FB2 или PDF"

        val temp = File.createTempFile("book", ".tmp", library)
        try {
            val digest = MessageDigest.getInstance("SHA-256")
            checkNotNull(contentResolver.openInputStream(uri)).use { input ->
                temp.outputStream().use { output ->
                    val buffer = ByteArray(65536)
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        output.write(buffer, 0, count)
                        digest.update(buffer, 0, count)
                    }
                }
            }
            if (temp.length() == 0L) return "Файл пуст"
            val folder = File(library, digest.digest().joinToString("") { "%02x".format(it) })
            if (copies.editions(folder.name).isNotEmpty()) throw Duplicate(folder.name)
            check(folder.isDirectory || folder.mkdir())
            check(temp.renameTo(File(folder, name)))
            return null
        } finally {
            temp.delete()
        }
    }
}
