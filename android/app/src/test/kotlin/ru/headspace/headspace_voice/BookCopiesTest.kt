package ru.headspace.headspace_voice

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class BookCopiesTest {
    @get:Rule val root = TemporaryFolder()

    private fun seed() {
        root.newFolder("book").resolve("HSV тест.fb2").writeText("original")
        repeat(3) { BookCopies(root.root).copyBook("book") }
    }

    private fun remove(number: Int) {
        val dir = File(root.root, "book-$number")
        check(dir.listFiles()!!.single().delete() && dir.delete())
    }

    private fun verify(number: Int) {
        assertEquals("original", File(root.root, "book-$number/HSV тест ($number).fb2").readText())
    }

    @Test fun firstGapThenNextNumberAfterReopening() {
        seed()
        remove(1)
        BookCopies(root.root).copyBook("book")
        verify(1)
        BookCopies(root.root).copyBook("book")
        (1..4).forEach { verify(it) }
    }

    @Test fun middleGapIgnoresOtherBooksAndEmptyDirectories() {
        seed()
        remove(2)
        root.newFolder("other-2").resolve("HSV тест (2).fb2").writeText("other")
        root.newFolder("book-2")
        BookCopies(root.root).copyBook("book")
        (1..3).forEach { verify(it) }
    }
}
