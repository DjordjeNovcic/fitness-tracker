# Fit Tracker za iOS (App Store)

iOS aplikacija je **ista web aplikacija** upakovana u nativnu ljusku preko
[Capacitor-a](https://capacitorjs.com) (v8). Web deo (`_site/`, isti build
kao za GitHub Pages) ide u Xcode projekat u `ios/`. Kod je jedan, pa svaka
izmena važi i za web i za app. U App Store verziji stiže tek sa novim buildom.

## Šta je drugačije u iOS aplikaciji

Prepoznaje se preko `window.Capacitor` (`NATIVE_APP` u `app.js`,
klasa `html.is-native-ios` u CSS-u). Web i PWA se ne menjaju.

| | Web / PWA | iOS app |
|---|---|---|
| Font | Manrope (Google Fonts) | sistemski SF Pro, bez mreže |
| Tab bar | traka uz dno | plutajuća staklena kapsula (iOS 26 stil) |
| Haptika | `navigator.vibrate` (samo Android) | Taptic Engine: tap, promena taba, uspeh/greška |
| Statusna traka | `theme-color` | prati svetlu/tamnu temu (StatusBar) |
| Podsetnici | Telegram bot | **lokalna obaveštenja** na telefonu, bez servera i bez Blaze-a |
| Ažuriranje | service worker + „Osveži aplikaciju“ | App Store (SW je isključen) |
| Izvoz fajla | preuzimanje | sistemski „Podeli“ (Sačuvaj u Fajlove…) |
| Prijava | `getAuth` | `initializeAuth` + IndexedDB (WKWebView) |
| Sat / Zdravlje | Prečica + Telegram inbox | **Apple Zdravlje (HealthKit)**, samo čitanje |

Obaveštenja koriste podešavanja iz **Ciljevi → Obaveštenja**. Obroci i
trening se zakazuju po datumu za naredna 4 dana, sa sadržajem iz plana.
Raspored se osvežava na svaku izmenu i svaki povratak u aplikaciju. Voda i
rezime dana se ponavljaju svaki dan. Dozvola za obaveštenja se traži tek kad
korisnik sam uključi neki podsetnik.

## Apple Zdravlje (HealthKit)

Nativni plugin `ios/App/App/FitHealthPlugin.swift` (registruje ga
`MainViewController.swift`, koji `SceneDelegate.swift` postavlja kao glavni
ekran) čita po danu:
- korake, aktivne kcal (Move), minute vežbanja, sate stajanja i distancu;
- san: spojeni intervali, na dan buđenja;
- poslednju težinu u danu;
- treninge;
- trčanja (`readRuns`): distanca, vreme, prosečan i maks. puls.

Trčanja sa sata se sama dodaju na Trčanje (`importHealthKitRuns`), jednom:
`store.healthRunsSeen` pamti viđene treninge, pa se obrisano ne vraća, a
ručno upisano trčanje istog dana i distance se ne duplira.

Težina uneta u aplikaciju (brzi unos ili puna forma merenja, samo novo
merenje) se upisuje u Zdravlje (`writeWeight`), ako je korisnik dozvolio.
Ko je Zdravlje povezao pre ovih dozvola dobije jednom novo pitanje
(`upgradeHealthKitAuthorization`, verzija u `ft-healthkit-auth`).

`syncHealthKit()` u `app.js` to upisuje istim `applyActivityImport` kao
Prečica. Dan se upisuje samo kad se promenio (potpis u
`store.healthKitApplied`). Move kcal se upisuju samo za tekuću nedelju, jer
se potrošnja po danu u nedelji briše svake nedelje.

Sinhronizacija ide:
- posle prijave (7 dana);
- pri svakom povratku u app (3 dana);
- na 5 min dok je app otvorena;
- na „Osveži“.

Povezuje se na Danas → Apple Zdravlje → „Poveži Zdravlje“ ili u
Ciljevi → Nalog. Veza važi po uređaju.

Potpisivanje: arhiva u CI je nepotpisana, pa workflow pre slanja ad-hoc
potpisom vrati `App.entitlements` (HealthKit) u binarni fajl. Pre toga
`ios/ci/ensure-capability.rb` preko API ključa uključi HealthKit na App
ID-ju.

App Review za HealthKit:
- u App Store opisu pomeni da app čita podatke iz Apple Health;
- podaci se ne koriste za reklame;
- u upitniku App Privacy, Health & Fitness je već naveden.

## Šta treba uraditi jednom (Apple nalog)

1. **Bundle ID.** U `capacitor.config.json` i Xcode projektu stoji
   `com.djordjenovcic.fittracker`. Ako hoćeš drugi, promeni ga na oba mesta
   pre prvog uploada. Posle prvog uploada se više ne menja.
2. **App u App Store Connect-u:** My Apps → **+** → New App.
   - Platforma iOS.
   - Ime: „Fit Tracker“ je verovatno zauzeto, pa probaj npr. „Fit Tracker: Plan i trening“.
   - Jezik: Serbian.
   - Bundle ID: gore navedeni. Ako ga nema na listi, registruj ga na
     developer.apple.com → Identifiers.
   - SKU: npr. `fittracker`.
3. **API ključ za upload:** App Store Connect → Users and Access →
   Integrations → App Store Connect API → **+**, uloga **Admin** (Admin je
   potreban da bi build mogao sam da napravi sertifikat). Skini
   `AuthKey_XXXX.p8`, jer se skida samo jednom.
4. **Tajne u GitHub-u:** repo → Settings → Secrets and variables → Actions
   → New repository secret:
   - `APPLE_TEAM_ID`: developer.apple.com → Account → Membership (10 znakova).
   - `ASC_KEY_ID`: Key ID iz koraka 3.
   - `ASC_ISSUER_ID`: Issuer ID sa iste stranice.
   - `ASC_KEY_P8`: ceo sadržaj `.p8` fajla, sa `-----BEGIN PRIVATE KEY-----` linijama.

   Ključ se ne lepi u chat i ne commit-uje se u repo.

## Build i TestFlight (bez Mac-a)

GitHub → Actions → **iOS → TestFlight** → Run workflow (verzija npr. `1.0`).
Workflow (`.github/workflows/ios-testflight.yml`) radi na Apple-ovom macOS
serveru:

1. `npm ci`;
2. `scripts/build-site.sh`;
3. `npx cap sync ios`;
4. `xcodebuild archive`, sa automatskim potpisivanjem preko API ključa;
5. upload na App Store Connect.

Build number je broj pokretanja workflow-a. Za ~10–20 min build se pojavi u
TestFlight-u. Tamo ga dodaš sebi kao internal tester i instaliraš iz
TestFlight aplikacije.

## Sa Mac-om (opciono, za simulator i debug)

```bash
npm install
npm run ios:sync     # build web dela + kopiranje u ios/
npm run ios:open     # otvara Xcode → izaberi Team → ▶︎ na simulatoru/telefonu
```

Safari → Develop → [telefon/simulator] daje konzolu web dela.

## Pre slanja na App Review

- **Politika privatnosti:** https://djordjenovcic.github.io/fitness-tracker/privacy.html
  (ista stranica je i Support URL, sekcija „Podrška“).
- **Demo nalog za recenzenta** (App Review Information → Sign-in required).
  Napravi poseban nalog sa popunjenim planom. Ne daji svoj.
- **App Privacy** (upitnik u App Store Connect-u):
  - prikuplja se: Contact Info → Email; Health & Fitness; Photos (samo ako ih korisnik doda); User Content;
  - sve je **Linked to user** i služi samo za *App Functionality*;
  - nema praćenja (Tracking: No).
- **Brisanje naloga** je u aplikaciji (Ciljevi → Nalog → Obriši nalog), kako Apple traži.
- **Sign in with Apple** nije obavezan: prijava je samo e-poštom, bez Google/Facebook prijave.
- **Screenshotovi:** 6,9" iPhone (1320×2868). Dovoljno je 3–5 ekrana: Danas, Hrana, Trening, Napredak, Vežba disanja.
- **Kategorija:** Health & Fitness. Age rating: 4+.
- Encryption: `ITSAppUsesNonExemptEncryption = NO` je već u Info.plist-u (samo HTTPS).

## Šta proveriti na pravom telefonu (TestFlight)

- prijava i sinhronizacija (Firebase u WKWebView-u);
- skeniranje barkoda (kamera traži dozvolu);
- podsetnici: uključi jedan za par minuta i zaključaj telefon;
- dugme „+250 ml“ na obaveštenju za vodu;
- Siri / Prečice: „Dodaj čašu vode u Fit Tracker“ (u Prečice app → Fit Tracker);
- Face ID zaključavanje (Ciljevi → Nalog);
- widget: dugo drži početni ekran → + → Fit Tracker; „+250 ml“ na widgetu;
- tajmer odmora na Treningu: odbrojavanje na zaključanom ekranu;
- izvoz rezervne kopije (otvara se „Podeli“);
- tamna tema i statusna traka.

## Face ID, Siri i dugmad na obaveštenjima

- `FitAppPlugin.swift` (`FitApp`): `openSystem` (Podešavanja / Zdravlje),
  `biometryType`, `authenticate`, `takePendingActions`.
- Zaključavanje: Ciljevi → Nalog → „Zaključavanje aplikacije“, po telefonu
  (`ft-applock`). Posle više od minuta van aplikacije traži Face ID.
- `FitIntents.swift`: App Intents za Siri, Prečice, Spotlight i dugme Action
  (voda, kafa, vežba disanja, otvori Danas). Radnja ide u
  `FitActionQueue`, a `drainNativeActions()` u `app.js` je primeni.
- Obaveštenja: voda ima dugme „+250 ml“, obrok „Pojedeno“
  (`registerNativeNotificationActions`).

## Widget i tajmer odmora

- Target `FitWidget` (`ios/App/FitWidget`, iOS 17+): widget „Danas“ (mali,
  srednji, na zaključanom ekranu) sa dugmetom „+250 ml“, i Live Activity za
  tajmer odmora (zaključan ekran + Dynamic Island).
- `ios/App/Shared/FitShared.swift` je u oba targeta: sažetak dana
  (`FitWidgetSnapshot`) i `RestTimerAttributes`.
- Podaci idu preko zajedničke keychain grupe
  `TEAMID.com.djordjenovcic.fittracker.shared`, ne preko App Group-a, jer
  grupa ne traži registraciju na portalu. Workflow u entitlements fajlovima
  zameni `$(AppIdentifierPrefix)` Team ID-jem pre ad-hoc potpisa.
- `scheduleNativeWidgetUpdate()` posle svake izmene šalje sažetak
  (`FitApp.updateWidget`). Čaše sa widgeta (`pendingWaterMl`) app pokupi
  preko `takePendingActions`.
- Tajmer odmora na Treningu pokreće Live Activity (`FitApp.startRestTimer`)
  i obaveštenje „Odmor je gotov“ (id 6990).
- App ID widgeta (`com.djordjenovcic.fittracker.FitWidget`) workflow napravi
  sam ako ne postoji (`CREATE_BUNDLE_NAME`).

## Sledeće (nativno)

- Interaktivni widget za obroke („Pojedeno“ bez otvaranja aplikacije).

## Apple Watch

Aplikacija za sat (`ios/App/FitWatch`, SwiftUI, watchOS 10+) ide uz iPhone
aplikaciju i instalira se sa nje (Watch app na telefonu → Dostupne
aplikacije → Fit Tracker → Instaliraj).

- Telefon šalje snimak „Danas“ (isti kao za widget) preko WatchConnectivity
  (`FitWatchLink` u `FitAppPlugin.swift`); sat čuva poslednji.
- Tri strane (prevlačenje gore/dole): kalorije i proteini, voda (+250 ml),
  sledeći obrok („Pojedeno“).
- Radnje sa sata idu istim putem kao dugmad na widgetu (`pendingWaterMl`,
  `pendingMealsDone`), pa ih aplikacija upiše pri sledećem otvaranju.
- CI pravi App ID `….watchkitapp` i po potrebi skida watchOS platformu.

### Komplikacije (brojčanik sata)

Target `FitWatchWidget` (ugrađen u aplikaciju za sat, bundle
`….watchkitapp.widget`): kružna (preostale kcal kao prsten), ugaona,
pravougaona (kcal, proteini, voda) i linijska. Čitaju snimak „Danas“ koji
aplikacija na satu sačuva u zajednički keychain kad ga dobije od telefona.
Dodaju se dugim pritiskom na brojčanik → Izmeni → Komplikacije → Fit Tracker.
