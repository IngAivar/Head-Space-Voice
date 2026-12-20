package ru.headspace.headspace_voice

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import java.io.ByteArrayOutputStream
import java.io.File

internal fun pdfPage(file: File, index: Int?): Any {
    val fd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
    fd.use {
        PdfRenderer(fd).use { pdf ->
            require(pdf.pageCount > 0)
            if (index == null) return pdf.pageCount
            pdf.openPage(index).use { page ->
                val scale = minOf(1200.0 / page.width, 2000.0 / page.height)
                val image = Bitmap.createBitmap((page.width * scale).toInt(),
                    (page.height * scale).toInt(), Bitmap.Config.ARGB_8888)
                try {
                    image.eraseColor(Color.WHITE)
                    page.render(image, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                    val output = ByteArrayOutputStream()
                    check(image.compress(Bitmap.CompressFormat.PNG, 100, output))
                    return output.toByteArray()
                } finally {
                    image.recycle()
                }
            }
        }
    }
}
