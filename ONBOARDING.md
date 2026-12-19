# Welcome to Blesková Faktúra

## Ako používame Claude

- Najprv skontroluj aktuálny `git status` a dotknuté diffy. Zachovávaj existujúce
  rozpracované zmeny; bez výslovného súhlasu nič necommituj, nepushuj, nestageuj
  ani nerevertuj.
- Používaj `CLAUDE.md` ako pracovné pravidlá a `docs/local-verification.md` ako
  postup lokálneho buildu/testovania.
- Živý Firebase, Google Play, produkčné dáta ani podpisy neupravuj bez súhlasu.
- Lokálne fakes, emulator a demo projekt nemeníš za dôkaz funkcie na živom účte.

## Checklist nového kolegu

### Codebase
- [ ] Naklonovať BLESKFAKTURA:
  https://github.com/youh4ck3dme/BLESKFAKTURA
- [ ] Pracovná vetva: `kepler/prepare-google-play-launch`
- [ ] Prečítať `CLAUDE.md`, `docs/local-verification.md` a
  `docs/project-status.md`
- [ ] Nastaviť JDK 21, Android SDK a lokalitu podľa lokálneho návodu

### Bezpečnostné pravidlá
- [ ] Neprepisovať `applicationId` ani Firebase/Play konfiguráciu
- [ ] Neukazovať obsah `app/google-services.json`, heslá, tokeny ani keystore
- [ ] Nevyvíjať náhradný podpisový kľúč
- [ ] NOT VERIFIED používať, kým chýba reálny dokaz

## Doporučené tipy

- Pred zmenou prečítaj súvisiace diffy; v špinavom worktree postupuj po malých
  súboroch a nechaj nesúvisiace úpravy nedotknuté.
- Backend testy spúšťaj cez `pnpm --dir functions test`.
- Firestore a Auth testy spúšťaj iba cez demo projekt a lokálne emulátory.
- Android build spúšťaj s JDK 21 a jediným workerom, nie so súbežným druhým buildom.
- V užšínej úlohe najprv over dostupný emulator, zariadenie a existujúci build.
  Starý APK hash sa nesmie zamieňať za hash novo zostaveného APK.
- Na zistenie krátkej úlohy používaj cielený search; veľké kódové trasy rieš
  postupným čítaním súborov, nie automatickým prepisovaním celého repozitára.

## Úvodná úloha pre nováčika

Vyber si malú čistú úlohu, ktorá nepotrebuje produkčné údaje:

1. Spusti lokálne backend testy:
   `pnpm --dir functions test`
2. Spusti shell regresie:
   ```sh
   bash scripts/tests/test_release_tooling.sh
   bash scripts/tests/test_wave2c.sh
   bash scripts/tests/test_wave2ea.sh
   ```
3. Pozri prebehnutý výsledok v terminále a uveď počet prechodov, zlyhaní a
   presné pokyny na replikáciu.
4. Neuprav API, Firebase, Play, podpisy ani produkčný stav.

## Bežné lokálne príkazy

```sh
git status --short --untracked-files=all
pnpm --dir functions test
./gradlew :app:testDebugUnitTest --console=plain
./gradlew :app:assembleDebug --console=plain
adb devices -l
```

Debug APK je v `app/build/outputs/apk/debug/app-debug.apk`. Pred odovzdáním
over jeho časovú pečiatku a SHA-256. Fyzické zariadenie alebo Android emulátor
spúšťaj iba pre lokálne testovanie a aktualizuj stav testu presne podľa reálneho
výsledku.
