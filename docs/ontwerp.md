# Ontwerp Polo Pilot

Vastgelegd op 23 december 2026, voor de rit naar Oostenrijk van zaterdag 26 december.

## Doel
Onderweg op het CarPlay-dashboard zien wanneer het tijd is voor een pauze en hoeveel bereik er naar schatting over is.
Dezelfde rit wordt bewaard voor de rittenregistratie.

## Gekozen aanpak
| Route | Keuze | Reden |
|---|---|---|
| SwiftUI-app met Live Activity en widget | **Gekozen** | Komt in CarPlay zonder aparte toestemming van Apple. |
| Volledige CarPlay-app (driving task) | Later | Apple moet de entitlement eerst toekennen. |
| Apple Opdrachten | Vervallen | Geen CarPlay-tegel, geen GPS en geen rittenregistratie. |

## Rekenregels
- **Afstand** komt uit GPS. Zijn begin- en eindstand van de kilometerteller ingevuld, dan geldt het verschil daartussen.
- **Bereik** is de ingevulde actieradius min de sindsdien gereden kilometers. Het blijft een schatting; de auto is leidend.
- **Marge bij de stop** is bereik min afstand tot de stop min reserve. Bij nul of minder luidt het advies: kies een eerdere stop.
- **Pauze** volgt na 120 minuten rijden (instelbaar), daarna elk halfuur een herinnering.
- **Vergeten te pauzeren:** 15 minuten stilstand telt alsnog als pauze. Wegrijden tijdens een pauze hervat de rit.
- **CarPlay-weergave:** iOS stopt een Live Activity na 8 uur. Pauzeren, verder rijden of de app openen ververst hem na 3 uur; na 7 uur volgt een herinnering.
- **Vergeten af te ronden:** na 45 minuten stilstand volgt een vraag, na 4 uur stopt de GPS. De aankomsttijd is het moment van stilstaan.

## Terugkijken en tanken (vanaf 23 december 2026)
Opzet afgekeken van autofabrikanten: ritten op een kaart met cijfers per rit, totalen per periode, brandstof en kosten, en de plek van de auto.
Zie bijvoorbeeld [MyToyota](https://www.toyota.co.uk/owners/connectivity/my-toyota-app/more-info).

- **Route:** een punt per vier seconden, in een eigen bestand per rit. Dat groeit per regel, dus een crash kost hooguit de laatste seconden.
- **Uitval van GPS:** de kaart trekt daar geen lijn.
- **Hoogste snelheid** moet drie punten achter elkaar gehaald zijn, zodat een uitschieter van de GPS niet telt.
- **Echt verbruik** loopt van volle tank tot volle tank, met kilometerstand. Ontbreekt er iets, dan blijft het onbekend.
- **Statistiek:** een rit telt mee in de periode waarin hij begon.
- **Niet overgenomen:** een rijstijlscore. Remmen en optrekken zijn uit GPS alleen niet betrouwbaar af te leiden.
- **Belastingdienst:** bij zakelijke ritten horen ook een afwijkende route en privé-omwegkilometers. Die staan in de notitie
  ([eisen](https://www.belastingdienst.nl/wps/wcm/connect/nl/auto-van-de-werkgever/content/hoe-houd-ik-een-sluitende-rittenregistratie-bij)).

## Privacy
- De route staat alleen op de iPhone, is uit te zetten en verdwijnt samen met de rit.
- Bij het noteren van een tankbeurt zoekt Apple Kaarten het tankstation waar je staat.
- Adressen worden opgezocht via Apple. Tankprijzen worden alleen op verzoek opgehaald, met een afgerond zoekpunt.
- Kenteken, sleutels en certificaten horen niet in deze openbare repo.

## Buiten versie 1.0
Volledige CarPlay-app, automatisch starten bij CarPlay-verbinding, routeberekening langs tankstations en OBD2.
