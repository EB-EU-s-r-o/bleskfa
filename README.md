# Blesková Faktúra

Android aplikácia pre slovenských živnostníkov: odfotenie alebo import dokladu,
AI extrakcia účtovných údajov, kontrola a uloženie dokladu, prehľad a PDF export.
Rozhranie používa Kotlin a Jetpack Compose; dáta spracúva lokálne cez Room alebo
po prihlásení cez Firebase.

## Stav vydania (2026-12-17)

Release na Google Play: **NO-GO**, readiness 61,7 %, 10 z 71 úloh hotových. Jediný zdroj pravdy je
[MASTER_RELEASE_BACKLOG.md](MASTER_RELEASE_BACKLOG.md); ručné kroky v Play Console sú v
[PLAY_CONSOLE_RUNBOOK.md](PLAY_CONSOLE_RUNBOOK.md), zadanie pre agenta s prehliadačom v
[PLAY_CONSOLE_MASTER_PROMPT.md](PLAY_CONSOLE_MASTER_PROMPT.md). Prvé vydanie je bez predplatného
(iba spotrebné kredity 10 / 50 / 100), backend je Cloudflare Worker.

## Kde začať

- [MASTER_RELEASE_BACKLOG.md](MASTER_RELEASE_BACKLOG.md) — úlohy, brány G1–G5, dôkazy a skóre.
- [RELEASE_REPORT.md](RELEASE_REPORT.md) — výsledky kontrol s dátumom, [RELEASE_GUIDE.md](RELEASE_GUIDE.md) — príkazy `release.sh`.
- [Historický stav a blokery](docs/project-status.md) — staršie dôkazy; aktuálny stav je v backlogu.
- [Architektúra a dátové toky](docs/architecture.md).
- [Lokálne zostavenie a testy](docs/local-verification.md).
- [Firebase, App Check a diagnostika](docs/firebase-and-troubleshooting.md).
- [Podpisovanie a release smoke test](docs/release-signing-and-smoke-test.md).
- [Backend overovania nákupov](functions/README.md).
- [Podklady pre Play Console](docs/play-console-declarations.md), [ochrana súkromia](docs/privacy-policy.html) a [vymazanie účtu](docs/account-deletion.html).

## Pokračovanie na inom počítači

1. `git clone https://github.com/EB-EU-s-r-o/bleskfa.git` (alebo pôvodné `youh4ck3dme/BLESKFAKTURA`), vetva `main`.
2. Nainštaluj JDK 21, Node.js 22, pnpm 12.15.0, Android SDK 36.1; `JAVA_HOME` nasmeruj na JDK 21
   (na vývojovom stroji `/home/vorkei/android-studio-install/jbr`).
3. **Do repozitára nepatria, musíš si ich zabezpečiť sám:** `app/google-services.json` (stiahni z Firebase Console,
   projekt `gen-lang-client-0115180408`, Android app `com.vorkei.bleskovafaktura`), upload keystore (`~/.secrets/apk/`,
   heslá zadáva iba Erik), `local.properties`, `.env`.
4. Unit testy bežia pod emulátormi: `firebase emulators:exec --only firestore,auth --project demo-no-project "./gradlew :app:testDebugUnitTest"`.
   Dnes (2026-12-17) plný beh zlyhal na timeout, viď B-02 v backlogu.
5. Debug APK na zariadenie: `./gradlew --offline :app:assembleDebug`, potom `adb install -r app/build/outputs/apk/debug/app-debug.apk`.
6. Pred každou prácou prečítaj [CLAUDE.md](CLAUDE.md) a backlog. Bez súhlasu Erika žiadny deploy, merge, upload do Play ani zmena podpisových kľúčov.

## Identita aplikácie

Zdrojom týchto hodnôt je [app/build.gradle.kts](app/build.gradle.kts);
nejde o potvrdenie stavu v Play Console.

| Parameter | Hodnota v kóde |
| --- | --- |
| `applicationId` | `com.vorkei.bleskovafaktura` |
| Android namespace | `com.example` |
| `versionName` / `versionCode` | `1.1` / `2` |
| `minSdk` / `targetSdk` / `compileSdk` | `24` / `36` / `36.1` |
| Release optimalizácia | R8 minifikácia aj zmenšovanie zdrojov zapnuté |

## Režimy aplikácie

| Režim | Čo možno overovať |
| --- | --- |
| Debug bez Firebase konfigurácie, napríklad PR artefakt z CI | Lokálne demo, Room a výslovne zvolené lokálne OCR so zabaleným modelom. Živý cloudový AI sken ani Google prihlásenie nie sú nakonfigurované. |
| Debug s lokálnym `google-services.json` | Živé Firebase volania po správnej konfigurácii a súkromnej registrácii App Check pre danú inštaláciu. Demo kredity zostávajú lokálne. |
| Release | Play Integrity a pôvodná podpisová identita; demo prihlásenie je zablokované. Play nákupy potrebujú samostatne overený backend a distribúciu. |

V skeneri možno výslovne zapnúť **Lokálne OCR · bez kreditu**. Model sa dodáva v APK;
rozpoznanie fotografie nevyžaduje cloudové AI ani prvotné stiahnutie modelu.
Výsledky sú návrhy na kontrolu, chýbajúca DPH sa nedopĺňa odhadom.
Cloudový účet môže uložené údaje ďalej synchronizovať; demo ich ukladá lokálne.
Limity, diagnostické metriky SDK a hranice testov sú v [architektúre](docs/architecture.md#lokalne-ocr).

Cloudový AI skener používa Firebase AI Logic, model `gemini-3.5-flash-lite`, MINIMAL thinking,
limit 4096 výstupných tokenov a aplikačný deadline 60 sekúnd. Zdrojom je
[InvoiceAiService.kt](app/src/main/java/com/example/data/InvoiceAiService.kt);
aplikácia nemá automatický prechod na iný model. Vlastný Gemini API kľúč v
`BuildConfig` nie je súčasťou tohto toku.

## Rýchle lokálne overenie

Použi JDK 21, Node.js 22, pnpm 12.15.0, Android SDK 36.1 a repozitárový
Gradle wrapper 9.3.1. Presný postup vrátane Firebase emulátorov je v
[lokálnom návode](docs/local-verification.md). Testy repozitára používajú
`demo-no-project`, nepotrebujú Android AVD a nesmú pristupovať do živého projektu.

[CI workflow](.github/workflows/android-ci.yml) zostavuje debug APK, spúšťa
backend aj Android testy a lint. PR zostavenia nedostávajú živú Firebase
konfiguráciu. Zelené CI preto samo nepotvrdzuje úspešný živý sken ani pripravené
vydanie v Google Play.

## Prevádzkové hranice

Platí rozhodnutie **0 €: platený billing neaktivovať**. Lokálne overovanie
nenasadzuje Functions, Firestore rules ani aplikáciu do Play. Dostupnosť živých
AI volaní závisí od konfigurácie a aktuálnych kvót; nejde o prísľub neobmedzenej
bezplatnej prevádzky. Podrobnosti a neoverené časti patria do
[aktuálneho stavu](docs/project-status.md).

Do Git nepatria `google-services.json`, App Check tajomstvá, prihlasovacie údaje,
keystores, APK/AAB ani súkromné doklady a logy. Pri údržbe zachovaj rozpracované
používateľské zmeny a do commitu vyber iba skontrolované súbory.

## Vydanie z organizácie EB-EU s. r. o.

Kanonický repozitár je [EB-EU-s-r-o/bleskfa](https://github.com/EB-EU-s-r-o/bleskfa).
Prevádzkovateľ podľa [zásad ochrany osobných údajov](docs/privacy-policy.html) je
EB-EU s. r. o., kontakt support@vorkei.com. Identita aplikácie je
`com.vorkei.bleskovafaktura` (v Play Console účtu EB-EU s. r. o. ako Draft,
Play App Signing aktívny, bez nahraného bundlu; kontrola 18. 12. 2026).
Historické ID `sk.bizagent.bleskovafaktura` sa nepoužíva a nie je cieľom vydania.
Stav jednotlivých krokov nižšie nie je potvrdením živej konzoly.

| Krok | Postup | Stav |
| --- | --- | --- |
| GitHub Actions | Odomknúť fakturáciu organizácie a znova spustiť CI na `main`. | NOT VERIFIED |
| Actions secrets | V Settings → Secrets and variables → Actions pridať `GOOGLE_SERVICES_JSON`, `UPLOAD_KEYSTORE_BASE64`, `STORE_PASSWORD`, `KEY_PASSWORD`. Hodnoty nepatria do Gitu ani chatu. | NOT VERIFIED |
| Právne stránky | Vetva `gh-pages` obsahuje iba `privacy-policy.html` a `account-deletion.html`. Settings → Pages → Deploy from a branch → `gh-pages` / `/ (root)`. Pri zmene súborov v `docs/` ich skopírovať do `gh-pages`. | NOT VERIFIED |
| Play Console | Balík `com.vorkei.bleskovafaktura` existuje ako Draft. Upload certifikát zatiaľ nie je registrovaný: určí ho prvý nahraný AAB, preto ho podpíš schváleným kľúčom z [`scripts/release-signing-config.sh`](scripts/release-signing-config.sh). Play App Signing SHA-256 `83:02:0B:E7:…:37:AE`, SHA-1 doplniť z konzoly. | PARTIAL |
| Play údaje | Cieľová doména právnych stránok je `https://eb-eu-s-r-o.github.io/bleskfa/`. `privacy_policy_url` v aplikácii a URL v Play Console (App content) zatiaľ ukazujú na `youh4ck3dme.github.io/BLESKFAKTURA`; prepnúť až po publikovaní schválených stránok na `gh-pages`. | OPEN |
| Backend nákupov | Release volá Cloudflare Worker [`cloudflare-worker/`](cloudflare-worker/) (`/verifyPlayPurchase`, `/claimStarterCredits`, `/rtdn`); Firebase Functions nie sú závislosťou a Blaze nie je potrebný. RTDN vyžaduje `RTDN_SERVICE_ACCOUNT_EMAIL` a Pub/Sub push subscription. | NOT VERIFIED |
| Licencia | Repozitár je verejný bez licencie; zvolí vlastník. | OPEN |

### Vzor eFaktúry 2027

Na domovskej obrazovke zvoľte **eFaktúra 2027 · Pozrieť vzor**. Prehľad zobrazuje údaje z priloženého XML. Tlačidlom **Zobraziť XML** otvoríte celý pôvodný doklad aj bez pripojenia. Ide o všeobecný ilustračný príklad OpenPeppol s pôvodnými dátumami a sadzbami. Ukážka slúži na prezeranie a neodosiela doklady.

Zdroj súboru: [OpenPeppol BIS Billing 3.0, Example files](https://docs.peppol.eu/poacc/billing/3.0/files/BIS-Billing3-Examples.zip), `rules/examples/base-example.xml`.
