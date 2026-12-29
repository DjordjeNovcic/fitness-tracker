# Fit Tracker: pregled stanja i plan (27. 12. 2026)

Pregled je urađen čitanjem koda i pokretanjem aplikacije u pregledaču (Chromium,
390 px i 1280 px, svetla i tamna tema, demo i prazan nalog). Ništa odavde nije
provereno na pravom iPhone-u ni na satu; gde to menja zaključak, piše izričito.

## 1. Šta je aplikacija danas

| Deo | Stanje |
| --- | --- |
| Okvir | Web aplikacija (običan JavaScript, bez frameworka) u Capacitor 8 omotu za iOS. Nije SwiftUI. |
| Kod | `app.js` 31.400 redova u jednom fajlu, `styles.css` 26.500 redova. Jedina spoljna zavisnost u radu je Firebase (prijava i Firestore). |
| Podaci | Ceo lični nalog je jedan Firestore dokument (`users/{uid}/app/state`), slike su zasebni dokumenti. Lokalna kopija u telefonu, pa radi i bez mreže. |
| iOS, svoj kod | 1.950 redova Swifta: HealthKit dodatak, widget, aplikacija i komplikacija za sat, Siri prečice, tajmer odmora na zaključanom ekranu, Face ID. |
| Isporuka | GitHub Actions: web na GitHub Pages (uz test u pravom pregledaču), iOS na TestFlight. |

Prelazak na SwiftUI značio bi pisanje aplikacije iznova. Ne preporučujem ga:
sve što traži pravi iOS (Zdravlje, obaveštenja, widget, sat, Face ID) već je
urađeno u Swiftu pored web dela, a ekran se iscrtava za 20 do 60 ms.

## 2. Šta postoji, šta je delimično, šta ne postoji

**Urađeno i radi u pregledaču**

- Danas: kalorije i preostalo, makroi, voda, koraci, kafa, san, težina, potrošnja treninga.
- Ishrana: dvonedeljni plan obroka, baza namirnica, recepti, omiljeno, brzi unos,
  grami i komadi, barkod (zajednički spisak korisnika + Open Food Facts),
  kopiranje dana i jelovnika, lista za kupovinu, priprema hrane unapred.
- Trening: plan po danima, biblioteka vežbi sa mišićnim grupama i mapom tela,
  serije i kilaže, tajmer odmora, rekordi i procena 1RM, napredak po vežbi.
- Trčanje: unos, uvoz iz Zdravlja, rekordi, istorija.
- Napredak: težina, mere, sastav tela, krvna slika, slike, uvidi, nedeljni izveštaj.
- Ciljevi: profil, proračun kalorija i makroa (uvek ručno izmenljiv), kalibracija iz stvarnih podataka.
- Obaveštenja: obroci, voda, trening, podrška, rezime dana; svako se posebno pali i gasi.
- Grupe sa pozivnim kodom (samo nadimak i bodovi).

**Urađeno u kodu, ali provereno samo sa lažnim iOS slojem u testu**

- Apple Zdravlje: čita korake, aktivne kalorije, vežbanje, stajanje, san, težinu,
  treninge, puls u mirovanju, HRV i VO2 max; upisuje samo težinu. Ima zaštitu od
  duplih trčanja i duplog brojanja kalorija (sat ili ručni unos, ne oba).
- Zakazivanje obaveštenja (do 60 komada, staro se briše pre novog).
- Widget, sat i komplikacija: prikaz dana i dva dugmeta (čaša vode, obrok pojeden).
- Tajmer odmora na zaključanom ekranu, Siri prečice, Face ID.

**Ne postoji**

- Trening na satu (trenutna vežba, serije, puls, odmor sa vibracijom). Sat danas
  pokazuje samo ishranu. Treninzi sa sata stižu posredno, iz Apple Workout aplikacije preko Zdravlja.
- Upis treninga iz aplikacije u Apple Zdravlje.
- ~~Dnevnik pojedene hrane po datumu~~: urađeno u koraku 6 (odeljak 10).
- Podrška za veličinu teksta iz iOS podešavanja (Dynamic Type).
- Funte i imperijalne jedinice.
- Prepoznavanje hrane sa slike. Tražilo bi slanje slika spoljnom AI servisu, za šta je potrebna tvoja izričita dozvola.
- Nedeljni rezime kao obaveštenje; zajednički „tihi sati“ za sva obaveštenja (voda i podrška imaju svoj raspon).
- ~~Testovi za računanje kalorija i makroa~~: dodati (odeljak 11).

## 3. Nalazi po težini

### Kritično

1. **Urađeni treninzi se nisu čuvali.** Čekirane vežbe su se brisale svakog
   ponedeljka i nigde nisu ostajale zapisane po datumu. Aplikacija nije mogla da
   kaže koliko si puta trenirao prošle nedelje. **Ispravljeno u ovom koraku** (odeljak 5).
2. **Nedeljom ne možeš da otvoriš proteklu nedelju.** Traka dana nedeljom već
   pokazuje narednu nedelju (zbog planiranja), pa subota i ostali protekli dani
   nisu dostupni: ne možeš naknadno da čekiraš obrok ni da pogledaš jučerašnje korake.
   **Ispravljeno** (odeljak 7).
3. **Nije bilo zaštite od pada.** Ako bi iscrtavanje ekrana bacilo grešku, ekran je
   ostajao prazan ili zaleđen, bez poruke i bez dugmeta za oporavak. **Ispravljeno** (odeljak 6).
4. **TestFlight build nije gledao testove.** Web isporuka staje kad test padne, iOS nije. **Ispravljeno** (odeljak 6).

### Važno za utisak prave iOS aplikacije

5. Veličina teksta nije pratila iOS podešavanje (pristupačnost). **Urađeno, čeka proveru na telefonu** (odeljak 9).
6. Na 12 mesta su se koristili sistemski prozori pregledača (`prompt`, `confirm`,
   `alert`) umesto prozora aplikacije: naziv recepta, naziv omiljenog treninga,
   izlazak iz grupe, uklanjanje slike, poruke o grešci u formama. **Ispravljeno** (odeljak 8).
7. Čekiranje vežbi ne zna za nedelju: čekirano u „Ova“ vidi se i u „Sledeća“.
8. VoiceOver: oznake postoje (194 `aria-label`), ali se ceo ekran iscrtava iznova
   posle svakog dodira, pa čitač može da izgubi mesto. Nije provereno na telefonu.

### Tehnički dug

9. `styles.css` je nastajao slojevima: ista komponenta je definisana na mnogo mesta
   (`.meal-card` u 188 pravila, `.seg-nav` u 65). Radi, ali svaka izmena izgleda
   traži proveru šta je već pregaženo. 510 KB, 82 KB sabijeno.
10. `app.js` je jedan fajl. Podela na module je moguća, ali bez vidljive koristi
    za korisnika; vredi je raditi samo uz jedinične testove.
11. Ceo nalog u jednom dokumentu ima granicu od 1 MiB. Slike su već izdvojene i
    postoji poruka kad se granica pređe, ali istorija raste bez podele po godinama.

## 4. Redosled rada

| # | Korak | Zašto ovim redom | Može li da se proveri ovde |
| --- | --- | --- | --- |
| 1 | Dnevnik treninga | Gubitak podataka | Da. **Urađeno.** |
| 2 | Nedelja i protekli dani | Dan u nedelji bez pristupa prošlosti | Da. **Urađeno.** |
| 3 | Zaštita od pada + test pre TestFlight-a | Pouzdanost, mali zahvat | Da. **Urađeno.** |
| 4 | Sistemski prozori → prozori aplikacije | Izgled, 12 mesta | Da. **Urađeno.** |
| 5 | Veličina teksta iz iOS-a | Pristupačnost | Raspored da; preuzimanje veličine iz iOS-a ne. **Urađeno, čeka proveru na telefonu.** |
| 6 | Dnevnik hrane po datumu | Odgovor na „šta sam jeo u utorak“ | Da. **Urađeno.** |
| 7 | Trening na satu | Najveća nova funkcija | Ne: build da, ponašanje samo na satu |
| 8 | Upis treninga u Zdravlje | Krugovi aktivnosti bez sata | Ne: samo na telefonu |
| 9 | Nedeljni rezime, tihi sati | Dopuna obaveštenja | Zakazivanje da, isporuka ne |
| 10 | Čišćenje CSS-a, jedinični testovi | Dug | Da |

Funte i prepoznavanje hrane sa slike nisu u planu dok ih ne zatražiš.

## 5. Korak 1: dnevnik treninga (urađeno)

- Svaki čekiran trening dobija zapis po datumu: naziv, koliko vežbi, potrošnja,
  vreme prve i poslednje čekirane vežbe. Zapis se pravi pri svakom čuvanju i još
  jednom pre nedeljnog brisanja čekiranja, pa preživljava ponedeljak.
- Trening → Evidencija → **Istorija treninga**, i Napredak → **Treninzi**:
  dani sa treningom po nedeljama (8 nedelja) i lista po datumu.
- Dan sa treningom se računa jednom, bez obzira da li je čekiran u planu, upisan
  kroz kilaže ili je stigao iz Zdravlja, pa nema duplog brojanja.
- Kad čekiraš poslednju vežbu stiže kratka potvrda „Trening završen“.
- Trajanje se prikazuje samo kad je izmereno (od prve do poslednje čekirane
  vežbe, 5 minuta do 3 sata). Trening čekiran odjednom nema trajanje.
- Ranije nedelje se ne mogu vratiti: za njih se vidi samo ono što je ostalo u
  kilažama, trčanjima i Zdravlju. To piše i na samoj kartici.
- Ništa postojeće nije obrisano ni promenjeno; dodato je jedno novo polje u nalogu.

Provera: u pregledaču, u obe teme. Test sada čekira trening, proverava zapis,
pa simulira početak nove nedelje i proverava da je zapis ostao a čekiranja nestala.

## 6. Korak 3: zaštita od pada i test pre TestFlight-a (urađeno)

- Greška u iscrtavanju više ne ostavlja prazan ekran: prikazuje se poruka
  „Ekran nije mogao da se prikaže“ sa dugmetom „Učitaj ponovo“ (vraća na Danas).
  Podaci su u tom trenutku već sačuvani, jer se čuvanje radi pre iscrtavanja.
- Neuhvaćena greška u radnji (dodir, forma) daje kratko obaveštenje „Radnja nije
  uspela“, najviše jednom u 8 sekundi.
- iOS build pre slanja na TestFlight čeka ishod testa za isti commit i staje ako
  je test pao.

Provera: test namerno izaziva grešku u iscrtavanju i proverava poruku, zatvaranje
i nastavak rada. Korak u iOS isporuci se potvrđuje prvim sledećim buildom.

## 7. Korak 2: nedelja kao svaki drugi dan (urađeno)

- „Ova“ je uvek kalendarska nedelja u kojoj smo, i nedeljom; „Sledeća“ je naredna.
- Nedeljom se zato mogu otvoriti protekli dani (pon–sub): naknadno čekiranje
  obroka i treninga, jučerašnji koraci, voda i kalorije.
- Plan obroka i treninga nije menjan ni premeštan; promenilo se samo koja
  nedelja se nedeljom zove „Ova“.

Provera: u pregledaču na dan koji je nedelja („Sub“ pod „Ova“ otvara juče, pod
„Sledeća“ subotu naredne nedelje). Test za jučerašnje korake sada važi i nedeljom.

## 8. Korak 4: prozori aplikacije umesto sistemskih (urađeno)

- Naziv recepta, naziv omiljenog treninga i ime prečice unose se u prozoru
  aplikacije (polje je već popunjeno predlogom, „Sačuvaj“ je isključeno dok je prazno).
- Uklanjanje profilne slike i izlazak iz grupe pitaju prozorom aplikacije, sa
  glagolom na dugmetu („Ukloni“, „Izađi“).
- Poruke o grešci u formama (trčanje, merenje, krvna slika, odjava, pun uređaj)
  stižu kao kratko obaveštenje umesto sistemskog prozora koji blokira ekran.
- U kodu više nema nijednog `window.prompt`, `confirm` ni `alert`.

Provera: u pregledaču, obe teme; test otvara prozor za naziv recepta, odustaje,
proba prazan naziv, čuva i proverava da se sistemski prozor nije pojavio.
Nije provereno na telefonu: položaj prozora dok je tastatura otvorena.

## 9. Korak 5: veličina teksta iz iOS podešavanja (urađeno, čeka proveru na telefonu)

- iOS aplikacija čita sistemsku veličinu teksta (Podešavanja → Ekran i
  osvetljenost → Veličina teksta) i skalira ceo tekst u rasponu 88–130 %.
  Čita se pri pokretanju i pri svakom povratku u aplikaciju.
- Veličine za pristupačnost iznad toga ostaju na 130 %: do te granice je
  raspored proveren, preko nje nije.
- Na pet mesta se tekst pri većim slovima odsecao sa „…“ (pločice Trening i
  Rutina, nedeljni plan treninga, natpisi u Evidenciji, brojevi u glavnoj
  kartici, dugmad praznog obroka). Sada se prelama u novi red.
- Na webu i na Mac-u se ništa ne menja.

Provera: raspored na 88 %, 100 % i 130 % u obe teme, sa demo i praznim nalogom,
glavni ekrani i podekrani; test na 130 % traži odsečen tekst i širenje stranice.
**Nije provereno:** da iOS zaista prijavi veličinu aplikaciji. To se vidi samo
na telefonu: promeni veličinu teksta u Podešavanjima i vrati se u aplikaciju.

## 10. Korak 6: dnevnik ishrane po datumu (urađeno)

- Uz zbir dana sada se čuva i spisak pojedenog: obrok, namirnica, količina,
  kalorije. Čuva se poslednjih 120 dana, da nalog ne raste bez granice.
- Napredak → Dnevnik ishrane: dan se bira dodirom na polje kalendara; ispod
  stoje kalorije prema cilju, makroi, voda, broj obroka i spisak pojedenog.
- Obrok čekiran naknadno (za raniji dan ove nedelje) sada ulazi u taj dan.
  Ranije se dnevnik pisao samo za današnji dan, pa naknadno čekiranje nije
  menjalo ništa. Raniji dan se dopunjuje tačno za čekirane stavke; postojeći
  zapis se ne računa iznova, pa ga zamena plana u međuvremenu ne može pregaziti.
- Za dane pre ove izmene postoji samo zbir; to piše uz dan.
- Poznato ograničenje: kafa dodata naknadno za raniji dan ne menja kalorije
  tog dana u dnevniku (za današnji dan se računa).

Provera: u pregledaču, obe teme, i na 130 % teksta. Test čekira obrok, proverava
zapis i detalje dana, odčekira i proverava da se stanje vratilo. Naknadno
čekiranje za juče provereno ručno (čekirano +378 kcal, odčekirano nazad).

## 11. Provere računice (urađeno)

Test sada proverava i samu računicu, na vrednostima izračunatim ručno:
BMR (Mifflin-St Jeor) za muškarca i ženu, cilj kalorija za održavanje,
mršavljenje i masu, donju granicu (cilj ne ide ispod BMR), raspodelu makroa
(uključujući slučaj velike telesne mase, gde makroi ne smeju da premaše cilj
i UH ostaje bar 20 %), preporuku vode, obračun namirnice na 100 g i po komadu,
zbir dana, procenu 1RM i skaliranje teksta.

## 12. Trening u toku (urađeno)

- Dugme „Započni trening“ na kartici treninga otvara ekran jedne vežbe: naziv,
  doza i odmor, predlog za kilažu, „Prošli put“, redovi serija (kg × ponavljanja).
- Čekirana serija pokreće odmor; traka odmora ima „+30 s“ i „Preskoči“. Odmor
  kreće i pri prelasku na sledeću vežbu.
- „Sačuvaj i dalje“ upisuje serije i prelazi na sledeću neurađenu vežbu. Vežba
  bez kilaže se označava sa „Urađeno bez kilaže“; „Preskoči“ je vraća na kraj.
- Ekran može da se smanji; trening teče dalje („Nastavi trening“ sa satom na
  kartici, „u toku“ na pločici na Danas). Započet trening se čuva na uređaju i
  vraća se posle zatvaranja aplikacije, do 8 sati.
- Na kraju rezime: izmereno trajanje, vežbe, serije, ukupno podignuto i novi
  rekordi. Trajanje i stvarni datum treninga ulaze u Istoriju treninga.
- Čekiranje sa spiska radi kao i do sada. Unos „Kilaža“ ispod vežbe je u
  koraku 13 zamenjen ekranom vežbe (isti kod za upis serija).

Provera: ceo tok u pregledaču (obe teme, 130 % teksta, široki ekran) i u testu.
Nije provereno na telefonu: tastatura preko polja serija i tajmer odmora na
zaključanom ekranu pokrenut iz ovog režima (koristi isti poziv kao i do sada).

## 13. Sedam UI/UX dorada (urađeno)

1. **Red vežbe** je naziv i doza; ceo red otvara ekran vežbe. Odmor, zamena i
   unos serija su tamo (dugmad „Odmor“ i „Zameni“ ispod doze). Kružić za
   čekiranje ostaje u redu. Vežba otvorena sa spiska ne pokreće sat: trening
   kreće prvom čekiranom serijom, urađenom vežbom ili pokrenutim odmorom, a
   zatvoren ekran bez radnje ne ostavlja „trening u toku“. Pod „Sledeća“ red
   ima samo zamenu, jer se trening sledeće nedelje ne može raditi.
   Uklonjeno: unos serija ispod vežbe u spisku (isto se radi na ekranu vežbe).
2. **Zatvoren obrok** prelama spisak namirnica u nov red; posle tri naziva
   piše „još N“. Ništa se ne odseca sa „…“.
3. **Napredak → Pregled** su tri kartice (Telo, Trening, Ishrana i navike) sa
   po jednim glavnim brojem i malim grafikom; staje u jedan ekran. Dodir
   otvara detalje te oblasti sa istim karticama kao ranije, „Pregled“ vraća.
   Brojevi na karticama dolaze iz istih funkcija kao detalji.
4. **Profil** je svoj ekran: naslov „Profil“, podtabovi Nalog i Obaveštenja,
   adresa `#profile`. Ciljevi imaju samo Cilj i Nedeljno.
5. **Treninzi**: stubići samo za nedelje otkad ima zapisa, prosek se računa
   preko tih nedelja, pasus objašnjenja je uklonjen.
6. **Ikone umesto emodžija**: niz dana, rekord, cilj na grafiku, zaključan dan,
   kafa u brzom unosu, mesta u grupi (broj u zlatnom, srebrnom, bronzanom krugu).
7. **Danas, „Aktivnost i telo“**: kalorije treninga i težina su pločice kao voda
   i koraci, u paru ispod reda koji se lista, pa su obe uvek u kadru.

Provera: testovi (red vežbe, ekran vežbe, zamena iznad ekrana, Pregled i
detalji, Profil, par pločica, bez emodžija), prelivanje u obe teme i na novom
nalogu, tekst na 130 % i 150 %, široki ekran. Rang lista grupe je proverena na
ubačenim primerima redova, jer demo nalog nema grupu.
Nije provereno na telefonu: dodir na red vežbe i da li tastatura ostaje
zatvorena kad se ekran vežbe otvori (polja serija više ne traže fokus sama).
