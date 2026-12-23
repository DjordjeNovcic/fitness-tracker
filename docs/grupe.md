# Grupe i nedeljna lista

Zatvorene grupe sa pozivnim kodom (6 znakova). Lista je po **doslednosti**,
nikad po kilogramima:

- 10 bodova za svaki dan ove nedelje u okviru kalorija (80–110 % cilja),
- 10 bodova za svaki urađen trening iz plana (najviše koliko je planirano).

Drugi članovi vide samo nadimak i te brojeve. Lista se resetuje u ponedeljak.

## Uključivanje na serveru (jednom)

Grupe traže nova pravila baze (`firestore.rules`, deo `groups`). Dok se ne
objave, aplikacija prikaže „Server još ne dozvoljava grupe“.

1. Firebase Console → projekat → Firestore Database → Rules.
2. Zameni ceo sadržaj sadržajem fajla `firestore.rules` iz repozitorijuma.
3. Publish.

(Ili, sa Firebase CLI: `firebase deploy --only firestore:rules`.)

## Podaci

- `groups/{kod}`: `{ name, createdBy, createdAt }`
- `groups/{kod}/members/{uid}`: `{ nickname, weekId, onTarget, logged, trainingDone, trainingPlanned, points, updatedAt }`

Svako upisuje samo svoj red; pravila proveravaju opseg brojeva i da su bodovi
tačno `(onTarget + trainingDone) * 10`. Bodove i dalje računa aplikacija, pa
ih neko ko menja kod može naduvati do maksimuma; za prijatelje je to dovoljno,
a server (Firebase funkcija) je moguć kasnije.
