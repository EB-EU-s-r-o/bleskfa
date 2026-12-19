# Play Console — ručné kroky (Erik)

Postup pre `com.vorkei.bleskovafaktura` 1.1 (2), prvé vydanie bez predplatného. Stav úloh sa vedie
iba v `MASTER_RELEASE_BACKLOG.md`; tu je poradie a hodnoty. Zdroj pre Clauda: master prompt 3 v
`docs/master-prompts.md`. Stav: 2026-12-17.

**Stav k 2026-12-17 večer:** vlny 0.1, 0.2, 1.x a 2.1, 2.3, 2.4, 2.7, 2.8 sú v Console uložené (draft, neodoslané). 2.6 Data safety je
draft. 2.2 App access a 2.5 Target audience čakajú na testovací Google účet. Vlny 3 až 6 sa nezačali. Podrobnosti a dôkazy sú v backlogu.

**Pravidlá:** Save, Submit, Accept, heslá, banka a daň sú iba tvoje. Claude pripraví hodnoty a po
kroku overí výsledok. Názvy menu sa v Console menia; ak sa líšia, pošli screenshot a neklikaj naslepo.
Do chatu pošli iba verejné veci: odtlačky certifikátov, screenshoty bez hesiel, URL.

## Čo robí kto

| Kto | Čo |
|---|---|
| **ERIK (klik v Console)** | účet, pozvánka SA, platobný profil, trader, vytvorenie aplikácie, App content, upload AAB, produkty, listing, publikovanie |
| **ERIK (terminál)** | `KEYSTORE_PATH`, `STORE_PASSWORD`, `KEY_PASSWORD` a `./release.sh --build` (heslá nikdy do chatu) |
| **ERIK (Firebase Console)** | pridanie odtlačkov App signing certifikátu, App Check Play Integrity |
| **CLAUDE** | texty, Data safety podklad, právne stránky, kontrola rozmerov, API probe, curl URL, zápis do backlogu |

## Vlna 0 — účet (môžeš hneď)

| # | Klik | Hodnota / dôkaz | Úloha |
|---|---|---|---|
| 0.1 | Account details | typ **Organization**, overenie dokončené; pošli screenshot | T-01, G3 |
| 0.2 | Trader status (nový účet ho má vyplniť hneď; oficiálny termín pre staré účty 1. 2. 2027) | firma ponúka platené nákupy, takže trader; kontakt sa zobrazí verejne v EÚ | rozhodnutie Erika |
| 0.3 | Users and permissions, Invite new users | e-mail `bf-worker@gen-lang-client-0115180408.iam.gserviceaccount.com`; práva „View financial data, orders, and cancellation survey responses“ a „Manage orders and subscriptions“ | F-03 |
| 0.4 | Payments profile (obchodný profil) | bankové a daňové údaje zadávaš iba ty; je podmienkou predaja nákupov | pre A-09 |
| 0.5 | Settings, License testing | pridaj Gmail účty testerov nákupov | T-03 |

Po pozvánke Claude spraví read-only probe; ak vráti 404 aplikácie, buď pozvánka ešte nie je účinná, alebo
aplikácia chýba. Dokumentácia Google propagačnú lehotu neuvádza, preto skús znova neskôr.

## Vlna 1 — vytvorenie aplikácie

| # | Klik | Hodnota |
|---|---|---|
| 1.1 | All apps, Create app | názov `Blesková Faktúra` (do 30 znakov), jazyk slovenčina, App, Free, kontakt `support@vorkei.com`; zaškrtni Developer Program Policies, US export laws a Play App Signing Terms |
| 1.2 | Package name | **`com.vorkei.bleskovafaktura`**; podľa dokumentácie Google sa registruje pri vytvorení aplikácie a potom sa nedá zmeniť; over, kde ho Console žiada |
| 1.3 | Store settings | kategória **Business**, tagy (faktúry, výdavky), kontakt `support@vorkei.com`, web podpory | A-01, A-03 |

## Vlna 2 — App content (po tom, čo Claude odovzdá podklady A1 až A4)

| # | Sekcia | Hodnota | Úloha |
|---|---|---|---|
| 2.1 | Privacy policy | `https://youh4ck3dme.github.io/BLESKFAKTURA/privacy-policy.html` až keď je text schválený a bez slova „návrh“ | A-10 |
| 2.2 | App access | prístup iba cez Google prihlásenie; vlastný testovací Google účet (heslo zadáš ty) a anglické kroky od Clauda | A-04 |
| 2.3 | Ads | nie (žiadne reklamy) | A-07 |
| 2.4 | Content rating | dotazník IARC, kategória nástroj, bez UGC, hazardu, násilia | A-05 |
| 2.5 | Target audience | iba 18+; odpovede musia sedieť s Data safety a IARC | A-06 |
| 2.6 | Data safety | podľa tabuľky P-04 od Clauda; výmaz účtu: URL `account-deletion.html` | P-05, P-07 |
| 2.7 | Financial features | žiadne finančné funkcie | A-08 |
| 2.8 | Government, News, Health, COVID, Advertising ID | všetko nie; zlúčený manifest nemá AD_ID | A-11 |

Cieľ: Dashboard, Set up your app bez červených úloh.

## Vlna 3 — prvé vydanie (po podpísanom AAB z promptu 1)

| # | Klik | Poznámka | Úloha |
|---|---|---|---|
| 3.1 | Testing, Internal testing, Create new release | prijmi Play App Signing; nahraj **iba** nový AAB z `./release.sh --build`; AAB z 12. 12. je zastaraný | T-02 |
| 3.2 | Internal testing, Testers | zoznam e-mailov, rollout | T-03 |
| 3.3 | App integrity | skopíruj SHA-1 a SHA-256 **App signing key certificate** a SHA-256 **Upload key certificate** a pošli ich Claudovi | B-08, C2 |
| 3.4 | Firebase Console, Add fingerprint | SHA-1 a SHA-256 App signing aj upload certifikátu do Android app `com.vorkei.bleskovafaktura`; bez toho zlyhá Google Sign-In z Play buildu | **navrhované rozšírenie C3, čaká na schválenie** |
| 3.5 | App Check a App integrity | Play Integrity so SHA-256 App signing certifikátu; prepojiť Play Integrity API s projektom | C3 |

## Vlna 4 — monetizácia (po prvom uploade a platobnom profile)

| # | Klik | Hodnota |
|---|---|---|
| 4.1 | Monetize with Play, Products, jednorazové produkty | `blesk_credits_10`, `blesk_credits_50`, `blesk_credits_100`; ceny v EUR (kód počíta s 1,99, 4,99, 7,99); aktivovať |
| 4.2 | Subscriptions | **nezakladať** nič (`blesk_premium_monthly` mimo rozsahu, G1) |

Ide o A-09; potom Claude spustí F-04 s license testerom.

## Vlna 5 — listing (po smoke z Play buildu)

Main store listing: popisy od Clauda (A-02), ikona 512, feature graphic 1024 x 500 a 5 screenshotov
1080 x 1920 zo skutočnej aplikácie z Play (V-04, V-06).

## Vlna 6 — Go/No-Go a produkcia

Až po zelenom Go/No-Go v backlogu a tvojom výslovnom súhlase: produkcia, staged rollout 20 %, potom 100 % (T-09). Uzavretý test 12 x 14 sa nerobí; do T-08 sa zapíše N/A s dôkazom z 0.1.

## Pozor pred merge do `main`

GitHub Pages beží z `main:/docs` a repo je verejné. Na `main` sú dnes iba `privacy-policy.html` a
`account-deletion.html`. Merge tejto vetvy by zverejnil celý `docs/` vrátane interných dokumentov.
Rozhodni to pred G-05.

## Zdroje

- Pravidlo testerov: <https://support.google.com/googleplay/android-developer/answer/14151465>
- Prístup service accountu: <https://developers.google.com/android-publisher/getting_started>
- Trader status: <https://support.google.com/googleplay/android-developer/answer/17594752>
- Registrácia package name: <https://developer.android.com/developer-verification/guides/google-play-console>
- Vytvorenie aplikácie: <https://support.google.com/googleplay/android-developer/answer/9859152>
