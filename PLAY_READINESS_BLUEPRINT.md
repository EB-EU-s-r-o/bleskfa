> **NAHRADENÉ** dokumentom [MASTER_RELEASE_BACKLOG.md](MASTER_RELEASE_BACKLOG.md) (2026-12-16).
> Obsah je zlúčený (mapovanie fáz na úlohy v sekcii *Zdroje*). Tento súbor sa už neaktualizuje.

# Blueprint: zvyšných 39,5 % do Google Play produkcie

Východisko: [RELEASE_AUDIT.md](RELEASE_AUDIT.md) — **60,5 %** (2026-12-16).
Cieľ: **100 %** = aplikácia `com.vorkei.bleskovafaktura` schválená v produkcii.
Každý krok má vlastníka (**TY** = klik v konzole / rozhodnutie, **AGENT** = kód, dokument, test),
zisk v percentách a podmienku „hotovo“. Kroky idú v poradí závislostí; ďalšia fáza začína až
po splnení brány predchádzajúcej.

## Prehľad ziskov

| Fáza | Obsah | Zisk |
|---|---|---|
| 1 | Kód: backend URL v release, výmaz účtu, R8 | +6,0 % |
| 2 | Podpis a podpísaný AAB cez `release.sh` | +5,5 % |
| 3 | Interný test, App Check, produkty | +3,25 % |
| 4 | Smoke test release + screenshoty | +5,0 % |
| 5 | Právne dokumenty, Data Safety, výmaz v appke aj cez web | +9,0 % |
| 6 | Store listing + App Content | +7,0 % |
| 7 | Uzavretý test → produkcia | +3,75 % |
| | **Spolu** | **+39,5 %** |

---

## Fáza 1 — Kód (AGENT, ~½ dňa) · +6,0 %

| # | Úloha | Zisk | Hotovo, keď |
|---|---|---|---|
| 1.1 | Trvalá adresa Workera pre release: `blesk.backendBaseUrl` do `gradle.properties` (alebo CI variable) | +5,0 | `release.sh --audit` hlási PASS backend URL bez exportu premennej |
| 1.2 | Výmaz účtu: pred `FirebaseUser.delete()` re-autentifikácia cez Google; poradie Auth → Firestore tak, aby nevznikol polovičný stav | (fáza 5) | na telefóne: zmazanie → Auth používateľ zmizne z konzoly, `users/{uid}` neexistuje, `starterGrants` zostáva |
| 1.3 | Overiť R8: `./gradlew :app:minifyReleaseWithR8` prejde, release smoke bez pádu | +1,0 | build PASS + fáza 4 bez `ClassNotFound` |
| 1.4 | Unit test pre 1.2, celé `./release.sh --test` zelené | — | 0 fail |

**Brána 1:** `--test` zelený, diff skontrolovaný → **TY** schváliš commit a merge do `main`
(dovtedy `main` = legacy `sk.bizagent…`).

## Fáza 2 — Podpis (TY + AGENT, ~1 h) · +5,5 %

| # | Úloha | Kto | Zisk |
|---|---|---|---|
| 2.1 | Play Console → *Test and release → App integrity* → porovnať *Upload key certificate* SHA-256 s `3380B645…082F` (`scripts/release-signing-config.sh`) | TY | — |
| 2.2 | Ak sa zhoduje: `UPLOAD_CERT_APPROVED="true"`. Ak Play ešte upload kľúč nemá, prvý upload ho nastaví — potom potvrdiť | AGENT po tvojom „zhoduje sa“ | +1,5 |
| 2.3 | Lokálne nastaviť `KEYSTORE_PATH`, `STORE_PASSWORD`, `KEY_PASSWORD` (heslá zadávaš ty) | TY | — |
| 2.4 | `./release.sh --build` → podpísaný AAB, jarsigner, 16 KB, `build/release-report.md` | AGENT | +4,0 |

**Brána 2:** report má `Verification | PASS`, SHA-256 AAB zapísaný. Nový kľúč sa nikdy negeneruje.

## Fáza 3 — Interné testovanie a integrácie (TY, ~1 h) · +3,25 %

| # | Úloha | Kto | Zisk |
|---|---|---|---|
| 3.1 | Nahrať AAB do *Internal testing*, pridať seba ako testera, *Start rollout* | TY | +2,25 |
| 3.2 | *App integrity → App signing key certificate* → SHA-1/SHA-256 poslať agentovi → `PLAY_APP_SIGNING_CERT_*` + approved | TY → AGENT | (podmienka 3.3) |
| 3.3 | Firebase App Check → Android app → **Play Integrity** → vložiť App signing SHA-256; v Play Console prepojiť Play Integrity API s projektom `gen-lang-client-0115180408`. **Enforce nezapínať.** | TY | (podmienka fázy 4) |
| 3.4 | *Monetize → Products*: vytvoriť `blesk_credits_10`, `blesk_credits_50`, `blesk_credits_100` (spotrebné), ceny v EUR, aktivovať | TY | +1,0 |
| 3.5 | Predplatné `blesk_premium_monthly`: **odporúčam spustiť bez neho** (vyžaduje RTDN cez Pub/Sub = billing). Spotrebné kredity overuje Worker pri nákupe a RTDN nepotrebujú | TY rozhodne | — |
| 3.6 | Overiť Play API: agent zopakuje test servisného účtu (`bf-worker`) — očakávané 400/404 *purchase token*, nie *No application found* | AGENT | — |

**Brána 3:** interný test dostupný v Play Store na tvojom telefóne, Play API odpovedá.

## Fáza 4 — Smoke test release + screenshoty (AGENT + TY, ~2 h) · +5,0 %

Inštalácia **z Play Store** (interný test), nie cez adb.

| # | Scenár | Očakávanie |
|---|---|---|
| 4.1 | Nový Google účet | profil, `claimStarterCredits` → `granted`, 10 kreditov (Play Integrity, nie debug token) |
| 4.2 | Sken dokladu (lokálne OCR + AI) | doklad uložený, kredit −1 pri AI |
| 4.3 | Export PDF a zdieľanie | PDF sa otvorí |
| 4.4 | Testovací nákup `blesk_credits_10` (license tester) | Worker `verifyPlayPurchase` → +10, opakovanie bez dvojitého pripísania |
| 4.5 | Výmaz účtu (fáza 1.2) | Auth + Firestore zmazané, opätovná registrácia → 0 kreditov |
| 4.6 | Screenshoty 1080 × 1920 (9:16), 5 ks: Prehľad · Sken · Kontrola údajov · Detail dokladu · PDF | fiktívne dáta, žiadne osobné údaje |

Zisk: screenshoty +5,0 %. Scenáre 4.1–4.5 sú dôkazom pre R8 (1.3), výmaz (5.4) a nákupy (3.4).

**Brána 4:** všetkých 6 scenárov PASS s logmi Workera a screenshotmi v `docs/play-store/`.

## Fáza 5 — Právne a Data Safety (AGENT pripraví, TY schváliš) · +9,0 %

| # | Úloha | Zisk |
|---|---|---|
| 5.1 | Privacy policy: odstrániť „návrh“, doplniť prevádzkovateľa (EB-EU s. r. o., IČO, adresa), spracovateľov (Google Firebase/AI, **Cloudflare**), trvalý **hash Google ID** (`starterGrants`) a jeho účel (ochrana proti zneužitiu bonusu), retenciu nákupov | +2,0 |
| 5.2 | Data Safety tabuľka pripravená presne podľa formulára (Collected/Shared, účel, povinné/voliteľné, šifrovanie, možnosť výmazu) | +2,0 |
| 5.3 | `account-deletion.html`: postup v aplikácii + e-mailová žiadosť, lehota vybavenia (napr. 30 dní), čo sa maže a čo zostáva (hash identity, záznamy nákupov z účtovných dôvodov) | +2,5 |
| 5.4 | Výmaz v aplikácii (fáza 1.2) overený vo fáze 4.5 | +2,5 |
| 5.5 | Publikovať obe stránky na GitHub Pages (už bežia), zapísať URL do Play Console | — |

**Brána 5:** obe URL vracajú 200 bez slova „návrh“, texty schválené tebou.

## Fáza 6 — Store listing a App Content (TY v konzole, AGENT dodá texty) · +7,0 %

| # | Položka | Návrh | Zisk |
|---|---|---|---|
| 6.1 | Kategória | **Business**, tagy: faktúry, výdavky | +1,5 |
| 6.2 | Dlhý popis | doplniť platené funkcie: kredity, AI extrakcia, čo je zadarmo | +0,6 |
| 6.3 | Web podpory | stránka na GitHub Pages + `support@vorkei.com` | +0,9 |
| 6.4 | App Access | Google prihlásenie: vytvoriť testovací Google účet pre recenzenta (heslo zadávaš ty v konzole), postup krok za krokom, kde sú kredity | +1,6 |
| 6.5 | Content rating (IARC) | nástroj na prácu, bez násilia/UGC zdieľania/hazardu → očakávané PEGI 3 / Everyone | +1,2 |
| 6.6 | Target audience | 18+, nie je pre deti | +1,2 |
| 6.7 | Ads | „Nie, aplikácia neobsahuje reklamy“ | — (hotové) |
| 6.8 | Financial features | „Žiadne“ (nejde o pôžičky, investície, platby medzi ľuďmi); nákupy cez Play Billing | (fáza 3.4) |
| 6.9 | Ostatné vyhlásenia | Government apps: nie; News: nie; Health: nie; Data safety z 5.2 | — |

Pozn.: 6.1–6.3 = Listing (+3,0), 6.4–6.6 = App Content (+4,0).

**Brána 6:** v Play Console *Dashboard → Set up your app* všetko zelené.

## Fáza 7 — Uzavretý test → produkcia (TY) · +3,75 %

| # | Úloha |
|---|---|
| 7.1 | *Account details*: overiť typ účtu. **Organizácia** (EB-EU s. r. o.) → požiadavka 12 testerov × 14 dní neplatí, ide sa rovno na žiadosť o produkciu |
| 7.2 | Ak je osobný účet založený po 13. 11. 2023: uzavretý test, 12 testerov nepretržite 14 dní, potom *Apply for production* |
| 7.3 | Produkcia: staged rollout 20 % → sledovať Android vitals, Worker logy (`wrangler tail`), Firestore → 100 % |
| 7.4 | Po vydaní: zmazať debug tokeny App Check, zálohovať keystore offline, zapísať verziu do `RELEASE_REPORT.md` |

---

## Brány a zákazy počas celého plánu

- Produkčný deploy (Worker, rules, Functions), commit/merge, upload a publikovanie len po tvojom výslovnom „áno“.
- Heslá, kľúče a tokeny zadávaš ty; agent ich nevypisuje ani nevkladá do formulárov.
- Žiadny nový podpisový kľúč. Žiadne zapnutie Blaze bez tvojho rozhodnutia.
- Každý krok končí dôkazom (príkaz + výstup, screenshot, log), nie tvrdením.

## Kritická cesta

```
1 (kód) ─► merge ─► 2 (podpis) ─► 3.1 upload ─► 3.2–3.3 App Check ─► 4 (smoke + screenshoty) ─► 6 ─► 7
                                   5 (právne) beží paralelne od fázy 1 ──────────────────────────┘
```

Najkratší realistický čas: **2–3 pracovné dni** pri organizačnom účte (bez 14-dňového testu),
**~3 týždne** pri osobnom účte.
