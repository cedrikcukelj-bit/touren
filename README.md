# Motorradtouren

Öffentliche Seite zum Ansehen und Abfahren von Motorradtouren: Karte (OpenStreetMap), Live-GPS im Fahrmodus,
Navigation mit Google Maps Etappe für Etappe ab dem eigenen Standort, GPX-Download.

- `index.html`: die Seite
- `tours.json`: die Touren (Strecke als Google-Encoded-Polyline, Wegpunkte, Zwischenstopps)
- `tools/touren.ps1`: Touren pflegen (Windows PowerShell)

```powershell
.\tools\touren.ps1 -Tour 'https://calimoto.com/de/calimotour/...-tt-XXXX'
.\tools\touren.ps1 -Stopp 'https://maps.app.goo.gl/...' -TourId XXXX -Name 'Tanken'
.\tools\touren.ps1 -Loeschen XXXX
.\tools\touren.ps1 -Liste
```

Danach committen und pushen; GitHub Pages veröffentlicht die Änderung nach ein bis zwei Minuten.
