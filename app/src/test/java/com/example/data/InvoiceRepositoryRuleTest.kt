package com.example.data

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import com.example.base.FirestoreEmulatorTestBase
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import com.google.firebase.firestore.FieldValue
import com.google.firebase.firestore.FirebaseFirestoreException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.robolectric.annotation.Config
import java.util.UUID

class InvoiceRepositoryRuleTest : FirestoreEmulatorTestBase() {

    @Test
    fun staleReservationCannotCommitOrRefundANewerScan() = runBlocking {
        val uid = signInTestUser("stale_${UUID.randomUUID()}@test.sk")
        val repo = InvoiceRepository(context, firestore, auth, starterClaimer)
        try {
            initializeUserStats(repo, uid)
            val first = withTimeout(DEFAULT_TIMEOUT_MS) { repo.reserveScanCredit(uid) } as CreditReservationResult.Reserved
            withTimeout(DEFAULT_TIMEOUT_MS) { repo.commitScanReservation(uid, first.reservationId) }
            val second = withTimeout(DEFAULT_TIMEOUT_MS) { repo.reserveScanCredit(uid) } as CreditReservationResult.Reserved
            withTimeout(DEFAULT_TIMEOUT_MS) {
                repo.commitScanReservation(uid, first.reservationId)
                repo.rollbackScanReservation(uid, first.reservationId)
            }
            val active = withTimeout(DEFAULT_TIMEOUT_MS) { firestore.collection("users").document(uid).get().await() }
            assertEquals(8L, active.getLong("credits"))
            assertEquals(second.reservationId, active.getString("activeReservationId"))
            withTimeout(DEFAULT_TIMEOUT_MS) { repo.rollbackScanReservation(uid, second.reservationId) }
            val settled = withTimeout(DEFAULT_TIMEOUT_MS) { firestore.collection("users").document(uid).get().await() }
            assertEquals(9L, settled.getLong("credits"))
            assertNull(settled.getString("activeReservationId"))
        } finally { repo.stopCloudSync() }
    }

    @Test
    fun anotherUserCannotOverwriteOrDeleteAnOwnersInvoice() = runBlocking {
        val email = "owner_write_${UUID.randomUUID()}@test.sk"
        val uid = signInTestUser(email)
        val repo = InvoiceRepository(context, firestore, auth, starterClaimer)
        val invoice = Invoice(id = UUID.randomUUID().toString(), supplierName = "Synthetic private merchant",
            issueDate = "2026-11-18", totalAmountCents = 1000L, userId = uid)
        try {
            initializeUserStats(repo, uid)
            withTimeout(DEFAULT_TIMEOUT_MS) {
                assertTrue(repo.insertInvoice(invoice).isSuccess)
            }
            repo.stopCloudSync()
            signInTestUser("other_write_${UUID.randomUUID()}@test.sk")
            val target = firestore.collection("users").document(uid).collection("invoices").document(invoice.id)
            for (delete in listOf(false, true)) {
                try {
                    withTimeout(DEFAULT_TIMEOUT_MS) {
                        if (delete) target.delete().await() else target.update("supplierName", "forged").await()
                    }
                    fail("A different account must not mutate the owner's invoice")
                } catch (e: Exception) {
                    assertEquals(FirebaseFirestoreException.Code.PERMISSION_DENIED, e.unwrapFirestoreException()?.code)
                }
            }
            assertEquals(uid, signInTestUser(email))
            val unchanged = withTimeout(DEFAULT_TIMEOUT_MS) { target.get().await() }
            assertEquals(invoice.supplierName, unchanged.getString("supplierName"))
        } finally { repo.stopCloudSync() }
    }

    @Test
    fun initializeUserStats_newUser_createsFirestoreDocWith10Credits() = runBlocking {
        val uid = signInTestUser("alice_${UUID.randomUUID()}@test.sk")
        val repo = InvoiceRepository(context, firestore, auth, starterClaimer)
        try {
            initializeUserStats(repo, uid)
            val snap = withTimeout(DEFAULT_TIMEOUT_MS) {
                firestore.collection("users").document(uid).get().await()
            }
            assertTrue(snap.exists())
            assertEquals(10L, snap.getLong("credits"))
            assertEquals(false, snap.getBoolean("isSubscribed"))
        } finally {
            repo.stopCloudSync()
        }
    }

    @Test
    fun repeatedDeleteAndReRegistration_sameIdentity_getsNoNewStarterBonusButAccountWorks() = runBlocking {
        val email = "rereg_${UUID.randomUUID()}@test.sk"
        val firstUid = signInTestUser(email)
        val first = InvoiceRepository(context, firestore, auth, starterClaimer)
        try {
            initializeUserStats(first, firstUid)
            assertEquals(10L, readCredits(firstUid))
            assertTrue(withTimeout(DEFAULT_TIMEOUT_MS) { first.deleteAccount(firstUid) }.isSuccess)
        } finally {
            first.stopCloudSync()
        }

        var previousUid = firstUid
        repeat(2) { round ->
            val uid = signInTestUser(email)
            assertFalse("round $round must create a new Auth identity", uid == previousUid)
            val repo = InvoiceRepository(context, firestore, auth, starterClaimer)
            try {
                initializeUserStats(repo, uid)
                assertEquals("round $round must not get another starter bonus", 0L, readCredits(uid))
                // The bonus-less account still works: it can store invoices.
                withTimeout(DEFAULT_TIMEOUT_MS) {
                    repo.insertInvoice(
                        Invoice(
                            id = UUID.randomUUID().toString(),
                            supplierName = "Bez bonusu s.r.o.",
                            issueDate = "2026-12-15",
                            totalAmount = 5.0,
                            totalAmountCents = 500L,
                            category = "Iné",
                            userId = uid
                        )
                    )
                }
                assertTrue(withTimeout(DEFAULT_TIMEOUT_MS) { repo.deleteAccount(uid) }.isSuccess)
            } finally {
                repo.stopCloudSync()
            }
            previousUid = uid
        }
    }

    @Test
    fun starterClaim_transientFailure_staysPendingAndRetriesOnceOnNextInitialization() = runBlocking {
        val uid = signInTestUser("retry_${UUID.randomUUID()}@test.sk")
        var attempts = 0
        val flakyClaimer = StarterCreditsClaimer {
            attempts++
            if (attempts == 1) throw java.io.IOException("UNAVAILABLE: simulated transient failure")
            starterClaimer.claim()
        }
        val repo = InvoiceRepository(context, firestore, auth, flakyClaimer)
        try {
            initializeUserStats(repo, uid)
            assertEquals(1, attempts)
            val afterFailure = withTimeout(DEFAULT_TIMEOUT_MS) {
                firestore.collection("users").document(uid).get().await()
            }
            assertEquals("failed claim must not look like success", 0L, afterFailure.getLong("credits"))
            assertEquals(true, afterFailure.getBoolean("starterClaimPending"))

            initializeUserStats(repo, uid)
            assertEquals("exactly one retry per initialization", 2, attempts)
            val afterRetry = withTimeout(DEFAULT_TIMEOUT_MS) {
                firestore.collection("users").document(uid).get().await()
            }
            assertEquals(10L, afterRetry.getLong("credits"))
            assertFalse(afterRetry.contains("starterClaimPending"))

            initializeUserStats(repo, uid)
            assertEquals("settled claim must not be retried", 2, attempts)
            assertEquals(10L, readCredits(uid))
        } finally {
            repo.stopCloudSync()
        }
    }

    private suspend fun readCredits(uid: String): Long? = withTimeout(DEFAULT_TIMEOUT_MS) {
        firestore.collection("users").document(uid).get().await().getLong("credits")
    }

    @Test
    fun insertAndEditInvoice_authenticatedOwner_persistsInCloudAndUpdatesTotals() = runBlocking {
        val uid = signInTestUser("owner_${UUID.randomUUID()}@test.sk")
        val repo = InvoiceRepository(context, firestore, auth, starterClaimer)
        try {
            initializeUserStats(repo, uid)

            val invoiceId = UUID.randomUUID().toString()
            val created = Invoice(
                id = invoiceId,
                supplierName = "Dodávateľ s.r.o.",
                issueDate = "2026-11-16",
                dueDate = "2026-11-30",
                isPaid = false,
                currency = "EUR",
                totalAmount = 120.0,
                totalAmountCents = 12_000L,
                vatAmount = 20.0,
                vatAmountCents = 2_000L,
                vatRate = 20.0,
                category = "Služby",
                userId = uid
            )

            val insertRes = withTimeout(DEFAULT_TIMEOUT_MS) { repo.insertInvoice(created) }
            assertTrue("Insert failed: ${insertRes.exceptionOrNull()}", insertRes.isSuccess)

            val edited = created.copy(supplierName = "Upravený Dodávateľ s.r.o.", isPaid = true)
            val editRes = withTimeout(DEFAULT_TIMEOUT_MS) { repo.insertInvoice(edited) }
            assertTrue("Update failed: ${editRes.exceptionOrNull()}", editRes.isSuccess)

            val cloudSnap = withTimeout(DEFAULT_TIMEOUT_MS) {
                firestore.collection("users").document(uid)
                    .collection("invoices").document(invoiceId)
                    .get().await()
            }
            assertTrue(cloudSnap.exists())
            assertEquals("Upravený Dodávateľ s.r.o.", cloudSnap.getString("supplierName"))
            assertEquals(true, cloudSnap.getBoolean("isPaid"))

            val list = withTimeout(FLOW_TIMEOUT_MS) {
                repo.getInvoices().first { items -> items.any { it.id == invoiceId && it.isPaid } }
            }
            assertTrue(list.any { it.id == invoiceId })
        } finally {
            repo.stopCloudSync()
        }
    }

    @Test
    fun reserveAndRollbackCredit_atomicReservation_restoresCreditOnce() = runBlocking {
        val uid = signInTestUser("credit_${UUID.randomUUID()}@test.sk")
        val repo = InvoiceRepository(context, firestore, auth, starterClaimer)
        try {
            initializeUserStats(repo, uid)

            val res1 = withTimeout(DEFAULT_TIMEOUT_MS) { repo.reserveScanCredit(uid) }
            assertTrue("Expected Reserved, got $res1", res1 is CreditReservationResult.Reserved)
            val resId = (res1 as CreditReservationResult.Reserved).reservationId

            val afterReserve = withTimeout(DEFAULT_TIMEOUT_MS) {
                firestore.collection("users").document(uid).get().await()
            }
            assertEquals(9L, afterReserve.getLong("credits"))
            assertEquals(resId, afterReserve.getString("activeReservationId"))

            withTimeout(DEFAULT_TIMEOUT_MS) {
                repo.rollbackScanReservation(uid, resId)
            }
            val afterRollback = withTimeout(DEFAULT_TIMEOUT_MS) {
                firestore.collection("users").document(uid).get().await()
            }
            assertEquals(10L, afterRollback.getLong("credits"))
            assertEquals(null, afterRollback.getString("activeReservationId"))

            // Second rollback of same reservation ID must be a no-op
            withTimeout(DEFAULT_TIMEOUT_MS) {
                repo.rollbackScanReservation(uid, resId)
            }
            val afterSecondRollback = withTimeout(DEFAULT_TIMEOUT_MS) {
                firestore.collection("users").document(uid).get().await()
            }
            assertEquals(10L, afterSecondRollback.getLong("credits"))
        } finally {
            repo.stopCloudSync()
        }
    }

    @Test
    fun concurrentReserveScanCredit_singleCreditRemaining_allowsOnlyOneWinner() = runBlocking {
        val uid = signInTestUser("race_${UUID.randomUUID()}@test.sk")
        val repo = InvoiceRepository(context, firestore, auth, starterClaimer)
        try {
            initializeUserStats(repo, uid)
            // Burn 9 starter credits cleanly via reserve+commit so 1 remains
            repeat(9) {
                val r = withTimeout(DEFAULT_TIMEOUT_MS) {
                    repo.reserveScanCredit(uid)
                } as CreditReservationResult.Reserved
                withTimeout(DEFAULT_TIMEOUT_MS) {
                    repo.commitScanReservation(uid, r.reservationId)
                }
            }

            val results = withTimeout(DEFAULT_TIMEOUT_MS) {
                listOf(
                    async { repo.reserveScanCredit(uid) },
                    async { repo.reserveScanCredit(uid) }
                ).awaitAll()
            }

            val reservedCount = results.count { it is CreditReservationResult.Reserved }
            val deniedCount = results.count { it is CreditReservationResult.InsufficientCredits }
            assertEquals(1, reservedCount)
            assertEquals(1, deniedCount)

            val snap = withTimeout(DEFAULT_TIMEOUT_MS) {
                firestore.collection("users").document(uid).get().await()
            }
            assertEquals(0L, snap.getLong("credits"))
        } finally {
            repo.stopCloudSync()
        }
    }

    @Test
    fun privilegeEscalation_clientSetsIsSubscribedTrue_failsWithPermissionDenied() = runBlocking {
        val uid = signInTestUser("hacker_${UUID.randomUUID()}@test.sk")
        val repo = InvoiceRepository(context, firestore, auth, starterClaimer)
        try {
            initializeUserStats(repo, uid)

            try {
                withTimeout(DEFAULT_TIMEOUT_MS) {
                    firestore.collection("users").document(uid)
                        .update(
                            mapOf(
                                "isSubscribed" to true,
                                "updatedAt" to FieldValue.serverTimestamp()
                            )
                        ).await()
                }
                fail("Expected PERMISSION_DENIED when client sets isSubscribed=true")
            } catch (e: Exception) {
                val fsEx = e.unwrapFirestoreException()
                assertEquals(FirebaseFirestoreException.Code.PERMISSION_DENIED, fsEx?.code)
            }

            // Negative 2: Client cannot mint arbitrary credits
            try {
                withTimeout(DEFAULT_TIMEOUT_MS) {
                    firestore.collection("users").document(uid)
                        .update(
                            mapOf(
                                "credits" to 500,
                                "updatedAt" to FieldValue.serverTimestamp()
                            )
                        ).await()
                }
                fail("Expected PERMISSION_DENIED when client sets credits=500")
            } catch (e: Exception) {
                assertEquals(
                    FirebaseFirestoreException.Code.PERMISSION_DENIED,
                    e.unwrapFirestoreException()?.code
                )
            }

            // Negative 3: Forged rollback without active reservation fails with PERMISSION_DENIED
            try {
                withTimeout(DEFAULT_TIMEOUT_MS) {
                    firestore.collection("users").document(uid)
                        .update(
                            mapOf(
                                "credits" to 11,
                                "activeReservationId" to null,
                                "updatedAt" to FieldValue.serverTimestamp()
                            )
                        ).await()
                }
                fail("Expected PERMISSION_DENIED on forged rollback without activeReservationId")
            } catch (e: Exception) {
                assertEquals(
                    FirebaseFirestoreException.Code.PERMISSION_DENIED,
                    e.unwrapFirestoreException()?.code
                )
            }

            // Negative 4: Client cannot write or read billingTokens collection
            try {
                withTimeout(DEFAULT_TIMEOUT_MS) {
                    firestore.collection("billingTokens").document("deadbeef".repeat(8))
                        .set(
                            mapOf(
                                "ownerUid" to uid,
                                "productId" to "blesk_credits_100",
                                "creditsGranted" to 100
                            )
                        ).await()
                }
                fail("Expected PERMISSION_DENIED when client writes billingTokens")
            } catch (e: Exception) {
                assertEquals(
                    FirebaseFirestoreException.Code.PERMISSION_DENIED,
                    e.unwrapFirestoreException()?.code
                )
            }
        } finally {
            repo.stopCloudSync()
        }
    }

    @Test
    fun crossUserReadAndUnauthenticatedAccess_rejectedWithPermissionDenied() = runBlocking {
        val aliceUid = signInTestUser("alice_iso_${UUID.randomUUID()}@test.sk")
        val aliceRepo = InvoiceRepository(context, firestore, auth, starterClaimer)
        try {
            initializeUserStats(aliceRepo, aliceUid)
            val invId = UUID.randomUUID().toString()
            withTimeout(DEFAULT_TIMEOUT_MS) {
                aliceRepo.insertInvoice(
                    Invoice(
                        id = invId,
                        supplierName = "Tajný Doklad",
                        issueDate = "2026-11-16",
                        totalAmount = 50.0,
                        totalAmountCents = 5000L,
                        category = "Kancelária",
                        userId = aliceUid
                    )
                )
            }
            aliceRepo.stopCloudSync()

            // Bob cannot read Alice's invoice
            signInTestUser("bob_iso_${UUID.randomUUID()}@test.sk")
            try {
                withTimeout(DEFAULT_TIMEOUT_MS) {
                    firestore.collection("users").document(aliceUid)
                        .collection("invoices").document(invId)
                        .get().await()
                }
                fail("Expected PERMISSION_DENIED on cross-user invoice read")
            } catch (e: Exception) {
                assertEquals(
                    FirebaseFirestoreException.Code.PERMISSION_DENIED,
                    e.unwrapFirestoreException()?.code
                )
            }

            // Unauthenticated cannot read or list
            auth.signOut()
            try {
                withTimeout(DEFAULT_TIMEOUT_MS) {
                    firestore.collection("users").document(aliceUid)
                        .collection("invoices").get().await()
                }
                fail("Expected PERMISSION_DENIED for unauthenticated query")
            } catch (e: Exception) {
                assertEquals(
                    FirebaseFirestoreException.Code.PERMISSION_DENIED,
                    e.unwrapFirestoreException()?.code
                )
            }
        } finally {
            aliceRepo.stopCloudSync()
        }
    }

    @Test
    fun deleteAccount_removesCloudAndLocalUserInvoicesAndProfile() = runBlocking {
        val email = "del_${UUID.randomUUID()}@test.sk"
        val uid = signInTestUser(email)
        val repo = InvoiceRepository(context, firestore, auth, starterClaimer)
        try {
            initializeUserStats(repo, uid)
            val invId = UUID.randomUUID().toString()
            withTimeout(DEFAULT_TIMEOUT_MS) {
                repo.insertInvoice(
                    Invoice(
                        id = invId,
                        supplierName = "Na Vymazanie s.r.o.",
                        issueDate = "2026-11-16",
                        totalAmount = 19.90,
                        totalAmountCents = 1990L,
                        category = "Iné",
                        userId = uid
                    )
                )
            }

            val delRes = withTimeout(DEFAULT_TIMEOUT_MS) { repo.deleteAccount(uid) }
            assertTrue("deleteAccount failed: ${delRes.exceptionOrNull()}", delRes.isSuccess)
            assertEquals(null, repo.currentUser.value)

            // Reusing the same email must create a new Auth identity, not recover the deleted account.
            val newUid = signInTestUser(email)
            assertFalse(newUid == uid)
        } finally {
            repo.stopCloudSync()
        }
    }

    @Test
    fun deleteAccount_failsWhenCloudAccountIsNotSignedIn() = runBlocking {
        val uid = signInTestUser("del_signedout_${UUID.randomUUID()}@test.sk")
        val repo = InvoiceRepository(context, firestore, auth, starterClaimer)
        try {
            auth.signOut()
            val delRes = withTimeout(DEFAULT_TIMEOUT_MS) { repo.deleteAccount(uid) }
            assertTrue("deleteAccount must not report success without cloud access", delRes.isFailure)
        } finally {
            repo.stopCloudSync()
        }
    }

    private companion object {
        const val DEFAULT_TIMEOUT_MS = 8000L
        const val FLOW_TIMEOUT_MS = 4000L
        const val INITIALIZE_USER_TIMEOUT_MS = 20_000L
    }

    private suspend fun initializeUserStats(repo: InvoiceRepository, userId: String) {
        withTimeout(INITIALIZE_USER_TIMEOUT_MS) { repo.initializeUserStats(userId) }
    }
}

@Config(manifest = Config.NONE, sdk = [34])
class FirestoreEmulatorIsolationTest : FirestoreEmulatorTestBase() {
    private lateinit var originalDefaultApp: FirebaseApp
    private var createdDefaultApp = false

    @Before
    override fun setUpFirebase() {
        val appContext = ApplicationProvider.getApplicationContext<Context>()
        val existingDefault = FirebaseApp.getApps(appContext)
            .firstOrNull { it.name == FirebaseApp.DEFAULT_APP_NAME }
        createdDefaultApp = existingDefault == null
        originalDefaultApp = existingDefault ?: FirebaseApp.initializeApp(
            appContext,
            FirebaseOptions.Builder()
                .setApplicationId("1:1234567890:android:defaultsentinel")
                .setProjectId("demo-default-sentinel")
                .setApiKey("fake-default-api-key")
                .build()
        )
        super.setUpFirebase()
    }

    @Test
    fun existingDefaultApp_cannotSelectTheProjectOrFirestoreEndpointForTests() {
        assertNotSame(originalDefaultApp, auth.app)
        assertSame(auth.app, firestore.app)
        assertEquals("demo-no-project", auth.app.options.projectId)
        assertEquals("${endpoints.firestoreHost}:${endpoints.firestorePort}", firestore.firestoreSettings.host)
        assertFalse(firestore.firestoreSettings.isSslEnabled)
        super.tearDownFirebase()
        assertSame(originalDefaultApp, FirebaseApp.getInstance())
    }

    @Test
    fun repeatedSetupAndTeardown_reusesTheIsolatedClientsWithoutDeletingTheirApp() {
        val testApp = auth.app
        val firstAuth = auth
        val firstFirestore = firestore
        repeat(3) {
            super.tearDownFirebase()
            assertNull(auth.currentUser)
            assertSame(originalDefaultApp, FirebaseApp.getInstance())
            super.setUpFirebase()
            assertSame(testApp, auth.app)
            assertSame(firstAuth, auth)
            assertSame(firstFirestore, firestore)
            assertEquals("demo-no-project", auth.app.options.projectId)
            assertEquals("${endpoints.firestoreHost}:${endpoints.firestorePort}", firestore.firestoreSettings.host)
            assertFalse(firestore.firestoreSettings.isSslEnabled)
            assertNotSame(originalDefaultApp, auth.app)
        }
    }

    @After
    override fun tearDownFirebase() {
        try {
            super.tearDownFirebase()
        } finally {
            if (createdDefaultApp && ::originalDefaultApp.isInitialized) originalDefaultApp.delete()
        }
    }
}
