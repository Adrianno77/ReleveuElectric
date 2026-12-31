# Releveu Electric

Aplicație iPhone (Pro, iOS 17 sau mai nou) care scanează o încăpere cu LiDAR și face planul electric: aparate, circuite, trasee, cădere de tensiune, materiale. Exportă PDF, DXF, CSV și USDZ.

## Instalare de pe Windows

1. Creează un cont pe github.com/signup, apoi un repository nou (`New repository`, nume `ReleveuElectric`).
2. În repository alege `uploading an existing file` și trage acolo **conținutul** acestui folder, inclusiv folderul `.github`. Apasă `Commit changes`.
3. Deschide fila `Actions`. Compilarea pornește singură. Când apare bifa verde, deschide rularea și descarcă `ReleveuElectric` din secțiunea `Artifacts`. Dezarhivează și obții `ReleveuElectric.ipa`.
4. Instalează pe PC iTunes și iCloud de pe site-ul Apple (nu din Microsoft Store), apoi Sideloadly de pe sideloadly.io.
5. Conectează iPhone-ul prin cablu, trage fișierul `.ipa` în Sideloadly, scrie Apple ID-ul și apasă `Start`.
6. Pe iPhone: Configurări > General > VPN și gestionare dispozitiv > Apple ID-ul tău > Autorizează. Apoi Configurări > Intimitate și securitate > Mod dezvoltator > activează și repornește.

Cu Apple ID gratuit aplicația merge 7 zile, apoi repeți pasul 5. Dacă o reinstalezi peste cea veche, fără să o ștergi, releveele rămân.

## Cote de montaj și simboluri

- Fiecare aparat are înălțime și distanță pe orizontală. Întrerupătoarele se cotează implicit de la tocul ușii de pe același perete, restul de la cel mai apropiat reper. Reperul și distanța se schimbă atingând aparatul.
- Corpurile din tavan au două cote, față de doi pereți.
- Înălțimile se verifică după I7-2011 modificat prin Ordinul 959/2023: art. 5.4.22 (întrerupătoare 0,6–1,5 m, recomandat), art. 5.4.25 (prize, recomandat, după destinația încăperii), art. 5.3.3.21 (tablou, latura de sus).
- Distanța pe orizontală este cotată, dar nu este verificată față de un articol I7.
- Simbolurile urmează convențiile IEC / SR EN 60617.

## AR, oglindire și deviz

- AR: după o scanare făcută cu versiunea 1.2 sau mai nouă, aplicația regăsește singură poziția camerei. Altfel se marchează două colțuri ale unui perete, iar aplicația arată diferența față de plan.
- Tur virtual: camera scanată la scara 1:1, pe tot ecranul sau împărțită pentru ochelari de tip Cardboard cu loc liber pentru camera din spate. Deformarea lentilelor nu este corectată. În ochelari se folosește pe loc sau pe scaun.
- Oglindire: pornește un mic server web în telefon. Adresa afișată se deschide în browserul unui PC sau televizor din aceeași rețea Wi-Fi. Conexiunea nu este criptată.
- Soluția constructivă se alege pe releveu sau pe circuit: conductoare în tub de protecție ori cablu 3x / 5x. La cablu, devizul nu include tub.
- Conductoare: prizele se calculează cu albastru, roșu și galben-verde, iluminatul cu albastru, maro și galben-verde. Fiecare conductor are lungimea întregului traseu, plus rezerva și capetele.
- Comenzi: la fiecare întrerupător se aleg corpurile comandate. Aplicația adaugă fazele comandate și câte două conductoare între comutatoarele cap scară sau cap cruce, pe porțiunile unde sunt necesare. În deviz apar ca „negru (comandă)” sau ca un cablu cu mai multe conductoare.
- Deviz: cantitățile de șliț, locașuri și pozare depind de materialul fiecărui perete. Prețurile le introduce utilizatorul și se păstrează pentru toate releveele. Diametrele tuburilor sunt orientative.

## Cum se calculează

- Traseul pleacă din tablou și merge de-a lungul pereților, la distanța setată sub tavan, spre aparatul cel mai apropiat. La fiecare aparat se adaugă coborârea și urcarea. Corpurile din tavan se leagă direct pe tavan, când este mai scurt.
- Căderea de tensiune consideră toată puterea la capătul circuitului, cupru la 70 °C (0,0225 Ω·mm²/m), cos φ = 1. Limite: 3% iluminat, 5% rest.
- Curentul admisibil este pentru cupru/PVC în tub, în perete izolant (metoda A2), la 30 °C, fără factori de grupare.

## Limitări

- Pereții curbi apar ca segmente drepte.
- Sensul de deschidere a ușilor este convențional.
- Un singur tablou pe releveu.
- Calculele sunt orientative și nu înlocuiesc proiectul sau măsurătorile.
