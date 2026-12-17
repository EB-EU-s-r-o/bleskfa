# Release report — Blesková Faktúra 1.1 (2)

Dátum: 2026-12-16, doplnené 2026-12-17 (večer) · worktree `kepler/prepare-google-play-launch`, HEAD `91c0b2b` + necommitnuté zmeny.
Stroj počas behov silne zaťažený (load average 14–22, ~1 GB voľnej RAM) — ovplyvnilo časové limity.
Úlohy a ďalší postup: [MASTER_RELEASE_BACKLOG.md](MASTER_RELEASE_BACKLOG.md).

| Kontrola | Stav | Dôkaz |
|---|---|---|
| Firebase project | PASS | `release.sh --audit`: `firebase.json`, `google-services.json` (`gen-lang-client-0115180408`, app `…:8191ba13…` = `com.vorkei…`), Worker `wrangler.jsonc` — rovnaký projekt a DB; `firebase functions:list` → `[]` |
| Android application ID | PASS | `com.vorkei.bleskovafaktura`, 1.1 (2), targetSdk 36; legacy `sk.bizagent…` v Gradle chýba (`--audit`) |
| Backend tests | PASS | `pnpm --dir functions test` 22/22; Worker `tsc --noEmit` OK, `jwt.test.ts` 4/4 |
| Firestore rules | PASS | emulátor `demo-no-project`: `firestore.test.js` 16/16 (93 s), Worker integrácia 6/6 — 2. beh; 1. beh zlyhal na 120 s timeout pri záťaži |
| Android unit tests | **NOT REPRODUCED (FAIL 2×)** | 2026-12-17 večer: `./gradlew :app:testDebugUnitTest` bez emulátora → `Timeout has been exceeded` po 34 min (69 testov, 1 zlyhal, 1 preskočený); s lokálnym emulátorom (Firestore 8085, Auth 9099) → `Timeout has been exceeded` po 21 min 12 s; príčina nenájdená. Predchádzajúci výsledok (08:41 UTC): `firebase emulators:exec --only firestore,auth --project demo-no-project` → `./gradlew :app:testDebugUnitTest` (JBR JDK) — **273/273 PASS, 0 fail, 0 skip**, `BUILD SUCCESSFUL in 8m 57s`, všetky XML výsledky z tohto behu. Predošlý beh bez emulátora: 255/273 (18× emulátor nedostupný) |
| UI testy zmenených obrazoviek | PASS | 2026-12-17: `DashboardScreenTest` 16/16, `PricingScreenTest` 14/14, `SettingsScreenTest` 10/10 (0 fail, 0 skip) |
| Debug APK na zariadení | PASS (manuálne) | 2026-12-17 21:37: `assembleDebug` exit 0, `adb install -r` Success na SM-G950F; Domov, Kredity a Nastavenia bez „Predplatné“, Pricing bez Premium; ceny balíkov „Cena sa načítava…“ (debug build, nie z Play) |
| Cielené testy C1/B-09/C4 | PASS | 2026-12-17 06:54, JBR JDK: `ReleaseScopeFlagsTest` 6/6, `PricingScreenTest` 14/14, `InvoiceViewModelScanTest` 21/21, `PlayBillingManagerTest` 9/9, `SettingsScreenTest` 10/10 (60/60). Nie je náhrada za celý beh |
| Android lint | PASS | 2026-12-17 11:01 `:app:lintDebug` (nový beh): 0 errors, 61 warnings, 1 hint; `:app:lintRelease` + `:app:compileReleaseKotlin`: BUILD SUCCESSFUL, 0 errors, 60 warnings, 1 hint |
| Lokálna náhrada CI (`android-ci.yml`) | PASS | commit `166658d`, 2026-12-17: `emulators:exec` → rules 16/16, `assembleDebug`, `testDebugUnitTest` 273/273 (UP-TO-DATE z behu 08:41, rovnaké vstupy), `lintDebug`; 2. krok `compileReleaseKotlin lintRelease` PASS. GitHub Actions na vetve skončili po 0 s (workflow issue) — CI na GitHube NOT VERIFIED |
| Release R8 | PASS | `./gradlew :app:minifyReleaseWithR8 -Pblesk.backendBaseUrl=https://bleskova-faktura-api.youh4ck3dme.workers.dev` → `BUILD SUCCESSFUL in 1h 5m 50s`, EXIT 0, bez R8 chýb (2026-12-16 23:18). Runtime overenie release buildu (B-01, T-05) zostáva otvorené |
| Release AAB | BLOCKED | `release.sh --build` → `STATUS: BLOCKED: The local upload certificate is an unapproved candidate` (C2); `KEYSTORE_PATH`/heslá nenastavené |
| Signing verification | BLOCKED | bez AAB; `UPLOAD_CERT_APPROVED=false`, Play App Signing certifikát neznámy |
| SHA-256 | NOT VERIFIED | AAB neexistuje |
| release.sh nové režimy | PASS | `bash -n` OK; `--audit` exit 0; `--build` bez URL / bez schválenia → BLOCKED; `--deploy-functions` bez TTY → BLOCKED; `scripts/tests/test_release_tooling.sh` exit 0 |

Produkčné overenia z 2026-12-16 (mimo `release.sh`): Worker smoke 405/401/404; debug APK na Samsungu —
bonus `granted` (17:56 UTC), opätovná registrácia `already_granted_to_identity`, Firestore `credits 0` (PASS_10b).

**Release: NO-GO.** Lokálne kontroly nie sú publikovaná aplikácia.
