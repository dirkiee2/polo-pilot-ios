# Polo Pilot

App voor iPhone en CarPlay (iOS 26 en nieuwer) die laat zien welke ritten je hebt gereden en wat er over je auto bekend is.
Tijdens een rit staan je volgende pauze, de gereden kilometers en je geschatte bereik op het CarPlay-dashboard.

## Functies
De app heeft twee tabbladen.

- **Auto**: je auto (een Polo als hologram, of je eigen uitgeknipte foto), geschat bereik, kilometerstand, APK, volgende beurt, gemiddeld verbruik en je laatste rit. Daaronder alle gegevens: Volkswagen-portaal (proef), voertuig en terugroepacties van de RDW, onderhoud met facturen en meldingen, en tankbeurten.
- **Ritten**: route op de kaart met pauzes en tankbeurten, rijtijd, snelheid, kilometerstanden, adressen, privé of zakelijk, zoeken en filteren, in één keer nakijken, tijden aanpassen, samenvoegen, splitsen en 30 dagen terughalen, statistiek, en onder *Delen* het belastingrapport en een CSV.
- **Lopende rit**: opent na het starten en via de kaart bovenaan beide tabbladen. Kilometers via GPS, ook bij een vergrendeld scherm, met een pauzemelding en een waarschuwing bij weinig bereik.
- **Op reis** (knop bij Auto): tankprijzen in Oostenrijk (E-Control), Duitsland (Tankerkönig, eigen sleutel), Frankrijk en Italië (open data), of omrijden loont, een reischecklist per land en de instellingen voor pauze, reserve en benzine.
- **Ritten vanzelf**: opdrachten voor Siri en Opdrachten (*Start rit*, *Auto verlaten*, *Rond rit af*, *Getankt*). De app legt dat uit bij *Instellingen › Ritten vanzelf*.
- **CarPlay en widgets**: Live Activity op het dashboard, widgets met pauzeknop en knoppen voor het Bedieningspaneel.
- **Auto van de zaak** (*Mijn auto*): teller en melding voor 500 km privé per jaar.
- **Back-up**: ritten, routes, tankbeurten, je auto en onderhoud met documenten in één bestand, dat je zelf bewaart (*Instellingen › Back-up*).

Het bereik is een schatting op basis van wat je zelf invult. Het dashboard van de auto is altijd leidend.

## Naar TestFlight
1. Maak bij [Apple › Identifiers](https://developer.apple.com/account/resources/identifiers/list):
   - de App Group `group.nl.polopilot.app`;
   - de App ID's `nl.polopilot.app` en `nl.polopilot.app.widgets`, allebei met **App Groups** aan en die groep gekozen.
2. Maak in [App Store Connect](https://appstoreconnect.apple.com/apps) een nieuwe iOS-app met die bundle-ID.
3. Zet `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` en `APPLE_TEAM_ID` bij *Settings › Secrets and variables › Actions*.
4. Start **Actions › Naar TestFlight › Run workflow** en voeg jezelf in App Store Connect toe aan een interne testgroep.

## Controle in de geparkeerde auto
1. Start een rit met actieradius 310 en stop 235. De app hoort 15 km marge te tonen.
2. Kijk of de rit op het CarPlay-dashboard staat, ook met een vergrendelde telefoon.
3. Voeg de widget toe via *Instellingen › Algemeen › CarPlay* en probeer de pauzeknop.
4. Tik in de app op *Instellingen › Test de stem* terwijl er muziek speelt.
5. Rijd een klein stukje, rond de rit af en vergelijk de kilometers met de teller.

## Ontwikkelen
```bash
swift test --package-path Core            # rekenregels, ook op Linux
cd apple && xcodegen generate             # Xcode 27
```
De keuzes en rekenregels staan in [docs/ontwerp.md](docs/ontwerp.md). Zet geen kenteken, sleutels of certificaten in deze openbare repo.

## Bronnen
Oostenrijkse prijzen: [E-Control Spritpreisrechner](https://www.spritpreisrechner.at). Duitse prijzen: [Tankerkönig](https://creativecommons.tankerkoenig.de), MTS-K, CC BY 4.0. Franse prijzen: [Prix des carburants](https://data.economie.gouv.fr), Licence Ouverte 2.0. Italiaanse prijzen: [MIMIT](https://www.mimit.gov.it), IODL 2.0.
