# Release & Google Play Readiness Audit — Blesková Faktúra

Dátum: 2026-12-16 · Audítovaný strom: worktree `kepler/prepare-google-play-launch`
(HEAD `91c0b2b` + necommitnuté zmeny) · release kandidát `com.vorkei.bleskovafaktura` 1.1 (2).
Audit je read-only voči produkcii. Skóre vychádza z kódu, dokumentov a lokálnych testov;
stav v Play Console a Firebase Console je overený len tam, kde je to výslovne uvedené.

## 1. Rozpor application ID

| Zdroj | Application ID | Stav |
|---|---|---|
| `main` (`bee999f`, aj `/home/vorkei/MCP-ForenzX/repos/BLESKFAKTURA`) | `sk.bizagent.bleskovafaktura` | legacy |
| tento worktree, `app/build.gradle.kts:31` | `com.vorkei.bleskovafaktura` | release kandidát (rozhodnutie vlastníka 12. 12. 2026) |
| `functions/src/verifier.ts` `EXPECTED_PACKAGE_NAME` | `com.vorkei.bleskovafaktura` | zhoda |
| `app/google-services.json` | obe aplikácie: `…:8191ba13…` = `com.vorkei…`, `…:45325d3d…` = `sk.bizagent…` | zhoda, release používa `com.vorkei` |
| Play Console | aplikácia *Blesková Faktúra* existuje; Play API pre `com.vorkei…` vracia 404 | balík ešte nie je viazaný (žiadny upload) |

**Rozhodnutie:** release ide z `com.vorkei.bleskovafaktura`. Vetva `main` je stále legacy —
pred releasom treba zmeny z tohto worktree commitnúť a zlúčiť (so súhlasom vlastníka).
Audit zadaný pre `/home/vorkei/MCP-ForenzX/repos/BLESKFAKTURA` (`main`, `sk.bizagent…`)
by hodnotil neaktuálny kód; preto je audítovaný release kandidát.

## 2. Databáza (`DB_ID`)

Named DB `ai-studio-android-bleskovf-056698ab-4e20-4c12-b4ec-52ee9d53a81d` sa reálne používa v:
`firebase.json` (rules), `firebase_applet_config.xml` → `FirebaseFirestore.getInstance(databaseId)`,
`functions/src/verifier.ts`, `cloudflare-worker/wrangler.jsonc`, Android emulator testy.
Overené aj živo: Worker zapísal kredity do tejto DB (test 2026-12-16 17:56 UTC).

## 3. Kritické nálezy

| # | Nález | Dopad | Návrh |
|---|---|---|---|
| C1 | Release build bez `-Pblesk.backendBaseUrl` volá Firebase Functions, ktoré nie sú nasadené | bonus aj overenie nákupov v release nefungujú | `--build` teraz URL vyžaduje; trvalo nastaviť v CI/`gradle.properties` |
| C2 | Upload certifikát `UPLOAD_CERT_APPROVED=false`, Play App Signing certifikát neznámy | podpísaný AAB sa nedá schváliť | vlastník overí SHA-256 v Play Console |
| C3 | App Check: Android app *Not registered* (Play Integrity) | release dostane od Workera 401 na bonus aj nákupy | registrovať Play Integrity po prvom uploade |
| C4 | Výmaz účtu: Firestore sa zmaže, `FirebaseUser.delete()` padá na `RecentLoginRequired` (log 2026-12-16 19:02) | Auth účet zostane — v rozpore s požiadavkou Play na výmaz | pred výmazom re-autentifikácia Google |
| C5 | Žiadne reálne screenshoty telefónu (9:16) | listing nejde odoslať | nasnímať 2–8 z release buildu |
| C6 | Privacy policy je verejná, ale označená ako „návrh“ a nespomína Cloudflare ani hash Google identity | Data Safety / privacy nesúlad | doplniť spracovateľov a retenciu `starterGrants` |

## 4. Google Play Readiness — skóre

Každá podkategória má rovnakú váhu v rámci svojej oblasti.

### 4.1 Technický build, podpis a manifest — váha 25 % → **60 %**

| Podkategória | % | Dôkaz |
|---|---|---|
| applicationId / version / SDK | 100 | `com.vorkei…`, 1.1 (2), minSdk 24, targetSdk 36 (≥ 35) |
| Podpis a podpísaný AAB | 20 | keystore existuje (`~/.secrets/apk/*.jks`), certifikát neschválený, AAB nepodpísaný |
| R8 / ProGuard | 80 | `isMinifyEnabled`, `isShrinkResources`, pravidlá pre Billing/Functions; release kompilácia viď report |
| Manifest | 100 | INTERNET, CAMERA (`required=false`), FileProvider `exported=false` + `file_paths.xml`, iba launcher activity exported, žiadne deep linky, `allowBackup=false` |
| Konfigurácia backendu v release | 0 | C1 |

### 4.2 Store listing — váha 15 % → **80 %**

| Podkategória | % | Dôkaz |
|---|---|---|
| Názov (≤ 30) | 100 | „Blesková Faktúra“ — 16 znakov |
| Krátky popis (≤ 80) | 100 | 60 znakov (`docs/google-play-launch.html`) |
| Dlhý popis (≤ 4000) | 80 | 610 znakov, koncept; treba doplniť platené funkcie |
| Kategória | 50 | nezvolená v dokumentoch (návrh: *Business*) |
| Kontakt / web podpory | 70 | `support@vorkei.com`; web podpory nie je určený |

### 4.3 Vizuálne podklady — váha 20 % → **75 %**

| Podkategória | % | Dôkaz |
|---|---|---|
| Ikona 512 × 512 | 100 | `docs/play-store/app-icon.png` (512 × 512) |
| Adaptívna ikona | 100 | `mipmap-anydpi-v26` s vlastným foreground/monochrome, nie default |
| Feature graphic 1024 × 500 | 100 | `docs/play-store/feature-graphic.png` |
| Screenshoty telefónu | 0 | chýbajú; `demo-doklad.png` 1080 × 1440 (3:4) nespĺňa 9:16 |

### 4.4 Právne, Privacy, Data Safety — váha 20 % → **55 %**

| Podkategória | % | Dôkaz |
|---|---|---|
| Privacy Policy URL | 60 | `https://youh4ck3dme.github.io/BLESKFAKTURA/privacy-policy.html` → 200, ale „návrh“, C6 |
| Data Safety podklad | 60 | `docs/play-console-declarations.md` — Auth, doklady, foto → Firebase AI, nákupy; chýba Cloudflare + hash identity |
| Výmaz v aplikácii | 50 | `InvoiceRepository.deleteAccount` maže lokál + Firestore; Auth zlyháva (C4) |
| Výmaz cez web | 50 | `account-deletion.html` → 200, proces a lehota nepotvrdené prevádzkovateľom |

Zbierané dáta podľa kódu: Google účet (UID, e-mail, meno, foto URL), doklady a sumy,
fotografie dokladov (posielané do Firebase AI Logic), nákupy (purchase token na server),
App Check atestácia, SHA-256 hash Google ID (`starterGrants`, trvalý). Reklamy ani
analytics/crash SDK v závislostiach nie sú.

### 4.5 App Content — váha 10 % → **50 %**

| Podkategória | % | Dôkaz |
|---|---|---|
| App Access (recenzent) | 20 | release nemá demo prihlásenie; inštrukcie nepripravené |
| Content rating (IARC) | 40 | len zmienka v `docs/play-compliance-audit.md` |
| Target audience | 40 | len zmienka; dospelí podnikatelia |
| Ads | 100 | žiadne ads SDK → „bez reklám“ |
| Financial features / Billing | 50 | Play Billing (`blesk_premium_monthly`, `blesk_credits_10/50/100`), produkty v Console neoverené |

### 4.6 Release & testing — váha 10 % → **25 %**

| Podkategória | % | Dôkaz |
|---|---|---|
| Interné testovanie | 10 | žiadny AAB nahratý; debug E2E bonusu na Samsungu PASS |
| Uzavretý test / 12 × 14 dní | 50 | Play účet vedený na *EB-EU s. r. o.* → pravdepodobne organizácia, požiadavka sa netýka; neoverené |
| Produkcia | 0 | blokované C1–C6 |
| Release pipeline | 40 | `release.sh` s `--audit/--test/--build/--deploy-functions`; podpísaný build blokovaný C2 |

### 4.7 Celkom

| Oblasť | Váha | % | Príspevok |
|---|---|---|---|
| Technický build | 25 % | 60 | 15,0 |
| Store listing | 15 % | 80 | 12,0 |
| Vizuály | 20 % | 75 | 15,0 |
| Právne / Data Safety | 20 % | 55 | 11,0 |
| App Content | 10 % | 50 | 5,0 |
| Release & testing | 10 % | 25 | 2,5 |
| **Spolu** | 100 % | | **60,5 %** |

## 5. Navrhované zmeny (poradie)

1. C1: nastaviť `blesk.backendBaseUrl` pre release (CI secret/variable alebo `gradle.properties`).
2. C2: overiť upload certifikát v Play Console → `UPLOAD_CERT_APPROVED=true`.
3. C4: re-autentifikácia pred `FirebaseUser.delete()`.
4. Commit + merge release kandidáta do `main` (súhlas vlastníka).
5. Podpísaný AAB → interné testovanie → Play App Signing SHA-256 → C3 (Play Integrity).
6. C5 screenshoty, C6 privacy/Data Safety, App Access inštrukcie, IARC dotazník.
