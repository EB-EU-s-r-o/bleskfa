package com.example.base

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import org.junit.After
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/**
 * A pre-existing Firebase app with the right demo project but WITHOUT emulator routing must be
 * rejected by the test base, instead of silently reaching production endpoints.
 */
class ReusedFirebaseAppGuardTest : FirestoreEmulatorTestBase() {
    private var rejection: Throwable? = null

    @Before
    override fun setUpFirebase() {
        val appContext = ApplicationProvider.getApplicationContext<Context>()
        // Same name as the base test app, demo project, but no useEmulator() on this instance.
        FirebaseApp.initializeApp(
            appContext,
            FirebaseOptions.Builder()
                .setApplicationId("com.vorkei.bleskovafaktura")
                .setProjectId(EmulatorEndpoints.PROJECT_ID)
                .setApiKey(APP_KEY)
                .build(),
            APP_NAME
        )
        try {
            super.setUpFirebase()
        } catch (e: IllegalStateException) {
            rejection = e
        }
    }

    @After
    fun deleteReusedApp() {
        FirebaseApp.getApps(ApplicationProvider.getApplicationContext<Context>())
            .firstOrNull { it.name == APP_NAME }
            ?.delete()
    }

    @Test
    fun reusedAppWithoutEmulatorRouting_isRejectedExplicitly() {
        val error = rejection
        assertNotNull("A reused app without emulator routing must not be accepted", error)
        assertTrue(
            "Unexpected failure: ${error?.message}",
            error?.message?.contains("must use the local emulator") == true
        )
    }

    private companion object {
        const val APP_NAME = FirestoreEmulatorTestBase.APP_NAME
        const val APP_KEY = FirestoreEmulatorTestBase.API_KEY
    }
}
