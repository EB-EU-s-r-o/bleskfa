package com.example.data

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import com.android.billingclient.api.BillingClient
import com.example.BuildConfig
import kotlinx.coroutines.test.TestScope
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** B-09 (subscriptions build flag), C1 (backend URL) and C4 (recent-login guard). */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class ReleaseScopeFlagsTest {
    private val context = ApplicationProvider.getApplicationContext<Context>()

    private fun manager(subscriptionsEnabled: Boolean) = PlayBillingManager(
        context = context,
        verifier = BillingPurchaseVerifier { _, _, _ -> error("must not verify") },
        billingScope = TestScope(),
        packageNameProvider = { "com.vorkei.bleskovafaktura" },
        enableBillingClient = false,
        subscriptionsEnabled = subscriptionsEnabled
    )

    @Test
    fun defaultBuild_hasSubscriptionsDisabledAndWorkerBackend() {
        assertFalse(BuildConfig.SUBSCRIPTIONS_ENABLED)
        assertEquals("https://bleskova-faktura-api.youh4ck3dme.workers.dev", BuildConfig.BACKEND_BASE_URL)
    }

    @Test
    fun subscriptionsDisabled_onlyCreditPacksOfferedAndQueried() {
        assertFalse(isProductOffered(BillingProduct.PREMIUM_MONTHLY, subscriptionsEnabled = false))
        BillingProduct.entries.filter { it.productType == BillingClient.ProductType.INAPP }
            .forEach { assertTrue(isProductOffered(it, subscriptionsEnabled = false)) }
        assertEquals(listOf(BillingClient.ProductType.INAPP), queriedPurchaseTypes(false))
    }

    @Test
    fun subscriptionsEnabled_keepsOriginalCatalog() {
        BillingProduct.entries.forEach { assertTrue(isProductOffered(it, subscriptionsEnabled = true)) }
        assertEquals(
            listOf(BillingClient.ProductType.INAPP, BillingClient.ProductType.SUBS),
            queriedPurchaseTypes(true)
        )
    }

    @Test
    fun subscriptionsDisabled_launchPurchaseRejectsSubscription() {
        val m = manager(subscriptionsEnabled = false)
        m.launchPurchase(null, BillingProduct.PREMIUM_MONTHLY)
        val state = m.billingState.value
        assertTrue(state is PlayBillingUiState.Error)
        assertEquals(
            "Predplatné nie je v tejto verzii aplikácie dostupné.",
            (state as PlayBillingUiState.Error).message
        )
    }

    @Test
    fun subscriptionsEnabled_launchPurchaseProceedsPastFlagCheck() {
        val m = manager(subscriptionsEnabled = true)
        m.launchPurchase(null, BillingProduct.PREMIUM_MONTHLY)
        assertEquals(
            "Nákup vyžaduje aktívne okno aplikácie.",
            (m.billingState.value as PlayBillingUiState.Error).message
        )
    }

    @Test
    fun recentLoginGuard_allowsOnlyFreshSignIn() {
        val now = 10_000_000L
        assertTrue(isRecentLogin(now - 60_000L, now))
        assertTrue(isRecentLogin(now - RECENT_LOGIN_WINDOW_MS, now))
        assertFalse(isRecentLogin(now - RECENT_LOGIN_WINDOW_MS - 1, now))
        assertFalse(isRecentLogin(null, now))
        assertFalse(isRecentLogin(0L, now))
        assertFalse(isRecentLogin(now + 60_000L, now))
    }
}
