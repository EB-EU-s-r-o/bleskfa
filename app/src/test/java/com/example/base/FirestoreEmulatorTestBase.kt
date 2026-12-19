package com.example.base

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import com.example.data.StarterCreditsClaimer
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.auth.FirebaseAuthInvalidUserException
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.FirebaseFirestoreException
import com.google.firebase.firestore.FirebaseFirestoreSettings
import com.google.firebase.firestore.MemoryCacheSettings
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import org.junit.After
import org.junit.Before
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.LooperMode
import java.net.HttpURLConnection
import java.net.URL

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE)
@LooperMode(LooperMode.Mode.INSTRUMENTATION_TEST)
abstract class FirestoreEmulatorTestBase {

    protected lateinit var context: Context
    protected lateinit var firestore: FirebaseFirestore
    protected lateinit var auth: FirebaseAuth
    protected lateinit var databaseId: String

    /** Emulator endpoints come from firebase.json; never from literals or the default app. */
    protected val endpoints: EmulatorEndpoints by lazy { EmulatorEndpoints.loadRepositoryConfig() }

    @Before
    open fun setUpFirebase() {
        val problems = endpoints.validate(System.getenv())
        check(problems.isEmpty()) { "Unsafe emulator configuration: ${problems.joinToString(" ")}" }
        EmulatorEndpoints.awaitFirestoreReady(endpoints.firestoreHost, endpoints.firestorePort)
        EmulatorEndpoints.awaitAuthReady(endpoints.authHost, endpoints.authPort)

        context = ApplicationProvider.getApplicationContext()
        val resId = context.resources.getIdentifier("firestore_database_id", "string", context.packageName)
        databaseId = if (resId != 0) {
            context.getString(resId)
        } else {
            "ai-studio-android-bleskovf-056698ab-4e20-4c12-b4ec-52ee9d53a81d"
        }

        // Never reuse the default app: it may point to a real project.
        // Auth caches emulator listeners by API key, so keep this app alive until the test JVM exits.
        // Gradle's forkEvery = 1 isolates test classes in separate JVMs.
        val existingApp = FirebaseApp.getApps(context).firstOrNull { it.name == APP_NAME }
        val app = existingApp ?: FirebaseApp.initializeApp(
            context,
            FirebaseOptions.Builder()
                .setApplicationId("com.vorkei.bleskovafaktura")
                .setProjectId(EmulatorEndpoints.PROJECT_ID)
                .setApiKey(API_KEY)
                .build(),
            APP_NAME
        )
        check(app.options.projectId == EmulatorEndpoints.PROJECT_ID && app.options.apiKey == API_KEY) {
            "The Firebase emulator test app must use isolated demo options."
        }
        firestore = FirebaseFirestore.getInstance(app, databaseId)
        auth = FirebaseAuth.getInstance(app)
        if (existingApp == null) {
            firestore.useEmulator(endpoints.firestoreHost, endpoints.firestorePort)
            firestore.firestoreSettings = FirebaseFirestoreSettings.Builder(firestore.firestoreSettings)
                .setLocalCacheSettings(MemoryCacheSettings.newBuilder().build())
                .build()
            auth.useEmulator(endpoints.authHost, endpoints.authPort)
        }
        check(auth.app === firestore.app &&
            auth.app.options.projectId == EmulatorEndpoints.PROJECT_ID &&
            auth.app.options.apiKey == API_KEY) {
            "Auth and Firestore tests must use the same isolated demo Firebase app."
        }
        check(firestore.firestoreSettings.host == "${endpoints.firestoreHost}:${endpoints.firestorePort}" &&
            !firestore.firestoreSettings.isSslEnabled) { "Firestore tests must use the local emulator." }
    }

    @After
    open fun tearDownFirebase() {
        if (::auth.isInitialized) auth.signOut()
    }

    protected suspend fun signInTestUser(email: String): String = withContext(Dispatchers.IO) {
        withTimeout(AUTH_TIMEOUT_MS) {
            val result = try {
                auth.signInWithEmailAndPassword(email, DEFAULT_PASSWORD).await()
            } catch (_: FirebaseAuthInvalidUserException) {
                auth.createUserWithEmailAndPassword(email, DEFAULT_PASSWORD).await()
            }
            checkNotNull(result.user?.uid) { "User auth failed" }
        }
    }

    /**
     * Test double for the server callable `claimStarterCredits`: grants 10 credits once per
     * identity via the emulator's rules-bypassing admin REST API. The test identity is the
     * e-mail (Google `sub` stand-in), and the ledger survives account deletion.
     */
    protected val starterClaimer = StarterCreditsClaimer {
        withContext(Dispatchers.IO) {
            val user = checkNotNull(auth.currentUser) { "claim requires a signed-in user" }
            val identity = checkNotNull(user.email) { "test identity requires an e-mail" }
            if (!starterLedger.add(identity)) return@withContext
            val dbPath = "projects/${EmulatorEndpoints.PROJECT_ID}/databases/$databaseId"
            val url = URL("http://${endpoints.firestoreHost}:${endpoints.firestorePort}/v1/$dbPath/documents:commit")
            val body = """{"writes":[{"update":{"name":"$dbPath/documents/users/${user.uid}",""" +
                """"fields":{"credits":{"integerValue":"10"}}},"updateMask":{"fieldPaths":["credits","starterClaimPending"]},""" +
                """"currentDocument":{"exists":true}}]}"""
            val conn = (url.openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                setRequestProperty("Authorization", "Bearer owner")
                setRequestProperty("Content-Type", "application/json")
                doOutput = true
            }
            conn.outputStream.use { it.write(body.toByteArray()) }
            check(conn.responseCode in 200..299) { "emulator starter grant failed: ${conn.responseCode}" }
            conn.disconnect()
        }
    }

    protected fun Throwable.unwrapFirestoreException(): FirebaseFirestoreException? {
        var current: Throwable? = this
        while (current != null) {
            if (current is FirebaseFirestoreException) return current
            current = current.cause
        }
        return null
    }

    internal companion object {
        const val APP_NAME = "firestore-emulator-tests"
        const val API_KEY = "fake-api-key-for-emulator"
        const val DEFAULT_PASSWORD = "password123"
        const val AUTH_TIMEOUT_MS = 15_000L
        /** Server-side starter grant ledger stand-in; never cleared by account deletion. */
        val starterLedger: MutableSet<String> = java.util.concurrent.ConcurrentHashMap.newKeySet()
    }
}
