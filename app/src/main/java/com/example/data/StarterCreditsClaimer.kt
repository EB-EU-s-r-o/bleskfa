package com.example.data

import kotlinx.coroutines.tasks.await

/**
 * Asks the server for the one-time starter bonus. The server decides (once per Google
 * identity), so deleting the account and signing in again cannot mint another bonus.
 */
fun interface StarterCreditsClaimer {
    suspend fun claim()
}

object FirebaseStarterCreditsClaimer : StarterCreditsClaimer {
    const val CALLABLE_CLAIM_STARTER_CREDITS = "claimStarterCredits"

    override suspend fun claim() {
        BackendCallables.callable(CALLABLE_CLAIM_STARTER_CREDITS)
            .call()
            .await()
    }
}
