package ru.headspace.headspace_voice

import android.content.Context
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import com.tom_roush.pdfbox.io.MemoryUsageSetting
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.text.PDFTextStripper
import java.io.File
import java.io.StringWriter

internal fun pdfMetadata(context: Context, file: File): Map<String, String> {
    PDFBoxResourceLoader.init(context)
    val storage = MemoryUsageSetting.setupTempFileOnly().setTempDir(context.cacheDir)
    return PDDocument.load(file, storage).use { document ->
        val info = document.documentInformation
        mapOf(
            "Полное название" to info.title.orEmpty(),
            "Автор" to info.author.orEmpty(),
            "Аннотация" to info.subject.orEmpty()
        )
    }
}

/**
 * Extracts text locally and keeps empty pages aligned with the original PDF.
 * (Извлекает текст локально. Пустые листы сохраняют свои номера для перехода к оригиналу.)
 */
internal fun pdfText(context: Context, file: File): List<String> {
    PDFBoxResourceLoader.init(context)
    val storage = MemoryUsageSetting.setupMixed(12L * 1024 * 1024).setTempDir(context.cacheDir)
    PDDocument.load(file, storage).use { document ->
        require(document.currentAccessPermission.canExtractContent())
        val pages = MutableList(document.numberOfPages) { "" }
        var remaining = 8 * 1024 * 1024
        // PDFBox нумерует листы с единицы, а список Flutter — с нуля.
        val stripper = object : PDFTextStripper() {
            override fun writePage() {
                val text = StringWriter()
                output = text
                super.writePage()
                remaining -= text.buffer.length
                require(remaining >= 0)
                pages[currentPageNo - 1] = text.toString()
            }
        }
        stripper.sortByPosition = true
        stripper.writeText(document, StringWriter())
        return pages
    }
}
