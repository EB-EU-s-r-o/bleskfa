# Podpisovanie a release smoke test

Toto je kontrolný postup, nie potvrdenie publikovaného vydania. Aktuálne platí
**0 €: neaktivovať platený billing ani nenasadzovať backend. Interný Play test
možno pripraviť po overení podpisu a účtu; produkčné vydanie sa týmto postupom
nepotvrdzuje.** Stav konkrétnych overení a blokery udržiava
[stav projektu](project-status.md). Lokálne testy a debug smoke nenahrádzajú
Play-distribuovaný release ani produkčné overenie nákupov.

## Parametre zo zdrojového kódu

| Parameter | Hodnota |
| --- | --- |
| `applicationId` | pracovný strom `com.vorkei.bleskovafaktura`; HEAD, backend verifier a CI `sk.bizagent.bleskovafaktura` |
| `versionName` / `versionCode` | `1.1` / `2` |
| `minSdk` / `targetSdk` / `compileSdk` | `24` / `36` / `36.1` |
| Release optimalizácia | R8 minifikácia aj resource shrinking zapnuté |
| Release App Check | `PlayIntegrityAppCheckProviderFactory`; debug provider je iba v debug source sete a závislostiach |

Hodnoty porovnaj s [app/build.gradle.kts](../app/build.gradle.kts) pri každej zmene
verzie. `versionCode` v kóde nepotvrdzuje, že Play prijme ďalší upload.

Pozor na identitu balíka: vlastník 12. 12. 2026 určil, že primárny balík je
`com.vorkei.bleskovafaktura`. Pracovný strom, `functions/src/verifier.ts`
(`EXPECTED_PACKAGE_NAME`), kontrola v CI aj `release.sh` sú naň zladené.
Komitnutý `main` (commit `bee999f`) má ešte `sk.bizagent.bleskovafaktura`, a preto
z neho vzniká len porovnávací debug build. Podpísaný AAB z 12. 12. je pre
`com.vorkei.bleskovafaktura`. AAB sa nenahráva, kým vlastník v Play Console
nepotvrdí, či aplikácia pre tento balík existuje a či treba reset upload kľúča.

## Podpisová identita (stav 12. 12. 2026)

Pôvodný upload keystore `~/.secrets/apk/bleskovafaktura-release.jks` (4 458 B,
30. 11. 2026) sa nepodarilo otvoriť: tri heslá z `BleskovaFaktura-pass.txt`
a jedno doplnené vlastníkom vrátili `keystore password was incorrect`. Súbor je
platný PKCS12, takže chýba iba heslo. Tie isté heslá nesedeli ani na
`~/.config/.android/debug.keystore`, `MCP-ForenzX/sample-android-app/test-upload.p12`
ani Gradle cache keystore.

CI podpísaný release nikdy nevytvorilo. Krok `Verify existing upload identity and
build signed release` je podmienený výstupom `release_gate`, v histórii behov
neexistuje artefakt `bleskova-faktura-release-signed` a posledné behy majú iba joby
`verify` a `Bundled OCR on offline Android`. Fingerprint
Pôvodný neoverený pin v CI a `release.sh` bol odstránený. Odtlačky sú teraz definované iba v
[`scripts/release-signing-config.sh`](../scripts/release-signing-config.sh).

Aktuálne dostupný lokálny upload keystore je kandidát (alias `upload`):

| Parameter | Hodnota |
| --- | --- |
| Kanonický zdroj odtlačkov | [`scripts/release-signing-config.sh`](../scripts/release-signing-config.sh) |
| Stav upload certifikátu | lokálne overený kandidát; `UPLOAD_CERT_APPROVED=false` |
| Stav Play App Signing | SHA-1/SHA-256 chýbajú; `PLAY_APP_SIGNING_CERT_APPROVED=false` |

Lokálny upload certifikát sa zhoduje s podpisom existujúceho AAB, ale táto zhoda
nepreukazuje registráciu v Play Console. Kandidát nie je schválený ani potvrdený
vo Firebase alebo v Play Console. Pred publikovaním musí vlastník potvrdiť, či
`com.vorkei.bleskovafaktura` už bol niekedy nahratý do Play Console. Ak áno, treba
v Play Console vyžiadať príslušný postup na zmenu upload kľúča; tento tooling
takú zmenu nevykonáva. SHA-1/SHA-256 Play App Signing certifikátu sa musia
samostatne overiť v Play Console. Kým vlastník nepotvrdí registráciu a neschváli
hodnoty v konfiguračnom zdroji, signed release ostáva zablokovaný.

Upload kľúč a distribučný `App signing key` sú dve rozdielne identity: pri Play App
Signing podpisuje distribuované APK Google svojím kľúčom. Pre integrácie sa preto
overujú príslušné certifikáty, nie iba lokálny upload podpis. Pozri
[oficiálny návod Android](https://developer.android.com/studio/publish/app-signing).

Lokálny release build používa premenné:

| Premenná | Význam |
| --- | --- |
| `KEYSTORE_PATH` | Absolútna cesta k upload keystore mimo Git |
| `STORE_PASSWORD` | Heslo ku keystore zo schváleného bezpečného úložiska |
| `KEY_PASSWORD` | Heslo k aliasu `upload` |

Nevkladaj hodnoty hesiel do príkazov uložených v histórii. `./release.sh signing-check`
porovná lokálny keystore s kandidátskym fingerprintom, ale neoznačuje ho ako
Play-approved. Overenie rob vždy na výslednom artefakte; bez neho označ podpisovanie
**NOT VERIFIED**. Tento návod nevykonáva Play Console zmenu upload kľúča.

## Rozsah testovania pri rozpočte 0 €

Lokálne demo s Room a lokálnym OCR možno otestovať bez nasadzovania cloudu.
Samostatný interný Play track distribuuje podpísaný build, ale pri súčasnom stave
nepreukazuje funkčnosť cloudových služieb. Gemini Developer API pre používateľov
v EHP vyžaduje Paid Services a aktívny Cloud Billing. Pred cloudovým AI testom,
Firebase Functions, Play nákupmi alebo E2E synchronizáciou treba schváliť rozpočet,
nastaviť a overiť cieľové služby a zaznamenať ich samostatný test. Pri 0 € tieto
kroky zostávajú vypnuté.

## Lokálny build a kontrola artefaktov

Najprv priprav JDK 21 a SDK podľa [lokálneho návodu](local-verification.md).
Pre funkčné živé Firebase musí existovať správna lokálna konfigurácia;
`google-services.json` sa necommitne. Keď sú pôvodná identita aj premenné bezpečne
dostupné a nebeží iný Gradle build, lokálny kontrolný príkaz je:

```sh
./release.sh release-check
./release.sh aab
```

`release-check` overí schválené odtlačky, dostupný lokálny upload keystore a
konkrétnu verziu Android Build Tools. Pri chýbajúcom schválení skončí nenulovým
kódom. Gradle release packaging úlohy navyše odmietnu build bez explicitnej
absolútnej `KEYSTORE_PATH`, hesiel a úspešného podpisového preflightu. Verzia
Build Tools je definovaná iba v `gradle.properties` a vyberá sa cez
`scripts/android-toolchain.sh`.

Po zostavení skript overí podpisy a vypíše hashe. Ak kontrolu spúšťaš samostatne,
nastav `ANDROID_HOME` na adresár s rovnakým SDK aj vtedy, keď Gradle používa iba
`sdk.dir` z `local.properties`:

```sh
: "${ANDROID_HOME:?Nastavte ANDROID_HOME na adresár Android SDK}"
bundle=app/build/outputs/bundle/release/app-release.aab
apk=app/build/outputs/apk/release/app-release.apk
bash scripts/android-toolchain.sh check
jarsigner -verify "$bundle"
"$ANDROID_HOME/build-tools/$(bash scripts/android-toolchain.sh version)/apksigner" verify --print-certs "$apk"
sha256sum "$bundle" "$apk"
```

Tieto príkazy neoverujú inštaláciu z Google Play ani úspech Play Integrity.
`scripts/check-16kb.sh` oddeľuje APK ZIP alignment (`zipalign -P 16`) od ELF
`PT_LOAD` alignmentu (`readelf`). Jediný zdroj požadovaných ABI je
`android.nativeRequiredAbis=arm64-v8a` v `gradle.properties`; skript kontroluje
skutočný AAB, lokálny APK a všetky APK v pripnutom Bundletool APK sete.
`android.bundletoolVersion` a `android.bundletoolSha256` pinujú nástroj. Lokálne
vygenerované Bundletool splits nie sú Google Play výstupy a nikdy sa za ne
nepovažujú. Inventár existujúceho AAB obsahuje 12 `.so` súborov v štyroch ABI;
`arm64-v8a` je explicitne povinné a všetky ďalšie nájdené ABI sa vypisujú a
kontrolujú, nie odhadujú podľa názvu knižnice.

Úplná release kontrola vyžaduje `PLAY_SPLITS_DIR` s reálnymi APK súbormi
z distribúcie cez Google Play a `manifest.json`, ktorý uvádza `source:
"google-play"`, `complete: true`, SHA-256 presného AAB, zariadenia v testovacej
matrici, pokryté ABI a SHA-256 každého APK. Skript overí zoznam aj hash všetkých
APK, zipalign, natívne knižnice/ELF a podpis proti samostatne schválenému Play
App Signing SHA-256. Manifest deklaruje pôvod a úplnosť; kontrola ho sama nevie
dokázať mimo kryptografického podpisu. Chýbajúci Bundletool, manifest, ABI,
fingerprint alebo Play APK znamená exit **2 / NOT VERIFIED**; neúspešná kontrola
znamená exit **1 / FAIL**; exit **0 / PASS** je možný iba po dokončení všetkých
požadovaných kontrol. `release.sh aab` aj `release.sh release-artifacts` preberajú
tieto exit kódy a nikdy nezmenia NOT VERIFIED na PASS. Pred distribúciou z Play
je preto lokálny release gate zámerne blokovaný. Runtime test na 16 KB zariadení
zostáva samostatný; `extractNativeLibs=false` ani ZIP PASS samy kompatibilitu
nepotvrdzujú.

Po osobitne schválenom internom Play teste skopíruj všetky nainštalované APK
split-y z testovaných zariadení do priečinkov pomenovaných podľa device-spec
matrice (napr. `arm64-16kb-api35/`). `adb shell pm path
com.vorkei.bleskovafaktura` zobrazí nainštalované base/config APK cesty; každú
cestu treba vytiahnuť cez `adb pull`. Do `manifest.json` uveď presný SHA-256 AAB,
`source: "google-play"`, `complete: true`, všetky použité `device_specs`,
pokryté `abis` a SHA-256 každého relatívneho APK súboru. `complete` je vlastníkovo
potvrdenie úplnosti dohodnutej matrice, nie automatické potvrdenie Google.
Kontroluj bez nového buildu, aby hash AAB zostal totožný:

```sh
PLAY_SPLITS_DIR=/path/to/play-splits
./release.sh verify-artifacts
```

Tento príkaz znovu overí podpis AAB/APK a odovzdá daný `PLAY_SPLITS_DIR`
kontroleru; neuploaduje nič do Play. Bez schváleného Play App Signing odtlačku,
hesiel alebo kompletného split dôkazu skončí nenulovým kódom.

## Výsledok lokálneho signed buildu (12. 12. 2026)

| Položka | Hodnota |
| --- | --- |
| Príkaz | `./gradlew :app:bundleRelease --no-daemon` (Gradle 9.3.1, JBR 25, 51 min 28 s) |
| AAB | `app/build/outputs/bundle/release/app-release.aab`, 27 452 777 B |
| SHA-256 AAB | `77e75e21ace497f07e729c0ee970b998a63b1469bf217533217c328e3bf95771` |
| Balík / verzie | `com.vorkei.bleskovafaktura`, `versionCode 2`, `versionName 1.1` |
| Podpis | AAB signer zodpovedá lokálnemu kandidátovi v [`scripts/release-signing-config.sh`](../scripts/release-signing-config.sh); Play registrácia nie je overená |
| APK ZIP alignment (historical) | `zipalign -c -P 16 -v 4` na universal APK z bundletool 1.18.3 → `Verification successful`; nejde o ELF dôkaz |

Predchádzajúci `jarsigner -verify -strict` beh hlásil `jar verified, with signer errors` a pri vstupoch
`signed in JarFile but is not signed in JarInputStream`. Je to dôsledok spôsobu,
akým AGP zapisuje v1 podpis do AAB. Release tooling používa `jarsigner -verify`,
porovnáva AAB aj APK signer s kandidátskym odtlačkom a spúšťa ELF/ZIP kontroly.
To nenahrádza runtime test na 16 KB zariadení ani distribúciu z Play. Nový signed
release sa nevytvára, kým chýbajú Play App Signing údaje a schválenie vlastníka.

Wave 1A checker na existujúcom AAB skontroloval všetkých 12 `.so`; všetky ELF
`PT_LOAD` segmenty v šiestich 64-bitových knižniciach (`arm64-v8a`, `x86_64`) majú
alignment `0x4000`. Šesť 32-bitových knižníc bolo tiež skontrolovaných; dve ML Kit
ELF majú `0x1000` a nepredstavujú dôkaz ani zlyhanie 64-bitovej požiadavky. APK ZIP
alignment a podpis boli overené iba na existujúcom **debug APK**. Release APK
neexistuje, preto jeho ZIP alignment zostáva **NOT VERIFIED**; Play App Signing
schválenie blokuje bezpečné vytvorenie nového release artefaktu.

## Oddelenie CI a autorizovaného release buildu

`android-ci.yml` je neprivilegovaný: PR/push testy používajú emulátory a demo
konfiguráciu, pričom signed release je explicitne **NOT RUN**. Fingerprinty
neoveruje workflow YAML; kanonické porovnanie vykonáva `release.sh`.

[`authorized-release.yml`](../.github/workflows/authorized-release.yml) má
neprivilegovaný test job bez signing secrets a samostatný manuálny signed job.
Signed job je obmedzený na `main`/`master`, vyžaduje `confirm_release: true` a
chránené prostredie `play-release-approval`. Pred aktiváciou musí vlastník v
GitHub Settings **ručne** nastaviť required reviewers, zapnúť prevent-self-review
ak je dostupný, obmedziť deployment branches na `main`/`master` a uložiť už
existujúce `UPLOAD_KEYSTORE_BASE64`, `STORE_PASSWORD`, `KEY_PASSWORD` a
`GOOGLE_SERVICES_JSON` ako environment-scoped secrets. YAML dokazuje iba
referenciu na environment, nie konfiguráciu reviewerov ani skutočné schválenie;
pred každým behom treba overiť výsledok approval gate v Actions.

Heslá `STORE_PASSWORD` a `KEY_PASSWORD` sú sprístupnené iba v jednom signing
step-e. Chýbajúce secrets alebo neschválený certifikát zablokujú build. Aj po
schválenom buil­de chýbajúce Play-generated split APKs ponechajú celú release
validáciu na **NOT VERIFIED**. Zelené unprivileged testy nie sú release
eligibility, Play approval ani úspešný vzdialený GitHub Actions beh.
Pri exit 2 môže workflow priložiť vzniknutý AAB iba ako
`NOT VERIFIED` kandidáta na samostatné interné Play overenie; samotný release
job zostáva failed a workflow nič nenahráva do Google Play.

`release.sh check` končí hláškou
`CONFIGURATION INSPECTION COMPLETE — RELEASE NOT APPROVED.`; `release-check`
overuje iba lokálne signed-build predpoklady a výslovne neschvaľuje publikovanie.
`--dry-run` vracia nenulový kód pre BLOCKED aj NOT VERIFIED. `aab` vykonáva
testy a kompletný release gate; `release-artifacts` oddeľuje packaging od testov,
nie však od signing/eligibility kontroly.

## Smoke checklist a hranice dôkazov

K 6. 12. 2026 Play účet je podľa dodanej snímky osobný s aktívnym statusom
obchodníka. Vlastník potvrdil firemný D‑U‑N‑S 495988697, ID organizácie 68265553
a verejný kontaktný e-mail support@vorkei.com. Tieto údaje samy osebe nepotvrdzujú
verifikáciu firemného profilu ani podpisových certifikátov. Táto informácia nemení požiadavky
na porovnanie firemného profilu, upload certifikátu a Play App Signing certifikátu.

Na každom výsledku uveď commit, variant, hash artefaktu, pôvod inštalácie,
Android verziu, dátum a PASS / FAIL / NOT VERIFIED. Používaj syntetické doklady;
do protokolu neukladaj App Check tajomstvá, auth tokeny ani raw HTTP telá.

| Kontrola | Akceptačné kritérium a rozsah |
| --- | --- |
| Identita | Nainštalovaný variant, applicationId, Firebase app ID a skutočný certifikát zodpovedajú zamýšľanej distribúcii. |
| Prihlásenie | Google prihlásenie funguje pre danú distribučnú identitu; demo tlačidlo v release chýba. |
| App Check | Release používa Play Integrity a chránené volanie je prijaté bez debug fallbacku a bez vypnutia enforcementu. |
| Kamera/import | Povolenie aj jeho odmietnutie sú zvládnuté bez pádu; import a zachytenie čitateľného testovacieho dokladu fungujú. |
| AI a kredity | Na testovacom účte bez predplatného úspech vytvorí validované údaje a spotrebuje jeden kredit; chyba/odmietnutie vráti rezerváciu správnemu účtu. Overiť aj zrušenie, opakovanie, zmenu účtu a samostatne režim predplatiteľa. |
| Uloženie a export | Kontrola údajov, uloženie, detail, dostupnosť lokálnej snímky a PDF export fungujú bez úniku údajov. |
| Cloud synchronizácia | Pri skutočnom Firebase účte sa účtovné údaje a kreditový stav obnovia na druhom zariadení. Lokálna snímka má pri neprítomnosti korektný fallback. |
| Play nákup | Licenčný tester dokončí nákup cez Play; nárok vznikne až po serverovom overení a opakované overenie ho nepripíše dvakrát. PENDING sa nepripisuje. |
| Predplatné/RTDN/výmaz | Obnova, zmena alebo zrušenie predplatného, opakované RTDN a výmaz účtu majú overený výsledok na testovacom účte. |

Lokálny demo smoke s Room nedokazuje produkčné Firestore účtovanie. Appetize
fresh inštalácia potrebuje vlastný debug App Check dôkaz a nepotvrdzuje release
Play Integrity ani Play nákup. Pri aktuálne blokovanom backend nasadení zostávajú
súvisiace cloudové a Play kontroly **NOT VERIFIED**; nepreskakujú sa vypnutím ochrany.

[Backend návod](../functions/README.md) popisuje implementáciu a bezplatné lokálne
testy. [Firebase diagnostika](firebase-and-troubleshooting.md) rieši konfiguráciu
a App Check bez publikovania či zdieľania tajomstiev.
