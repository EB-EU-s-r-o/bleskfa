# Release guide — Blesková Faktúra

Postup od auditu po podpísaný AAB. Lokálny build **nie je** publikovaná aplikácia;
upload do Play Console, recenzia a produkčný deploy sú samostatné kroky so súhlasom vlastníka.

## Identita

| Položka | Hodnota |
|---|---|
| Firebase projekt | `gen-lang-client-0115180408` (číslo `356987646276`) |
| Firestore databáza | `ai-studio-android-bleskovf-056698ab-4e20-4c12-b4ec-52ee9d53a81d` (europe-west2) |
| Application ID (release) | `com.vorkei.bleskovafaktura` |
| Legacy application ID | `sk.bizagent.bleskovafaktura` — iba vetva `main` (`bee999f`), porovnávací build |
| Backend | Cloudflare Worker `https://bleskova-faktura-api.youh4ck3dme.workers.dev` |
| Firebase Functions (`europe-west1`) | v kóde, **nenasadené** (projekt je na pláne Spark) |

## Režimy `release.sh`

| Príkaz | Čo robí | Mení cloud? |
|---|---|---|
| `./release.sh --audit` | konfigurácia, application ID, Worker ↔ DB, `targetSdk ≥ 35` | nie |
| `./release.sh --test` | functions testy, Worker testy, rules + Worker v emulátore, Android testy + lint | nie |
| `./release.sh --build` | podpísaný AAB/APK, jarsigner/apksigner, 16 KB gate, SHA-256, `build/release-report.md` | nie |
| `./release.sh --deploy-functions` | produkčný deploy Firebase Functions (vyžaduje Blaze) | **áno** |

Pôvodné režimy (`check`, `--dry-run`, `release-check`, `signing-check`, `verify-artifacts`,
`backend`, `android`, `local`, `release-artifacts`, `aab`) zostávajú; používa ich CI.

## 1. Audit

```bash
BLESK_BACKEND_BASE_URL=https://bleskova-faktura-api.youh4ck3dme.workers.dev ./release.sh --audit
```

## 2. Testy

Potrebné: Node 22, pnpm, JDK 21+ (`JAVA_HOME`), Android SDK. Emulátory bežia v projekte
`demo-no-project`, nikdy nie v produkcii. Na pomalom stroji môže `test:rules` naraziť
na 120 s limit — vtedy zatvor náročné aplikácie a spusti znova.

```bash
JAVA_HOME=$HOME/android-studio-install/jbr ./release.sh --test
```

## 3. Podpísaný build

Predpoklady (inak skript zastaví so `STATUS: BLOCKED`):

1. V `scripts/release-signing-config.sh` je `UPLOAD_CERT_APPROVED="true"` — až keď vlastník
   overí, že SHA-256 upload certifikátu sa zhoduje s Play Console
   (*Test and release → App integrity → Upload key certificate*).
2. Vyplnené `PLAY_APP_SIGNING_CERT_SHA1/SHA256` a `PLAY_APP_SIGNING_CERT_APPROVED="true"`
   (*App integrity → App signing key certificate*; dostupné po prvom uploade).
3. Premenné prostredia nastavené lokálne, nikdy nie v repozitári:
   `KEYSTORE_PATH` (absolútna cesta, alias `upload`), `STORE_PASSWORD`, `KEY_PASSWORD`.
4. `BLESK_BACKEND_BASE_URL` — bez neho release volá nenasadené Firebase Functions.

```bash
export KEYSTORE_PATH=/absolutna/cesta/upload.jks   # heslá zadaj sám, nie do histórie shellu
BLESK_BACKEND_BASE_URL=https://bleskova-faktura-api.youh4ck3dme.workers.dev ./release.sh --build
```

Skript nikdy nevytvára nový kľúč. Výstup: `app/build/outputs/bundle/release/app-release.aab`
a `build/release-report.md` (SHA-256 AAB, SHA-256 podpisového certifikátu, commit).

## 4. Pred uploadom do Play Console

- App Check: zaregistrovať **Play Integrity** s SHA-256 *App signing key certificate*
  a prepojiť Play Integrity API s Cloud projektom. Bez toho Worker odmietne bonus aj nákupy.
- Firebase App Check **Enforce** pre Firestore/Auth nezapínať (Worker si App Check kontroluje sám).
- `firestore.rules` v produkcii musia zodpovedať repozitáru (nasadené 2026-12-16 17:46 UTC).
- Debug tokeny App Check po testoch zmazať.

## 5. Produkčné nasadenia (len so súhlasom)

| Čo | Príkaz |
|---|---|
| Cloudflare Worker | `cd cloudflare-worker && npx wrangler deploy` |
| Firestore rules | `bash scripts/firebase-cli.sh deploy --only firestore:rules --project gen-lang-client-0115180408` |
| Firebase Functions | `CONFIRM_PROJECT=gen-lang-client-0115180408 ./release.sh --deploy-functions` (Blaze) |

## 6. Po uploade

Interný test → smoke test na release builde (prihlásenie, bonus, sken, export PDF, výmaz účtu,
testovací nákup) → uzavretý test → produkcia. Požiadavka 12 testerov × 14 dní platí iba
pre osobný vývojársky účet založený po 13. 11. 2023.
