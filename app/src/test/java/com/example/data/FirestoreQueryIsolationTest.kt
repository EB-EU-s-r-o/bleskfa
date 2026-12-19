package com.example.data

import com.example.base.FirestoreEmulatorTestBase
import com.google.firebase.firestore.FirebaseFirestoreException
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.util.UUID

/**
 * Query-scope isolation against the real Firestore emulator and firestore.rules.
 * Every account, invoice and profile is created with a fresh UUID and removed in `finally`;
 * no collection is cleared globally.
 */
class FirestoreQueryIsolationTest : FirestoreEmulatorTestBase() {

    @Test
    fun repositoryQuery_returnsExactlyTheSignedInOwnersInvoices() = runBlocking {
        val aliceEmail = "scope_alice_${UUID.randomUUID()}@test.sk"
        val bobEmail = "scope_bob_${UUID.randomUUID()}@test.sk"
        val aliceIds = List(3) { UUID.randomUUID().toString() }
        val bobId = UUID.randomUUID().toString()
        val aliceUid = signInTestUser(aliceEmail)
        var bobUid: String? = null
        try {
            // User A: three invoices.
            val aliceRepo = InvoiceRepository(context, firestore, auth, starterClaimer)
            try {
                withTimeout(INIT_TIMEOUT_MS) { aliceRepo.initializeUserStats(aliceUid) }
                aliceIds.forEach { id ->
                    val res = withTimeout(WRITE_TIMEOUT_MS) { aliceRepo.insertInvoice(invoice(id, aliceUid)) }
                    assertTrue("Alice insert failed: ${res.exceptionOrNull()}", res.isSuccess)
                }
                val seenByAlice = withTimeout(QUERY_TIMEOUT_MS) {
                    aliceRepo.getInvoices().first { it.size == 3 }
                }
                assertEquals(aliceIds.toSet(), seenByAlice.map { it.id }.toSet())
            } finally {
                aliceRepo.stopCloudSync()
            }

            // User B: one invoice. Bob's repository must never surface Alice's rows.
            val bob = signInTestUser(bobEmail)
            bobUid = bob
            val bobRepo = InvoiceRepository(context, firestore, auth, starterClaimer)
            try {
                withTimeout(INIT_TIMEOUT_MS) { bobRepo.initializeUserStats(bob) }
                val res = withTimeout(WRITE_TIMEOUT_MS) { bobRepo.insertInvoice(invoice(bobId, bob)) }
                assertTrue("Bob insert failed: ${res.exceptionOrNull()}", res.isSuccess)
                val seenByBob = withTimeout(QUERY_TIMEOUT_MS) {
                    bobRepo.getInvoices().first { it.size == 1 }
                }
                assertEquals(setOf(bobId), seenByBob.map { it.id }.toSet())
                assertTrue(seenByBob.all { it.userId == bob })
            } finally {
                bobRepo.stopCloudSync()
            }

            // Alice's repository still sees exactly her three after Bob wrote his own row.
            signInTestUser(aliceEmail)
            val aliceRepoAgain = InvoiceRepository(context, firestore, auth, starterClaimer)
            try {
                withTimeout(INIT_TIMEOUT_MS) { aliceRepoAgain.initializeUserStats(aliceUid) }
                val again = withTimeout(QUERY_TIMEOUT_MS) {
                    aliceRepoAgain.getInvoices().first { it.size == 3 }
                }
                assertEquals(aliceIds.toSet(), again.map { it.id }.toSet())
            } finally {
                aliceRepoAgain.stopCloudSync()
            }
        } finally {
            bobUid?.let { cleanup(bobEmail, it, listOf(bobId)) }
            cleanup(aliceEmail, aliceUid, aliceIds)
        }
    }

    @Test
    fun crossUserAndUnscopedAccess_areDeniedByRules() = runBlocking {
        val ownerEmail = "scope_owner_${UUID.randomUUID()}@test.sk"
        val otherEmail = "scope_other_${UUID.randomUUID()}@test.sk"
        val invoiceId = UUID.randomUUID().toString()
        val ownerUid = signInTestUser(ownerEmail)
        try {
            // First Firestore call in a fresh JVM also opens the gRPC connection, so it gets the init limit.
            withTimeout(INIT_TIMEOUT_MS) {
                firestore.collection("users").document(ownerUid).collection("invoices")
                    .document(invoiceId).set(invoiceFields(ownerUid)).await()
            }
            val otherUid = signInTestUser(otherEmail)
            assertTrue(otherUid != ownerUid)

            // Direct list of another user's subcollection.
            expectDenied("list of another user's invoices") {
                firestore.collection("users").document(ownerUid).collection("invoices").get().await()
            }
            // Unscoped query across every user's invoices: no collection-group rule exists.
            expectDenied("collection-group query over all invoices") {
                firestore.collectionGroup("invoices").get().await()
            }
            // Listing the users collection is denied for everyone.
            expectDenied("list of users collection") {
                firestore.collection("users").get().await()
            }
        } finally {
            cleanup(ownerEmail, ownerUid, listOf(invoiceId))
        }
    }

    @Test
    fun ownedCleanup_removesRecordsEvenWhenTheBodyFails() = runBlocking {
        val email = "scope_cleanup_${UUID.randomUUID()}@test.sk"
        val invoiceId = UUID.randomUUID().toString()
        val uid = signInTestUser(email)
        withTimeout(WRITE_TIMEOUT_MS) {
            firestore.collection("users").document(uid).collection("invoices")
                .document(invoiceId).set(invoiceFields(uid)).await()
        }
        val thrown = try {
            withOwnedFixture(email, uid, listOf(invoiceId)) { throw IllegalStateException("simulated failure") }
            null
        } catch (e: IllegalStateException) {
            e
        }
        assertEquals("simulated failure", thrown?.message)

        signInTestUser(email)
        val remaining = withTimeout(WRITE_TIMEOUT_MS) {
            firestore.collection("users").document(uid).collection("invoices").document(invoiceId).get().await()
        }
        assertFalse("Cleanup must delete the test-owned invoice after a failed body", remaining.exists())
        val profile = withTimeout(WRITE_TIMEOUT_MS) { firestore.collection("users").document(uid).get().await() }
        assertFalse("Cleanup must delete the test-owned profile after a failed body", profile.exists())
    }

    /** Runs [block] and always removes the listed test-owned records afterwards. */
    private suspend fun withOwnedFixture(email: String, uid: String, invoiceIds: List<String>, block: suspend () -> Unit) {
        try {
            block()
        } finally {
            cleanup(email, uid, invoiceIds)
        }
    }

    private suspend fun expectDenied(what: String, block: suspend () -> Unit) {
        try {
            withTimeout(QUERY_TIMEOUT_MS) { block() }
            fail("Expected PERMISSION_DENIED for $what")
        } catch (e: Exception) {
            val code = e.unwrapFirestoreException()?.code
            assertEquals("Wrong error for $what: ${e.message}", FirebaseFirestoreException.Code.PERMISSION_DENIED, code)
        }
    }

    private fun invoice(id: String, uid: String) = Invoice(
        id = id,
        supplierName = "Synthetic scope merchant",
        issueDate = "2026-11-18",
        totalAmount = 10.0,
        totalAmountCents = 1_000L,
        category = "Iné",
        userId = uid,
    )

    private fun invoiceFields(uid: String): Map<String, Any?> = mapOf(
        "userId" to uid,
        "supplierName" to "Synthetic scope merchant",
        "issueDate" to "2026-11-18",
        "isPaid" to false,
        "currency" to "EUR",
        "totalAmount" to 10.0,
        "totalAmountCents" to 1_000L,
        "category" to "Iné",
        "createdAt" to com.google.firebase.firestore.FieldValue.serverTimestamp(),
        "updatedAt" to com.google.firebase.firestore.FieldValue.serverTimestamp(),
    )

    /** Removes only the documents this test created, as their owner (owner rules allow it). */
    private suspend fun cleanup(email: String, uid: String, invoiceIds: List<String>) {
        runCatching {
            signInTestUser(email)
            invoiceIds.forEach { id ->
                firestore.collection("users").document(uid).collection("invoices").document(id).delete().await()
            }
            firestore.collection("users").document(uid).delete().await()
        }
        runCatching { auth.signOut() }
    }

    private companion object {
        const val INIT_TIMEOUT_MS = 20_000L
        const val WRITE_TIMEOUT_MS = 8_000L
        const val QUERY_TIMEOUT_MS = 8_000L
    }
}
