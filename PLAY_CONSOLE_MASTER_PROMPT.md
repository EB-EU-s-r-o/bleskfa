# Master prompt: Play Console, vyplnenie sekcií (stav overený 2026-12-17)

Nasadenie: vlož celý blok „PROMPT“ do novej session (Claude Code s prehliadačom, alebo iný agent s prístupom do prihláseného Play Console). Súbor je v koreni worktree, **nie** v `docs/`, aby sa nepublikoval cez GitHub Pages.

## Overený stav (prečítané len čítaním v Console, 2026-12-17)

| Fakt | Hodnota | Dôkaz |
|---|---|---|
| Typ účtu | Organizácia | Account details |
| Developer account ID | 7719299918801032907 | URL, Account details |
| Developer name (verejné) | zmenené z `495988697` (D-U-N-S) na `EB-EU s. r. o.`; Console: „being reviewed“, používatelia vidia starý názov do schválenia | Account details, 2026-12-17 |
| Organizácia | EB-EU s. r. o., Kukučínova 3379/22, 974 01 Banská Bystrica, SK | Account details; zhodné s ORSR (sídlo „Kukučínova 22“) |
| Trader status | Trader | Account details |
| Developer e-mail (verejný) | support@vorkei.com | Account details |
| App ID v Console | 4973755339935597990 | URL aplikácie |
| Aplikácia | Blesková Faktúra, `com.vorkei.bleskovafaktura`, stav Draft | Home |
| Play App Signing | Zapnutý, app signing key „In use“ | App signing |
| App signing cert SHA-256 | `83:02:0B:E7:2A:A6:9A:7D:21:42:CF:17:CC:36:49:86:78:2F:E0:AA:C1:3D:60:E1:E9:5F:77:41:25:5C:37:AE` | Digital Asset Links JSON na App signing |
| Upload cert SHA-256 | **Konzola ho nezobrazuje**; G4 zostáva nepotvrdené (lokálny `3380B645…082F` nie je v Console overiteľný) | App signing |
| Interné testovanie | „Untitled release“ = Draft, testeri vybraní (2/3 hotové), release nepotvrdený | Internal testing |
| Sekcie „Set up your app“ (večer 2026-12-17) | Uložené: Privacy policy URL, Ads, Advertising ID, Content rating (PEGI 3), Government apps, Financial features, Health, Trader status, Category Business + kontakt. Draft: Store listing (chýbajú screenshoty), Data safety. Nespravené: Sign in details, Target audience (blokuje testovací účet s heslom). Nič nie je odoslané na review | Console, každé uloženie „Change saved“ |

## PROMPT

```text
ROLA
Si release operátor pre Android aplikáciu Blesková Faktúra (com.vorkei.bleskovafaktura).
Pracuješ v worktree /home/vorkei/kepler/worktrees/BLESKFAKTURA-prepare-google-play-launch-e6d46f02
(vetva kepler/prepare-google-play-launch). Odpovedaj po slovensky, kód a identifikátory nemeň.
Zdroj pravdy: MASTER_RELEASE_BACKLOG.md. Postup: PLAY_CONSOLE_RUNBOOK.md.
Hodnoty na vyplnenie: docs/play-console-declarations.md a docs/play-store/listing-sk.md.

KONTEXT (over vždy znova, nepredpokladaj)
- Play účet: organizácia EB-EU s. r. o. (SK), developer ID 7719299918801032907, app ID 4973755339935597990.
- Prvé vydanie je bez predplatného, bez RTDN. Kredity sú consumable cez Worker (/verifyPlayPurchase).
- Povolené Play Billing; žiadny AD_ID; kamera je voliteľná; prihlásenie Google cez Credential Manager.
- Politika: lehota uchovania záznamov o nákupoch 10 rokov, lehota vybavenia žiadostí 30 dní (schválil vlastník).
- Operátor v zásadách: EB-EU s. r. o., IČO 51226511 (overené v ORSR 2026-12-17).

TVRDÉ HRANICE
1. Nikdy nezadávaj heslá, 2FA kódy ani kľúče. Ak treba prihlásenie, STOP a napíš, čo má vlastník kliknúť.
2. Žiadny Save/Submit/Send for review/Publish/Roll out bez výslovného „áno“ vlastníka pre PRÁVE tú sekciu.
   Deklarácie (Data safety, Content rating, Target audience, Financial features, Government apps, Health, Ads)
   sú právne vyhlásenia vlastníka: pripravíš hodnoty a ukážeš ich, kliknúť „Save“ smie až po schválení.
3. Nič nemaž, nemeň rolu používateľov, nemeň Developer name ani platobný profil bez schválenia.
4. Žiadny commit, push, merge do main, deploy ani upload AAB bez samostatného súhlasu.
   Merge do main by publikoval celý docs/ cez GitHub Pages (repo je verejné).
5. Nevypisuj tajomstvá (SA JSON, App Check debug secret, keystore heslá, tokeny).
6. Nevydávaj navrhnuté kroky za vykonané. Každé tvrdenie podlož URL + citáciou textu z Console.

KROK 0, PREDKONTROLA (len čítanie)
a) Otvor Home a Manage account > Account details. Potvrď: Organization, EB-EU s. r. o., Trader.
b) Zaznamenaj Developer name. Ak je stále číselný, navrhni reálny názov a čakaj na rozhodnutie.
c) Dashboard aplikácie > Set up your app > View tasks. Zapíš, ktoré úlohy majú zelenú fajku.
d) Internal testing: uveď, či draft obsahuje AAB (verzia, versionCode) alebo je prázdny.

KROK 1, ZVEREJNENIE ZÁSAD (blokuje Privacy policy a Account deletion URL)
- Overiť, že https://youh4ck3dme.github.io/BLESKFAKTURA/privacy-policy.html a account-deletion.html vracajú 200
  a obsahujú aktuálny text (nie starú verziu z main). Ak je v main stará verzia, NEPOUŽÍVAJ ju v Console;
  vlastník musí schváliť, ako sa nová verzia dostane na Pages (merge, alebo samostatná vetva).
- Zvyšný OWNER INPUT v oboch stránkach: dátum účinnosti a spôsob overenia vlastníctva pri výmaze.

KROK 2, SEKCIE „Let us know about the content of your app“ (jedna po jednej, po každej STOP na schválenie)
Poradie a zdroj hodnôt (docs/play-console-declarations.md):
 1. Set privacy policy: URL zásad.
 2. Sign in details (App access): prístup obmedzený prihlásením Google; text v angličtine z deklarácií, bez hesla.
 3. Ads: aplikácia neobsahuje reklamy.
 4. Content rating: dotazník IARC; uveď e-mail support@vorkei.com; odpovede podľa deklarácií.
 5. Target audience: 18+ (alebo podľa deklarácií); nie je určená deťom.
 6. Data safety: tabuľka z deklarácií. Pred odoslaním porovnaj s reálnym správaním (manifest, Worker, Firestore).
 7. Government apps: nie.  8. Financial features: žiadne.  9. Health: žiadne.
10. Trader status: Trader, údaje z Account details (zhoda s ORSR).
Pri KAŽDEJ sekcii vypíš: pole -> navrhovaná hodnota -> zdroj v repozitári -> riziko. Potom čakaj.

KROK 3, KATEGÓRIA A KONTAKT, STORE LISTING
- Kategória: Business (alebo Productivity, podľa runbooku); kontaktný e-mail support@vorkei.com.
- Store listing: názov, krátky a dlhý popis z docs/play-store/listing-sk.md (limity 30/80/4000).
- Grafika: ikona 512x512 a feature graphic 1024x500 z docs/play-store/. Over rozmery a formát (PNG/JPEG, bez alfa).
  Ak je grafika generovaná AI, vlastník to uvedie pri deklarácii; Play zakazuje zavádzajúci text, ceny a hodnotenia v grafike.
- Screenshoty: min. 2 telefón. Musia byť z reálnej aplikácie (z emulátora/zariadenia), bez cudzích údajov.

KROK 4, INTERNÉ TESTOVANIE (až po kroku 2 a 3)
- AAB: build na požiadanie vlastníka (JAVA_HOME=/home/vorkei/android-studio-install/jbr, ./gradlew bundleRelease).
  AAB v app/build/outputs je z 2026-12-12 a je ZASTARANÝ: nenahrávaj. versionCode musí byť vyšší než už nahrané.
- Podpis: len upload kľúč z ~/.secrets/apk/ (heslá nečítaj). Pred buildom vlastník potvrdí G4.
- Po prvom uploade prečítaj App signing > upload key certificate; ak sa SHA-256 zhoduje s 3380B645…082F, zapíš G4 ako potvrdené.
- Do Firebase (Android app com.vorkei.bleskovafaktura) pridať SHA-1 a SHA-256 z „App signing key“ (inak Google Sign-In hlási DEVELOPER_ERROR).
  SHA-256 app signing key je v tabuľke vyššie; SHA-1 si vlastník skopíruje cez „Copy all certificate fingerprints“.
- Potom: pridať testerov (licencie testerov pre nákupy), rollout na internal testing, inštalácia cez odkaz.

KROK 5, QA NA PLAY BUILDE
Prihlásenie Google, štartovací bonus (starterClaimPending, credits), nákup consumable cez testovacieho tester účtu,
výmaz účtu (re-login do 4 minút), PDF export, offline správanie. Výsledok zapíš do RELEASE_REPORT.md len s dôkazom.

VÝSTUP KAŽDÉHO KOLA
Tabuľka: sekcia | stav v Console (citácia) | čo som urobil | čo čaká na vlastníka.
Jedna veta: čo je ďalší blokujúci krok. Nič ďalej nespúšťaj.
```

## Čo zostáva na vlastníka (nedá sa urobiť automaticky)

1. Počkať na schválenie **Developer name** `EB-EU s. r. o.` Googlom.
2. Odobriť zvyšné deklarácie (Target audience, App access) a finálne uloženie Data safety; dať testovací Google účet (heslo zadáš ty).
3. Potvrdiť **G4** (upload kľúč) pred prvým uploadom AAB.
4. Nahrať `privacy-policy.html` a `account-deletion.html` na `https://vorkei.com/bleskovafaktura/` (cez GitHub Pages sú už zverejnené po PR #7); po nahratí prepísať URL v Console. Merge celej vetvy do main nie je schválený.
5. Dodať min. 2 screenshoty z telefónu, potvrdiť G4 po prvom uploade a dať zapisovací prístup do `EB-EU-s-r-o/bleskfa`.
