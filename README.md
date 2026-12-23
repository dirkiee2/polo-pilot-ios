# Polo Pilot

Reisassistent voor iPhone en CarPlay (iOS 26 en nieuwer). Tijdens een rit staan je volgende pauze, de gereden
kilometers en je geschatte bereik op het CarPlay-dashboard. Na afloop komt de rit in je rittenregistratie.

## Functies
- **Auto**: beginscherm met je auto (een Polo als hologram, of je eigen uitgeknipte foto), geschat bereik, snelknoppen, grafieken, APK en onderhoud.
- **Rit**: kilometers via GPS, ook bij een vergrendeld scherm. Pauzemelding na 2 uur en waarschuwing bij 60 km reserve, uitgesproken via de auto.
- **Ritten vanzelf**: opdrachten voor Siri en Opdrachten (*Start rit*, *Auto verlaten*, *Rond rit af*, *Getankt*, *Waar staat mijn auto?*). Met twee automatiseringen start en stopt een rit met CarPlay; de app legt dat uit bij *Instellingen › Ritten vanzelf*.
- **CarPlay**: Live Activity op het dashboard en een widget met pauzeknop.
- **Ritten**: route op de kaart met pauzes en tankbeurten, rijtijd, gemiddelde en hoogste snelheid, kilometerstanden, adressen, privé of zakelijk, en export als CSV.
- **Zoeken en reizen** (bij Ritten): filteren op soort, periode, plaats en reis; reizen met totaalkaart, kosten en hoogteprofiel.
- **Belastingrapport**: PDF en CSV over een jaar of periode, en het bedrag voor zakelijke kilometers in je eigen auto.
- **Auto van de zaak** (*Instellingen › Mijn auto*): teller en melding voor 500 km privé per jaar, en brandstof via een tankpas telt niet als jouw kosten.
- **Statistiek** (bij Ritten): kilometers, rijtijd, verbruik en kosten per maand, per jaar of in totaal.
- **Garage**: onderhoudslogboek met profieldiepte en facturen, kosten per maand en per kilometer, meldingen voor APK en onderhoud, en een handschoenenkastje met bandenspanning, pechhulp en papieren achter Face ID. Als proef ook kilometerstand, tankinhoud en actieradius uit het portaal van Volkswagen.
- **Back-up**: ritten, routes, tankbeurten, je auto en je garage met documenten in één bestand, dat je zelf bewaart (*Instellingen › Back-up*).
- **Tanken**: tankbeurten noteren met echt verbruik van volle tank tot volle tank, prijzen op lijst en kaart in Oostenrijk (E-Control), Duitsland (Tankerkönig, eigen sleutel), Frankrijk en Italië (open data), en of omrijden loont, met de omweg uit Apple Kaarten.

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
