# Audit pripravenosti na Google Play: Blesková Faktúra

- Dátum: 15. 12. 2026, 22:37–23:10
- HEAD `91c0b2b`, vetva `kepler/prepare-google-play-launch`
- applicationId `com.vorkei.bleskovafaktura`, versionCode 2, versionName 1.1, targetSdk 36
- Zariadenie: Samsung SM-G950F (ce11171ba56e4c1004). Telefón bol počas auditu zamknutý.
- Dôkazy: `/tmp/claude-1000/s/983344307246/scratchpad/audit/20261215-2237/`

## Verdikt: NO-GO

Blokátory (P0):
1. **F-01:** Verejné stránky (zásady ochrany súkromia, výmaz účtu) uvádzajú starý balík `sk.bizagent.bleskovafaktura`. Appka sa volá `com.vorkei.bleskovafaktura`.
2. **F-02:** Zásady ochrany súkromia nemajú identitu prevádzkovateľa, sídlo, dátum účinnosti, prenos mimo EÚ ani časť o deťoch.
3. **F-03:** V AI ceste chýba nahlásenie obsahu priamo v appke. Či sa politika AI-Generated Content vzťahuje na extrakciu z dokladov, je NOT VERIFIED. Rozhodnúť pred odoslaním.
4. **F-04:** `deleteAccount` môže vrátiť úspech bez výmazu cloudových dát.

## Zhrnutie čísel

| | Hodnota |
|---|---|
| Nálezy | P0: 4 · P1: 6 · P2: 5 |
| Lint `:app:lintDebug` | 0 chýb, 61 varovaní, 1 hint (EXIT 0) |
| Unit a integračné testy | Nespúšťané v tomto audite. Posledný beh: 261/261, EXIT 0 (15. 12. 2026). |
| Kontrast farieb (WCAG) | Všetky textové páry ≥ 6,17:1. Okraj `BentoBorder` na bielej má 1,70:1, teda menej ako 3:1 pre ne-textové prvky. |
| UI matica na telefóne | BLOCKED (telefón zamknutý) |

## A. Pravidlá Google Play

Zdroje boli prečítané 15. 12. 2026 a sú uvedené pri každom riadku.

| # | Požiadavka a zdroj | Stav v appke | Dôkaz | Čo dokončiť | Overenie |
|---|---|---|---|---|---|
| A1 | Privacy policy: verejná URL, úplný obsah ([User Data](https://support.google.com/googleplay/android-developer/answer/10144311)) | Stránka vracia 200. Chýba sídlo prevádzkovateľa, dátum účinnosti, prenos mimo EÚ a deti. Prevádzkovateľ je len „vydavateľ“. Uvádza `sk.bizagent…`. | `policy/live-privacy.html` | Doplniť identitu (meno alebo firma, IČO, sídlo), účinnosť, prenosy (Google/Gemini) a deti. Opraviť balík. | VERIFIED |
| A2 | Data safety ([Data safety](https://support.google.com/googleplay/answer/11416267)) | Release manifest obsahuje oprávnenia z knižníc: biometric 1.1.0 (USE_BIOMETRIC, USE_FINGERPRINT), firebase-iid 21.1.0 (WAKE_LOCK, c2dm), recaptcha 18.6.1 (READ_GSERVICES). AD_ID tam nie je. | `logs/release-perms.txt` | Overiť, či sedia s deklaráciou. Zvážiť odstránenie firebase-iid (zastarané) a biometric, ak sa nepoužívajú (v kóde appky sa nenašli). | VERIFIED (manifest), deklarácia NOT VERIFIED |
| A3 | Výmaz účtu v appke aj na webe ([13327111](https://support.google.com/googleplay/android-developer/answer/13327111)) | V appke: Nastavenia → „Vymazať účet a všetky dáta“. Web `account-deletion.html` vracia 200 a ponúka mailto. Mailto uvádza `sk.bizagent…`. | `InvoiceRepository.kt:668`, `policy/live-account-deletion.html` | Opraviť balík. Opraviť F-04. Retenciu `billingTokens` uviesť v zásadách. | VERIFIED |
| A4 | Platby iba cez Play Billing ([Payments](https://support.google.com/googleplay/android-developer/answer/9858738)) | Produkty `blesk_premium_monthly`, `blesk_credits_10/50/100`. Iné platobné cesty sa nenašli. | `PlayBillingManager.kt:40-67` | Nič. Pozor na F-07. | VERIFIED (kód) |
| A5 | Subscriptions: cena, obdobie, obnova, zrušenie ([9900533](https://support.google.com/googleplay/android-developer/answer/9900533)) | Odkaz „Spravovať v Google Play“ existuje (`PricingScreen.kt:305`). Text o automatickom obnovení sa v kóde nenašiel. | grep „automaticky obnov“: 0 výskytov | Pridať text o automatickom obnovení, období a spôsobe zrušenia pri kúpe (F-06). | VERIFIED (kód) |
| A6 | Oprávnenia: kamera, fotky | CAMERA s rationale. Galéria cez Photo Picker. READ_MEDIA_IMAGES ani READ_EXTERNAL_STORAGE nie sú v release manifeste. | `logs/release-perms.txt` | Nič. | VERIFIED |
| A7 | AI-Generated Content ([13985936](https://support.google.com/googleplay/android-developer/answer/13985936), [14094294](https://support.google.com/googleplay/android-developer/answer/14094294)) | Appka upozorní, že fotka ide externej AI (`ScanScreen.kt:444`), a vyzve skontrolovať údaje (`:933`). Nahlásenie výstupu AI v appke chýba. | grep „nahlás“: 0 | F-03 | Rozsah politiky NOT VERIFIED |
| A8 | Prístup pre recenzentov | Len Google prihlásenie. Hosť je iba v debug (`BuildConfig.DEBUG` v `LoginScreen.kt:350` a `InvoiceRepository.kt:154`). | kód | Vlastník vytvorí testovací Google účet a vyplní App access v Console. | VERIFIED (kód) |
| A9 | targetSdk 36 od 31. 8. 2026 ([11926878](https://support.google.com/googleplay/android-developer/answer/11926878)). 16 KB povinné pre updaty od 1. 2. 2027 ([page sizes](https://developer.android.com/guide/practices/page-sizes)). | targetSdk 36 spĺňa. Lint hlási `OldTargetApi`, teda existuje novšie API (informatívne). 16 KB sa v tomto audite nespúšťal. | `build.gradle.kts:27` | Spustiť `scripts/check-16kb.sh` na release AAB. versionCode porovnať s Console. | Čiastočne VERIFIED |
| A10 | Store listing | Podklady sú v `docs/play-store/`. Rozmery sa nekontrolovali. | — | Overiť pred uploadom. | NOT VERIFIED |
| A11 | Financial features declaration, povinná pre každú appku ([13849271](https://support.google.com/googleplay/android-developer/answer/13849271)) | Appka eviduje doklady, nejde o finančnú službu. | — | V Console zvoliť „My app doesn't provide any financial features“. | Vyplní vlastník |
| A12 | Deklarácia trader/non-trader (EEA/UK) ([17594752](https://support.google.com/googleplay/android-developer/answer/17594752)) | Appka predáva predplatné, takže pravdepodobne trader. Zdroje uvádzajú rôzne termíny (november 2026 vs. 1. 2. 2027). Pre trader sa adresa a telefón zobrazia verejne. | — | Rozhodne vlastník. | Vyplní vlastník |
| A13 | Zavádzajúce tvrdenia | Appka sa neprezentuje ako daňové poradenstvo. Chýba disclaimer „nie je účtovné ani daňové poradenstvo“. | — | P2: doplniť do popisu v obchode a do Nastavení. | NOT VERIFIED (listing) |
| A14 | GDPR | Firestore lokalita, retencia `billingTokens`, archív snímok. | — | Otázky pre vlastníka nižšie. | — |

## B. Funkčná logika

| Tok | Stav | Poznámka |
|---|---|---|
| Prihlásenie cez Credential Manager (`GetSignInWithGoogleOption`) | NOT VERIFIED ručne | V tejto session to po registrácii App Check debug tokenu fungovalo (logcat bez chýb po 16:21). |
| Hosť iba v debug | VERIFIED (kód) | Dvojitá brána: v UI aj v repozitári. |
| Firestore sync a App Check | Debug VERIFIED, release NOT VERIFIED | F-05 |
| Sken: AI a lokálne OCR | VERIFIED (kód) | Varovania sú prítomné. Rezervácia kreditu je pokrytá testami. |
| Výmaz účtu | Nález | F-04 |
| Billing | VERIFIED (kód a backend) | `functions/src/verifier.ts` viaže token na `ownerUid`. Pri zmene vlastníka zamietne (`:210`, `:280`). |
| Celý test suite | Posledný beh zelený | Pri preťažení PC padá `FirestoreQueryIsolationTest` (F-12). |

## C. UI/UX

Matica obrazovka × podmienka (font 1,3 a 2,0, density 720, na šírku, klávesnica) je **BLOCKED**. Telefón bol zamknutý (`mDreamingLockscreen=true`) a audit ho podľa pravidiel neodomyká. Nastavenia telefónu sa nemenili.

Overené staticky a zo skorších screenshotov:
- Balíky kreditov: opravené a overené screenshotom (commit 91c0b2b).
- Nastavenia: `contentPadding = PaddingValues(vertical = 16.dp)`. FAB s výškou okolo 56 dp pravdepodobne prekryje posledné položky vrátane „Vymazať účet“ (F-08).
- Scan: spodný odstup 32 dp (F-09).
- Kontrast: OK okrem okrajov (F-13).

## Nálezy

| ID | Oblasť | Priorita | Názov | Dôkaz | Návrh opravy | Súbory | Rozsah | Overenie po oprave | Rozhodnutie vlastníka? |
|---|---|---|---|---|---|---|---|---|---|
| F-01 | Play | P0 | Starý balík `sk.bizagent` na verejných stránkach | `policy/live-*.html` | Nahradiť `com.vorkei.bleskovafaktura` v `docs/*.html` a znova publikovať GitHub Pages | `docs/privacy-policy.html`, `docs/account-deletion.html` | S | `curl` a grep | Áno (publish) |
| F-02 | Play/GDPR | P0 | Neúplné zásady (identita, sídlo, účinnosť, prenosy, deti) | `policy/live-privacy.html` | Doplniť od vlastníka, `OWNER INPUT REQUIRED` odstrániť z repa | `docs/privacy-policy.html` | S | grep a revízia | Áno (právne údaje) |
| F-03 | Play | P0* | Chýba nahlásenie výstupu AI v appke | grep | Tlačidlo „Nahlásiť nesprávny výsledok AI“ na výsledku skenu (mailto alebo Firestore). *P0, ak sa politika vzťahuje. | `ScanScreen.kt` | S–M | UI test | Áno (rozsah politiky) |
| F-04 | Logika | P0 | `deleteAccount` vráti úspech bez výmazu cloudu, keď `isFirebaseReady` je false alebo auth uid nesedí s cieľovým uid | `InvoiceRepository.kt:683-707` | Pre ne-demo uid bez dostupného cloudu vrátiť chybu. Netvrdiť úspech. | `InvoiceRepository.kt` + test | S | Unit test s nedostupným Firebase | Nie |
| F-05 | Logika | P1 | Release App Check: odtlačok `33:80:b6…` v Play Integrity nie je potvrdený ako app-signing kľúč | — | Porovnať s Play Console → App signing | — | S | Interný test track | Áno |
| F-06 | Play | P1 | Chýba text o automatickom obnovení, období a zrušení predplatného | grep | Pod cenu Premium doplniť text | `PricingScreen.kt` | S | Screenshot | Nie |
| F-07 | Logika | P1 | Pevné `fallbackPrice` sa zobrazí ako skutočná cena, keď katalóg z Play nie je načítaný | `PricingScreen.kt:227,356-378` | Zobraziť „Cena sa načítava“ a nákup nepovoliť | `PricingScreen.kt` | S | Compose test | Nie |
| F-08 | UI | P1 | Nastavenia nemajú spodný odstup pod FAB | `SettingsScreen.kt:147` | `PaddingValues(top = 16.dp, bottom = 96.dp)` | `SettingsScreen.kt` | S | Screenshot | Nie |
| F-09 | UI | P1 | Scan má spodný odstup iba 32 dp | `ScanScreen.kt:904` | 96 dp | `ScanScreen.kt` | S | Screenshot | Nie |
| F-10 | UI | P1 | Zastaraný text „Bleskový Sken“ | `DashboardScreen.kt:774`, `DashboardSummaryComponents.kt:400` | „tlačidlo s fotoaparátom vpravo dole“ | 2 súbory | S | grep | Nie |
| F-11 | Data safety | P2 | Nepoužívané oprávnenia z knižníc (biometric, firebase-iid) | `logs/release-perms.txt` | Odstrániť závislosti alebo `tools:node="remove"`. Inak ich uviesť v Data safety. | `build.gradle.kts`, manifest | S | Zlúčený manifest | Nie |
| F-12 | Testy | P2 | `FirestoreQueryIsolationTest` nestabilný pri záťaži, zmena `INIT_TIMEOUT_MS` v b2e3a3b nepomohla | log z 15. 12. | Revert alebo ponechať | test | S | Suite | Áno |
| F-13 | UI | P2 | Kontrast okraja 1,70:1 | `logs/contrast.txt` | Tmavší `BentoBorder` (napr. `#79747E`) | `Color.kt` | S | Výpočet | Nie |
| F-14 | Lint | P2 | 24× GradleDependency, 13× NewerVersionAvailable, 5× IconLauncherShape | `logs/lint-summary.txt` | Aktualizovať v samostatnej vetve | `libs.versions.toml` | M | lint | Nie |
| F-15 | Play | P2 | Chýba disclaimer „nie je daňové poradenstvo“ | — | Doplniť do popisu a Nastavení | listing | S | — | Nie |

## Kontrolný zoznam pre Play Console (vyplní vlastník)

- Privacy policy URL: po F-01 a F-02.
- App access: testovací Google účet a postup.
- Ads: Nie.
- Content rating: dotazník (utility, bez UGC).
- Target audience: 18+.
- Data safety: Auth (e-mail, meno, UID), doklady a fotky (posielané AI, neukladané), nákupy. Šifrované pri prenose. Výmaz možný (URL `account-deletion.html`).
- Financial features: „žiadne finančné funkcie“.
- Government, News, Health: Nie.
- Trader status: rozhodnutie vlastníka.
- AI-generated content (store assets): deklarovať, ak sú screenshoty alebo grafika generované AI.
- Testeri 12 × 14 dní: iba pri osobnom účte založenom po 13. 11. 2023.

## Rozhodnutia pre vlastníka

1. Právne údaje do zásad: meno alebo firma, IČO, sídlo, dátum účinnosti.
2. Trader vs. non-trader.
3. Rozsah AI politiky, teda či pridať nahlásenie (odporúčam pridať, je to lacné).
4. Retencia faktúr a `billingTokens` po výmaze účtu.
5. Play Integrity certifikát (`33:80:b6…`) vs. app-signing kľúč.
6. versionCode 2 vs. verzie už nahrané v Console.
7. Revert `INIT_TIMEOUT_MS`.
8. Biele pozadie a tmavý režim: samostatná úloha po oprave P0/P1.

## Overenie

| Príkaz | Výsledok |
|---|---|
| preflight (`git status`, `uptime`, `adb`) | OK. Load 0,53. APK na telefóne = build (`e167eff7…`). |
| `./gradlew :app:lintDebug :app:processReleaseMainManifest` | EXIT 0, 4 min 40 s |
| `curl` privacy, account-deletion | 200 a 200 (`index.html` 404) |
| kontrast (Python) | `logs/contrast.txt` |

BLOCKED: UI matica a logcat (telefón zamknutý), release build a podpis (tajomstvá), 16 KB na release AAB.

NOT VERIFIED: Play Console stav, rozsah AI politiky, store listing, release App Check.
