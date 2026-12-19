# Výmaz účtu: možné kontrakty (návrh na rozhodnutie vlastníka)

Stav: návrh, bez zmeny správania. Overené na pracovnom strome `bee999f`, súbor
`app/src/main/java/com/example/data/InvoiceRepository.kt`, funkcia `deleteAccount`
(riadky 668–712).

## Čo kód dnes robí

1. `stopCloudSync()`, potom lokálne mazanie: fotky, Room faktúry, štatistiky, dočasné
   súbory. Toto beží **pred** cloud krokom.
2. Ak `isCloudUser` (Firebase Auth relácia zodpovedá `uid` a nejde o `demo_`):
   zmazanie cloud faktúr, potom profilu `users/{uid}`. Pri chybe vráti `failure`.
3. Zmazanie Firebase Auth účtu. Pri chybe vráti `failure`, cloud dáta už sú preč.
4. Inak `_currentUser = null` a `Result.success`.

## Zistené riziká

- **Úspech bez cloud výmazu:** ak Auth relácia chýba alebo nezodpovedá `uid`, `isCloudUser`
  je `false`, krok 2 sa preskočí a funkcia vráti `success`. Cloud faktúry a profil zostanú.
- **Lokálne dáta sú preč skôr, než cloud krok uspeje:** pri zlyhaní siete alebo
  pravidiel zostane cloud čiastočný a lokálna kópia už neexistuje, takže obnova nie je
  z aplikácie možná.
- **Auth krok po cloud kroku:** pri `requires-recent-login` vráti `failure`, cloud dáta
  sú vymazané a účet v Auth stále existuje. Opakovanie funguje až po novom prihlásení.
- **Nepokryté testmi:** existuje len test úspešného výmazu
  (`deleteAccount_removesCloudAndLocalUserInvoicesAndProfile`). Chýbajú testy zlyhaní
  pre lokálne súbory, čiastočný cloud výmaz, expirovanú reláciu a opakovanie.
- `runCatching` v `clearTempCacheDirectories` tieše prehltne chyby mazania dočasných súborov.

## Možné kontrakty

| Možnosť | Čo sa zmení | Dopad |
| --- | --- | --- |
| A. Fail-closed bez Auth relácie | Ak `uid` nezodpovedá aktuálnej relácii, vráť `failure` a nič nemaž | Zablokuje výmaz po odhlásení; používateľ musí byť prihlásený |
| B. Cloud pred lokálnym mazaním | Najprv cloud (faktúry, profil, Auth), až potom lokálne dáta | Pri chybe zostanú lokálne dáta, takže retry je bezpečný |
| C. Re-auth pred výmazom | Vyžiadať čerstvé prihlásenie pred krokom Auth | Viac trenia, ale zabráni `requires-recent-login` po čiastočnom výmaze |
| D. Stav „výmaz čaká" | Lokálny marker v Room, ktorý pretrvá do úspešného dokončenia | Najrobustnejšie, ale väčšia zmena dátového modelu |
| E. Pravdivá notifikácia | UI ukáže úspech len pri potvrdenom cloud aj Auth výmaze; inak čiastočný stav | Nemení dáta, ale vyžaduje nové texty a stavy UI |

Odporúčanie na zváženie: **A + B + E** ako minimum. Potom **C** a **D** podľa
toho, ako dlho môže čiastočný stav trvať.

## Čo ostáva nezmenené

- `billingTokens` sa týmto návrhom nemení; retenčná politika zostáva otvorené rozhodnutie vlastníka.
- Ak sa kontrakt zmení, treba doplniť testy zlyhaní pre každú cestu, nie zafixovať
  súčasný false-success.

## Rozhodnutie potrebné od vlastníka

1. Má výmaz vyžadovať aktívnu prihlásenú reláciu (A), alebo je prijateľný zlyhávajúci výmaz?
2. Má cloud krok bežať pred lokálnym mazaním (B)?
3. Je potrebný re-auth (C) a stav čakania (D), alebo stačí pravdivá notifikácia (E)?
