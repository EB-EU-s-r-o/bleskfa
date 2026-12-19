# Blesková Faktúra — pracovný prehľad pre Claude

Tento súbor je vstupný kontext pre prácu na aplikácii. Pred zmenami vždy over
aktuálny stav repozitára; nižšie uvedené cesty a výsledky sú snapshot z
14. 12. 2026 a artefakty sa môžu neskôr zmeniť.

## Hlavná cesta a identita

- Repo/worktree: `/home/vorkei/kepler/worktrees/BLESKFAKTURA-prepare-google-play-launch-e6d46f02`
- Branch pri poslednej kontrole: `kepler/prepare-google-play-launch`
- HEAD pri poslednej kontrole: `bee999faea9a8e94d149477c5ff60f852df0f373`
- Android `applicationId`: `com.vorkei.bleskovafaktura`
- `versionName`: `1.1`; `versionCode`: `2`
- Firebase project: `gen-lang-client-0115180408`

Pracovný strom obsahuje veľa existujúcich necommitnutých zmien. Pred úpravou
spusti `git status --short --untracked-files=all`, skontroluj dotknuté diffy a
zmeny zachovaj. Nepoužívaj `git reset`, `git clean`, `git checkout` na
vracanie súborov ani stash bez výslovného súhlasu. Nič nestageuj, necommituj
ani nepushuj bez požiadania.

## APK a release artefakty

- Debug APK:
  `app/build/outputs/apk/debug/app-debug.apk`
  - pri poslednej kontrole existoval, 71,126,954 B
  - SHA-256: `40f46428409a25752919625eb8eeb0af1bfd17badf398e9f8a9ab90195df5196`
- Instrumentačný test APK:
  `app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk`
- Existujúci release AAB:
  `app/build/outputs/bundle/release/app-release.aab`
  - SHA-256: `77e75e21ace497f07e729c0ee970b998a63b1469bf217533217c328e3bf95771`
  - tento AAB sa iba kontroloval; pri poslednej práci sa nový release AAB
    nevytváral.
- Release APK:
  `app/build/outputs/apk/release/app-release.apk` — pri poslednej kontrole
  **neexistoval**.

Debug build: `./gradlew :app:assembleDebug`. Pred odovzdaním APK over, že
časová pečiatka a SHA-256 patria práve novému buildu. Debug APK nie je dôkaz
release podpisu, Play distribúcie ani 16 KB kompatibility.

## Kde hľadať kód a konfiguráciu

- Android Gradle/varianty/podpisovanie: `app/build.gradle.kts`
- Manifest a oprávnenia: `app/src/main/AndroidManifest.xml`
- Android zdrojový kód: `app/src/main/java/`; UI a texty:
  `app/src/main/res/`
- Jednotná verzia Android Build Tools, Bundletool hash a povinné ABI:
  `gradle.properties`
- Release vstupné body a explicitné statusy:
  `release.sh`
- Android toolchain: `scripts/android-toolchain.sh`
- Porovnanie podpisového certifikátu: `scripts/release-signing-config.sh`
- 16 KB AAB/APK/ELF/Play-split kontroly: `scripts/check-16kb.sh`
- Firebase CLI wrapper: `scripts/firebase-cli.sh`
- Firestore pravidlá a emulator testy: `firestore.rules`, `firestore.test.js`,
  `firebase.json`
- Backend Functions: `functions/src/index.ts`,
  `functions/src/verifier.ts`; testy a závislosti:
  `functions/package.json`, `functions/pnpm-lock.yaml`
- CI: `.github/workflows/android-ci.yml` (neprivilegované testy),
  `.github/workflows/authorized-release.yml` (chránený manuálny release job)
- Stav a otvorené body: `docs/project-status.md`
- Lokálne build/test postupy: `docs/local-verification.md`
- Play a signing postupy: `docs/release-signing-and-smoke-test.md`
- Play deklarácie/právne texty: `docs/play-console-declarations.md`,
  `docs/privacy-policy.html`, `docs/account-deletion.html`

Lokálny `app/google-services.json` je citlivá/ignorovaná konfigurácia:
neukazuj jeho obsah, nekopíruj ho do Git-u ani do reportov. Je v ňom aktuálny
klient `com.vorkei.bleskovafaktura` aj legacy klient
`sk.bizagent.bleskovafaktura`; legacy nemaž bez potvrdenia vlastníka.

## Stav release gate pri poslednej kontrole

- `./release.sh check` môže skončiť exit 0 iba ako kontrola konfigurácie;
  správa `CONFIGURATION INSPECTION COMPLETE — RELEASE NOT APPROVED.` nie je
  schválenie vydania.
- `./release.sh release-check`, `./release.sh signing-check` a
  `./release.sh --dry-run` musia pri chýbajúcich predpokladoch zlyhať
  nenulovým kódom.
- Upload keystore súbor bol lokálne prítomný, ale jeho heslo nebolo dostupné;
  certifikát upload kľúča sa preto neoveril. Nevytváraj náhradný kľúč.
- `UPLOAD_CERT_APPROVED=false`; Play App Signing SHA-1/SHA-256 chýbajú.
- Android Build Tools `36.0.0` neboli dostupné. 16 KB checker skončil
  **exit 2 / NOT VERIFIED**: chýbal release APK, `zipalign`, `apksigner` aj
  podpísané Play-generated split APKs. Lokálne Bundletool splits nie sú
  náhradou Play výstupu.
- Existujúci AAB Bundletool validoval; inventár obsahoval 258 lokálnych APK
  variantov/štyri ABI. Kontrolované 64-bitové ELF `PT_LOAD` segmenty mali
  alignment `0x4000`; ZIP alignment release/Play APKs ostáva NOT VERIFIED.
- Firebase lokálny súbor nepreukazuje aktuálny stav Firebase Console ani
  OAuth fingerprinty. Google Play, živá Firebase a reviewer nastavenia
  neboli overené.

## Užitočné bezpečné kontroly

- Backend unit/build testy: `pnpm --dir functions test`
- Firestore/Auth emulator a Android testy: `./release.sh android`
  (používa demo projekt; neprepínaj na produkčný projekt)
- Release konfigurácia: `./release.sh check`
- Prísny release gate: `./release.sh release-check`
- Pred uvoľnením vždy spusti shell regresie cez `bash`:
  `bash scripts/tests/test_release_tooling.sh`,
  `bash scripts/tests/test_wave2c.sh`,
  `bash scripts/tests/test_wave2ea.sh`

## Bezpečnostné a pracovné hranice

- Nemeň `applicationId` ani produkčné nastavenia bez výslovného súhlasu.
- Nevytváraj kľúče; nevypisuj heslá, tokeny ani obsah `google-services.json`.
- Bez súhlasu nič nenahrávaj do Google Play, nenasadzuj Firebase/backend ani
  neupravuj produkčné dáta.
- Chýbajúci dôkaz označ **NOT VERIFIED**, nikdy PASS. Oddeľuj upload
  certifikát od Google Play App Signing certifikátu.
- Pred zmenou si prečítaj aktuálny diff a pridaj iba úzko súvisiace opravy.
