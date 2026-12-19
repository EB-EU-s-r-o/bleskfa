# Stav projektu a otvorené body

> **Pozn. 2026-12-17 (večer):** aktuálny stav vydania je iba v `MASTER_RELEASE_BACKLOG.md` (backend = Cloudflare Worker, prvé vydanie bez predplatného). Tento dokument je historický.

Technická revízia začala 18. 11. 2026 z `origin/main` **5230a3f**. Tento dokument je
aktuálny rozcestník; počty testov a živé merania zo starších revízií nie sú automaticky
výsledkami tejto vetvy. Postup buildu je v [lokálnom návode](local-verification.md),
architektúra v [dátových tokoch](architecture.md).

## Rozsah a ochrana práce

Údržba zachováva nové rozhrania dátovej vrstvy a dashboard/pending-purchase zmeny
z `9af69da` a `5230a3f`. Pôvodný checkout na `cdf5616` obsahuje štyri nezahrnuté
drafty: `docs/RELEASE_EXECUTION_STATUS.md`, `docs/play-console-declarations.md`,
`firebase.legal.json`, `scripts/stage-legal-pages.mjs`. Zostávajú v pôvodnej pracovnej
kópii; ich kontrolné súčty a celý stav sú uložené v lokálnom overovacom zázname.
Táto vetva ich automaticky nepreberá. Play deklarácie opravuje nezávisle podľa kódu.

Rozpočet je **0 €**. Táto údržba neaktivuje billing/Blaze, nemení App Check
enforcement ani podpisové kľúče a nenasadzuje žiadnu službu, pravidlá alebo vydanie.
Živý stav projektu sa pri tejto revízii nemení a bez nového čítania konzoly sa
neoznačuje za čerstvo overený.

## Release pipeline hardening (Wave 2C)

Bežné PR/push CI je neprivilegované a výslovne zapisuje signed release ako
**NOT RUN**. Podpísaný kandidát je oddelený do manuálneho
[`authorized-release.yml`](../.github/workflows/authorized-release.yml), ktorý
je obmedzený na `main`/`master` a používa GitHub environment
`play-release-approval`. Vlastník musí v nastaveniach repozitára zapnúť required
reviewers pre toto prostredie a vložiť už existujúce release secrets; samotná
referencia environment v YAML reviewer pravidlo nevytvára.

`./release.sh release-check` je fail-closed eligibility gate, nie dôkaz
publikovateľného artefaktu. Aktuálny konfiguračný zdroj stále uvádza
`UPLOAD_CERT_APPROVED=false` a neobsahuje Play App Signing odtlačky, takže gate
musí skončiť **BLOCKED**. `./release.sh --dry-run` vracia nenulový kód pre
BLOCKED alebo NOT VERIFIED stav; nenahrádza release-check. Android Build Tools
majú jedinú verziu z `gradle.properties`. Kontrola 16 KB oddeľuje ZIP alignment
od ELF `PT_LOAD` a vyžaduje `arm64-v8a` pre súčasnú ML Kit text-recognition
závislosť. Lokálny un-split APK neoveruje Play-generated split APKs ani runtime
na 16 KB zariadení; tieto dôkazy zostávajú **NOT VERIFIED**.

## Release pipeline hardening (Wave 2E-A)

`scripts/check-16kb.sh` má jednotné exit kódy: **0** iba po PASS všetkých
požadovaných kontrol, **1** pri neplatnom artefakte/validácii a **2** pri
chýbajúcom dôkaze alebo nástroji. Overuje AAB native inventory, lokálny APK,
Bundletool APK-set (ZIP alignment aj ELF) a samostatne dodané Play-generated
splits. Bundletool je pripnutý na `gradle.properties`; požadované ABI sú
konfigurované cez `android.nativeRequiredAbis`, nie odhadované podľa názvu
závislosti. Lokálne vygenerovaný APK-set nikdy nenahrádza Play split výstup.

Play split gate potrebuje manifest viazaný na SHA-256 daného AAB, explicitnú
device/ABI coverage, všetky APK hash-e a schválený Play App Signing fingerprint.
Play Console súbory a fingerprint momentálne chýbajú, preto je úplný release gate
**NOT VERIFIED/BLOCKED**; chybný alebo prázdny natívny inventár je FAIL. Workflow
dependency checker vytlačí presný staging manifest a nikdy nespúšťa `git add`.
Aktuálne lokálne necommitnuté helpery/workflow sú zámerne označené UNTRACKED;
remote CI výsledok z lokálneho behu nemožno odvodiť.
Aktuálna lokálna kontrola AAB (`77e75e21ace497f07e729c0ee970b998a63b1469bf217533217c328e3bf95771`)
validovala AAB cez Bundletool a vytvorila inventár 258 APK súborov/štyroch ABI;
18 kontrolovaných 64-bitových ELF load segmentov má `0x4000` alignment.
Release APK ani nakonfigurované Build Tools 36.0.0 nie sú dostupné, preto ZIP
alignment nie je overený a checker správne končí **2 / NOT VERIFIED**. Tieto
lokálne Bundletool APK nie sú Play-generated splits.
Po exit 2 môže autorizovaný workflow priložiť vytvorený AAB iba ako
`NOT VERIFIED` interný validačný kandidát; strict release step a celý workflow
zostávajú neúspešné a nič sa nenahráva do Google Play.

Release workflow vyžaduje `main`/`master`, manuálne `confirm_release: true` a
environment `play-release-approval`. Testy bežia bez podpisových secrets;
`STORE_PASSWORD` a `KEY_PASSWORD` sú obmedzené na signing step. Required
reviewers, prevent-self-review, deployment branch rules a environment secrets
musia byť nakonfigurované v GitHub Settings a skontrolované v skutočnom approval
behu; YAML ich nenastavuje ani nedokazuje.

Lokálny `google-services.json` obsahuje aktuálny klient
`com.vorkei.bleskovafaktura` (2 Android OAuth clients) aj legacy
`sk.bizagent.bleskovafaktura` (4 Android OAuth clients). Gradle má len aktuálny
applicationId a bez flavors; legacy klient sa nemaže bez potvrdenia vlastníka.
Obsah súboru nepreukazuje aktuálne Firebase Console registrácie ani zhodu OAuth
certifikátov. Play App Signing SHA-1/SHA-256 a approval sú naďalej **NOT VERIFIED**.

Časové limity sa nesmú odvodzovať zo zmiešaných historických behov: dokumentované
19m56s bolo debug build/test/lint spolu, 25m51s release Kotlin compilation a
51m28s AAB packaging na inom lokálnom prostredí. V tejto kontrole forced
`./gradlew :app:compileReleaseKotlin --no-daemon --rerun-tasks` prebehol za
5m22s (9 úloh); nezahŕňa AAB packaging ani signing. Backend `pnpm --dir
functions test` prešiel 14 testami za 34.43s. 16 KB Bundletool kontrola trvala
67.88s a skončila exit 2. Izolované aktuálne Android unit/emulator testy,
release packaging a signing neboli zmerané; signing zostáva **NOT VERIFIED** bez
povolených credentials. Nový CI job separation nie je dôkazom čerstvého
vzdialeného behu.

## Nálezy a riešenie

| ID | Priorita | Dôkaz a dôsledok | Riešenie / overenie |
| --- | --- | --- | --- |
| M-01 | P1 | Main stratil executable bits skriptov; CI skončilo exit 126 pred Android buildom | Obnovené práva, kontrola vstupných skriptov v CI |
| M-02 | P1 | Revízia ignorovala neúspešný Result uloženia a opustila formulár | Zachovať formulár, umožniť retry so stabilnou identitou; regresné testy |
| M-03 | P1 | Výnimka rezervácie mohla nechať Scanning; oneskorený starý job mohol prepísať nový stav | Ohraničené vlastníctvo skenu, spracovanie chyby a cancellation; regresné testy |
| M-04 | P1 | Firestore diagnostika obsahovala UID, e-mail, cestu a surovú SDK správu | Iba operácia a konečný kód chyby; test redakcie |
| M-05 | P2 | README opisovalo starú identitu a neexistujúci AI tok; odkazy na nezahrnutý audit | Aktuálne návody a jeden kanonický stav projektu; kontrola odkazov v CI |
| M-06 | P2 | Release helper preferoval JDK 17, kým projektové kontroly používajú 21 | Zjednotený helper; shell kontrola bez podpisovania |
| M-07 | P2 | Právne texty sľubovali PDF časovač a bezpodmienečne okamžitý výmaz | Technický opis podľa kódu, právne a prevádzkové schválenie zostáva otvorené |
| M-08 | P2 | .gitignore nechráni ďalšie .env súbory a APK mimo build priečinkov | Rozšírené ignorovanie, .env.example zostáva verzované |

Príčina posledného zlyhania pôvodného main je doložená v
[CI 44245372738](https://github.com/youh4ck3dme/BLESKFAKTURA/actions/runs/44245372738).
Backend prešiel, Android sa vtedy nespustil a release bol preskočený; nejde o
úspešné Android overenie.

## Overenie tejto údržby

Prvý kompletný beh: [CI 44253693317](https://github.com/youh4ck3dme/BLESKFAKTURA/actions/runs/44253693317),
head **71aaddb3fc4ee7f97459b32b1023cc760b5db0f1**, 18. 11. 2026. Nasledujúca tabuľka
je dôkazom tejto konkrétnej revízie. Následné spresnenia hlášok a ich regresné testy
majú vlastný výsledok pri aktuálnom head v [PR #5](https://github.com/youh4ck3dme/BLESKFAKTURA/pull/5);
starý zelený beh sa nepreberá ako dôkaz nového kódu.

| Kontrola | Stav | Rozsah |
| --- | --- | --- |
| Backend | PASS | Lokálne: uzamknutá inštalácia, TypeScript build, 10/10 verifier testov |
| Android regresie a celý unit suite | PASS | 89 testov / 15 suites, 0 failures/errors/skipped v uvedenom CI |
| Lint a debug APK | PASS | 0 errors/fatal, 61 warnings a 1 hint; assembleDebug úspešný |
| Dokumentačné odkazy a shell vstupy | PASS | 53 lokálnych odkazov; syntax, executable bits a helper preflight; aj negatívna kontrola chýbajúceho cieľa/fragmentu |
| Pôvodné drafty | PASS | Zhodné SHA-256 štyroch súborov, git status aj cached/working diff oproti vstupu |
| Fyzický telefón / fotoaparát / Google sign-in | NOT VERIFIED | V tejto revízii sa nespúšťajú |
| Živý cloudový ledger, Play nákup a distribuovaný release | NOT VERIFIED | Lokálne fakes/emulátory ich nenahrádzajú |
| AI v novej Appetize relácii | NOT VERIFIED | Každá relácia má vlastnú debug identitu |

Preskočený release nie je PASS. CI PR zámerne nedostáva živú Firebase konfiguráciu
ani signing secrets; jeho APK slúži na demo a automatizované lokálne testy.

### Vyhodnotenie lintu

Existujúce upozornenia sa nepotláčali. Z 61 warnings je 39 návrhov novších verzií
Gradle/pluginov/závislostí; plošná aktualizácia bez kompatibilitného overenia nie je
súčasťou údržby. Ďalej sú tu 2 odporúčania AndroidX ExifInterface, 1 OldTargetApi,
6 odporúčaní ikon, 1 nepoužitý resource a 12 štýlových KTX/label odporúčaní.
Hint sa týka inicializácie poľa. Nejde o dôkaz aktuálneho pádu; prípadné zmeny SDK,
Exif podpory a cieľovej platformy potrebujú cielené regresné/runtime overenie.

### Pokrytie auditovaných oblastí

| Oblasť | Rozhodnutie a hranica dôkazu |
| --- | --- |
| Kamera a import | Zachovať TakePicture/Photo Picker a bounded decode; fyzické povolenia, odmietnutie a orientácie fotografií NOT VERIFIED |
| Validácia dát, centy a dátumy | Zachovať existujúce validácie; príslušné unit testy sú súčasťou uvedeného CI |
| AI, timeout, zrušenie a retry | Zachovať AI service; opraviť rezerváciu a vlastníctvo stavu; fakes/regresie PASS, živý cloud NOT VERIFIED |
| Uloženie a export | Opraviť neúspešný scan save a stabilné ID; PDF testy PASS, zdieľanie na telefóne NOT VERIFIED |
| Dashboard a čakajúce nákupy | Zachovať nový main a jeho regresie; žiadne pripísanie nákupu bez overenia |
| Súkromie a účet | Redakcia diagnostiky a presnejšie hlášky; retencia a kompletný serverový výmaz zostávajú blokéry |
| Backend a nákupy | Implementácia ponechaná, 10 testov PASS; deployment a skutočný nákup NOT VERIFIED |
| GitHub, CI a návody | Opravené vstupy, odkazy a historické tvrdenia; staré PR sa posudzujú samostatne |

## Zostávajúce funkčné obmedzenia

- Cloudová chyba rezervácie sa v repository zatiaľ mapuje na `InsufficientCredits`;
  UI preto nemusí rozlíšiť nedostatok kreditu od chyby siete/pravidiel.
- Lokálny demo ledger neuchováva perzistentné identifikátory rezervácií ako cloud.
  Obnova po násilnom ukončení procesu a súbežné cloudové zariadenia nie sú overené.
- Cloudový rollback má zatiaľ návratový typ Unit a môže interne spracovať chybu bez
  potvrdenia zmeny zostatku. UI preto potvrdzuje iba vyžiadanie refundu; potvrdený
  výsledok vyžaduje synchronizovaný stav účtu a živý test.
- Room zápis a synchronizácia nie sú distribuovaná transakcia. Chybu cloudového
  zápisu treba overiť aj pri obnove spojenia a snapshot listeneroch.
- Odhlásenie neodstraňuje všetky archivované fotografie. Výmaz účtu je viac krokov
  a môže pri chybe siete alebo opätovného prihlásenia zostať čiastočný; nie je to
  dôkaz kompletnej serverovej retencie alebo výmazu osirelých súborov.
- Dostupnosť konkrétneho AI modelu, kvóty a podmienky nie sú garantované lokálnym
  úspechom. Pre interné skúšky používaj syntetické doklady.

## Lokálne prostredie overené 6. 12. 2026

Android Studio je nainštalované v `/home/vorkei/.local/opt/android-studio-2026.2.2`;
Android SDK v `/home/vorkei/Android/Sdk` obsahuje `platforms;android-36.1` a
`build-tools;36.0.0`. Dostupný systémový JDK je 25; projektový návod a CI používajú
JDK 21. K 12. 12. 2026 je stav iný: pôvodný upload keystore
`~/.secrets/apk/bleskovafaktura-release.jks` existuje, ale jeho heslo sa nedá zistiť
(štyri kandidáti vrátili `keystore password was incorrect`). Bol vytvorený nový upload
kľúč `~/.secrets/apk/bleskovafaktura-upload.jks` a podpísaný release AAB
(27 452 777 B, `versionCode 2`). CI workflow očakáva secrets, ale krok `release_gate`
sa v histórii behov nikdy neaktivoval a artefakt `bleskova-faktura-release-signed`
neexistuje.

Prvý pokus o `:app:compileReleaseKotlin` zlyhal, pretože `ANDROID_HOME` nebolo
nastavené a v strome nie je `local.properties`. Opakovaný pokus s dočasným
`ANDROID_HOME=/home/vorkei/Android/Sdk` a JDK z Android Studio úspešne dokončil
`:app:compileReleaseKotlin` 6. 12. 2026 za 25 minút 51 sekúnd
(2 úlohy vykonané, 7 up-to-date). Build použil lokálny Android Studio JBR 25,
nie JDK 21 z CI; pri SDK sa objavilo upozornenie o XML verzii 4 oproti podporovanej
verzii 3. **Kotlin Release kompilácia PASS iba pre toto prostredie.** Nespustil sa
lint, test suite ani bundle task; AAB nevznikol. Podpis, Play App Signing fingerprint,
release manifest, runtime a 16 KB kompatibilita preto zostávajú **NOT VERIFIED**.
SDK/JDK cesty nastavovať len lokálne v shelli alebo v necommitovanom
`local.properties`; nevkladať tieto cesty do repozitára.

## Aktualizácia pripravenosti k 6. 12. 2026

Vlastník dodal snímku Play Console z 29. 11. 2026: účet aplikácie je typu Personal,
verejné meno vývojára je Larsen Evans a status obchodníka je aktívny. Vlastník uviedol,
že EB‑EU s. r. o. má D‑U‑N‑S 495988697 a ID organizácie 68265553. Verejný kontaktný
e-mail support@vorkei.com vlastník určil ako kontaktnú adresu vývojára a podpory.
V aplikácii aj v pracovných právnych textoch už táto adresa sedí. Nahratie a OTP
overenie verejného vývojárskeho e-mailu v Play Console však snímka nepotvrdzuje.
Prihlasovací e-mail vlastníka, kontaktný e-mail pre Google, verejný e-mail vývojára
a e-mail podpory aplikácie sú samostatné polia; nemeniť prihlasovací účet ako náhradu
za verejný kontakt. Názov, D‑U‑N‑S a ID organizácie sú údaje od vlastníka, nie
nezávisle overené údaje z registra alebo Play Console.
Aktuálnu konzolu sa v tejto relácii nepodarilo otvoriť, takže stav po snímke z 29. 11.
zostáva **NOT VERIFIED**.

Play účet ešte treba previesť na Organization: najprv overiť, že zadaný web
`https://larsenevans.com/` je oficiálny web EB‑EU s. r. o., a dokončiť jeho vlastníctvo
cez Google Search Console. Potom vlastník vytvorí alebo vyberie firemný Google
Payments profil s presným názvom/adresou z D&B a D‑U‑N‑S 495988697, odošle požadované
doklady, prepojí overený profil a zadá telefón aj e-mail pre Google a verejný
vývojársky e-mail s overením OTP. Pre verejný kontakt je určené support@vorkei.com;
firemný telefón, sídlo a zhoda adresy s D&B ešte nie sú doložené. Google uvádza
aspoň 72-hodinové čakanie po zmene typu účtu pred podaním novej aplikácie. Osobný
obchodnícky profil a EUR bankový účet treba overiť oddelene. Kroky vychádzajú
z [oficiálneho postupu prevodu účtu](https://support.google.com/googleplay/android-developer/answer/16260648).
Google neponúka spätnú zmenu Organization na Personal; návrat vyžaduje nový účet
a prevod aplikácie. Vlastník musí preto pred potvrdením skontrolovať právne údaje,
vlastníctvo účtu a platobný model.

Google Play od 31. 8. 2026 vyžaduje pre nové aplikácie a aktualizácie API 36 alebo
vyššie; `targetSdk = 36` v [Gradle konfigurácii](../app/build.gradle.kts) túto
požiadavku spĺňa. Android dokumentácia uvádza, že od 1. 2. 2027 Play zablokuje
aktualizácie aplikácií cieliacich na API 35+ bez podpory 16 KB stránok. Preto je
16 KB overenie povinnou prípravou najneskôr pred prvou aktualizáciou po tomto dátume,
ale konkrétny AAB zatiaľ chýba a kompatibilita nie je PASS. [Oficiálna politika API](https://support.google.com/googleplay/android-developer/answer/11926878)
· [Android: 16 KB stránky](https://developer.android.com/guide/practices/page-sizes).

Rozpočet zostáva **0 €**. V tomto režime povoľuje súčasný plán iba lokálne demo s
Room/OCR a bezplatné interné technické prípravy. Cloudová Gemini Developer API pre
používateľov v EHP vyžaduje Paid Services s aktívnym Cloud Billing. Nasadenie Firebase
Functions, platený cloudový tok, Play nákupy a ich E2E overenie preto zostávajú
pozastavené, kým vlastník neurčí rozpočet a prevádzkový rozsah. Neklasifikovať ich
ako chyby, ktoré možno odstrániť dokumentačnou úpravou.

Uzavretý test má vlastnú požiadavku účtu. Ak ide o osobný účet vytvorený po
13. 11. 2023, dvanásť testerov musí byť prihlásených nepretržite aspoň 14 dní pred
žiadosťou o produkčný prístup. Ak sa uzavretý test začne 6. 12., najskorší koniec
lehoty je 20. 12.; potom nasleduje samostatná žiadosť a posúdenie produkčného
prístupu. Decembrové vydanie preto nemožno sľúbiť. Po prípadnej konverzii na
Organization overiť aktuálnu bránu priamo na dashboarde účtu.

## Testovacia základňa meraná 13. 12. 2026

Per-class beh `:app:testDebugUnitTest --tests <trieda>` v dvoch snapshotoch
(`com.vorkei.bleskovafaktura` z pracovného stromu a `sk.bizagent.bleskovafaktura`
z `main`):

| Metricá | Snapshot A (`com.vorkei…`) | Snapshot B (`sk.bizagent…`) |
| --- | --- | --- |
| Testovacie triedy | 26 (+1 emulátorová = 27) | rovnako |
| Testovacie behy (per class) | 243 | 243 |
| PASS | 234 | 234 |
| FAIL | 9 | 9 |
| Emulátorový beh `InvoiceRepositoryRuleTest` | 9/9 PASS | 9/9 PASS |
| Emulátorový beh `FirestoreEmulatorIsolationTest` | 2/2 PASS | 2/2 PASS |

Všetkých 9 zlyhaní v per-class behu je `com.example.data.InvoiceRepositoryRuleTest`
bez Firestore/Auth emulátora; s emulátormi prechádza celá trieda. Nejde o regresiu
business logiky, ale o závislosť testu na prostredí.

Plný `:app:testDebugUnitTest` v jednom behu nedobehne pre limit v
`app/build.gradle.kts:145` (`timeout.set(Duration.ofMinutes(10))`, `forkEvery = 1`):
A dokončil 188 behov za 11 m 33 s, B 67 behov za 11 m 56 s, oba ukončené hlásením
*Timeout has been exceeded*. Zmena limitu je otvorené rozhodnutie vlastníka, nie
súčasť tejto úpravy.

Nepokryté: validácia IČO/DIČ, číslovanie faktúr a unikátnosť, offline režim a obnova
synchronizácie, automatické odvodenie DPH, distribuovaný zápis Room + Firestore,
inštrumentačné testy kamery, Photo Pickeru a Google Sign-In.

## Blokéry interného/produkčného vydania

1. **Interný track:** podpísaný AAB je hotový (12. 12., 27 452 777 B, `versionCode 2`),
   jeho signer zodpovedá lokálnemu kandidátovi v
   [`scripts/release-signing-config.sh`](../scripts/release-signing-config.sh), ale
   podpisová identita nie je potvrdená. Vlastník
   12. 12. určil primárny balík `com.vorkei.bleskovafaktura`; pracovný strom, verifikátor,
   CI aj `release.sh` sú naň zladené, `main` (`bee999f`) má ešte `sk.bizagent…` a slúži
   len na porovnávací build. Ďalej treba v Play Console overiť, či aplikácia pre
   `com.vorkei…` existuje: ak áno, je potrebný reset upload kľúča, ak nie, nový kľúč sa
   registruje vo Firebase aj v CI. Potom overiť manifest a 16 KB kompatibilitu.
   [Release návod](release-signing-and-smoke-test.md).
2. **Uzavretý test a produkčný prístup:** po internom smoke teste pripraviť uzavretý
   test a zber spätnej väzby. Ak ide o nový osobný účet založený po 13. 11. 2023,
   treba 12 testerov počas 14 dní; najskorší koniec testu pri štarte 6. 12. je 20. 12.
   Potom sa ešte žiada o produkčný prístup. Ak účet prejde na Organization, overiť
   konkrétny stav na dashboarde; nespoliehať sa na predpoklad.
3. **Účet firmy a kontakt:** overiť firemný web cez Search Console, zhodu právneho
   názvu a sídla s D&B, firemný Payments profil a Organization verifikáciu. Verejný
   vývojársky e-mail support@vorkei.com treba nastaviť a overiť OTP; kontaktný e-mail
   pre Google a prihlasovací účet sú iné polia. Zostávajú neznáme sídlo, firemný telefón
   a stav EUR merchant/výplatného účtu. Po zmene typu účtu počítať s aspoň 72 hodinami.
4. **Základné Play požiadavky:** hostiť potvrdené právne stránky cez HTTPS, nastaviť
   `privacy_policy_url`, otestovať úplný výmaz, zvoliť Data safety podľa distribuovaného
   buildu a nasadení a dodať opakovane funkčný prístup recenzenta. Právne HTML sú návrhy;
   prevádzkovateľ, sídlo, účely, retencia a vybavenie žiadostí zatiaľ nie sú schválené.
5. **Cloud a nákupy:** rozpočet je 0 €. Neaktivovať Cloud Billing, nenasadzovať Functions
   a nespúšťať Play predaj bez nového rozhodnutia vlastníka. Gemini API pre API klienta
   dostupného ľuďom v EHP vyžaduje Paid Services cez aktívne Cloud Billing. Firebase
   produkčná konfigurácia, Play Integrity, OAuth a platený nákup nie sú v tomto prostredí
   overené; [backendový návod](../functions/README.md) odlišuje kód od nasadenia.
   Do rozhodnutia používať iba syntetické doklady v lokálnom OCR deme.

## GitHub inventúra a návrh ďalšieho postupu

Pri pôvodnej revízii neboli issues, tagy, releasy alebo milestones. Aktualizácia
18. 11. 2026:

- [PR #1](https://github.com/youh4ck3dme/BLESKFAKTURA/pull/1) bol s výslovným súhlasom
  vlastníka zatvorený ako prekonaný. Cielil na `grokbranch`; aktuálny main pôvodné
  problematické java.time API nepoužíva. Vetva zostala zachovaná.
- [PR #5](https://github.com/youh4ck3dme/BLESKFAKTURA/pull/5) je zlúčený do main.
- [PR #2](https://github.com/youh4ck3dme/BLESKFAKTURA/pull/2) sa obnovuje nad aktuálnym
  main ako výslovne voliteľné lokálne OCR popri cloudovom AI. Pôvodné commity
  zostávajú v histórii; rozsah je znovu posúdený bez automatického prevzatia starých
  backendových zmien a variantov. Výsledky každého aktuálneho head sú v jeho CI.

## Rozšírenie lokálneho OCR

Implementácia, obmedzenia a súkromie sú v [OCR architektúre](architecture.md#lokalne-ocr).
Lokálna voľba neodpočítava kredit, neposiela fotografiu cloudovému AI a pri chybe
na cloud automaticky neprechádza. OCR nenahrádza kontrolu účtovných údajov človekom.
Revízia aj úprava zachovávajú neznámu DPH; parser nerozhoduje o zákonnej správnosti
IČO/DIČ ani o daňovom režime. Instrumentácia testuje syntetický doklad bez siete,
Room a natívne vytvorenie/otvorenie PDF. Fyzická kamera, reálne bločky a Play release
zostávajú samostatnými kontrolami. Nové SDK vyžaduje zohľadnenie diagnostických
metrík v právnych údajoch a Data safety pred vydaním.

Na samostatné rozhodnutie o voliteľnom odstránení zostávajú tieto merged vetvy:

- `codex/android-release-fixes-20261117` — zlúčené cez PR #3;
- `codex/ai-deadline-privacy-jdk21-20261117` — zlúčené cez PR #4.

Vetvy sa nemažú. PR #2 sa aktualizuje normálnymi commitmi bez force push alebo
prepisu histórie; prístupy ani ochranné nastavenia sa nemenia.

## Wave 2E-B: test infrastructure (14. 12. 2026, lokálne)

Overené lokálne na pracovnom strome nad `bee999f`; nie je to výsledok vzdialeného CI
a nie je to dôkaz pre `main`, ktorý ešte používa `sk.bizagent…`.

- Emulátory: jediný zdroj portov je `firebase.json` (Firestore `127.0.0.1:8085`,
  Auth `127.0.0.1:9099`). Test base ho načítava cez `EmulatorEndpoints`, validuje projekt
  `demo-no-project`, lokálne hostiteľa a konflikty `FIRESTORE_EMULATOR_HOST`,
  `FIREBASE_AUTH_EMULATOR_HOST` a `GCLOUD_PROJECT`, a pred každým testom čaká na
  skutočnú pripravenosť emulátora (Firestore root vracia `Ok`, Auth root `"ready": true`),
  nie len na TCP spojenie. Nepripravený alebo obsadený port zlyhá explicitne.
- Query izolácia: `FirestoreQueryIsolationTest` cez `InvoiceRepository.getInvoices()`:
  používateľ A dostane presne 3 faktúry, B presne 1; `collectionGroup("invoices")`
  a výpis `users` sú zamietnuté pravidlami. Dáta patria len testom (UUID), upratujú sa
  ako vlastník.
- Výsledky (`bee999f` + pracovný strom, Gradle `:app:testDebugUnitTest`, JBR 25.0.4):
  259 vykonaní v 29 triedach, 0 zlyhaní, 0 chýb, 0 preskočených; XML v
  `app/build/test-results/testDebugUnitTest/`. Pôvodné čísla 89, 243 a 245 sa nepridávajú.
- Lint (`:app:lintDebug`): 0 errors, 61 warnings, 1 hint. APK `:app:assembleDebug`
  bol UP-TO-DATE (SHA-256 `40f46428…`, nový build nevznikol).
- Rules (`firestore.test.js`): 9/9; functions (`pnpm --dir functions test`): 14/14.
- Gradle beh zlyhal s JDK 25 JRE bez `javac` (`/usr/lib/jvm/java-25-openjdk`); funkčný
  build používa JBR 25 z Android Studio. CI konfigurácia je JDK 21; JDK 21 lokálne nie
  je nainštalované, takže paritu CI **NOT VERIFIED**.
- Shell regresie: `test_wave2ea.sh` 0, `test_release_tooling.sh` 0; `test_wave2c.sh`
  **FAIL** s `sk_SK.UTF-8` (súhrnný výpis ABI je zoradený lokálne), s `LC_ALL=C` 0.
  Oprava je zoradenie v C locale v `scripts/check-16kb.sh`; nebola vykonaná.
- Ostáva NOT VERIFIED / BLOCKED: účet mazania (`deleteAccount`) má cestu, kde pri
  chýbajúcej Auth relácii vráti úspech bez výmazu cloud dát a lokálne dáta sa mažú pred
  cloud krokom; vyžaduje rozhodnutie vlastníka, test nebol pridaný. Test chýbajúceho
  `google-services.json` nebol spustený (build má `WARN`, release skript ho vyžaduje).
  Rules test stále používa `clearFirestore()` na celý demo projekt. Pomalé testy sa
  nerozdeľovali; najdlhšia trieda `DashboardScreenTest` 86,2 s. Medián/p95 z troch behov
  NOT VERIFIED.

### Wave 2E-B: uzavretie zvyškov (15. 12. 2026, lokálne, bez emulátora a bez stagingu)
- A (jeden zdroj portov): VERIFIED. `firestore.test.js` číta porty z `firebase.json`, 4 nové testy odmietnutia (`pnpm --dir functions test:rules` 13/13, exit 0).
- B (FirebaseApp reuse): VERIFIED lokálne. `ReusedFirebaseAppGuardTest` 1/1 v `:app:testDebugUnitTest`.
- C (cleanup bez globálneho `clearFirestore()`): VERIFIED lokálne. Cleanup maže len testovacie UID pred aj po teste.
- D (query scope): VERIFIED lokálne. `FirestoreQueryIsolationTest` 3/3 (A=3, B=1, cross-user a `collectionGroup` odmietnuté).
- E (chýbajúci `google-services.json`): release brána VERIFIED (`scripts/tests/test_wave2c.sh`, exit 0, v dočasnom fixture). Debug build bez súboru VERIFIED v dočasnej kópii repa bez `app/google-services.json` (`./gradlew :app:assembleDebug --no-daemon --max-workers=1`, EXIT=0, `BUILD SUCCESSFUL in 3m 15s`, Gradle hlási chýbajúci súbor ako varovanie). Skutočný `app/google-services.json` sa nedotknutý.
- F (výmaz účtu): DOKUMENTOVANÉ v `docs/account-deletion-contract-options.md`. Správanie sa nemení, čaká na rozhodnutie vlastníka.
- G (timeouty, p95): NOT VERIFIED. Len jeden plný beh (259/259, 18m08s).
- AVD smoke: NOT VERIFIED. BF_API30 a BF_Stock sa nenabootovali (ADB `unauthorized`, pády/timeouty QEMU). Appka nebola nainštalovaná ani spustená, Firebase presmerovanie na `demo-no-project` nie je dokázané.
- Zvyšné riziká: plný test suite nebol spustený po posledných zmenách, CI (JDK 21) nie je overené, `billingTokens.ownerUid` v cleanupe je overený len vo fixture, server-side zápis v `functions/` neoverený.
