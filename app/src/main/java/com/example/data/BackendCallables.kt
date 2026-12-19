package com.example.data

import com.example.BuildConfig
import com.google.firebase.functions.FirebaseFunctions
import com.google.firebase.functions.HttpsCallableReference
import java.net.URL

/**
 * Server callables. With `blesk.backendBaseUrl` set, they go to the Cloudflare Worker, which speaks the
 * Firebase callable protocol (the SDK still attaches the Firebase ID token and App Check token);
 * otherwise to Firebase Cloud Functions in [FUNCTIONS_REGION].
 */
object BackendCallables {
    const val FUNCTIONS_REGION = "europe-west1"

    fun callable(name: String, baseUrl: String = BuildConfig.BACKEND_BASE_URL): HttpsCallableReference {
        val functions = FirebaseFunctions.getInstance(FUNCTIONS_REGION)
        return if (baseUrl.isBlank()) {
            functions.getHttpsCallable(name)
        } else {
            functions.getHttpsCallableFromUrl(URL("${baseUrl.trimEnd('/')}/$name"))
        }
    }
}
