import type { PlayDeveloperClient } from "../../functions/src/verifier.ts";
import type { AccessTokenProvider } from "./google-auth.ts";

/** Google Play Developer API v3 over REST, same mapping as playClient in functions/src/index.ts. */
export function createPlayClient(accessToken: AccessTokenProvider, fetchImpl: typeof fetch = fetch): PlayDeveloperClient {
  const base = "https://androidpublisher.googleapis.com/androidpublisher/v3/applications";
  const call = async (url: string, method: "GET" | "POST"): Promise<Record<string, unknown>> => {
    const res = await fetchImpl(url, {
      method,
      headers: { authorization: `Bearer ${await accessToken()}`, "content-type": "application/json" },
      body: method === "POST" ? "{}" : undefined,
    });
    if (!res.ok) throw new Error(`Play Developer API ${method} failed (${res.status}).`);
    const text = await res.text();
    return text ? (JSON.parse(text) as Record<string, unknown>) : {};
  };
  const e = encodeURIComponent;
  const num = (v: unknown, fallback: number) => (typeof v === "number" ? v : fallback);
  const str = (v: unknown) => (typeof v === "string" ? v : undefined);

  return {
    async getProductPurchase(packageName, productId, purchaseToken) {
      const d = await call(`${base}/${e(packageName)}/purchases/products/${e(productId)}/tokens/${e(purchaseToken)}`, "GET");
      return {
        purchaseState: num(d.purchaseState, -1),
        acknowledgementState: num(d.acknowledgementState, 0),
        consumptionState: num(d.consumptionState, 0),
        orderId: str(d.orderId),
        obfuscatedExternalAccountId: str(d.obfuscatedExternalAccountId),
      };
    },
    async consumeProductPurchase(packageName, productId, purchaseToken) {
      await call(`${base}/${e(packageName)}/purchases/products/${e(productId)}/tokens/${e(purchaseToken)}:consume`, "POST");
    },
    async getSubscriptionV2(packageName, purchaseToken) {
      const d = await call(`${base}/${e(packageName)}/purchases/subscriptionsv2/tokens/${e(purchaseToken)}`, "GET");
      const lineItem = (Array.isArray(d.lineItems) ? d.lineItems[0] : undefined) as Record<string, unknown> | undefined;
      const expiryMillis = typeof lineItem?.expiryTime === "string" ? Date.parse(lineItem.expiryTime) : NaN;
      const ids = d.externalAccountIdentifiers as Record<string, unknown> | undefined;
      return {
        subscriptionState: str(d.subscriptionState) ?? "SUBSCRIPTION_STATE_UNSPECIFIED",
        acknowledgementState: str(d.acknowledgementState),
        latestOrderId: str(lineItem?.latestSuccessfulOrderId),
        expiryTimeMillis: Number.isFinite(expiryMillis) ? expiryMillis : undefined,
        productIdFromLineItems: str(lineItem?.productId),
        obfuscatedExternalAccountId: str(ids?.obfuscatedExternalAccountId),
      };
    },
    async acknowledgeSubscription(packageName, productId, purchaseToken) {
      await call(
        `${base}/${e(packageName)}/purchases/subscriptions/${e(productId)}/tokens/${e(purchaseToken)}:acknowledge`,
        "POST"
      );
    },
  };
}
