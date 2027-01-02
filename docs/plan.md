# Fasenplan Polo Pilot

Opgesteld op 23 december 2026, na controle van het verbeterplan tegen de code van build 3 en tegen openbare bronnen.

## Kern
- **Volgorde:** eerst nooit gegevens verliezen, dan ritten zonder handwerk, dan de garage, dan de extra's.
- **Elke fase** eindigt met een build in TestFlight die op zichzelf bruikbaar is.
- **Pas verder** als het klaar-criterium van de fase in de echte auto is gehaald.
- **Nieuw in dit plan:** het dataportaal van Volkswagen. Dat levert mogelijk kilometerstand en tankinhoud zonder stekker in de auto.

| Fase | Resultaat | Hangt af van |
|---|---|---|
| 0. Vóór de vakantierit | Betrouwbare opname, minder typen | Proefrit in de auto |
| 1. Nooit iets kwijt | Back-up, veilige updates, ritten corrigeren | Ervaring van de vakantierit |
| 2. Ritten vanzelf | Start en stop zonder de app te openen | Proef met CarPlay en vergrendeld scherm |
| 3. Garage | Onderhoud, kosten, RDW, parkeren | Fase 1 |
| 4. Ritten en uitstraling | Zoeken, reizen, belastingrapport, widgets, licht thema | Fase 1 |
| 5. Echte autodata en CarPlay | Portaal of OBD, bonnen scannen, eigen CarPlay-scherm | Uitslag van drie proeven |

---

## Fase 0: vóór de vakantierit
Alleen kleine, goed te testen wijzigingen. Na de proefrit komen er alleen nog herstellingen bij.

- [x] **Rit starten vanaf het beginscherm.** Een kort venster met geschatte kilometerstand en één veld: de actieradius. Eén tik start.
- [x] **Kilometerstand overal gelijk.** Het startscherm gebruikt nu alleen de laatste rit met eindstand. Het afrondvenster krijgt dezelfde schatting, inclusief tankbeurten.
- [x] **Omrijden met eigen cijfers.** Vul je eigen verbruik en de lege ruimte in de tank in, in plaats van vast 6,0 en 30.
- [x] **Locatie met tijdslimiet.** Blijft de vraag om toestemming openstaan, dan wacht de app nu eindeloos. Een tweede aanvraag krijgt ten onrechte meteen niets.
- [x] **Alles in één bestand bewaren.** Een knop die ritten, routes, tankbeurten en auto als één bestand deelt, bijvoorbeeld naar Bestanden.

**Klaar als:** een proefrit met vergrendelde iPhone compleet op de kaart staat en de Live Activity op het CarPlay-dashboard verschijnt.

## Fase 1: nooit iets kwijt
- [x] **Veilig bijwerken.** Nieuwe velden hebben altijd een standaardwaarde, zodat oudere bestanden leesbaar blijven. Een test opent bij elke wijziging de bestanden van build 3.
- [x] **Terugzetten** van dat bestand uit fase 0, met controle vooraf en zonder dubbele ritten.
- [x] **Automatische back-up** na elke rit, naar een map die je zelf kiest, bijvoorbeeld in iCloud Drive.
- [x] **Rit overleeft een herstart.** Sluit iOS de app tijdens het rijden, dan stopt de opname nu tot je hem opent. Met locatietoestemming *Altijd* kan iOS hem weer wekken.
- [x] **Ritten corrigeren:** achteraf toevoegen, splitsen en samenvoegen, met de route erbij.
- [x] **Sluitcontrole:** toon gaten en overlappingen tussen kilometerstanden, met een voorstel om ze te vullen.
- [x] **Adressen in een wachtrij.** Ook voor oudere ritten en tankbeurten, met rust na een fout.
- [x] **Logboek delen.** Een knop die technische gegevens zonder locaties deelt, zodat een fout uit de auto te onderzoeken is.
- [x] **Bijhouden van TestFlight.** Een build werkt 90 dagen. Elke maand komt er een nieuwe, en de app waarschuwt twee weken voor het einde.

**Klaar als:** een teruggezette back-up op een lege app exact dezelfde totalen geeft.

## Fase 2: ritten vanzelf
Eerst een proef, dan pas de rest. Een app met alleen toestemming *Bij gebruik* mag GPS niet zomaar op de achtergrond starten.
Ook melden gebruikers dat CarPlay-automatiseringen sinds iOS 26 soms niet afgaan.

- [ ] **Proef:** opdracht *Start rit* via CarPlay, met vergrendelde iPhone en toestemming *Altijd*, tien keer achter elkaar.
- [x] **Opdrachten** *Start rit*, *Auto verlaten*, *Rond rit af*, *Getankt* en *Waar staat mijn auto?*, ook voor Siri.
- [x] **Slim stoppen.** Verbinding weg betekent eerst pauze. Pas na 30 minuten stilstand rondt de app de rit af op het moment van aankomst. Anders knipt elke tankstop een rit in tweeën.
- [x] **Terugval:** gaat de automatisering niet af, dan herkent de app rijden via grote verplaatsing en snelheid en stelt hij de rit alsnog voor.
  Bewegingssensoren zijn niet gebruikt, dat scheelt een extra toestemming.
- [x] **Instelhulp** van drie stappen. Apple laat de gebruiker de automatisering zelf aanmaken; de app kan dat niet overnemen.
- [x] **Vaste plekken** (*Thuis*, *Werk*) met leesbare namen en een voorstel voor privé of zakelijk.
- [x] **Even nakijken:** automatische ritten krijgen een markering tot je de soort bevestigt.

**Klaar als:** twee weken dagelijks gebruik zonder gemiste rit en zonder rit die door een tankstop is gesplitst.

## Fase 3: garage
- [x] **Tab Garage.** Statistiek verhuist naar *Ritten*, zodat het bij vijf tabs blijft.
- [x] **Voertuigkaart van de RDW:** massa, trekgewicht, verzekerd, emissieklasse en WLTP-verbruik als startschatting.
- [x] **Terugroepacties met uitleg:** het defect, de gevolgen, het herstel en de status.
- [x] **Onderhoudslogboek:** beurten, APK, banden met profieldiepte, reparaties en facturen als foto of PDF.
- [x] **Kosten:** vaste lasten, tol en vignetten, met totaal per maand en per kilometer.
- [x] **Meldingen:** APK 60 en 30 dagen vooraf, onderhoud op kilometers én tijd, en een maandelijkse RDW-controle als je die aanzet.
- [x] **Handschoenenkastje:** bandenspanning normaal en beladen, oliesoort, pechhulp met belknop, en documenten achter Face ID.
- [x] **Parkeren:** etage, vak, foto, timer en minikaart op het beginscherm.
- [x] **Reischecklist per land:** vignet, milieusticker, winterbanden en verplichte spullen, met datum van controle en link naar de officiële bron.

**Klaar als:** de eerstvolgende APK, beurt en maandkosten kloppen met je papieren.

## Fase 4: ritten en uitstraling
- [x] **Zoeken en filteren** op soort, periode, plaats en reis.
- [x] **Reizen:** bundel ritten en tankbeurten, zoals *Wintersport*, met totaalkaart, kosten en hoogteprofiel.
- [x] **Belastingrapport:** PDF en CSV met alle velden die de Belastingdienst vraagt, waaronder omrijkilometers en afwijkende route.
- [x] **Zakelijk in eigen auto:** jaarbedrag met een tarief dat je zelf instelt. In 2026 is dat maximaal € 0,25 per kilometer.
- [x] **Widgets en knoppen:** middelgroot en groot, toegangsscherm en Bedieningspaneel.
- [x] **Eén stijl:** de kaarten van het beginscherm ook in Rit, Ritten, Tanken en Instellingen.
  Rit, Ritten, Tanken, Instellingen en Garage hebben dezelfde achtergrond.
- [x] **Thema:** donker, licht of systeem. De Polo krijgt een eigen versie voor een lichte achtergrond.
- [x] **Kleur met tekst** op onderhoudstegels, die doorklikken naar het detail.
- [x] **Snelheid:** vereenvoudigde lijn op minikaarten. Gemeten met een jaar aan ritten: geen berekening is zo zwaar dat de uitkomst bewaard moet worden.

**Klaar als:** een jaar testdata soepel scrolt en het rapport alle verplichte velden bevat.

## Fase 5: echte autodata en CarPlay
Drie proeven bepalen wat hiervan doorgaat.

- [x] **Proef A, dataportaal van Volkswagen.** Meld de auto aan op het [EU Data Act-portaal](https://eu-data-act.vwgroup-datahub.com/de/en/eu-data-act.html). Andere gebruikers krijgen daar kilometerstand, tankinhoud in procenten en tijd tot onderhoud. Download een ZIP en kies die in de app bij Garage, *Autodata (proef)*.
  - [x] De import staat klaar. Herkent de app niets, dan toont hij alleen bestandsnamen en veldnamen om door te geven. Voor een ZIP heeft de app je Volkswagen-wachtwoord niet nodig.
  - [x] Geslaagd met een echt bestand van de Polo: kilometerstand, tankinhoud, inspectie, olie, oliepeil, buitentemperatuur en de ritcijfers van de boordcomputer. Geen bereik, deuren of waarschuwingen in dat bestand.
- [ ] **Proef B, OBD-stekker.** Alleen als proef A niets oplevert. Test met een gratis app welke waarden de auto geeft, vóór er code komt.
  - Tankinhoud, accuspanning, temperatuur en foutcodes zijn standaardwaarden, maar niet elke auto geeft ze. De kilometerstand is niet zeker.
- [ ] **Proef C, CarPlay-toestemming.** Vraag bij Apple de categorie *driving task* aan. De uitkomst en doorlooptijd liggen bij Apple. De tekst en stappen staan in [carplay.md](carplay.md).
  - Toegestaan zijn vaste lijsten, tegels en meldingen. Een eigen kaart mag niet, en tankstations mogen niet het hoofddoel zijn.
  - [x] Het CarPlay-scherm is gebouwd, maar staat uit tot er toestemming is.
- [x] **Bon scannen:** liters, bedrag, datum en station, altijd met controle voordat het wordt bewaard. Nog te proberen met echte bonnen.
- [ ] **Dashboard scannen:** wacht op een proef van jou: maak een paar foto's van het eigen dashboard (dag, nacht en schuin) en kijk of de iPhone de cijfers daarop goed herkent. Alleen als dat betrouwbaar is, komt er code. De OBD-stekker wacht op proef B, en die pas op de uitslag van proef A. Van beide is nog niets gebouwd.
- [x] **Prijzen in Frankrijk en Italië** en een kaart met stations. Beide landen hebben open data zonder sleutel.
- [x] **Bronnen tegelijk ophalen** in grensgebieden.

---

## Fase 6: leaseauto en slimmer gebruik van gegevens
- [x] **Stand voor een auto van de zaak**, met de bewaking van 500 km privé per jaar (minder bij een deel van het jaar) en een melding bij 80% en boven de grens.
- [x] **Belastingrapport en kosten** passen zich aan: geen bedrag per kilometer, en met een tankpas telt brandstof niet als jouw kosten.
- [x] **Reischecklist** met snelheidswaarschuwingen, E10 en punten voor de auto van de zaak.
- [x] **Meer ZIP-bestanden tegelijk** uit het portaal, met uitleg bij lege bestanden en een controle dat ze van één auto zijn.
- [x] **Actieradius en tankinhoud uit het portaal** overnemen. De schatting trekt de sindsdien gereden kilometers eraf
  en noemt de herkomst. Nog te proberen met echte bestanden.
- [x] **Stations vergelijken op je route**, zonder zelf kilometers en minuten in te vullen. Nog te proberen onderweg.

---

## Fase 7: terug naar de kern
De app was te uitgebreid geworden. Het doel is: zien welke ritten je hebt gereden en zoveel mogelijk over de auto zien.
Een lange reis komt één keer per jaar voor en staat daarom achter één knop.

- [x] **Twee tabbladen:** *Auto* en *Ritten*. De lopende rit is een eigen venster.
- [x] **Op reis:** tankprijzen, omrijden, checklist en de instellingen voor onderweg op één scherm.
- [x] **Alle gegevens van Volkswagen** op één scherm. Kilometerstand, tankinhoud en actieradius gaan meteen naar de auto.
- [x] **Weggehaald:** stations vergelijken op je route, handschoenenkastje, parkeren, bon scannen, reizen met hoogteprofiel,
  het kostenoverzicht en de schakelaar voor een tankpas. De tabbladen Rit, Garage en Tanken zijn vervallen.
- **Ingevulde gegevens blijven.** Reizen, uitgaven, het handschoenenkastje met documenten en opgeslagen hoogtes blijven
  op de iPhone en in back-ups. Ze zijn niet meer in de app te zien. Ook `parkeren.json` blijft staan.

## Fase 8: ritten en cijfers die kloppen
Uit een proefweek op papier: een week ritten, tanken en invoeren, met de code ernaast.

- [x] **Ritten die kloppen:** een vergeten rit sluit na 4 uur vanzelf en blokkeert de volgende niet. Een schatting wordt nooit
  als echte kilometerstand bewaard. Elke rit heeft een geschat bereik, ook na tanken.
- [x] **Dashboard:** kilometerstand en actieradius los invullen, zonder rit of tankbeurt.
- [x] **Veilig verbeteren:** tijden aanpassen, verwijderde ritten 30 dagen terughalen, zelf de soort kiezen bij samenvoegen,
  en geen melding over 500 km door een half getypt getal.
- [x] **Rustige indeling:** op *Auto* eerst wat er te doen is, dan bereik met herkomst, drie knoppen en de laatste rit.
  Bij *Ritten* alles in één keer nakijken, deze week, en ritten per dag met tijden.
- [x] **Weggehaald:** de maandgrafiek op Auto, het label *Verouderd* en de tweede manier om RDW-gegevens op te halen.
- [ ] **In de auto te proeven:** of de klok bij stilstand doorloopt op een vergrendelde iPhone. Zo niet, dan kan een gewone vergeten
  rit ten onrechte *Einde niet opgenomen* tonen.

## Fase 9: Volkswagen-gegevens vanzelf
- [x] **Proef:** inloggen bij Volkswagen in de app, nieuwe bestanden ophalen bij het openen en met *Ververs*.
- [x] Op de iPhone werken inloggen, ophalen en inlezen.
- [x] De sessie duurt hooguit ongeveer een uur en is niet te verlengen.
- [x] Zelf weer inloggen met e-mailadres en wachtwoord in de sleutelhanger, zoals jij koos.
- [x] Zelf inloggen werkt op de iPhone, ook elk uur opnieuw tijdens een rit.
- [x] Ophalen tijdens en na een rit.
- [x] Ophalen elk kwartier tijdens een rit werkt op de achtergrond.
- [ ] **Op de iPhone te proeven:** wanneer wekt iOS de app na een rit?
- [ ] **Te volgen in het logboek:** wanneer geeft de auto een nieuwere kilometerstand en tankinhoud door?

De fasen hierboven beschrijven wat toen is gebouwd, niet wat er nu in de app zit.

---

## Beoordeling van het verbeterplan

| Punt | Oordeel | Toelichting |
|---|---|---|
| Automatisch starten via CarPlay | Aangepast, fase 2 | Direct afronden bij verbreken knipt ritten bij elke tankstop. |
| Direct starten | Akkoord, fase 0 | |
| Bon en dashboard scannen | Akkoord, fase 5 | Dashboard pas na een proef. |
| Bekende locaties | Akkoord, fase 2 | |
| Toevoegen, splitsen, samenvoegen | Naar voren, fase 1 | Automatisch starten maakt fouten; herstellen moet dan al kunnen. |
| Zoeken en filteren | Akkoord, fase 4 | |
| Siri, Bedieningspaneel, widgets | Verdeeld | Siri in fase 2, widgets in fase 4. |
| OBD-II | Eerst proef, fase 5 | Het dataportaal is goedkoper en vraagt geen stekker. |
| Rijkere RDW-data | Akkoord, fase 3 | De bronnen zijn gecontroleerd en werken zonder sleutel. |
| Parkeermodus | Akkoord, fase 3 | |
| Onderhoud en kosten | Akkoord, fase 3 | |
| Handschoenenkastje | Akkoord, fase 3 | Specificaties vul je zelf in vanuit het instructieboekje. |
| Nederlandse brandstofprijzen | **Kan nu niet** | Er is geen openbare bron per station. De ACM heeft verplicht delen pas in november 2026 aanbevolen. |
| Reizen, hoogte, belastingexport | Akkoord, fase 4 | |
| Volwaardige CarPlay-app | Wacht op Apple, fase 5 | |
| iCloud en back-up | Aangepast, fase 0 en 1 | De bestanden gaan al mee in een iCloud-reservekopie van de iPhone, als die aanstaat. Overstappen op SwiftData is voor één toestel onnodig risico. |
| Toestemming *Altijd* | Akkoord, fase 1 en 2 | Optioneel, met uitleg in de app. |
| Kilometerstand-suggestie | Klopt, fase 0 | |
| Tijdslimiet op locatie | Klopt deels, fase 0 | Een mislukte meting geeft al antwoord. Het hangt alleen bij een onbeantwoorde toestemmingsvraag. |
| Adressen opzoeken | Klopt deels, fase 1 | Alleen ontbrekende adressen worden opgevraagd, maar na een fout steeds opnieuw. |
| GPS in file en stad | **Eerst meten** | Langzaam rijden telt al mee vanaf het laatste punt; alleen bochten worden iets afgesneden. Vergelijk eerst GPS en teller. |
| Rekenwerk in schermen | Eerst meten, fase 4 | Met weinig ritten is er geen merkbaar effect. |
| Live status op het beginscherm | Klein, fase 2 | De cijfers verversen al bij elke GPS-meting. |
| Prijzen tegelijk ophalen | Klein, fase 5 | |
| Eén designtaal | Akkoord, fase 4 | |
| Statuskleuren op tegels | Akkoord, fase 3 en 4 | Altijd met tekst erbij. |
| Parkeerkaart op beginscherm | Akkoord, fase 3 | |
| Dag- en nachtmodus | Akkoord, fase 4 | |
| Tabs en eerste gebruik | Akkoord, fase 2 en 3 | |

## Regels voor elke fase
- Rekenregels krijgen tests in `Core`. De controle met schermafdrukken en gesimuleerde rit moet groen zijn.
- Gegevens blijven op de iPhone. Elke dienst van buiten staat uit tot je hem zelf gebruikt.
- Geen kenteken, reisdata, sleutels of eigen ritten in deze openbare repo.
- Een schatting heet altijd schatting. Ontbreekt er iets, dan staat er *onbekend*.

## Bronnen
- Apple: [locatie op de achtergrond](https://developer.apple.com/documentation/corelocation/handling-location-updates-in-the-background), [driving task](https://developer.apple.com/documentation/carplay/driving-task), [LiveActivityIntent](https://developer.apple.com/documentation/appintents/liveactivityintent), [automatiseringen](https://support.apple.com/guide/shortcuts/apdfbdbd7123/), [TestFlight](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/)
- Meldingen over iOS 26: [Apple Community](https://discussions.apple.com/thread/256180192)
- Autodata: [portaal](https://eu-data-act.vwgroup-datahub.com/de/en/eu-data-act.html), [ervaringen en velden](https://github.com/mikrohard/CarConnectivity-connector-vw-eu-data-act)
- RDW: [brandstof](https://opendata.rdw.nl/resource/8ys7-d773.json), [status terugroepactie](https://opendata.rdw.nl/resource/t49b-isb7.json), [uitleg terugroepactie](https://opendata.rdw.nl/resource/j9yg-7rg9.json)
- Overheid: [rittenregistratie](https://www.belastingdienst.nl/wps/wcm/connect/nl/auto-van-de-werkgever/content/hoe-houd-ik-een-sluitende-rittenregistratie-bij), [kilometervergoeding 2026](https://www.belastingdienst.nl/wps/wcm/connect/bldcontentnl/belastingdienst/prive/auto_en_vervoer/u_reist_naar_uw_werk/eigen_vervoer/u_reist_met_eigen_vervoer_naar_uw_werk), [verwerking in de loonaangifte](https://www.belastingdienst.nl/wps/wcm/connect/bldcontentnl/berichten/nieuws/verhoging-onbelaste-kilometervergoeding-hoe-verwerkt-u-dit-in-de-loonaangifte), [ACM over brandstofprijzen](https://www.acm.nl/en/node/29818)
