package ru.headspace.headspace_voice

import android.content.SharedPreferences
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.InputStream
import java.io.OutputStream
import java.security.DigestInputStream
import java.security.MessageDigest
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream

internal fun bookSizeLimit(extension: String, external: Boolean = false) = when (extension) {
    "html", "htm", "rtf" -> 8L shl 20
    "docx", "mht", "mhtml", "doc", "txt", "fb2" -> 32L shl 20
    "djvu", "djv" -> 96L shl 20
    "cbz", "cbr" -> 256L shl 20
    "mobi", "azw3", "epub" -> 128L shl 20
    else -> if (external) 512L shl 20 else Long.MAX_VALUE
}

internal fun InputStream.bookHash(output: OutputStream? = null, limit: Long): String {
    val digest = MessageDigest.getInstance("SHA-256")
    val stream = DigestInputStream(this, digest)
    val buffer = ByteArray(65536)
    var size = 0L
    while (true) {
        val count = stream.read(buffer)
        if (count < 0) break
        size += count
        require(size <= limit)
        output?.write(buffer, 0, count)
    }
    require(size > 0)
    return digest.digest().joinToString("") { "%02x".format(it) }
}

/**
 * Streams local copies and reading data, validating the entire backup before merging by copy ID.
 * (Переносит книги и данные чтения, проверяя архив до объединения по ID копий.)
 */
internal class LibraryBackup(
    private val library: File,
    private val reading: SharedPreferences,
    private val metadata: SharedPreferences
) {
    private val root = checkNotNull(library.parentFile)
    private val manifest = "headspace-voice-1.json"
    private val extras = listOf("cover-%s.jpg", "edits-%s.json")
    private val limit = 16 shl 20

    fun export(output: OutputStream): Int {
        val rows = JSONArray()
        val files = linkedMapOf<String, File>()
        for (dir in checkNotNull(library.listFiles()).filter { it.isDirectory }) {
            val id = dir.name
            val book = checkNotNull(dir.listFiles()).single()
            val row = JSONObject().put("id", id).put("name", book.name)
                .put("added", dir.lastModified())
                .put("metadata", JSONObject(metadata.getString(id, "{}")!!))
                .put("position", reading.getString(id, null))
                .put("read", reading.getLong("read:$id", 0))
                .put("percent", reading.getInt("percent:$id", -1))
                .put("marks", JSONArray(reading.getStringSet("bookmarks:$id", emptySet())!!))
                .put("quotes", JSONArray(reading.getString("quotes:$id", "[]")!!))
            files["books/$id"] = book
            for (pattern in extras) {
                val file = File(root, pattern.format(id))
                if (file.isFile) {
                    require(file.length() <= (64L shl 20))
                    row.put(file.name, true)
                    files[file.name] = file
                }
            }
            rows.put(row)
        }
        val data = JSONObject().put("books", rows)
            .put("shelves", JSONArray(reading.getStringSet("shelves", emptySet())!!))
            .toString().toByteArray()
        require(data.size <= limit)
        ZipOutputStream(output.buffered()).use { zip ->
            zip.putNextEntry(ZipEntry(manifest))
            zip.write(data)
            for ((key, file) in files) {
                zip.putNextEntry(ZipEntry(key))
                file.inputStream().use { it.copyTo(zip, 65536) }
            }
        }
        return rows.length()
    }

    private fun JSONArray.strings() = List(length()) { get(it) as String }

    fun restore(input: InputStream): Int {
        val staging = File(root, "restore-${java.util.UUID.randomUUID()}")
        check(staging.mkdir())
        try {
            return ZipInputStream(input.buffered()).use { zip -> stage(zip, staging) }
        } finally {
            staging.deleteRecursively()
        }
    }

    private fun stage(zip: ZipInputStream, staging: File): Int {
        require(zip.nextEntry?.name == manifest)
        val header = java.io.ByteArrayOutputStream()
        val buffer = ByteArray(8192)
        while (true) {
            val n = zip.read(buffer)
            if (n < 0) break
            require(header.size() + n <= limit)
            header.write(buffer, 0, n)
        }
        val data = JSONObject(header.toString("UTF-8"))
        val rows = data.getJSONArray("books")
        val shelves = reading.getStringSet("shelves", emptySet()).orEmpty() +
            data.getJSONArray("shelves").strings()
        val prefs = reading.edit().putStringSet("shelves", shelves)
        val descriptions = metadata.edit()
        val ids = mutableSetOf<String>()
        val changes = linkedMapOf<File, File?>()
        for (index in 0 until rows.length()) {
            val row = rows.getJSONObject(index)
            val id = row.getString("id")
            require(id.matches(Regex("[0-9a-f]{64}(-[1-9][0-9]{0,8})?")) && ids.add(id))
            val name = row.getString("name")
            require(File(name).name == name && name.substringBeforeLast('.').isNotBlank() &&
                name.substringAfterLast('.', "").lowercase() in bookExtensions)
            val fields = row.getJSONObject("metadata")
            require(fields.keys().asSequence().all { fields.get(it) is String })
            descriptions.putString(id, fields.toString())
            if (row.has("position")) {
                val point = row.getString("position")
                require(point.matches(Regex("-?[0-9]+:[0-9]+")))
                prefs.putString(id, point)
            } else prefs.remove(id)
            val percent = row.getInt("percent")
            require(percent in -1..100)
            prefs.putLong("read:$id", row.getLong("read"))
                .putInt("percent:$id", percent)
                .putStringSet("bookmarks:$id", row.getJSONArray("marks").strings().toSet())
                .putString("quotes:$id", JSONArray(row.getJSONArray("quotes").strings()).toString())

            require(zip.nextEntry?.name == "books/$id")
            val target = File(library, id)
            val dir = File(staging, id)
            check(dir.mkdir())
            val maxBytes = minOf(bookSizeLimit(File(name).extension.lowercase()), dir.usableSpace - (32L shl 20))
            val hash = if (target.exists()) zip.bookHash(limit = checkNotNull(target.listFiles()).single().length())
                else File(dir, name).outputStream().use { zip.bookHash(it, maxBytes) }
            require(hash == id.substringBefore('-'))
            if (!target.exists()) {
                dir.setLastModified(row.getLong("added"))
                changes[target] = dir
            } else {
                check(target.listFiles()?.singleOrNull()?.isFile == true)
                check(dir.deleteRecursively())
            }
            for (pattern in extras) {
                val extra = pattern.format(id)
                val file = File(staging, extra)
                if (row.optBoolean(extra)) {
                    require(zip.nextEntry?.name == extra)
                    file.outputStream().use { out ->
                        var size = 0L
                        while (true) {
                            val n = zip.read(buffer)
                            if (n < 0) break
                            size += n
                            require(size <= (64L shl 20))
                            out.write(buffer, 0, n)
                        }
                    }
                    if (extra.endsWith(".json")) {
                        val edits = JSONObject(file.readText())
                        require(edits.keys().asSequence().all { it.toIntOrNull() != null && edits.get(it) is String })
                    }
                    changes[File(root, extra)] = file
                } else changes[File(root, extra)] = null
            }
        }
        require(zip.nextEntry == null)
        val undo = mutableListOf<() -> Unit>()
        try {
            for ((target, file) in changes) {
                if (target.exists()) {
                    check(target.isFile)
                    val old = File(staging, "old-${target.name}")
                    check(target.renameTo(old))
                    undo.add { old.renameTo(target) }
                }
                if (file != null) {
                    check(file.renameTo(target))
                    undo.add { target.renameTo(file) }
                }
            }
            descriptions.apply()
            prefs.apply()
        } catch (error: Exception) {
            undo.asReversed().forEach { it() }
            throw error
        }
        return rows.length()
    }
}
