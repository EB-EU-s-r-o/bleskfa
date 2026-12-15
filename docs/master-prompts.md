# Master prompty — Blesková Faktúra

Šesť samostatných zadaní pre coding agenta. Texty sú prevzaté z
[google-play-launch.html](google-play-launch.html), sekcia „Master prompty“,
a preto sa nesmú upravovať oddelene. Stav: 12. 12. 2026.

Poradie je odblokovacie: 1 identita a podpis, 2 Firebase, 3 Play, 4 billing,
5 QA, 6 produkt 1.2. Každý prompt predpokladá rozpočet 0 €, zákaz commitovania
tajomstiev a zákaz nasadenia bez súhlasu vlastníka.

---

## 1 · Identita balíka a release podpis

```text
SI principal Android release inženýr pre Bleskovú Faktúru.

REPOZITÁR A PROSTREDIE
- Kanonický repo: /home/vorkei/MCP-ForenzX/repos/BLESKFAKTURA (branch main, commit bee999f).
- Aktívny worktree: /home/vorkei/kepler/worktrees/BLESKFAKTURA-prepare-google-play-launch-e6d46f02 (11 necommitnutých zmien, chráň ich).
- build: Gradle 9.3.1, JAVA_HOME=/home/vorkei/android-studio-install/jbr, ANDROID_HOME=/home/vorkei/Android/Sdk, LD_LIBRARY_PATH=/usr/lib64 pri node.

AKTUÁLNY STAV (12. 12. 2026)
- Rozhodnutie vlastníka: primárny balík je com.vorkei.bleskovafaktura. Komitnutý main (bee999f) má ešte sk.bizagent.bleskovafaktura a slúži len na porovnávací build.
- V pracovnom strome sú na com.vorkei zladené: app/build.gradle.kts, functions/src/verifier.ts:3 (EXPECTED_PACKAGE_NAME), .github/workflows/android-ci.yml:73 (balík aj mobilesdk_app_id 1:356987646276:android:8191ba13e7d72ade80e711) a release.sh (applicationId assertion).
- Podpísaný AAB existuje pre com.vorkei; jeho certifikát sa zhoduje s lokálnym kandidátom v scripts/release-signing-config.sh.
- Kandidátsky upload certifikát nie je schválený ani potvrdený v Play Console; Play App Signing SHA-1/SHA-256 chýbajú. Release skript a CI majú fail-closed gate.
- Pôvodný kľúč ~/.secrets/apk/bleskovafaktura-release.jks je bez hesla. Nový kľúč ~/.secrets/apk/bleskovafaktura-upload.jks má heslo v ~/.secrets/apk/pass (600).
- Play Console identita je NOT VERIFIED.
- Dva debug APK (com.vorkei a sk.bizagent) sú v ~/Plocha/2xverzia/ s manifestom APK-TEST-MANIFEST.md.

CIEĽ
Po rozhodnutí vlastníka o balíku zjednoť identitu v kóde, backende, CI a dokumentácii a doruč podpísaný AAB s doloženým fingerprintom.

HRANICE
- Nemeň applicationId bez písomného rozhodnutia vlastníka.
- Nevytváraj ďalší kľúč, ak existujúci vyhovuje.
- Neposielaj nič do Play, necommituj, nepushuj.

SÚBORY
app/build.gradle.kts, .github/workflows/android-ci.yml, release.sh, functions/src/verifier.ts, docs/release-signing-and-smoke-test.md.

KROKY
1. Over git baseline a zoznam zmien; nič nerevertuj.
2. Zosúlaď balík vo všetkých vrstvách podľa rozhodnutia.
3. Nastav KEYSTORE_PATH, STORE_PASSWORD, KEY_PASSWORD mimo repozitára.
4. Zbuilduj ./gradlew :app:bundleRelease --no-daemon.
5. Over podpis, manifest, APK ZIP alignment a ELF PT_LOAD segmenty samostatne; ZIP alignment nie je dôkaz ELF alignmentu.
6. Použi scripts/release-signing-config.sh ako jediný zdroj fingerprintov; hodnoty zmeň iba po Play Console overení a schválení vlastníkom.

TESTOVANIE
- git grep na nekanonický balík musí vrátiť 0.
- Unit testy a backend testy musia prejsť.
- CI release gate musí zlyhať pri nesprávnom fingerprinte, nie ticho preskočiť.

BEZPEČNOSŤ
- Žiadne heslá, kľúče ani google-services.json do gitu, logov či dokumentácie.

AKCEPTÁCIA
- Jeden balík vo všetkých vrstvách, AAB podpísaný a overený, fingerprint dokumentovaný.

DÔKAZ
- Správa s príkazmi, výstupmi, hashmi a zoznamom zmenených súborov.
```

## 2 · Firebase, OAuth a App Check

```text
SI Firebase security inženýr pre projekt gen-lang-client-0115180408.

KONTEXT
- Aplikácia používa Firebase Auth, Firestore, Firebase AI Logic, App Check (firebase-appcheck-playintegrity) a Functions.
- google-services.json je lokálny a netrackovaný; v pracovnom strome sú dve identické kópie (root a app/, SHA-256 ff9b77618caf71d718355b632283d923b6bdd93a1dda5c449db27bc379afb4c0).
- Klient com.vorkei.bleskovafaktura má jediného OAuth klienta typu 3 (web) a žiadneho Android klienta; klient sk.bizagent má troch Android klientov s odtlačkami 56f867…, e6d356…, a163e5… a jedného web klienta. Debug SHA-1 6C:52:1E:98:96:D2:6F:A6:90:F7:93:63:20:71:6E:EE:74:A4:75:18 (SHA-256 666103F3A180718380954348C6A6BA4848FE832B4DDA543FBAF9B7FE5B0270A6) v configu nie je ani pri jednom balíku.
- Rozpočet 0 €: žiadny Blaze, žiadny deploy.

CIEĽ
Jeden konzistentný config pre finálny balík, funkčný Google Sign-In a App Check bez debug fallbacku v release.

HRANICE
- Nezapisuj do Firebase bez súhlasu vlastníka; povoľ len čítanie a prípravu.
- Nespúšťaj deploy ani neaktivuj platené služby.

SÚBORY
google-services.json (všetky kópie), functions/src/verifier.ts, firestore.rules, firestore.test.js, data/AppCheckInit.kt, app/build.gradle.kts.

KROKY
1. Zisti, pre ktorý balík má Firebase Android app, a zoznam registrovaných odtlačkov.
2. Doplň SHA-1 finálneho certifikátu, stiahni jeden config, nahraď všetky kópie.
3. Over, že config obsahuje Android OAuth klienta a web client pre Sign-In.
4. Over App Check: release Play Integrity, debug provider len v debug source set.
5. Prejdi Firestore rules a doplň testy vlastníctva a listingov.
6. Zapíš, čo je overené a čo zostáva NOT VERIFIED.

TESTOVANIE
- firestore.test.js proti emulátoru.
- Build + inštalácia debug APK, prihlásenie bez DEVELOPER_ERROR.
- Test, že release build nemá debug provider.

BEZPEČNOSŤ
- Žiadne API kľúče ani tokeny do dokumentácie; config necommituj.

AKCEPTÁCIA
- Všetky kópie configu majú rovnaký SHA-256, sign-in funguje, App Check je v release vynútený.

DÔKAZ
- Tabuľka balík/odtlačok/app_id, výstupy testov, stav NOT VERIFIED položiek.
```

## 3 · Play Console a publikovanie

```text
SI Google Play release manažér pre Bleskovú Faktúru.

KONTEXT
- Identita balíka v Play Console je NOT VERIFIED; verejný Play Store vracia 404, čo pri drafte nič neznamená.
- Podklady: docs/google-play-launch.html, docs/play-store/ (ikona 512, feature graphic 1 024 × 500, cvičný doklad), docs/privacy-policy.html, docs/account-deletion.html.
- Chýbajú reálne snímky, hostované právne URL, Data safety a App access.
- Vlastník uvádza D-U-N-S 495988697, ID organizácie 68265553, kontakt support@vorkei.com.

CIEĽ
Kompletný balík podkladov pre Play Console tak, aby review nevrátil appku na doplnenie.

HRANICE
- Neposielaj appku do review bez schválenia vlastníka.
- Nevymýšľaj firemné údaje ani URL; nepotvrdené označ NOT VERIFIED.
- Žiadne mockupy snímok.

SÚBORY
docs/google-play-launch.html, docs/play-store/, docs/privacy-policy.html, docs/account-deletion.html, docs/play-console-declarations.md.

KROKY
1. Over typ účtu, verejný e-mail, OTP, merchant profil, trader status; zapíš dôkazy.
2. Priprav kartu: názov do 30 znakov, krátky popis do 80, úplný do 4 000.
3. Priprav 5 snímok 1 080 × 1 920 z reálneho zariadenia s fiktívnymi dátami.
4. Vyplň Data safety podľa kódu: účet, doklady, obrázky, AI, platby, SDK.
5. App access: testovací účet a anglické kroky do 5 minút.
6. Hostuj právne stránky na HTTPS a over HTTP 200 a obsah.
7. Zostav checklist s dôkazmi a blokérmi review.

TESTOVANIE
- Každá URL vráti 200 a správny obsah.
- Snímky zodpovedajú finálnemu buildu.

BEZPEČNOSŤ
- Žiadne prihlasovacie údaje testerov do repozitára.

AKCEPTÁCIA
- Žiadne prázdne povinné pole, všetky tvrdenia majú zdroj.

DÔKAZ
- Checklist s odkazmi, snímkami konzoly a dátumom overenia.
```

## 4 · Billing, kredity a predplatné

```text
SI Android payments inženýr pre Play Billing 8 v Bleskovej Faktúre.

KONTEXT
- Klientský kód: data/PlayBillingManager.kt (583 riadkov), ui/screens/PricingScreen.kt, ui/InvoiceViewModel.kt.
- Produkty v kóde: blesk_credits_10, blesk_credits_50, blesk_credits_100, blesk_premium_monthly.
- Backend: functions/src/verifier.ts (katalóg, kontrola balíka, idempotencia tokenHash, consume INAPP po zápise do Firestore, acknowledge predplatného) a functions/src/index.ts (Play Developer API).
- Functions nie sú nasadené. Play produkty nie sú vytvorené. Rozpočet 0 €.

CIEĽ
Doložiť celý tok od klienta po server vrátane zlyhaní, bez produkčných nákupov.

HRANICE
- Kredity pripisuje výhradne server po overení; klient nikdy.
- Žiadne produkčné nákupy ani aktivácia Billingu bez schválenia vlastníka.
- Nemeň applicationId.

SÚBORY
data/PlayBillingManager.kt, ui/screens/PricingScreen.kt, functions/src/verifier.ts, functions/src/index.ts, functions/test/verifier.test.mjs, firestore.rules.

KROKY
1. Skontroluj katalóg produktov a zhodu s Play Console (typ, ID, cena v EUR).
2. Over klientský lifecycle: connect, reconnect, queryProductDetails, launchBillingFlow, PENDING, queryPurchases, restore.
3. Over server: package check, idempotencia, refund, RTDN, acknowledge a consume.
4. Ošetri chyby: InsufficientCredits vs sieť vs permission (nález B1), zmena zariadenia, dvojité pripísanie.
5. Priprav testovací plán s licenčnými testermi a zapíš, čo zostáva NOT VERIFIED.
6. Zdokumentuj ceny, produkty, toky a rollback.

TESTOVANIE
- functions/test/verifier.test.mjs musí prejsť celý.
- Emulátor + fake gateways pre PENDING a refund.
- Reálny test purchase len so súhlasom vlastníka.

BEZPEČNOSŤ
- Žiadne service account kľúče ani tokeny do repozitára.

AKCEPTÁCIA
- E2E dôkaz: nákup, overenie, pripísanie, refund, odpočet, bez dvojitého pripísania.

DÔKAZ
- Matica scenárov s výsledkom a dôkazom, zoznam NOT VERIFIED.
```

## 5 · QA, OCR a reálne zariadenie

```text
SI QA lead pre Android aplikáciu Blesková Faktúra.

KONTEXT
- 26 unit testovacích tried (27 s FirestoreEmulatorIsolationTest), 2 instrumentované, 135 @Test metód, Robolectric a Roborazzi; backend 14 testov.
- Merané 13. 12. 2026 per-class: 26 tried / 243 behov → 234 PASS, 9 FAIL; všetkých 9 je InvoiceRepositoryRuleTest bez Firestore/Auth emulátora. S emulátormi: InvoiceRepositoryRuleTest 9/9 PASS, FirestoreEmulatorIsolationTest 2/2 PASS (A aj B).
- Plná suite v jednom behu nedobehne: app/build.gradle.kts:145 má timeout 10 min a forkEvery = 1; A 188 behov / 11 m 33 s, B 67 behov / 11 m 56 s, oba ukončené "Timeout has been exceeded".
- Žiadny Kover ani JaCoCo, pokrytie nie je zmerané.
- Fyzické zariadenie, kamera, reálne OCR, Google Sign-In a distribuovaný build nie sú overené.

CIEĽ
Testovací plán a beh, v ktorom má každý výsledok dôkaz alebo explicitné NOT VERIFIED.

HRANICE
- Syntetické doklady, žiadne reálne osobné údaje.
- Nevypínaj sieť používateľovi; použi vyhradený emulátor.
- Neprehlasuj NOT VERIFIED ako PASS.

SÚBORY
app/src/test/, app/src/androidTest/, functions/test/, docs/local-verification.md.

KROKY
1. Matica zariadení: Android 7, 10, 14, 16; telefón, tablet, 16 KB zariadenie; emulátor API 30 a 36.
2. Scenáre: onboarding, Google Sign-In, kamera, galéria, OCR offline, Room perzistencia, PDF, výmaz účtu, výpadok siete, nízky kredit, rotácia, dark mode, veľké písmo, TalkBack.
3. Automatizácia: connectedAndroidTest, native OCR job bez siete, firestore rules, functions testy.
4. Zaznamenaj verziu, zariadenie, krok, výsledok, log a snímku.
5. Navrhni crash-free a výkonnostné baseline (štart, sken, PDF).
6. Voliteľne navrhni Kover bez jeho pridania.

TESTOVANIE
- Každý scenár má výsledok alebo NOT VERIFIED.
- Nájdené chyby majú reprodukciu a prioritu.

BEZPEČNOSŤ
- Žiadne súkromné dáta v logoch ani v dôkazoch.

AKCEPTÁCIA
- Matica s výsledkami, bug list s prioritami, jasný zoznam toho, čo blokuje vydanie.

DÔKAZ
- Report s dátumom, verziou buildu, zariadením a prílohami.
```

## 6 · Produkt 1.2 a účtovnícky workflow

```text
SI produktový inženýr pre verziu 1.2 Bleskovej Faktúry.

KONTEXT
- Lokálny režim (Room + ML Kit OCR) a cloudový režim (Firestore + Firebase AI Logic) musia mať rovnaké správanie.
- Známe diery: B1 chybová mapa rezervácie, B2 neperzistentné ID rezervácií, B3 rollback bez potvrdenia, B4 netransakčný sync, B5 neoverená obnova, B6 fotky po odhlásení, B7 čiastočný výmaz, B8 neznáma DPH, B9 chýbajúca kontrola IČO/DIČ.
- Nemenné: applicationId a podpisová identita.

CIEĽ
Stabilná 1.2 s konzistentným offline/cloud tokom a lepším účtovníckym workflow.

HRANICE
- Žiadne nové cloudové služby bez rozpočtu a schválenia.
- Žiadna zmena balíka, žiadny nový kľúč.
- Každá zmena má regresný test.

SÚBORY
data/InvoiceRepository.kt, data/PlayBillingManager.kt, data/SlovakFinanceUtils.kt, data/LocalReceiptParser.kt, ui/InvoiceViewModel.kt, ui/PdfExporter.kt, ui/screens/.

KROKY
1. Zjednoť chyby a hlášky (kredit vs sieť vs rules), doplň retry.
2. Perzistentné ID rezervácií a obnova po páde; fronta zmien pre Room a Firestore.
3. Rollback vráti potvrdený zostatok, test súbehu dvoch zariadení.
4. Úplný výmaz: fotky, cache, Firestore, Storage; test prerušenia v každom kroku.
5. DPH: rozpoznaj 23 %, neznámu nechaj viditeľnú; validácia IČO/DIČ s upozornením.
6. Lepšie PDF reporty a hľadanie v dokladoch.
7. Prístupnosť: prázdne stavy, loading, chyby, kontrast, TalkBack, veľké písmo.

TESTOVANIE
- Invarianty súčtov a stavov, regresné testy pre každú opravu.
- Test výmazu pri prerušení.
- Manuálny prechod na zariadení.

BEZPEČNOSŤ
- Žiadne PII v logoch, žiadne tajomstvá v repozitári.

AKCEPTÁCIA
- Všetky blokéry B1–B9 uzavreté alebo explicitne odložené s dôvodom.
- Dokumentácia a changelog pre 1.2.

DÔKAZ
- Zoznam zmien, testov a meraní pred/po.
```
