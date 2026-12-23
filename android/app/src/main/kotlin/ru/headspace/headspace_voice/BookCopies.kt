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
    fun nextFile(hash: String, name: String): File {
        val existing = editions(hash)
        val original = existing.firstOrNull()?.listFiles()?.single() ?: return File(File(library, hash), name)
        val stem = original.nameWithoutExtension
            .replace(Regex("""(?:\s*\(\d+\))+$"""), "").ifBlank { original.nameWithoutExtension }
        val used = existing.map { it.name.substringAfter('-', "0").toInt() }.toSet()
        var number = 0
        while (number in used) number++
        val folder = File(library, if (number == 0) hash else "$hash-$number")
        val title = if (number == 0) stem else "$stem ($number)"
        return File(folder, title + "." + original.extension)
    }

    @Synchronized
    fun copyBook(hash: String) {
        val original = checkNotNull(editions(hash).first().listFiles()).single()
        val target = nextFile(hash, original.name)
        val temp = File.createTempFile("copy", ".tmp", library)
        try {
            original.inputStream().use { input -> temp.outputStream().use { input.copyTo(it) } }
            val folder = checkNotNull(target.parentFile)
            check(folder.mkdir() || (folder.isDirectory && folder.listFiles()?.isEmpty() == true))
            check(temp.renameTo(target))
        } finally {
            temp.delete()
        }
    }
}
