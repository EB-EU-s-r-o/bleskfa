# Google Play: podklad deklarácií (release bez predplatného)

Stav 2026-12-17 pre `com.vorkei.bleskovafaktura` 1.1 (2). Podklad pre Erika, nie vyplnený formulár.
Vychádza z kódu a zlúčeného manifestu z buildu z 12. 12. (po novom builde zopakovať). Mapovanie na
kategórie Data safety je návrh a **NOT VERIFIED** voči aktuálnemu formuláru Play; pred odoslaním ho
Erik porovná s formulárom. Stav úloh je v `MASTER_RELEASE_BACKLOG.md` (A-04, A-05, A-06, A-07, A-08, A-11, P-04, P-05).

## Rozsah vydania

- Iba spotrebné balíky kreditov `blesk_credits_10`, `blesk_credits_50`, `blesk_credits_100`. Žiadne predplatné (G1), RTDN mimo rozsahu (G2).
- Backend: Cloudflare Worker, databáza Cloud Firestore. Aplikácia je 18+, bez reklám.

## Data safety: návrh odpovedí

Spoločné: údaje sa prenášajú šifrovane (TLS). Používateľ môže požiadať o výmaz (v aplikácii a cez webovú URL).
Účet sa vytvára cez Google. Nesplnené: Play Families (aplikácia je 18+).

| Kategória Play | Typ | Zbierané | Zdieľané | Povinné | Účel | Zdroj v kóde |
|---|---|---|---|---|---|---|
| Personal info | Email address | áno | nie | áno | App functionality, Account management | Firebase Auth (Google prihlásenie) |
| Personal info | Name | áno | nie | áno | Account management | Firebase Auth |
| Personal info | User IDs | áno | nie | áno | App functionality, Fraud prevention | `UID`, hash Google identity (`starterGrants`) |
| Financial info | Purchase history | áno | nie | nie | App functionality, Fraud prevention | `billingTokens` (hash tokenu, ID balíka) |
| Financial info | Other financial info | áno | nie | áno | App functionality | doklady: IČO, DIČ, sumy, DPH vo Firestore |
| Photos and videos | Photos | áno (iba pri AI extrakcii) | nie | nie | App functionality | snímka ide do Firebase AI Logic |
| Device or other IDs | Device or other IDs | áno | nie | áno | Fraud prevention, security | App Check (Play Integrity), Firebase inštalácia |
| App info and performance | Diagnostics | áno (SDK) | nie | áno | Analytics (diagnostika SDK) | ML Kit a Firebase SDK |

Poznámky na rozhodnutie Erika:
- „Zdieľané: nie“ platí iba ak Google a Cloudflare konajú ako spracovatelia podľa definície Play (prenos poskytovateľovi služby nie je zdieľanie). Over v aktuálnej definícii.
- Platobné údaje (karty) aplikácia nezískava: Payment info sa nedeklaruje.
- Poloha, kontakty, SMS, mikrofón, reklamný identifikátor: nepoužité (v zlúčenom manifeste nie je `AD_ID`).
- Zlúčený manifest obsahuje aj knižničné oprávnenia `USE_BIOMETRIC`, `USE_FINGERPRINT`, `WAKE_LOCK`, `ACCESS_NETWORK_STATE`, `READ_GSERVICES`, `c2dm RECEIVE`. Aplikácia ich vo vlastnom kóde nepoužíva (F-11 auditu, P2).
- Výmaz účtu: URL `https://youh4ck3dme.github.io/BLESKFAKTURA/account-deletion.html`, odkaz zadať až po zverejnení finálneho textu (P-07).

## Ostatné vyhlásenia

| Sekcia Console | Odpoveď | Poznámka |
|---|---|---|
| Ads | nie | žiadne ads SDK |
| Target audience | iba 18+ | nesmie osloviť deti; musí sedieť s IARC a Data safety |
| Content rating (IARC) | kategória nástroj; bez násilia, sexuálneho obsahu, hazardu, drog, UGC | e-mail a odpovede vyplní Erik |
| Financial features | žiadne finančné funkcie | evidencia dokladov, nie pôžičky, investície ani platby medzi ľuďmi |
| Government, News, Health, COVID | nie | |
| Advertising ID | nepoužíva | |
| Trader status | rozhodnutie Erika (firma ponúka platené nákupy) | kontakt sa v EÚ zobrazí verejne |

## App access: text pre recenzenta

Vložiť do Console po tom, čo Erik vytvorí testovací Google účet. Heslo zadáva iba Erik v Console, nie do repozitára.
Pred odoslaním overiť kroky na release builde z Play (T-05); názvy tlačidiel sa môžu líšiť.

```text
The app requires sign-in with a Google account; there is no guest mode in the release build.
Test account: [e-mail and password are entered by the owner in Play Console only]

1. Install and open the app. Tap the Google sign-in button on the first screen and choose the test account.
2. On first sign-in the account automatically receives 10 starter credits (visible on the dashboard).
3. Tap the camera button ("Skenovať") and photograph any printed receipt, or pick a photo from the gallery.
4. Review the extracted fields and save the document. Local OCR works offline and is free; AI extraction costs 1 credit.
5. Open "Doklady" to see saved documents; export a PDF report from the documents screen.
6. Credit packs (10, 50, 100) are one-time in-app purchases via Google Play Billing. There is no subscription.
7. Settings > "Vymazať účet a všetky dáta" starts account deletion (requires a sign-in newer than 4 minutes).
All steps take under 5 minutes. If Google asks for extra verification, use the verification-free test account provided.
```

Tip: testovací účet bez 2-krokového overenia, prihlásený raz na reálnom zariadení vopred, aby recenzenta nezastavila výzva Google.

## Oprávnenia a podpis

Manifest deklaruje `INTERNET` a `CAMERA` (nepovinný hardvér, runtime žiadosť); galéria cez Photo Picker. Upload a App signing
certifikát sú dva rôzne certifikáty; nevytvárať nový kľúč a nepotvrdzovať deklarácie automaticky. Postup:
`RELEASE_GUIDE.md`, `PLAY_CONSOLE_RUNBOOK.md`.

## Overenie Data safety voči kódu (2026-12-17, čítanie kódu, nie formulára Play)

Overené v `app/build.gradle.kts`, manifeste a `InvoiceRepository.kt` / `InvoiceAiService.kt`:

- Žiadna analytika ani crash reporting v závislostiach (nie je Firebase Analytics, Crashlytics ani Storage; `AD_ID` chýba).
- Dokument `users/{uid}` obsahuje len `userId`, `credits`, `isSubscribed`, súčty a časové značky; e-mail a meno uchováva Firebase Auth, nie Firestore.
- Snímky dokladov sa ukladajú len lokálne (`imageUrl` je lokálna cesta). Do cloudu odchádza len extrahované údaje a pri voliteľnej AI extrakcii snímka cez Firebase AI Logic.
- Platobné údaje aplikácia nezískava; nákup overuje Worker (`billingTokens`).
- Oprávnenia vo vlastnom manifeste: `INTERNET`, `CAMERA` (nepovinná).

Zostáva NEOVERENÉ: či ML Kit a Firebase SDK podľa Google definície zakladajú riadok „App info and performance / Diagnostics“ (v návrhu ponechané konzervatívne ako áno), a presné znenie otázok v aktuálnom formulári Data safety.
