# BLESKOVÁ FAKTÚRA — MASTER RELEASE BACKLOG

**Jediný zdroj pravdy** pre vydanie `com.vorkei.bleskovafaktura` 1.1 (2) na Google Play.
Nahrádza `PLAY_READINESS_BLUEPRINT.md` (obsah zlúčený), vychádza z `RELEASE_AUDIT.md` (2026-12-16)
a checklistu 9 etáp / 71 úloh (69 + B-09, F-09 schválené 2026-12-16). Stav k 2026-12-17 (večer): **10 / 71 dokončených · readiness 61,7 % · release NO-GO.** (2026-12-16: 2 / 71 · 60,5 %.)

## Pravidlá

- `[ ]` → `[x]` iba s dôkazom zapísaným do stĺpca *Dôkaz* (príkaz + výstup, log, screenshot, URL, dátum).
- Skóre sa zvyšuje iba pri zaškrtnutí úlohy s nenulovým prínosom. Každá podkategória auditu je
  započítaná práve v jednej úlohe — žiadne dvojité počítanie.
- Vlastník: **CLAUDE** = kód, dokumenty, lokálne testy · **ERIK** = Play Console, Firebase Console,
  heslá, schválenia · **SPOLOČNE** = Erik vykoná/odsúhlasí, Claude pripraví a overí.
- Bez výslovného súhlasu Erika: žiadny produkčný deploy (Worker, rules, Functions), commit, push, merge,
  upload do Play, publikovanie. Žiadny nový podpisový kľúč. Heslá a tokeny zadáva iba Erik.

## Architektúra (opravené C1)

| Vrstva | Stav |
|---|---|
| Backend release aplikácie | **Cloudflare Worker** `https://bleskova-faktura-api.youh4ck3dme.workers.dev` (`/claimStarterCredits`, `/verifyPlayPurchase`, `/rtdn`) — nasadený 2026-12-16 17:28 UTC, verzia `842290fb…` |
| Firebase | projekt `gen-lang-client-0115180408` na pláne **Spark**; Firestore DB `ai-studio-android-bleskovf-056698ab-4e20-4c12-b4ec-52ee9d53a81d` |
| Firebase Functions | **nenasadené** (`firebase functions:list` → `[]`, 2026-12-16); nie sú závislosťou release buildu |
| Firestore rules | produkcia = repozitár, deploy 2026-12-16 17:46 UTC |

## Povinné poradie (kritická cesta)

```
C1, C4 (kód) → G-01..G-05 (git) → C2 + G4 (upload cert) → B-06 podpísaný AAB
 → T-02 prvý upload do Play Console (Internal testing)
 → B-08 Play App Signing certifikát
 → C3 registrácia Play Integrity + Firebase App Check
 → F-03 / T-04 produkčné overenie Worker API z Play buildu
 → V-04 screenshoty z release → 06/07 Console → T-08/T-09 → Go/No-Go → publikovanie (súhlas Erika)
```

## Rozhodovacie brány

| Brána | Otázka | Odporúčanie | Ovplyvní | Rozhoduje |
|---|---|---|---|---|
| **G1** | Prvé vydanie s predplatným `blesk_premium_monthly` alebo bez? | **Bez** — iba spotrebné kredity 10/50/100 | F-05, F-06, A-09, A-08 | ERIK |
| **G2** | Pri vydaní bez predplatného: vyradiť RTDN z rozsahu? | **Áno.** Kredity overuje Worker synchrónne pri nákupe; RTDN treba pre obnovy/zrušenia predplatného a refundy. Pub/Sub push vyžaduje fakturačný účet. Refundy kreditov riešiť ručne do zavedenia RTDN | F-06 | ERIK |
| **G3** | Typ Play účtu EB-EU s. r. o.: *Organization* alebo *Personal*? Platí 12 testerov × 14 dní? | Organizácia → pravidlo neplatí; Personal založený po 13. 11. 2023 → platí | T-01, T-08 | ERIK |
| **G4** | Zhoduje sa SHA-256 upload certifikátu v Play Console s `3380B6455619D5A6BB30EF73C242A6D1C774CD6507175F6192E95F44FBC5082F`? | Ak Play ešte upload kľúč nemá, prvý upload ho nastaví — potom potvrdiť | C2, B-06 | ERIK potvrdí, CLAUDE porovná |
| **G5** | Zachovať `starterGrants` (hash Google ID) po výmaze účtu? | **Áno** — jediná ochrana proti opakovanému bonusu; zdokumentovať účel, hash, retenciu v Privacy Policy | C4, P-03, P-09 | ERIK |

### Rozhodnutia (záznam)

| Brána | Rozhodnutie | Dátum | Stav |
|---|---|---|---|
| G1 | Prvé vydanie **bez predplatného** | 2026-12-16 | SCHVÁLENÉ (Erik) |
| G2 | RTDN vyradiť z prvého releasu | 2026-12-16 | SCHVÁLENÉ PODMIENEČNE — po overení závislostí (nižšie) |
| G3 | Typ účtu / 12 × 14 | 2026-12-17 | ROZHODNUTÉ A OVERENÉ: nový vývojársky účet `support@vorkei.com` je **organizácia (slovenská firma)** → pravidlo 12 testerov × 14 dní sa neuplatňuje. Dôkaz: Console › Account details = Organization (overené 2026-12-17, T-01 [x]) |
| G4 | Upload certifikát SHA-256 | — | OTVORENÉ — Console upload certifikát nezobrazuje; dá sa potvrdiť až po prvom uploade AAB |
| G5 | `starterGrants` ponechať po výmaze, transparentne zdokumentovať účel a retenciu | 2026-12-16 | SCHVÁLENÉ (Erik) |

### Analýza G2 — dopad vyradenia RTDN (2026-12-16, read-only)

| Oblasť | Zistenie (súbor) | Dopad bez RTDN |
|---|---|---|
| Kredity (INAPP) | Worker `/verifyPlayPurchase` overí, pripíše a skonzumuje nákup synchrónne (`cloudflare-worker/src/index.ts`, `functions/src/verifier.ts`) | žiadny — nákup kreditov RTDN nepotrebuje |
| Refundy / zrušené nákupy kreditov | RTDN spracúva aj `voidedPurchaseNotification` pre INAPP (`verifier.ts:363–373`) → odobratie kreditov | **chýba**: refundované kredity zostanú používateľovi. Náhrada: ručná kontrola Voided Purchases v Play Console, alebo neskôr Worker Cron Trigger nad Voided Purchases API (bez Pub/Sub, zadarmo) |
| Predplatné | `subscriptionNotification` (obnova, zrušenie, expirácia) — relevantné iba pre SUBS | žiadny pri G1 |
| Worker `/rtdn` | `RTDN_SERVICE_ACCOUNT_EMAIL=""` → endpoint odmieta všetko (401) | bezpečné ponechať nasadené; netreba mazať kód |
| **Android UI** | `PlayBillingManager.kt:44–49` má `PREMIUM_MONTHLY` (SUBS) s fallback cenou „9,99 € / mesiac“; `PricingScreen.kt:226, 333` zobrazuje kartu Premium a tlačidlo nákupu vždy | **blokuje G1**: bez produktu v Play Console by používateľ videl Premium za 9,99 € a nákup by zlyhal → treba skryť |
| Firestore rules | `isSubscribed` v profile; klient ho nemôže zapnúť (`firestore.rules:77, 91`) | žiadny — ostáva `false` |
| Kredity pri `isSubscribed` | `InvoiceRepository.kt:604` neobmedzené skeny pre predplatiteľa | nedosiahnuteľné bez SUBS; bez zmeny |

**Záver:** RTDN je možné vyradiť z prvého releasu bez odstraňovania kódu. Podmienky:
(a) skryť predplatné v UI a nedotazovať SUBS produkty (nová úloha B-09 → navrhnuté nižšie),
(b) prijať riziko refundov kreditov a zaviesť ručný postup (F-06),
(c) v Data Safety / popise neuvádzať predplatné.

### Zmeny backlogu N1–N5 (SCHVÁLENÉ Erikom 2026-12-16, zapracované)

| Návrh | Typ | Obsah |
|---|---|---|
| N1 | úprava F-06 | „RTDN mimo rozsahu 1. releasu“: `/rtdn` ponechať nasadený s prázdnym `RTDN_SERVICE_ACCOUNT_EMAIL` (401); dokumentovať ručný postup refundov (Play Console → *Order management* / Voided Purchases, ručné odpočítanie kreditov) |
| N2 | nová úloha B-09 (P0, CLAUDE) | Build flag `blesk.subscriptionsEnabled` (default `false` pre release): skryť kartu Premium v `PricingScreen`, vynechať SUBS z `queryProductDetails` a `queryPurchases`; kód predplatného ponechať. Dôkaz: unit test + screenshot Pricing bez Premium |
| N3 | úprava A-02, A-08, A-09, P-04 | texty bez predplatného; produkty iba `blesk_credits_10/50/100` |
| N4 | nová úloha F-09 (P1, CLAUDE, voliteľná) | Worker Cron Trigger: denne Voided Purchases API → odpočítať kredity za refundy (náhrada RTDN pre INAPP) — po 1. releasi |
| N5 | žiadne mazanie | `functions/` (handlePlayRtdn), Worker `/rtdn`, `subscriptionsv2` klient ostávajú v repozitári pre budúce predplatné |

Prínos do skóre: N1–N5 nemenia body (podkategória *Financial features / Billing* zostáva v F-04).
N1 → F-06, N2 → B-09, N3 → A-02/A-08/A-09/P-04, N4 → F-09, N5 → nič sa nemaže. Počet úloh: 71.

---

### Priebeh implementácie (2026-12-17, necommitnuté, bez bodov kým nie je dôkaz)

| Úloha | Čo je v kóde | Chýba do [x] |
|---|---|---|
| C1 | `app/build.gradle.kts`: default `blesk.backendBaseUrl` = Worker URL; `-Pblesk.backendBaseUrl=` (prázdne) = Firebase Functions. Test `ReleaseScopeFlagsTest.defaultBuild_hasSubscriptionsDisabledAndWorkerBackend` | zelený test + `release.sh --audit` + release `BuildConfig` z AAB (B-06) |
| B-09 | `blesk.subscriptionsEnabled` (default `false`) → `BuildConfig.SUBSCRIPTIONS_ENABLED`; `PricingScreen` skryje Premium; `PlayBillingManager` nedotazuje SUBS a odmietne nákup SUBS. Subscription kód zachovaný. Testy `false` aj `true` (`ReleaseScopeFlagsTest`, `PricingScreenTest`) — 2026-12-17 21:38 debug APK na Samsungu SM-G950F: Domov/Kredity/Nastavenia bez „Predplatné“, Pricing bez Premium; testy UI Dashboard 16/16, Pricing 14/14, Settings 10/10. Chýba release `BuildConfig` + screenshot z release | zelené testy + screenshot Pricing z release buildu |
| C4 | **Odchýlka od zadania:** namiesto `reauthenticate` v dialógu výmazu je pred výmazom kontrola čerstvosti prihlásenia (≤ 4 min, `isRecentLogin`). Pri starom prihlásení sa **nič nezmaže** a appka vyzve: odhlásiť → prihlásiť cez Google → zopakovať. Polovičný stav pri vypršanom prihlásení je tým vylúčený; plná `reauthenticate` cez Credential Manager ostáva možné vylepšenie | zelené testy + test na zariadení (starý login → nič nezmazané; čerstvý → Auth používateľ zmizne) |

### Stav k 2026-12-17 (večer) — čo je hotové a čo čaká

**Play Console** (účet organizácie EB-EU s. r. o., developer ID 7719299918801032907, app ID 4973755339935597990; aplikácia je Draft; nič nie je odoslané na review):

| Sekcia | Stav |
|---|---|
| Ads, Advertising ID, Government apps, Financial features, Health | uložené |
| Content rating (IARC) | uložené, PEGI 3 |
| Kategória Business, kontakt `support@vorkei.com`, trader status aplikácie | uložené |
| Store listing (sk) | draft: texty, ikona a feature graphic; **chýbajú min. 2 screenshoty z telefónu** |
| Privacy policy URL | uložená (GitHub Pages) |
| Data safety | draft vyplnený, finálne uloženie čaká na Target audience |
| Sign in details, Target audience | **nespravené** — treba testovací Google účet; heslo zadáva iba Erik |
| Developer name | zmenené z „495988697“ (D-U-N-S) na „EB-EU s. r. o.“, **čaká na schválenie Googlom** |
| Internal testing | draft „Untitled release“, AAB nenahraný, G4 nepotvrdené |

**Iné fakty z 2026-12-17:** PR #7 s dvoma právnymi stránkami zlúčený (Pages ich zverejnili, `privacy-policy.html` aj `account-deletion.html` vracajú 200 bez `OWNER INPUT`). Rovnaké súbory sú pripravené na nahratie Erikom na `https://vorkei.com/bleskovafaktura/` (WordPress, hosting Websupport) a ako záloha na Google Drive účtu `youh4ck3dme@gmail.com`. Debug APK z aktuálnych zdrojov je nainštalovaný na Samsungu (SM-G950F). Úplný unit test nie je zelený (viď B-02). Nový repozitár `https://github.com/EB-EU-s-r-o/bleskfa` je prázdny a verejný; účty `youh4ck3dme` ani `erikbabcan-commits` do neho zatiaľ nemôžu zapisovať (nie sú členmi organizácie). Firebase CLI je prihlásené ako `erikbabcan@gmail.com`; prihlásenie `support@vorkei.com` robí Erik.

**Čaká na Erika:** (1) testovací Google účet pre Sign in details; (2) potvrdenie G4 po prvom uploade; (3) min. 2 screenshoty z telefónu; (4) nahratie súborov na `vorkei.com`; (5) pridanie zapisovacieho prístupu do `EB-EU-s-r-o/bleskfa`; (6) súhlas so zostavením nového release AAB; (7) pridanie SHA-1 a SHA-256 *App signing key* do Firebase. (8) rozhodnutie o návrhoch N6–N9 z handoffu round5 (nižšie).

### Externý handoff „round5“ — spracovanie 2026-12-17

Zdroj: `204b981b-round5-final-handoff-c0c13bd.zip` (sha256 `6ea310899826fca4…`, 5 súborov: listing sk, kontrola právnych návrhov, 2 HTML drafty) z vetvy `round5/com-vorkei-migration`, commit `779aacc`. Ten commit v tomto repozitári neexistuje (iná kópia), preto sa každé tvrdenie overovalo voči vetve `kepler/prepare-google-play-launch` @ `01ea925`. Draft HTML s `[DOPLNIŤ]` sa nezverejňuje; naše stránky sú bez zástupných textov a **draft sa nesmie prevziať celý** (chýba v ňom Cloudflare Worker aj `starterGrants`).

| Nález handoffu | Stav v našej vetve | Akcia |
|---|---|---|
| Identifikácia prevádzkovateľa | pokryté (ORSR, IČO 51226511); DPH status stále neuvedený | Erik |
| Právne základy podľa účelov | iba súhrnne (sekcia 4 zásad) | **N6** |
| Spracovatelia, región, prenosy | pokryté (Google, Cloudflare, Play); región Firestore zistený `firebase firestore:databases:get`: **`europe-west2` (Londýn)** | doplnené do zásad |
| Retencia `billingTokens` (kód nastavuje `expireAt` 400 dní, TTL nezapnutá) | **v našom kóde `expireAt` nie je** (grep `cloudflare-worker/src`, `functions/src`), takže TTL nemôže fungovať; zásady sľubujú 10 rokov a automatické mazanie po 10 rokoch **neexistuje** | **N7** |
| Práva, lehota, ÚOOÚ | pokryté (30 dní, overenie e-mailom); odkaz na ÚOOÚ doplnený | doplnené |
| Výmaz ≠ zrušenie predplatného | nerelevantné (G1: bez predplatného) | vrátiť sa pri zavedení SUBS |
| Hranice výmazu | pokryté; doplnená veta o kópiách PDF mimo aplikácie | doplnené |
| URL zásad v aplikácii je prázdna | **neplatí**: `strings.xml:5` = `https://youh4ck3dme.github.io/BLESKFAKTURA/privacy-policy.html`; pri prechode na `vorkei.com` treba zmeniť `strings.xml`, Console a zostaviť nový AAB | **N8** |
| Účinnosť, verzia, oznamovanie zmien | účinnosť 17. 12. 2026 je, verzia a oznamovanie zmien chýbajú | **N9** |
| Vek 18+, Data Safety | pokryté | — |
| Listing: odsek „KREDITY A PREDPLATNÉ“ a `blesk_premium_monthly` | **v rozpore s G1** (bez predplatného, B-09); neprevzaté, v Console ostáva náš text (A-02) | — |
| Listing: poznámky k vydaniu, 3 krátke popisy | prevzaté do `docs/play-store/listing-sk.md` (253/500; 69, 75, 70 z 80 znakov, počty overené `len()` a zhodné s handoffom) | hotovo |
| Listing: „ikona a feature graphic chýbajú“ | neplatí: obe sú v drafte listingu nahrané, chýbajú iba screenshoty | — |

**Návrhy na schválenie Erikom** (nie sú v 71 úlohách, kým ich Erik neschváli): **N6** právne základy podľa účelov (právnik); **N7** retencia `billingTokens` — buď zapisovať `expireAt = nákup + 10 rokov` a zapnúť Firestore TTL, alebo mazať ručne; **N8** jedna kanonická URL zásad (`vorkei.com` alebo Pages) a jej zosúladenie v `strings.xml`, Console a AAB; **N9** verzia zásad a spôsob oznamovania zmien.

## 01 — Kritické technické blokery · P0 · 0/4

| ID | P | ✓ | Úloha | Vlastník | Závislosti | Hotovo, keď | Dôkaz | pb |
|---|---|---|---|---|---|---|---|---|
| C1 | P0 | [ ] | Release build volá **Cloudflare Worker**: trvalo nastaviť `blesk.backendBaseUrl=https://bleskova-faktura-api.youh4ck3dme.workers.dev` (gradle.properties alebo CI variable `BLESK_BACKEND_BASE_URL` v `authorized-release.yml`). Firebase Functions nie sú závislosť | CLAUDE | — | release `BuildConfig.BACKEND_BASE_URL` = Worker URL bez ručného `-P`; `./release.sh --audit` PASS backend URL bez exportu premennej | grep vygenerovaného `BuildConfig.java` (release) + výstup `--audit` | +5,0 |
| C2 | P0 | [ ] | Potvrdiť upload certifikát (brána G4); nastaviť `UPLOAD_CERT_APPROVED="true"` v `scripts/release-signing-config.sh` iba po zhode | SPOLOČNE | G4 | SHA-256 v Play Console = lokálny `upload` alias; žiadny nový kľúč | screenshot *App integrity → Upload key certificate* + `./release.sh signing-check` PASS | +1,5 |
| C3 | P0 | [ ] | Firebase App Check → Android app `com.vorkei…` → **Play Integrity** s SHA-256 *App signing key certificate*; v Play Console prepojiť Play Integrity API s projektom. **Enforce pre Firestore/Auth nezapínať** | ERIK | B-08 | aplikácia z Play Store (bez debug tokenu) prejde atestáciou; Worker nevracia 401 `App Check` | App Check konzola *Registered* + `wrangler tail` `claimStarterCredits granted` z Play buildu | 0 (podmienka T-04) |
| C4 | P0 | [ ] | Výmaz účtu: pred `FirebaseUser.delete()` Google re-autentifikácia (`reauthenticate` s novým Google credential); ošetriť `FirebaseAuthRecentLoginRequiredException`, zrušenie dialógu, chybu siete; poradie bez polovičného stavu; `starterGrants` sa zámerne nemaže (G5) | CLAUDE | G5 | unit test zelený; na zariadení: Auth používateľ zmizne, `users/{uid}` aj `invoices` zmazané, `starterGrants` ostáva; chybové scenáre zobrazia zrozumiteľnú hlášku | test report + log zariadenia + Firebase Console (Auth, Firestore) | +2,5 |

## 02 — Android build a podpis · P0 · 0/9

| ID | P | ✓ | Úloha | Vlastník | Závislosti | Hotovo, keď | Dôkaz | pb |
|---|---|---|---|---|---|---|---|---|
| B-01 | P0 | [ ] | R8/ProGuard: `:app:minifyReleaseWithR8` prejde; pravidlá pre Firebase, Billing, Compose, PDF | CLAUDE | C1 | build PASS, žiadne R8 chyby; release smoke (T-04/T-05) bez `ClassNotFoundException` | log `minifyReleaseWithR8` + T-05 — čiastočne: kompilácia R8 PASS 2026-12-16 23:18 (1h 5m 50s); runtime T-05 chýba | +1,0 |
| B-02 | P0 | [ ] | Android unit testy kompletne (`:app:testDebugUnitTest` pod emulátormi) pri bežnej záťaži stroja | CLAUDE | C4 | 264+/264+ PASS, 0 fail, task neprekročí 20 min timeout | 2026-12-17 08:41 UTC: 273/273 PASS pod emulátorom, 8m 57s (RELEASE_REPORT.md) — **REGRESIA 2026-12-17 večer:** 2 plné behy `testDebugUnitTest` zlyhali na timeout (bez emulátora po 34 min; s emulátorom po 21 min 12 s), príčina nenájdená; ranné 273/273 sa nereprodukovalo | 0 |
| B-03 | P0 | [ ] | Lint release (`:app:lintRelease`) | CLAUDE | B-01 | 0 errors | `lint-results-release.xml` | 0 |
| B-04 | P1 | [ ] | Verzia prvého uploadu: ponechať `versionCode 2 / 1.1` alebo zvýšiť; každý ďalší upload +1 | SPOLOČNE | — | rozhodnuté a zapísané v `app/build.gradle.kts` | diff + záznam tu | 0 |
| B-05 | P0 | [ ] | Lokálne nastaviť `KEYSTORE_PATH` (absolútna cesta, alias `upload`), `STORE_PASSWORD`, `KEY_PASSWORD` — heslá zadáva Erik, nie do repozitára ani histórie | ERIK | C2 | `./release.sh release-check` PASS | výstup `release-check` (bez hesiel) | 0 |
| B-06 | P0 | [ ] | Podpísaný AAB: `BLESK_BACKEND_BASE_URL=… ./release.sh --build` | SPOLOČNE | C1, C2, B-05, G-05 | `app-release.aab` podpísaný upload certifikátom, `build/release-report.md` `Verification PASS` | report (SHA-256 AAB, SHA-256 signera) + `jarsigner -verify` | +2,5 |
| B-07 | P0 | [ ] | 16 KB page-size gate (`scripts/check-16kb.sh`) na release AAB/APK | CLAUDE | B-06 | gate PASS (nie NOT VERIFIED) | výstup `check-16kb.sh` | 0 |
| B-08 | P0 | [ ] | Po prvom uploade: *App signing key certificate* SHA-1/SHA-256 do `PLAY_APP_SIGNING_CERT_*`, `PLAY_APP_SIGNING_CERT_APPROVED="true"` | SPOLOČNE | T-02 | hodnoty zapísané, `--audit` ich validuje | screenshot Play Console + diff | 0 |
| B-09 | P0 | [ ] | Build-time flag `blesk.subscriptionsEnabled` (BuildConfig, default `false` pre release aj debug). Pri `false`: karta Premium v `PricingScreen` sa nevykreslí, `PREMIUM_MONTHLY` sa nedá spustiť (`launchBillingPurchase` odmietne SUBS), `queryProductDetails`/`queryPurchases` vynechajú `ProductType.SUBS`, texty v Dashboard/Settings bez zmienky o predplatnom. Existujúci subscription kód sa **nemaže** | CLAUDE | G1 | unit testy pre `false` (Premium nedostupné, SUBS sa nedotazuje, nákup SUBS odmietnutý) aj `true` (pôvodné správanie); release BuildConfig má `false` | test report (oba prípady) + grep release `BuildConfig` + screenshot Pricing bez Premium — 2026-12-17 21:38 debug APK na Samsungu SM-G950F: Domov/Kredity/Nastavenia bez „Predplatné“, Pricing bez Premium; testy UI Dashboard 16/16, Pricing 14/14, Settings 10/10. Chýba release `BuildConfig` + screenshot z release | 0 |

## 03 — Firebase a backend · P0 · 1/9

| ID | P | ✓ | Úloha | Vlastník | Závislosti | Hotovo, keď | Dôkaz | pb |
|---|---|---|---|---|---|---|---|---|
| F-01 | P0 | [ ] | Smoke Worker API pred vydaním: GET → 405, POST bez tokenu → 401, neznáma cesta → 404; tajomstvo `GOOGLE_SERVICE_ACCOUNT_JSON` existuje | CLAUDE | — | všetky odpovede podľa očakávania | `curl` výstup + `wrangler secret list` (bez hodnoty) | 0 |
| F-02 | P0 | [ ] | Produkčné `firestore.rules` = repozitár; emulator testy 16/16 | CLAUDE | — | žiadny rozdiel od deployu 2026-12-16 17:46 UTC; testy PASS | `git log -- firestore.rules` + emulator log | 0 |
| F-03 | P0 | [ ] | Play Developer API pre `bf-worker@…iam.gserviceaccount.com` — **pozvať do nového dev účtu `support@vorkei.com`** (pozvánka z 16. 12. bola v pôvodnom účte); nie *No application found* | CLAUDE | T-02 | probe vráti chybu tokenu (400/404 purchase), nie 404 aplikácie | výstup probe skriptu (read-only) | 0 |
| F-04 | P0 | [ ] | E2E testovací nákup `blesk_credits_10` (license tester) cez Worker `verifyPlayPurchase`; opakovanie bez dvojitého pripísania; cudzí token → 403 | SPOLOČNE | A-09, T-04, F-03 | +10 kreditov raz; `billingTokens` záznam | `wrangler tail` + Firestore Console | +1,0 |
| F-05 | P0 | [x] | Brána G1 — rozsah predplatného v prvom vydaní | ERIK | — | rozhodnutie zapísané v tabuľke brán | Rozhodnutie Erika 2026-12-16: bez predplatného (tabuľka Rozhodnutia) | 0 |
| F-06 | P1 | [ ] | **RTDN mimo prvého releasu** (G2). Worker `/rtdn` ostáva nasadený s prázdnym `RTDN_SERVICE_ACCOUNT_EMAIL` → 401 pre všetko; `functions/` (`handlePlayRtdn`) ostáva v repozitári. Zdokumentovať manuálny postup refundov: (1) týždenne Play Console → *Order management* → filter *Refunded* / *Voided*; (2) pre každý refund kreditov nájsť `billingTokens` podľa order ID; (3) Erik rozhodne o ručnom odpočítaní kreditov v Firestore Console (zápis = produkčná zmena, iba Erik); (4) záznam do refund logu | SPOLOČNE | F-05 | postup zapísaný v `RELEASE_GUIDE.md`; `curl -X POST …/rtdn` → 401 | diff dokumentu + `curl` výstup | 0 |
| F-07 | P0 | [ ] | Po App Check testoch zmazať nepoužívané debug tokeny (vrátane tokenu zverejneného v chate 2026-12-16) | ERIK | T-04 | v *Manage debug tokens* iba aktívne potrebné | screenshot zoznamu tokenov | 0 |
| F-08 | P1 | [ ] | Overiť fakturáciu projektu: konzola ukazuje „Blaze“ v paneli a „spark“ pri DB — potvrdiť plán, žiadne nechcené platené služby | ERIK | — | plán potvrdený | screenshot *Usage and billing* | 0 |
| F-09 | P1 | [ ] | **Post-release, iba návrh:** denná kontrola voided/refunded nákupov cez Cloudflare Worker Cron Trigger a Play Developer API *Voided Purchases* (`purchases.voidedpurchases.list`). Dodať: analýzu (kvóty API, okno `startTime`, idempotencia podľa `orderId`/hash tokenu), návrh dátového toku (voided → `billingTokens` → navrhovaná korekcia), testovací plán (emulátor + fake Play API: refund, duplicita, neznámy token, záporný zostatok) a bezpečnostné požiadavky (iba čítanie Play API, žiadne automatické odpočítanie kreditov, audit log, ručné schválenie korekcie). **Žiadna implementácia v produkcii a žiadne automatické odpočítavanie bez ďalšieho schválenia Erika** | CLAUDE | F-06, T-09 | návrhový dokument schválený Erikom | `docs/voided-purchases-cron-design.md` + schválenie | 0 |

## 04 — Git a integrácia release kandidáta · P0 · 0/5

| ID | P | ✓ | Úloha | Vlastník | Závislosti | Hotovo, keď | Dôkaz | pb |
|---|---|---|---|---|---|---|---|---|
| G-01 | P0 | [ ] | Revízia necommitnutých zmien (BF-01, Worker, routing, release.sh, docs) — `code-reviewer` | CLAUDE | C1, C4 | žiadne otvorené P0 nálezy | výstup revízie | 0 |
| G-02 | P0 | [ ] | Commit na `kepler/prepare-google-play-launch` (správa podľa CLAUDE.md) | SPOLOČNE | G-01, súhlas Erika | commit existuje, `git status` čistý (okrem ignorovaných) | `git log -1` — commit vykonaný na žiadosť Erika 2026-12-17 pred revíziou G-01, preto zostáva otvorené | 0 |
| G-03 | P0 | [ ] | Push + PR do `main` | SPOLOČNE | G-02, súhlas Erika | PR otvorený | URL PR — PR #7 (len `docs/privacy-policy.html` a `docs/account-deletion.html`) zlúčený do `youh4ck3dme/BLESKFAKTURA` main 2026-12-17; PR celej vetvy neexistuje | 0 |
| G-04 | P0 | [ ] | CI `android-ci.yml` zelené na PR | CLAUDE | G-03 | všetky joby PASS | odkaz na CI run | 0 |
| G-05 | P0 | [ ] | Merge do `main`; `main` už nie je legacy `sk.bizagent.bleskovafaktura` | ERIK | G-04 | `main` má `applicationId = "com.vorkei.bleskovafaktura"` | `git show main:app/build.gradle.kts` | 0 |

## 05 — Google Play vizuály · P1 · 0/6

| ID | P | ✓ | Úloha | Vlastník | Závislosti | Hotovo, keď | Dôkaz | pb |
|---|---|---|---|---|---|---|---|---|
| V-01 | P1 | [ ] | Ikona 512 × 512 PNG finálna (`docs/play-store/app-icon.png`) a zhodná s adaptívnou ikonou | CLAUDE | — | rozmer a obsah overené | `file`/rozmer + náhľad | 0 |
| V-02 | P1 | [ ] | Feature graphic 1024 × 500 (`docs/play-store/feature-graphic.png`) bez textu mimo bezpečnej zóny | CLAUDE | — | rozmer overený, obsah schválený | rozmer + náhľad | 0 |
| V-03 | P1 | [ ] | Fiktívne testovacie dáta pre screenshoty (doklady, sumy, dodávatelia — žiadne reálne osobné údaje) | CLAUDE | T-04 | dataset pripravený na testovacom účte | zoznam dokladov | 0 |
| V-04 | P1 | [ ] | 5 screenshotov 1080 × 1920 (9:16) **zo skutočnej release aplikácie z Play Store**: Prehľad · Sken · Kontrola údajov · Detail dokladu · PDF | SPOLOČNE | T-04, V-03 | 5 PNG v `docs/play-store/screenshots/`, žiadne mockupy | súbory + `adb shell dumpsys package` verzia z Play | +5,0 |
| V-05 | P1 | [ ] | Rozhodnutie o tablet screenshotoch (7"/10") — voliteľné | ERIK | — | rozhodnuté | záznam | 0 |
| V-06 | P1 | [ ] | Nahrať ikonu, feature graphic a screenshoty do *Main store listing* | ERIK | V-01, V-02, V-04 | Console bez varovania pri grafike | screenshot listingu — ikona a feature graphic nahrané do draftu listingu 2026-12-17; chýbajú min. 2 screenshoty z telefónu | 0 |

## 06 — Privacy, GDPR a Data Safety · P0 · 4/9

| ID | P | ✓ | Úloha | Vlastník | Závislosti | Hotovo, keď | Dôkaz | pb |
|---|---|---|---|---|---|---|---|---|
| P-01 | P0 | [x] | Údaje prevádzkovateľa: EB-EU s. r. o., IČO, sídlo, kontakt `support@vorkei.com` | ERIK | — | údaje dodané | záznam — 2026-12-17: ORSR Sro 49430/S, IČO 51226511, Kukučínova 22, Banská Bystrica (curl HTTP 200) | 0 |
| P-02 | P0 | [x] | Privacy Policy: spracovatelia Google Firebase (Auth, Firestore, App Check), Firebase AI Logic (fotografie dokladov), **Cloudflare** (Worker, overovanie tokenov), Google Play Billing | CLAUDE | P-01 | sekcia spracovateľov úplná | diff `docs/privacy-policy.html` — PR #7 zlúčený 2026-12-17 19:00 UTC; živá stránka obsahuje Cloudflare, Firebase AI Logic, Google Play Billing, `starterGrants` | 0 |
| P-03 | P0 | [ ] | Privacy Policy: `starterGrants` — SHA-256 hash Google identity, účel (jednorazový bonus, ochrana proti zneužitiu), **zachovanie po výmaze účtu**, retencia; odstrániť označenie „návrh“ | CLAUDE | G5, P-02 | živá URL vracia 200, bez slova „návrh“, Erik schválil text | `curl` živej URL + schválenie — živá URL 200 a bez slova „návrh“ (2026-12-17); čaká na schválenie textu Erikom | +2,0 |
| P-04 | P0 | [x] | Podklad Data Safety pre release bez predplatného: Collected/Shared, účel, povinné/voliteľné, šifrovanie pri prenose, žiadosť o výmaz — Auth údaje, doklady, fotografie → Firebase AI, **história nákupov kreditov** (purchase token hash, `billingTokens`), hash Google identity (`starterGrants`), App Check; bez údajov o predplatnom | CLAUDE | P-02, B-09 | tabuľka 1:1 s formulárom Play | `docs/play-console-declarations.md` aktualizovaný — `docs/play-console-declarations.md` + overenie voči kódu 2026-12-17 (žiadne Analytics/Crashlytics/Storage SDK, fotografie len lokálne, v Firestore profile nie je e-mail ani meno) | 0 |
| P-05 | P0 | [ ] | Vyplniť Data Safety formulár v Play Console podľa P-04 | ERIK | P-04 | sekcia *Data safety* odoslaná | screenshot — Data safety vyplnené a uložené ako **draft** 2026-12-17 (Name, Email, User IDs, Purchase history, Other financial info, Photos, Diagnostics, Device IDs; šifrované pri prenose; nič nezdieľané); finálne uloženie blokuje Target audience a neodoslané na review | +2,0 |
| P-06 | P0 | [ ] | `account-deletion.html`: postup v aplikácii (s re-autentifikáciou), e-mailová žiadosť, lehota, čo sa maže a čo zostáva (hash identity, záznamy nákupov) | CLAUDE | C4, G5 | text schválený Erikom | diff — stránka zverejnená (PR #7) a podmienku čerstvého prihlásenia ≤ 4 min už obsahuje (overené čítaním `docs/account-deletion.html` 2026-12-17 večer; skoršia poznámka o chýbajúcej podmienke bola chybná); čaká na schválenie textu Erikom | 0 |
| P-07 | P0 | [ ] | Webová URL výmazu účtu publikovaná a zadaná v Play Console (*Data deletion*) | ERIK | P-06 | URL 200, zadaná v Console | `curl` + screenshot — URL zadaná v drafte Data safety; živá stránka 200 po PR #7 | +2,5 |
| P-08 | P1 | [x] | Retencia `billingTokens` / záznamov nákupov (účtovné dôvody) — rozhodnutie a lehota | ERIK | — | lehota zapísaná v Privacy Policy | záznam + diff — Erik 2026-12-17: záznamy o nákupoch 10 rokov, vybavenie žiadostí do 30 dní; zapísané v zásadách (PR #7) | 0 |
| P-09 | P1 | [ ] | Texty v aplikácii pri výmaze: čo sa zmaže, čo zostane, potreba prihlásenia | CLAUDE | C4, G5 | texty zodpovedajú P-03/P-06 | diff + screenshot dialógu — texty v SettingsScreen upravené (necommitnuté pred 2026-12-17); screenshot dialógu chýba | 0 |

## 07 — Google Play Console / App Content · P1 · 4/11

| ID | P | ✓ | Úloha | Vlastník | Závislosti | Hotovo, keď | Dôkaz | pb |
|---|---|---|---|---|---|---|---|---|
| A-01 | P1 | [ ] | Kategória **Business**, tagy (faktúry, výdavky) | ERIK | — | uložené v *Store settings* | screenshot — kategória Business uložená 2026-12-17; tagy ešte nezadané | +1,5 |
| A-02 | P1 | [ ] | Dlhý popis finálny pre release **bez predplatného**: zadarmo (lokálne OCR, evidencia, PDF export), štartovací bonus 10 kreditov raz na Google účet, AI extrakcia za kredit, balíky kreditov 10/50/100; žiadna zmienka o Premium/predplatnom; ≤ 4 000 znakov | CLAUDE | F-05, B-09 | text schválený, dĺžka overená, slovo „predplatné“ sa nevyskytuje | text + počet znakov + grep | +0,6 |
| A-03 | P1 | [ ] | Kontakt: e-mail `support@vorkei.com` + web podpory (GitHub Pages) v *Store settings* | SPOLOČNE | P-03 | URL 200 a uložené | `curl` + screenshot — kontaktný e-mail `support@vorkei.com` nastavený; web podpory chýba | +0,9 |
| A-04 | P1 | [ ] | App Access: testovací Google účet pre recenzenta (heslo zadáva Erik), postup krok za krokom, kde nájsť kredity a sken | SPOLOČNE | T-04 | inštrukcie uložené a overené na release | screenshot *App access* — blokované: treba testovací Google účet (heslo zadá Erik); „Sign in details“ neuložené | +1,6 |
| A-05 | P1 | [x] | Content rating (IARC) dotazník — nástroj na prácu, bez UGC/hazardu/násilia | ERIK | — | certifikát hodnotenia vydaný | screenshot — 2026-12-17 18:46: IARC uložený (e-mail support@vorkei.com, All Other App Types; PEGI 3, ESRB Everyone, USK všetky vekové skupiny, ClassInd 14+); Console „Change saved“, **neodoslané na review** | +1,2 |
| A-06 | P1 | [ ] | Target audience: 18+, nie je určené deťom | ERIK | — | uložené | screenshot — blokované Sign in details (poradie v Console) | +1,2 |
| A-07 | P1 | [x] | Ads: „neobsahuje reklamy“ (v závislostiach nie je žiadne ads SDK) | ERIK | — | uložené | screenshot — 2026-12-17: Ads = No a Advertising ID = No uložené (Console „Change saved“) | 0 |
| A-08 | P1 | [x] | Financial features: „žiadne“ (nie pôžičky, investície, platby medzi ľuďmi, kryptomeny); jednorazové in-app nákupy kreditov cez Play Billing, **bez predplatného** | ERIK | F-05 | uložené | screenshot — 2026-12-17: Financial features = žiadne, Government apps = No, Health = žiadne; uložené | 0 |
| A-09 | P0 | [ ] | In-app produkty iba `blesk_credits_10`, `blesk_credits_50`, `blesk_credits_100` (spotrebné), ceny v EUR, aktívne. `blesk_premium_monthly` sa v Play Console **nezakladá** (G1) | ERIK | T-02, F-05 | 3 produkty aktívne, žiadne predplatné | screenshot *Monetize → Products* (one-time) + prázdne *Subscriptions* | 0 |
| A-10 | P1 | [x] | Privacy Policy URL v *App content* | ERIK | P-03 | URL uložená | screenshot — 2026-12-17: uložená URL `https://youh4ck3dme.github.io/BLESKFAKTURA/privacy-policy.html`; môže sa prepísať na `vorkei.com/bleskovafaktura/` po nahratí súborov | 0 |
| A-11 | P1 | [ ] | Ostatné vyhlásenia: government, news, health, COVID, data safety odkazy | ERIK | P-05 | *Dashboard → Set up your app* všetko zelené | screenshot dashboardu — Government/Health/Financial uložené 2026-12-17; Data safety je zatiaľ draft | 0 |

## 08 — Testovanie a distribúcia · P1 · 1/10

| ID | P | ✓ | Úloha | Vlastník | Závislosti | Hotovo, keď | Dôkaz | pb |
|---|---|---|---|---|---|---|---|---|
| T-01 | P0 | [x] | Brána G3 — nový dev účet `support@vorkei.com`, organizácia (SK firma): pravidlo 12 testerov × 14 dní neplatí (Erik, 2026-12-17) | ERIK | — | typ účtu Organization potvrdený v Play Console | screenshot *Account details* — 2026-12-17: Console › Account details = Organization, EB-EU s. r. o., D-U-N-S 495988697, Trader (screenshot zdieľaný Erikovi) | 0 |
| T-02 | P0 | [ ] | Prvý upload AAB do **Internal testing**, rollout | ERIK | B-06 | release dostupný testerom | screenshot tracku — draft „Untitled release“ existuje, AAB nepotvrdený | 0 |
| T-03 | P1 | [ ] | Zoznam interných testerov + license testers pre testovacie nákupy | ERIK | T-02 | testeri pridaní | screenshot | 0 |
| T-04 | P0 | [ ] | Smoke z Play Store: nový Google účet → profil → `claimStarterCredits granted` → 10 kreditov cez Play Integrity (bez debug tokenu) | SPOLOČNE | C3, T-02 | bonus pripísaný | `wrangler tail` + Firestore | +2,25 |
| T-05 | P1 | [ ] | Smoke: sken (lokálne OCR + AI, −1 kredit), uloženie, export a zdieľanie PDF | SPOLOČNE | T-04 | bez pádu | screenshoty + logcat bez FATAL | 0 |
| T-06 | P0 | [ ] | Smoke: výmaz účtu (C4) + nová registrácia → 0 kreditov, `already_granted_to_identity` | SPOLOČNE | C4, T-04 | Auth aj Firestore zmazané, bonus znova nepridelený | `wrangler tail` + Console | 0 |
| T-07 | P0 | [ ] | Smoke: testovací nákup (F-04) na release | SPOLOČNE | F-04 | PASS | odkaz na dôkaz F-04 | 0 |
| T-08 | P1 | [ ] | Uzavretý test: pri osobnom účte 12 testerov × 14 dní; pri organizácii zdokumentovať N/A | ERIK | T-01, T-04 | podmienka produkcie splnená | screenshot / záznam | +1,25 |
| T-09 | P1 | [ ] | Produkcia: staged rollout 20 % → 100 % **iba po Go/No-Go a výslovnom súhlase Erika** | ERIK | Go/No-Go | aplikácia live | odkaz na Play listing | +2,5 |
| T-10 | P1 | [ ] | Monitoring po vydaní: Android vitals, `wrangler tail`, Firestore chyby (48 h) | SPOLOČNE | T-09 | bez kritických chýb | záznam | 0 |

## 09 — Release pipeline a dokumentácia · P1 · 0/8

| ID | P | ✓ | Úloha | Vlastník | Závislosti | Hotovo, keď | Dôkaz | pb |
|---|---|---|---|---|---|---|---|---|
| D-01 | P1 | [ ] | `./release.sh --audit` PASS bez ručných premenných | CLAUDE | C1 | všetky PASS, žiadne NOT VERIFIED backend URL | výstup | 0 |
| D-02 | P1 | [ ] | `./release.sh --test` kompletne zelený (functions, Worker, rules, Android, lint) | CLAUDE | C4, B-02 | exit 0 | log | 0 |
| D-03 | P1 | [ ] | `./release.sh --build` vytvorí `build/release-report.md` s PASS | CLAUDE | B-06 | report PASS | report | +1,5 |
| D-04 | P1 | [ ] | CI `authorized-release.yml`: Worker URL ako repository variable, nie hardcode | CLAUDE | C1 | workflow používa premennú | diff | 0 |
| D-05 | P1 | [ ] | `RELEASE_REPORT.md` finálny so skutočnými výsledkami | CLAUDE | D-02, D-03 | každý PASS má dátum a dôkaz | súbor | 0 |
| D-06 | P1 | [ ] | Neaktuálne dokumenty: odkazy na Firebase Functions ako backend (`play-console-declarations.md`, `functions/README.md`, `project-status.md`) | CLAUDE | — | dokumenty opisujú Worker | diff | 0 |
| D-07 | P1 | [ ] | Offline záloha upload keystore + postup obnovy (bez hesiel v repozitári) | ERIK | C2 | záloha existuje mimo stroja | záznam | 0 |
| D-08 | P0 | [ ] | Go/No-Go záznam a výslovný súhlas Erika s publikovaním | ERIK | všetky P0/P1 | rozhodnutie zapísané | dátum + text súhlasu | 0 |

---

## Výpočet readiness skóre

Váhy auditu: Technický 25 % (5 podkat. × 5 pb), Listing 15 % (5 × 3), Vizuály 20 % (4 × 5),
Právne 20 % (4 × 5), App Content 10 % (5 × 2), Release 10 % (4 × 2,5).
Prínos úlohy = chýbajúce % podkategórie × body podkategórie.

| Podkategória | Dnes | Chýba | Body | Prínos | Úloha |
|---|---|---|---|---|---|
| Konfigurácia backendu v release | 0 % | 100 % | 5 | 5,00 | C1 |
| Podpis a podpísaný AAB (časť: potvrdený upload certifikát) | 20 % | 80 % | 5 | 1,50 | C2 |
| Podpis a podpísaný AAB (časť: podpísaný AAB) | ↑ | ↑ | ↑ | 2,50 | B-06 |
| R8 / ProGuard | 80 % | 20 % | 5 | 1,00 | B-01 |
| Dlhý popis | 80 % | 20 % | 3 | 0,60 | A-02 |
| Kategória | 50 % | 50 % | 3 | 1,50 | A-01 |
| Kontakt / web podpory | 70 % | 30 % | 3 | 0,90 | A-03 |
| Screenshoty | 0 % | 100 % | 5 | 5,00 | V-04 |
| Privacy Policy | 60 % | 40 % | 5 | 2,00 | P-03 |
| Data Safety | 60 % | 40 % | 5 | 2,00 | P-05 |
| Výmaz v aplikácii | 50 % | 50 % | 5 | 2,50 | C4 |
| Výmaz cez web | 50 % | 50 % | 5 | 2,50 | P-07 |
| App Access | 20 % | 80 % | 2 | 1,60 | A-04 |
| Content rating (dnes dokončené 2026-12-17) | 100 % | 0 % | 2 | 0,00 | A-05 ✔ |
| Target audience | 40 % | 60 % | 2 | 1,20 | A-06 |
| Financial features / Billing | 50 % | 50 % | 2 | 1,00 | F-04 |
| Interné testovanie | 10 % | 90 % | 2,5 | 2,25 | T-04 |
| Uzavretý test | 50 % | 50 % | 2,5 | 1,25 | T-08 |
| Produkcia | 0 % | 100 % | 2,5 | 2,50 | T-09 |
| Release pipeline | 40 % | 60 % | 2,5 | 1,50 | D-03 |
| **Spolu** | | | | **38,30** | 19 úloh |

**61,7 % + 38,3 = 100 %.** Ostatných 52 úloh má prínos 0 pb — sú podmienkou alebo dôkazom
pre bodované úlohy (napr. C3 → T-04). Podkategórie, ktoré sú už na 100 % (applicationId/SDK,
manifest, názov, krátky popis, ikona, adaptívna ikona, feature graphic, ads), sa nezapočítavajú.

**Aktuálne skóre: 61,7 %** (+1,2 za A-05 Content rating; ostatné dnes dokončené úlohy majú prínos 0 pb).

## Go/No-Go

Vyhodnocuje sa pred T-09. **GO** iba ak sú všetky riadky PASS; inak **NO-GO**.

| Kontrola | Úlohy | Stav |
|---|---|---|
| Kritické blokery | C1, C2, C3, C4 | NO-GO |
| Build a podpis | B-01 … B-09 | NO-GO |
| Backend a Firebase | F-01 … F-08 (F-09 post-release, mimo Go/No-Go) | NO-GO |
| Git integrácia | G-01 … G-05 | NO-GO |
| Vizuály | V-01 … V-06 | NO-GO |
| Privacy / Data Safety | P-01 … P-09 | NO-GO |
| App Content | A-01 … A-11 | NO-GO |
| Testovanie (bez T-09, T-10) | T-01 … T-08 | NO-GO |
| Pipeline a dokumenty | D-01 … D-07 | NO-GO |
| Rozhodovacie brány | G1 … G5 | NO-GO (G4 otvorená) |
| **Výsledok** | | **NO-GO** |

Brány: G1 a G5 schválené, G2 schválená podmienečne, G3 rozhodnutá a overená (2026-12-17), G4 otvorená.

Aj pri GO: publikovanie (T-09) iba po samostatnom výslovnom súhlase Erika (D-08).

## Zdroje

- `RELEASE_AUDIT.md` — nálezy C1–C6, skóre po oblastiach.
- `RELEASE_GUIDE.md` — príkazy `release.sh`.
- `RELEASE_REPORT.md` — výsledky kontrol s dôkazmi.
- Handoff round5 — viď sekcia „Externý handoff round5“ vyššie (originál mimo repozitára).
- `PLAY_CONSOLE_RUNBOOK.md` — ručné kroky Erika v Play/Firebase Console (poradie, hodnoty); stav sa vedie iba tu.
- `docs/master-prompts.md` — zadania pre agenta (prepísané 2026-12-17), zrkadlené v `docs/google-play-launch.html`.
- `PLAY_READINESS_BLUEPRINT.md` — **nahradený týmto dokumentom**; fázy 1–7 sú zlúčené takto:
  fáza 1 → C1, C4, B-01, B-02 · fáza 2 → C2, B-05, B-06, B-07, D-03 · fáza 3 → T-02, B-08, C3, A-09, F-05, F-06, F-03 ·
  fáza 4 → T-04 … T-07, V-03, V-04 · fáza 5 → P-01 … P-09 · fáza 6 → A-01 … A-11 · fáza 7 → T-01, T-08, T-09, T-10, F-07, D-07.
