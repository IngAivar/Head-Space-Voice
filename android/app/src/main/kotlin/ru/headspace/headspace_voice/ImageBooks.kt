package ru.headspace.headspace_voice

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.util.zip.ZipFile

internal val imageFormats = setOf("djvu", "djv", "cbz", "cbr")

/**
 * Reads DjVu pixels or a single RAR entry through the offline Rust decoders.
 * (Получает пиксели DjVu или одну запись RAR через локальные декодеры Rust.)
 */
private object NativePages {
    init { System.loadLibrary("hsv_pages") }
    external fun decode(path: String, index: Int, detailed: Boolean): ByteArray?
}

private val number = Regex("[0-9]+")
private fun pageOrder(names: List<String>): List<Int> = names.indices.filter { i ->
    val path = names[i]
    !path.startsWith("__MACOSX/") && !path.substringAfterLast('/').startsWith('.') &&
        path.substringAfterLast('.', "").lowercase() in setOf("png", "jpg", "jpeg", "webp", "bmp", "gif")
}.sortedBy { i ->
    number.replace(names[i].lowercase()) { it.value.trimStart('0').padStart(16, '0') }
}

private fun comic(file: File, page: Int?, detailed: Boolean): Any {
    val bytes = if (file.extension.equals("cbz", true)) {
        ZipFile(file).use { zip ->
            require(zip.size() in 1..4096)
            val entries = zip.entries().asSequence().filterNot { it.isDirectory }.toList()
            val order = pageOrder(entries.map { it.name })
            require(order.isNotEmpty())
            if (page == null) return mapOf("pages" to order.size)
            val entry = entries[order[page]]
            require(entry.size in 1..(24L shl 20))
            zip.getInputStream(entry).use { stream ->
                val data = ByteArray(entry.size.toInt())
                java.io.DataInputStream(stream).readFully(data)
                require(stream.read() == -1)
                data
            }
        }
    } else {
        val listing = checkNotNull(NativePages.decode(file.path, -1, false))
        val order = pageOrder(listing.toString(Charsets.UTF_8).split('\u0000'))
        require(order.isNotEmpty())
        if (page == null) return mapOf("pages" to order.size)
        checkNotNull(NativePages.decode(file.path, order[page], false))
    }
    val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
    require(opts.outWidth in 1..20000 && opts.outHeight in 1..20000)
    opts.inJustDecodeBounds = false
    opts.inSampleSize = 1
    val pixels = opts.outWidth.toLong() * opts.outHeight
    val budget = if (detailed) 4000000L else 1500000L
    while (pixels > budget * opts.inSampleSize * opts.inSampleSize) opts.inSampleSize *= 2
    return encodePage(checkNotNull(BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)))
}

private fun encodePage(bitmap: Bitmap): ByteArray = try {
    ByteArrayOutputStream().use {
        check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, it))
        it.toByteArray()
    }
} finally { bitmap.recycle() }

internal fun imagePage(file: File, page: Int?, detailed: Boolean): Any {
    if (file.extension.lowercase() in setOf("cbz", "cbr")) return comic(file, page, detailed)
    val data = ByteBuffer.wrap(checkNotNull(NativePages.decode(file.path, page ?: -1, detailed)))
    if (page == null) return mapOf("pages" to data.int.also { require(it in 1..4096) })
    val width = data.int
    val height = data.int
    require(width.toLong() * height in 1..4000000L)
    val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
    bitmap.copyPixelsFromBuffer(data)
    return encodePage(bitmap)
}
