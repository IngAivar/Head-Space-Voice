package ru.headspace.headspace_voice

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.RectF
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.math.roundToInt
import kotlin.math.sqrt

private fun PdfRenderer.Page.raster(bounds: RectF, pixels: Int, longest: Int): Bitmap {
    val scale = minOf(longest / maxOf(bounds.width(), bounds.height()),
        sqrt(pixels / (bounds.width() * bounds.height())))
    val w = (bounds.width() * scale).roundToInt().coerceAtLeast(1)
    val h = (bounds.height() * scale).roundToInt().coerceAtLeast(1)
    val matrix = Matrix().apply {
        setRectToRect(bounds, RectF(0f, 0f, w.toFloat(), h.toFloat()), Matrix.ScaleToFit.FILL)
    }
    val image = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
    image.eraseColor(Color.WHITE)
    render(image, null, matrix, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
    return image
}

/**
 * Keeps padding around content and crops at most 20% per edge.
 * (Оставляет запас вокруг содержимого и убирает не более 20% с каждой стороны.)
 */
private fun PdfRenderer.Page.contentBounds(full: RectF): RectF {
    val preview = raster(full, 640000, 960)
    try {
        val w = preview.width
        val h = preview.height
        var left = w
        var top = h
        var right = 0
        var bottom = 0
        val row = IntArray(w)
        for (y in 0 until h) {
            preview.getPixels(row, 0, w, 0, y, w, 1)
            for (x in row.indices) {
                if (row[x] == Color.WHITE) continue
                left = minOf(left, x)
                top = minOf(top, y)
                right = maxOf(right, x + 1)
                bottom = y + 1
            }
        }
        if (right == 0) return full
        return RectF(
            (left.toFloat()/w - .025f).coerceIn(0f,.2f) * width,
            (top.toFloat()/h - .025f).coerceIn(0f,.2f) * height,
            (right.toFloat()/w + .025f).coerceIn(.8f,1f) * width,
            (bottom.toFloat()/h + .025f).coerceIn(.8f,1f) * height)
    } finally { preview.recycle() }
}

/**
 * Returns the page count or a PNG of one page within a pixel budget.
 * (Возвращает число листов при открытии или PNG одного листа с ограничением числа пикселей.)
 */
internal fun pdfPage(file: File, index: Int?, crop: Boolean, detailed: Boolean): Any {
    ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { fd ->
        PdfRenderer(fd).use { pdf ->
            require(pdf.pageCount > 0)
            if (index == null) return pdf.pageCount
            pdf.openPage(index).use { page ->
                val full = RectF(0f, 0f, page.width.toFloat(), page.height.toFloat())
                val area = if (crop) page.contentBounds(full) else full
                val image = if (detailed) page.raster(area, 4000000, 3200)
                            else page.raster(area, 1300000, 1800)
                try {
                    val output = ByteArrayOutputStream()
                    check(image.compress(Bitmap.CompressFormat.PNG, 100, output))
                    return output.toByteArray()
                } finally { image.recycle() }
            }
        }
    }
}
