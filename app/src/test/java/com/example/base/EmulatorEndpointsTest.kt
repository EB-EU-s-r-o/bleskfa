package com.example.base

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.net.ServerSocket
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread

/** Plain JVM tests for the emulator endpoint policy and readiness checks. No Firebase SDK is used. */
class EmulatorEndpointsTest {

    private val valid = EmulatorEndpoints(
        projectId = EmulatorEndpoints.PROJECT_ID,
        firestoreHost = "127.0.0.1",
        firestorePort = 8085,
        authHost = "127.0.0.1",
        authPort = 9099,
    )

    @Test
    fun repositoryFirebaseJson_isTheSingleSourceAndMatchesTheTestPorts() {
        val fromRepo = EmulatorEndpoints.loadRepositoryConfig()
        assertEquals(valid, fromRepo)
        assertTrue("firebase.json endpoints must validate: ${fromRepo.validate()}", fromRepo.validate().isEmpty())
    }

    @Test
    fun validEndpoints_withoutEnvironmentOverrides_passPolicy() {
        assertTrue(valid.validate(emptyMap()).isEmpty())
    }

    @Test
    fun productionOrWrongProjectId_isRejected() {
        val problems = valid.copy(projectId = "gen-lang-client-0115180408").validate()
        assertTrue(problems.any { it.contains("Project must be demo-no-project") })
    }

    @Test
    fun nonLocalHost_isRejected() {
        val problems = valid.copy(firestoreHost = "firestore.googleapis.com").validate()
        assertTrue(problems.any { it.contains("must be local") })
    }

    @Test
    fun conflictingEnvironmentOverrides_areRejected() {
        val problems = valid.validate(
            mapOf(
                "FIRESTORE_EMULATOR_HOST" to "127.0.0.1:9999",
                "FIREBASE_AUTH_EMULATOR_HOST" to "127.0.0.1:9100",
                "GCLOUD_PROJECT" to "gen-lang-client-0115180408",
            )
        )
        assertEquals(3, problems.size)
    }

    @Test
    fun matchingEnvironmentOverrides_areAccepted() {
        val problems = valid.validate(
            mapOf(
                "FIRESTORE_EMULATOR_HOST" to "127.0.0.1:8085",
                "FIREBASE_AUTH_EMULATOR_HOST" to "127.0.0.1:9099",
                "GCLOUD_PROJECT" to "demo-no-project",
            )
        )
        assertTrue(problems.isEmpty())
    }

    @Test
    fun conflictingPorts_areRejected() {
        val problems = valid.copy(authPort = 8085).validate()
        assertTrue(problems.any { it.contains("different ports") })
    }

    @Test
    fun missingEmulatorBlock_failsExplicitly() {
        try {
            EmulatorEndpoints.parseFirebaseJson("{\"functions\": {}}")
            fail("Parsing without an emulators block must fail")
        } catch (e: IllegalArgumentException) {
            assertTrue(e.message!!.contains("emulators"))
        }
    }

    @Test
    fun missingPort_isNotReadyAndFailsExplicitly() {
        val free = ServerSocket(0).use { it.localPort } // port is free after close
        try {
            EmulatorEndpoints.awaitFirestoreReady("127.0.0.1", free, timeoutMs = 600)
            fail("A closed port must not count as a Firestore emulator")
        } catch (e: IllegalStateException) {
            assertTrue(e.message!!, e.message!!.contains("Firestore emulator is not ready"))
        }
    }

    @Test
    fun occupiedPortByNonEmulator_isNotReadyAndFailsExplicitly() {
        withServer(body = "hello from something else") { port ->
            try {
                EmulatorEndpoints.awaitFirestoreReady("127.0.0.1", port, timeoutMs = 600)
                fail("A non-emulator listener on the port must fail the readiness check")
            } catch (e: IllegalStateException) {
                assertTrue(e.message!!, e.message!!.contains("Firestore emulator is not ready"))
            }
        }
    }

    @Test
    fun firestoreReady_acceptsOnlyTheEmulatorOkResponse() {
        withServer(body = "Ok") { port ->
            EmulatorEndpoints.awaitFirestoreReady("127.0.0.1", port, timeoutMs = 2_000)
        }
    }

    @Test
    fun authReady_requiresReadyTrueJson() {
        withServer(body = "{\"authEmulator\": {\"ready\": true}}") { port ->
            EmulatorEndpoints.awaitAuthReady("127.0.0.1", port, timeoutMs = 2_000)
        }
        withServer(body = "{\"authEmulator\": {\"ready\": false}}") { port ->
            try {
                EmulatorEndpoints.awaitAuthReady("127.0.0.1", port, timeoutMs = 600)
                fail("ready=false must not pass")
            } catch (e: IllegalStateException) {
                assertTrue(e.message!!.contains("Auth emulator is not ready"))
            }
        }
    }

    /** Serves one fixed HTTP body on a random localhost port for the duration of [block]. */
    private fun withServer(body: String, block: (Int) -> Unit) {
        val server = ServerSocket(0)
        val running = AtomicBoolean(true)
        val worker = thread(isDaemon = true) {
            while (running.get()) {
                try {
                    server.accept().use { socket ->
                        socket.getInputStream().bufferedReader().readLine()
                        val bytes = body.toByteArray()
                        val header = "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: ${bytes.size}\r\nConnection: close\r\n\r\n"
                        socket.getOutputStream().apply {
                            write(header.toByteArray())
                            write(bytes)
                            flush()
                        }
                    }
                } catch (_: Exception) {
                    // server closed
                }
            }
        }
        try {
            block(server.localPort)
        } finally {
            running.set(false)
            server.close()
            worker.join(1_000)
        }
    }
}
