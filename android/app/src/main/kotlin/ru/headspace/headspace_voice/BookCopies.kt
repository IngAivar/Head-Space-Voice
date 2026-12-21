package ru.headspace.headspace_voice

import java.io.File

/**
 * Finds editions by content hash and creates a separate copy with an available name.
 * (Находит издания по хешу содержимого и создаёт независимую копию со свободным именем.)
 */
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
        val used = existing.map { it.name.substringAfter('-', "0").toInt() }.toSet()
        var number = 0
        while (number in used) number++
        val temp = File.createTempFile("copy", ".tmp", library)
        try {
            original.inputStream().use { input -> temp.outputStream().use { input.copyTo(it) } }
            val folder = File(library, if (number == 0) hash else "$hash-$number")
            check(folder.mkdir() || (folder.isDirectory && folder.listFiles()?.isEmpty() == true))
            val title = if (number == 0) stem else "$stem ($number)"
            check(temp.renameTo(File(folder, "$title.${original.extension}")))
        } finally {
            temp.delete()
        }
    }
}
