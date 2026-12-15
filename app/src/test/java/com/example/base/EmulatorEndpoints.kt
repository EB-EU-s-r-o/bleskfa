package com.example.base

import java.io.File
import java.net.HttpURLConnection
import java.net.URL

/**
 * Single source of truth for local Firebase emulator endpoints: the repository's `firebase.json`.
 *
 * Plain JVM code (no Android or Robolectric types) so the endpoint policy and the readiness
 * checks can be unit-tested directly. Nothing here may point at a non-local host or a
 * non-demo project.
 */
data class EmulatorEndpoints(
    val projectId: String,
    val firestoreHost: String,
    val firestorePort: Int,
    val authHost: String,
    val authPort: Int,
) {
    /** Returns every policy violation; an empty list means the endpoints may be used. */
    fun validate(env: Map<String, String> = emptyMap()): List<String> {
        val problems = mutableListOf<String>()
        if (projectId != PROJECT_ID) {
            problems += "Project must be $PROJECT_ID, was '$projectId'."
        }
        if (firestoreHost !in LOCAL_HOSTS) problems += "Firestore host must be local, was '$firestoreHost'."
        if (authHost !in LOCAL_HOSTS) problems += "Auth host must be local, was '$authHost'."
        if (firestorePort !in PORT_RANGE) problems += "Firestore port out of range: $firestorePort."
        if (authPort !in PORT_RANGE) problems += "Auth port out of range: $authPort."
        if (firestorePort == authPort) problems += "Firestore and Auth emulators must use different ports."

        env["FIRESTORE_EMULATOR_HOST"]?.let { value ->
            if (value != "$firestoreHost:$firestorePort") {
                problems += "FIRESTORE_EMULATOR_HOST conflicts with firebase.json: '$value'."
            }
        }
        env["FIREBASE_AUTH_EMULATOR_HOST"]?.let { value ->
            if (value != "$authHost:$authPort") {
                problems += "FIREBASE_AUTH_EMULATOR_HOST conflicts with firebase.json: '$value'."
            }
        }
        for (name in PROJECT_ENV_VARS) {
            val value = env[name] ?: continue
            if (value != PROJECT_ID) problems += "$name must be $PROJECT_ID, was '$value'."
        }
        return problems
    }

    companion object {
        const val PROJECT_ID = "demo-no-project"
        private val LOCAL_HOSTS = setOf("127.0.0.1", "localhost")
        private val PORT_RANGE = 1..65535
        private val PROJECT_ENV_VARS = listOf("GCLOUD_PROJECT", "GCP_PROJECT", "GOOGLE_CLOUD_PROJECT")

        /** Parses the emulator block of firebase.json. Fails explicitly when a value is missing. */
        fun parseFirebaseJson(json: String): EmulatorEndpoints {
            val emulators = requireNotNull(Regex("\"emulators\"\\s*:\\s*\\{").find(json)) {
                "firebase.json has no \"emulators\" block."
            }
            val tail = json.substring(emulators.range.last)
            val firestore = service(tail, "firestore")
            val auth = service(tail, "auth")
            return EmulatorEndpoints(
                projectId = PROJECT_ID,
                firestoreHost = firestore.first,
                firestorePort = firestore.second,
                authHost = auth.first,
                authPort = auth.second,
            )
        }

        /** Loads firebase.json from the repository root (unit tests run with the module as cwd). */
        fun loadRepositoryConfig(): EmulatorEndpoints {
            val file = listOf(File("../firebase.json"), File("firebase.json")).firstOrNull { it.exists() }
                ?: error("firebase.json not found next to the Android module.")
            return parseFirebaseJson(file.readText())
        }

        private fun service(emulatorsBlock: String, name: String): Pair<String, Int> {
            val match = Regex(
                "\"$name\"\\s*:\\s*\\{[^}]*?\"host\"\\s*:\\s*\"([^\"]+)\"[^}]*?\"port\"\\s*:\\s*(\\d+)",
                RegexOption.DOT_MATCHES_ALL
            ).find(emulatorsBlock) ?: error("firebase.json has no host/port for the $name emulator.")
            return match.groupValues[1] to match.groupValues[2].toInt()
        }

        /**
         * Waits until the Firestore emulator answers its root with "Ok". A bare TCP connect is not
         * enough: another process on the same port must fail explicitly.
         */
        fun awaitFirestoreReady(host: String, port: Int, timeoutMs: Long = DEFAULT_READY_TIMEOUT_MS) {
            awaitReady("Firestore", "http://$host:$port/", timeoutMs) { body -> body.trim() == "Ok" }
        }

        /** Waits until the Auth emulator reports `"ready": true` on its root. */
        fun awaitAuthReady(host: String, port: Int, timeoutMs: Long = DEFAULT_READY_TIMEOUT_MS) {
            awaitReady("Auth", "http://$host:$port/", timeoutMs) { body ->
                Regex("\"ready\"\\s*:\\s*true").containsMatchIn(body)
            }
        }

        const val DEFAULT_READY_TIMEOUT_MS = 20_000L

        private fun awaitReady(
            service: String,
            url: String,
            timeoutMs: Long,
            accept: (String) -> Boolean,
        ) {
            val deadline = System.currentTimeMillis() + timeoutMs
            var last = "no response"
            while (true) {
                val result = probe(url)
                if (result.body != null && accept(result.body)) return
                last = result.description
                if (System.currentTimeMillis() >= deadline) {
                    throw IllegalStateException(
                        "$service emulator is not ready at $url after ${timeoutMs} ms (last: $last). " +
                            "Start it with scripts/firebase-cli.sh emulators:exec --only firestore,auth."
                    )
                }
                Thread.sleep(250)
            }
        }

        private data class Probe(val body: String?, val description: String)

        private fun probe(url: String): Probe = try {
            val connection = URL(url).openConnection() as HttpURLConnection
            connection.connectTimeout = 1_000
            connection.readTimeout = 1_000
            try {
                val code = connection.responseCode
                val body = connection.inputStream.bufferedReader().use { it.readText() }
                Probe(body, "HTTP $code")
            } finally {
                connection.disconnect()
            }
        } catch (e: Exception) {
            Probe(null, e.javaClass.simpleName)
        }
    }
}
