# Ontwerp Polo Pilot

Vastgelegd op 23 december 2026. Het vervolg staat in het [fasenplan](plan.md).

## Doel
Onderweg op het CarPlay-dashboard zien wanneer het tijd is voor een pauze en hoeveel bereik er naar schatting over is.
Dezelfde rit wordt bewaard voor de rittenregistratie.

## Gekozen aanpak
| Route | Keuze | Reden |
|---|---|---|
| SwiftUI-app met Live Activity en widget | **Gekozen** | Komt in CarPlay zonder aparte toestemming van Apple. |
| Volledige CarPlay-app (driving task) | Gebouwd, staat uit | Apple moet de entitlement eerst toekennen, zie [carplay.md](carplay.md). |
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
- **Belastingdienst:** bij zakelijke ritten horen ook een afwijkende route en privé-omrijkilometers. Die hebben een eigen veld in de rit
  ([eisen](https://www.belastingdienst.nl/wps/wcm/connect/nl/auto-van-de-werkgever/content/hoe-houd-ik-een-sluitende-rittenregistratie-bij)).

## Beginscherm Auto
- **De auto** is een bewerkte foto die met de iPhone mee kantelt. Een eigen foto wordt op de iPhone uitgeknipt.
- **Bron:** [Volkswagen Polo VI (2021)](https://commons.wikimedia.org/wiki/File:Volkswagen_Polo_VI_(2021)_IMG_5700.jpg) van Alexander Migl, [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). De bewerking (uitgeknipt, kenteken gewist, belichting aangepast) valt onder dezelfde licentie.
- **Bereik** komt uit de laatste volle tank, je eigen verbruik en de geschatte kilometerstand. Zonder twee volle tanks blijft het onbekend.
- **RDW:** APK-datum en terugroepacties komen uit [open data](https://opendata.rdw.nl/resource/m9d7-ebf2.json), alleen na een tik op de knop.
- **Beweging** staat uit als de gebruiker *Verminder beweging* aan heeft.

## Bewaren en herstellen
- **Terugzetten** vult alleen aan wat ontbreekt, op basis van het id. Eerst zie je wat erbij komt. De ritten worden als laatste weggeschreven.
- **Automatische back-up** gaat naar een map die je zelf kiest, bijvoorbeeld in iCloud Drive. Dat vraagt geen iCloud-recht van de app.
  Er wordt 10 seconden na de laatste wijziging geschreven, en bij het verlaten van de app. De vorige versie blijft staan.
  Een back-up zonder ritten of tankbeurten overschrijft nooit een gevulde, ook niet als je zelf alles hebt verwijderd.
  Stond er bij het kiezen van de map al een back-up, dan blijft die apart bewaard.
- **Toestemming Altijd** is optioneel en vraag je zelf aan in Instellingen. Alleen zolang een rit loopt, start iOS de app dan weer
  na een grotere verplaatsing. Zonder Altijd werkt alles zoals voorheen.
- **Logboek:** vaste meldingen met tijd en hooguit een foutcode, maximaal ongeveer 200 kB. Geen plaatsen, kenteken, standen of notities.
  Je deelt het zelf.

## Ritten corrigeren
- **Toevoegen:** achteraf met tijden en kilometerstanden, of anders de afstand. Zo'n rit heet *Zelf ingevuld* en niet GPS.
  Een ingetypt adres krijgt geen plek op de kaart.
- **Samenvoegen** kan met de vorige rit als die hooguit 24 uur eerder eindigde. De vroegste rit houdt zijn id.
- **Splitsen** kan op een lange pauze of een eigen tijdstip. De kilometerstand op het knippunt blijft onbekend.
- **Volgorde van opslaan:** eerst de nieuwe route, dan de ritten, pas daarna wordt een oude route ingekort of verwijderd.
  Een fout onderweg laat hooguit een stuk route dubbel achter.
- **Sluitcontrole** stelt voor een gat een rit voor. Die wordt pas bewaard als jij hem hebt gecontroleerd.
- **Adressen** van ritten en tankbeurten worden één voor één opgezocht, nieuwste eerst. Binnen 50 meter van een bekend adres
  is geen aanvraag nodig. Na een fout wacht de app 5 minuten, daarna steeds het dubbele tot een uur.

## Ritten vanzelf
Gekozen: twee automatiseringen in Opdrachten die de gebruiker zelf aanmaakt (CarPlay verbindt: *Start rit*, verbroken: *Auto verlaten*).
Zonder CarPlay-toestemming van Apple is er geen andere manier om het verbinden te zien.

- **Verbinding weg is eerst een pauze.** Een tankstop met contact uit verbreekt CarPlay ook. Na 30 minuten stilstand is de rit klaar,
  met de tijd van aankomst en zonder kilometerstand. Controle gebeurt bij elke tik van de klok, bij openen en bij een herstart.
- **Weer wegrijden** of opnieuw verbinden hervat de rit. Korter dan een minuut weg is geen pauze.
- **Nakijken:** ritten die vanzelf begonnen of eindigden, krijgen een markering tot je de soort bevestigt.
- **Geen GPS:** kan iOS de GPS op de achtergrond weigeren, dan volgt na 90 seconden een melding. De app openen start de opname.
- **Zonder CarPlay** (optioneel, alleen met *Altijd*): een grote verplaatsing of snelheid boven 8 m/s geeft hooguit eens per
  2 uur de vraag of je rijdt. De app start nooit zelf een rit, want je kunt ook in de trein zitten.
- **Onzeker tot de proef in de auto:** of de automatiseringen altijd afgaan en of de GPS met vergrendeld scherm meteen start.

## Vaste plekken en nakijken
- **Plek:** een naam, soort en straal (standaard 150 meter). Bij overlap wint de dichtstbijzijnde. Een ingetypt adres zonder
  positie hoort bij geen plek.
- **Namen** vervangen het adres in de app. De CSV houdt het volledige adres, want dat is nodig voor de rittenregistratie.
- **Voorstel** bij een vanzelf begonnen rit: eerst je laatste bevestigde keuze tussen dezelfde twee plekken, heen of terug.
  Anders is thuis en werk zakelijk, zoals woon-werk telt bij een auto van de zaak. Anders geen voorstel.
  Wie zelf startte, houdt zijn gekozen soort.
- **Naam geven:** een aankomstplek die drie keer voorkwam (binnen 150 meter) wordt voorgesteld.
- **Nakijken:** een voorstel blijft een voorstel tot je Privé of Zakelijk kiest, in *Nakijken* of in de rit.
- **Bewaren:** in `plekken.json`, en in elke back-up als optioneel veld. Oude back-ups blijven leesbaar.

## Voertuigkaart en terugroepacties
- **Bronnen:** open data van de RDW zonder sleutel: voertuig, brandstof, status en uitleg van terugroepacties.
  De verzoeken lopen tegelijk. Mislukt een deel, dan blijft dat deel van de vorige keer staan of is het onbekend.
- **Bewaren** in `voertuig.json`, zodat het zonder internet zichtbaar is. Bij een ander kenteken vervalt het.
- **Wanneer:** op verzoek, of bij het openen van de app als *Controleer elke maand bij de RDW* aan staat (standaard uit)
  en de laatste keer meer dan 30 dagen geleden is. Er is geen achtergrondtaak. Een nieuwe terugroepactie of andere APK-datum geeft een melding.
- **Startschatting:** zolang er geen eigen verbruik uit volle tanken is, rekent de app met het WLTP-cijfer en zegt erbij
  dat het een schatting volgens fabrieksopgave is.

## Parkeren en reischecklist
- **Parkeerplek** ontstaat bij het afronden van een rit met een eindplek en vervalt bij het starten van een nieuwe rit.
  Etage, vak, notitie, foto en parkeertijd (melding 15 minuten vooraf en op tijd) staan in `parkeren.json`.
- **Niet in de back-up:** de parkeerplek is tijdelijk en de voertuiggegevens zijn opnieuw op te halen.
  Alleen APK-datum, terugroepactie en fabrieksverbruik staan bij de auto en gaan wel mee.
- **Reischecklist:** vaste tekst in de app, per punt met bron en één datum van controle. Regels veranderen; de link is leidend.
  Vinkjes staan in de instellingen van de app.

## Garage
- **Tabs:** Auto, Rit, Ritten, Garage, Tanken. Statistiek is een onderdeel van Ritten.
- **Bewaren:** `garage.json` voor onderhoud, uitgaven en handschoenenkastje. Een eigen `GarageController`, zodat de ritcode niet groeit.
  Na een leesfout wordt er niets overschreven.
- **Bijlagen** staan in `documenten/` en zijn alleen leesbaar bij een ontgrendelde iPhone. Foto's worden verkleind tot 2000 punten,
  een PDF is hooguit 15 MB. In de back-up staan ze als optioneel veld en daar zijn ze niet extra beveiligd; de app zegt dat erbij.
  De automatische back-up neemt een bijlage over uit de vorige, omdat hij bij een vergrendeld scherm niet te lezen is.
- **Kosten:** alleen wat je invult, zonder afschrijving. Een terugkerend bedrag telt per begonnen maand voor zijn deel mee.
  Per kilometer pas vanaf 100 gereden kilometers.
- **Meldingen** (standaard uit): APK 60 en 30 dagen vooraf, onderhoud 30 dagen voor de datum, om 10:00. Bij nog 1500 km of minder
  volgt één melding per ingevulde kilometerstand. Ze worden opnieuw gepland bij openen, sluiten en wijzigen van de auto.
- **Tegels** tonen de stand in kleur en tekst: Goed, Binnenkort (APK 60 dagen, beurt 30 dagen of 1500 km) of Te laat.
- **Papieren** (polis en documenten) zitten achter Face ID of de toegangscode en gaan weer op slot als de app naar de achtergrond gaat.

## Widgets en knoppen
- **Twee widgets:** *Rit* (klein, ook in CarPlay, altijd donker) en *Auto* (middel, groot en toegangsscherm).
- **Gegevens** gaan via dezelfde stand in de App Group. De cijfers van de auto en het thema zijn optionele velden.
  Ze worden bijgewerkt bij een wijziging van ritten, tankbeurten, auto of thema, en tijdens een rit mee met de rit.
- **Privacy:** geen kenteken, adressen of naam van je stop. Ook niet op het toegangsscherm.
- **Bedieningspaneel:** *Start rit*, *Getankt* en *Parkeerplek* openen de app. *Start rit* doet daarna hetzelfde als de opdracht,
  dus zo'n rit kijk je nog na.

## Thema
- **Donker** is de standaard, licht en systeem kies je bij Instellingen. CarPlay, Live Activity en de widget *Rit* blijven donker.
- **Kleuren** staan in `Shared/Theme.swift` en halen als tekst minstens 4,5:1.
- **De auto** staat in licht op een donker podium, omdat het hologram licht bijmengt en op wit wegvalt.

## Snelheid
Gemeten met `PerformanceTests` (1000 ritten, 60 tankbeurten, een route van 500 punten), gemiddelde van tien keer,
op een Linux-machine met 4 kernen. Een iPhone is niet gemeten.

| Berekening | Debug | Release |
|---|---|---|
| Beginscherm, één opbouw | 3,5 ms | 0,3 ms |
| Statistiek, maand of jaar | 0,8 ms | 0,2 ms |
| Statistiek, alles | 5,7 ms | 2,8 ms |
| Rittenlijst, maanden en jaartotalen | 6,6 ms | 3,4 ms |
| Sluitcontrole (alleen na een wijziging) | 0,6 ms | 0,1 ms |
| Route lezen (buiten het hoofdscherm) | 2,5 ms | 1,1 ms |

Alles blijft ruim onder 16 ms, dus er wordt geen uitkomst bewaard. Ritdata wordt nergens per opbouw van schijf gelezen.
Alleen de minikaarten tekenden de volledige route. Ze tekenen nu een vereenvoudigde lijn (Douglas-Peucker,
hier 49 van 500 punten). De grote kaart houdt alle punten.

## Zoeken, reizen en rapport
- **Zoeken** kijkt in adressen, namen van vaste plekken, notitie en afwijkende route. Hoofdletters en accenten tellen niet mee.
  Met een filter aan volgen de totalen de lijst; de CSV-knop bij Ritten geeft altijd alle ritten.
- **Reizen** staan in `reizen.json` met de id's van de ritten. Een id wordt bij samenvoegen en splitsen alleen toegevoegd, nooit weggehaald.
  Een id zonder rit doet niets en werkt weer als de rit uit een back-up terugkomt.
  Tankbeurten en tol, vignet en parkeren in de periode horen er vanzelf bij; bewaard wordt alleen wat je aan- of uitzet.
- **Hoogte** is een optioneel zesde veld per routepunt, alleen bij een geldige verticale nauwkeurigheid. Stijgmeters tellen pas vanaf
  10 meter verschil en heten altijd geschat.
- **Zakelijke kilometers** zijn de ritafstand min de privé omgereden kilometers, ook in de statistiek.
- **Rapport:** PDF (A4 liggend) en CSV. Merk en type komen van de RDW of vul je zelf in. Wat ontbreekt staat als *onbekend*
  en wordt vooraf gemeld. De app keurt niets goed; jij blijft verantwoordelijk.
- **Tarief** voor zakelijk in eigen auto staat bij de auto en is standaard leeg. € 0,25 is het onbelaste maximum in 2026.

## Brandstofprijzen
- **Bronnen:** E-Control (Oostenrijk), Tankerkönig (Duitsland, eigen sleutel),
  [Frankrijk](https://data.economie.gouv.fr/explore/dataset/prix-des-carburants-en-france-flux-instantane-v2/) (Licence Ouverte 2.0) en
  [Italië](https://www.mimit.gov.it/it/open-data/elenco-dataset/carburanti-prezzi-praticati-e-anagrafica-degli-impianti) (IODL 2.0).
  Nederland heeft geen openbare bron; de app zegt dat er geen prijzen zijn.
- **Land:** grove rechthoeken. Alleen landen die de zoekstraal van 15 km raakt worden bevraagd, tegelijk. Mislukt er een, dan blijven de andere staan.
- **Benzine:** Frankrijk volgt de keuze (SP95-E10, of SP95 en anders SP98). Italië kent alleen *Benzina* (E5): zelf tanken gaat voor bediend.
- **Frankrijk:** de tijden heten in het antwoord UTC, maar zijn Franse tijd. Merk of naam geeft de bron niet.
- **Italië:** twee landelijke CSV-bestanden (samen ongeveer 8 MB) met de stand van gisteren 8 uur, een dag bewaard in de cachemap.
- **Oude prijzen:** in Frankrijk en Italië vallen prijzen ouder dan 14 dagen af. Of een station open is, is daar onbekend.
- **Kaart:** de goedkoopste heeft een ster, is groter en is gevuld.

## Tankbon scannen
- **Op het toestel:** Vision leest de tekst, `Receipt.swift` in Core haalt er liters, literprijs, bedrag, datum en merk uit. De foto wordt niet bewaard.
- **Controle:** liters x literprijs moet op 3 cent na het bedrag zijn. Klopt dat niet, dan heet het onzeker. Wat ontbreekt, wordt niet uitgerekend.
- **Winkelartikelen:** het bedrag is alleen de brandstof; het eindbedrag van de bon staat erbij.
- **Bewaren** doe je altijd zelf in het ingevulde formulier.

## Autodata uit het portaal (proef)
- **Formaat:** een ZIP met JSON (`Data` met `dataFieldName`, `value`, `timestampUtc`), afgeleid uit
  [deze open koppeling](https://github.com/mikrohard/CarConnectivity-connector-vw-eu-data-act) en het voorbeeld van een Caddy diesel.
  Met deze Polo is het nog niet geprobeerd.
- **Velden:** `mileage`, `fuel_level_current_level` en de vier `maintenance_interval`-velden. Daarbij is negatief wat je nog hebt.
- **Overnemen** gaat na een tik. De stand mag niet lager zijn dan de laatst genoteerde en telt daarna mee als meting.
  Tankinhoud en actieradius (`cruising_range_combined`, anders `cruising_range_primary_engine`) neem je samen over,
  niet als er daarna al is getankt. Na een tankbeurt rekent de app weer met de tankbeurten. Vanaf 30 minuten oud heet een meting *Verouderd*.
- **Meer bestanden tegelijk:** per veld wint de nieuwste meting. Lege en onleesbare bestanden worden geteld. Horen de
  chassisnummers niet bij elkaar, dan wordt er niets overgenomen. Ze worden alleen in het geheugen vergeleken.
- **Niet bewaard:** het bestand, het chassisnummer en de gebruiker. Alleen wat je overneemt komt in `auto.json`.
- **Grenzen:** ZIP tot 20 MB, inhoud tot 10 MB, samen hooguit 50 bestanden, 60 MB aan ZIP en 40 MB inhoud.
  Geen uitpakken naar schijf.

## Stations vergelijken op je route
- **Kandidaten:** van één soort benzine de 3 goedkoopste en de 2 dichtstbijzijnde. Een andere soort doet niet mee en dat staat erbij. Super 95 uit Oostenrijk telt als E10 ([ÖAMTC](https://www.oeamtc.at/autotouring/auto/e10-das-neue-super-95-58631752)).
- **Omweg:** Apple Kaarten geeft afstand en tijd via het station, min de directe route. Zonder bestemming heen en terug.
- **IJkpunt:** het station met de kleinste omweg ligt *langs je route*. Van de andere tellen alleen de extra kilometers en minuten.
- **Bestemming** (naam en coördinaten) staat alleen in de instellingen op de iPhone en is te wissen.

## Auto van de zaak
- **Eigen auto blijft de standaard.** Drie schakelaars bij *Mijn auto*: auto van de zaak, 500 km privé bewaken, tankpas. Ze staan uit in oude bestanden.
- **Privékilometers** zijn wat `Trip.personalKm` zegt, dus ook de privé omgereden kilometers. Een rit telt in het jaar waarin hij begon. Heb je de auto een deel van het jaar, dan is de grens naar verhouding lager ([Belastingdienst](https://www.belastingdienst.nl/wps/wcm/connect/nl/personeel-en-loon/content/verklaring-geen-privegebruik-auto-500-privekilometers)). Waarschuwen vanaf 80%, precies op de grens mag nog. Niet nagekeken ritten tellen mee zoals ze nu staan.
- **Meldingen** bij 80% en boven de grens komen per kalenderjaar hooguit één keer, alleen als een bewaarde of gewijzigde rit de grens passeert.
- **Geen bedrag per kilometer.** Het onbelaste tarief geldt niet voor een auto van de zaak. Woon-werkverkeer telt als zakelijk ([Belastingdienst](https://www.belastingdienst.nl/wps/wcm/connect/nl/auto-van-de-werkgever/content/hoe-houd-ik-een-sluitende-rittenregistratie-bij)).
- **Tankpas:** brandstof telt niet in de kosten en de totalen van een reis. Statistiek en tankbeurten blijven zoals ze zijn.
- **Checklist:** punten die naar je werkgever of leasemaatschappij verwijzen hebben geen bron. Waarschuwingen voor snelheidscontroles staan bij Duitsland, Zwitserland en Frankrijk; in Oostenrijk mag een app volgens de ANWB.

## Privacy
- Het kenteken staat alleen op de iPhone en gaat alleen naar de RDW op verzoek, of maandelijks als je dat zelf aanzet. Het hoort niet in deze repo.
- De route staat alleen op de iPhone, is uit te zetten en verdwijnt samen met de rit.
- Een back-up is één JSON-bestand met ritten, routes, reizen, tankbeurten, vaste plekken, auto, kenteken, foto en garage met documenten, zonder de lopende rit. Jij kiest waar het blijft.
- Bij het noteren van een tankbeurt zoekt Apple Kaarten het tankstation waar je staat.
- Adressen worden opgezocht via Apple. Tankprijzen worden alleen op verzoek opgehaald, met een afgerond zoekpunt.
- Kenteken, sleutels en certificaten horen niet in deze openbare repo.

## Buiten versie 1.0
Een route tekenen langs tankstations en OBD2.
