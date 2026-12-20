package ru.headspace.headspace_voice

import java.io.File

internal class BookCopies(private val library: File) {
    fun editions(hash: String) = checkNotNull(library.listFiles()).filter {
        it.isDirectory && it.name.substringBefore('-') == hash && it.listFiles()?.size == 1
    }.sortedBy { it.name.substringAfter('-', "0").toInt() }

    @Synchronized
    fun copyBook(hash: String) {
        val existing = editions(hash)
        val original = checkNotNull(existing.first().listFiles()).single()
        val stem = original.nameWithoutExtension
            .replace(Regex("""(?:\s*\(\d+\))+$"""), "").ifBlank { original.nameWithoutExtension }
        val used = existing.mapNotNull { it.name.substringAfter('-', "").toIntOrNull() }.toSet()
        var number = 1
        while (number in used) number++
        val temp = File.createTempFile("copy", ".tmp", library)
        try {
            original.inputStream().use { input -> temp.outputStream().use { input.copyTo(it) } }
            val folder = File(library, "$hash-$number")
            check(folder.mkdir() || (folder.isDirectory && folder.listFiles()?.isEmpty() == true))
            check(temp.renameTo(File(folder, "$stem ($number).${original.extension}")))
        } finally {
            temp.delete()
        }
    }
}
