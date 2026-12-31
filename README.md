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

## Cum se calculează

- Traseul pleacă din tablou, trece prin aparatele circuitului în ordinea celui mai apropiat, în unghi drept, la distanța setată sub tavan. La fiecare aparat se adaugă coborârea și urcarea.
- Căderea de tensiune consideră toată puterea la capătul circuitului, cupru la 70 °C (0,0225 Ω·mm²/m), cos φ = 1. Limite: 3% iluminat, 5% rest.
- Curentul admisibil este pentru cupru/PVC în tub, în perete izolant (metoda A2), la 30 °C, fără factori de grupare.

## Limitări

- Pereții curbi apar ca segmente drepte.
- Sensul de deschidere a ușilor este convențional.
- Un singur tablou pe releveu.
- Calculele sunt orientative și nu înlocuiesc proiectul sau măsurătorile.
