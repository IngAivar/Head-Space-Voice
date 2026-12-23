package ru.headspace.headspace_voice

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Checks import destinations and numbering for duplicate books.
 * (Проверяет пути импорта и нумерацию копий книги.)
 */
class BookCopiesTest {
    @get:Rule val root = TemporaryFolder()

    @Test
    fun previewDoesNotCreateAnEntry() {
        val copies = BookCopies(root.root)
        assertEquals(File(root.root, "book/First.fb2"), copies.nextFile("book", "First.fb2"))
        assertEquals(0, copies.editions("book").size)
        seed()
        remove(2)
        assertEquals(File(root.root, "book-2/HSV тест (2).fb2"), copies.nextFile("book", "Other.fb2"))
        assertEquals(3, copies.editions("book").size)
    }

    private fun seed() {
        root.newFolder("book").resolve("HSV тест.fb2").writeText("original")
        repeat(3) { BookCopies(root.root).copyBook("book") }
    }

    private fun remove(number: Int) {
        val dir = File(root.root, if (number == 0) "book" else "book-$number")
        check(dir.listFiles()!!.single().delete() && dir.delete())
    }

    private fun verify(number: Int) {
        assertEquals("original", File(root.root, "book-$number/HSV тест ($number).fb2").readText())
    }

    @Test fun missingBaseIsStillADuplicateAfterReopening() {
        seed()
        remove(0)
        val reopened = BookCopies(root.root)
        assertEquals(3, reopened.editions("book").size)
        reopened.copyBook("book")
        assertEquals("original", File(root.root, "book/HSV тест.fb2").readText())
        (1..3).forEach { verify(it) }
        assertEquals(4, BookCopies(root.root).editions("book").size)
    }

    @Test fun restoreBaseBeforeNumberedGapsAcrossRestarts() {
        seed()
        remove(0)
        remove(1)
        remove(2)
        BookCopies(root.root).copyBook("book")
        assertEquals("original", File(root.root, "book/HSV тест.fb2").readText())
        assertEquals(listOf("book", "book-3"), BookCopies(root.root).editions("book").map { it.name })
        BookCopies(root.root).copyBook("book")
        verify(1)
        BookCopies(root.root).copyBook("book")
        (1..3).forEach { verify(it) }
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
