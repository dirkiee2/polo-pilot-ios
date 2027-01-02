# Ontwerp Polo Pilot

Vastgelegd op 23 december 2026. Het vervolg staat in het [fasenplan](plan.md).

## Doel
Zien welke ritten je hebt gereden en zoveel mogelijk over de auto zien. Onderweg toont het CarPlay-dashboard
wanneer het tijd is voor een pauze en hoeveel bereik er naar schatting over is.

## Indeling
- **Twee tabbladen:** *Auto* en *Ritten*. Statistiek is een onderdeel van Ritten.
- **Schakelaar Ritten en Statistiek** scrolt mee met de pagina. Zet niets vast onder een grote titel: die balk verandert van hoogte bij het scrollen, en dan schuift de titel eroverheen.
- **Lopende rit:** een venster over de app. Het opent na het starten, via een widget of knop en via de kaart bovenaan beide
  tabbladen. Zonder rit sluit het en opent een widget-link gewoon Auto.
- **Op reis:** een venster vanaf Auto met alles wat je bij een lange reis nodig hebt.
- **Verborgen gegevens:** reizen, uitgaven en het vroegere handschoenenkastje zijn niet meer te zien, maar worden
  gelezen, bewaard, samengevoegd en teruggezet zoals voorheen.

## Gekozen aanpak
| Route | Keuze | Reden |
|---|---|---|
| SwiftUI-app met Live Activity en widget | **Gekozen** | Komt in CarPlay zonder aparte toestemming van Apple. |
| Volledige CarPlay-app (driving task) | Gebouwd, staat uit | Apple moet de entitlement eerst toekennen, zie [carplay.md](carplay.md). |
| Apple Opdrachten | Vervallen | Geen CarPlay-tegel, geen GPS en geen rittenregistratie. |

## Rekenregels
- **Afstand** komt uit GPS. Zijn begin- en eindstand van de kilometerteller ingevuld, dan geldt het verschil daartussen.
- **Bereik** rekent vanaf het nieuwste ijkpunt: een volle tank, of een meting van Volkswagen of het dashboard. Latere tankbeurten
  tellen erbij, gereden kilometers gaan eraf. Een afgelezen bereik geldt ook zonder bekend verbruik, tot je tankt. Een rit zonder
  ingevulde actieradius begint met deze schatting. Het blijft een schatting; de auto is leidend.
- **Kilometerstand:** een schatting staat er alleen als hulp en wordt nooit als echte stand bewaard.
- **Marge bij de stop** is bereik min afstand tot de stop min reserve. Bij nul of minder luidt het advies: kies een eerdere stop.
- **Pauze** volgt na 120 minuten rijden (instelbaar), daarna elk halfuur een herinnering.
- **Vergeten te pauzeren:** 15 minuten stilstand telt alsnog als pauze. Wegrijden tijdens een pauze hervat de rit.
- **CarPlay-weergave:** iOS stopt een Live Activity na 8 uur. Pauzeren, verder rijden of de app openen ververst hem na 3 uur; na 7 uur volgt een herinnering.
- **Vergeten af te ronden:** na 45 minuten stilstand volgt een vraag, na 4 uur wordt de rit bewaard met het moment van stilstaan
  als aankomst. De volgende rit begint dus altijd los. De geplande pauzemelding vervalt na een kwartier stilstand.
- **Opname gestopt onderweg:** was het laatste punt minstens 8 m/s en liep de opname daarna niet door, dan is de aankomst
  onbekend (`endMissing`). De rit zegt dat, tot je de tijd of de kilometerstand bij aankomst invult.

## Terugkijken en tanken (vanaf 23 december 2026)
Opzet afgekeken van autofabrikanten: ritten op een kaart met cijfers per rit, totalen per periode en brandstof.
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
- **Volgorde:** naam en kenteken, wat er te doen is, kaart van de lopende rit, de auto, bereik met herkomst, drie knoppen
  (*Start rit*, *Getankt*, *Op reis*), laatste rit, tegels, *Van Volkswagen* en de lijst *Meer over je auto*.
- **Wat er te doen is:** een waarschuwing als locatie uit staat of als ritten vanzelf 14 dagen niet werkte, en de kaart
  *Nog instellen*, die je kunt verbergen.
- **Kilometerstand** opent een venster om stand en actieradius van het dashboard over te tikken. Een lagere stand vraagt om bevestiging.
- **Volgende beurt** toont kilometers en datum; wat het eerst komt staat groot.
- **Van Volkswagen** staat er alleen met gegevens: waarschuwingen, wat open staat, onderhoud en verbruik, met het meetmoment.
- **De auto** is een bewerkte foto die met de iPhone mee kantelt. Een eigen foto wordt op de iPhone uitgeknipt.
- **Bron:** [Volkswagen Polo VI (2021)](https://commons.wikimedia.org/wiki/File:Volkswagen_Polo_VI_(2021)_IMG_5700.jpg) van Alexander Migl, [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). De bewerking (uitgeknipt, kenteken gewist, belichting aangepast) valt onder dezelfde licentie.
- **RDW:** APK-datum en terugroepacties komen uit [open data](https://opendata.rdw.nl/resource/m9d7-ebf2.json), alleen na een tik op de knop.
- **Beweging** staat uit als de gebruiker *Verminder beweging* aan heeft.

## Bewaren en herstellen
- **Terugzetten** vult alleen aan wat ontbreekt, op basis van het id. Eerst zie je wat erbij komt. De ritten worden als laatste weggeschreven.
  Bij de auto geldt dat per veld, maar alleen als het kenteken gelijk is of ontbreekt. Van metingen wint de nieuwste.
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
- **Tijden** zijn aan te passen. Kilometers en standen blijven, pauzes buiten de rit vervallen. Overlap geeft een waarschuwing.
- **Verwijderen** gaat naar *Onlangs verwijderd* (`verwijderd.json`). Na 30 dagen verdwijnt de rit met zijn route. Niet in de back-up.
- **Getallen** in een rit worden pas bewaard als je klaar bent met typen, zodat een half getal geen melding geeft.
- **Samenvoegen** kan met de vorige rit als die hooguit 24 uur eerder eindigde. De vroegste rit houdt zijn id.
  Is de ene rit privé en de andere zakelijk, dan kies je zelf.
- **Splitsen** kan op een lange pauze of een eigen tijdstip. De kilometerstand op het knippunt blijft onbekend.
  De kilometers van de teller worden naar de route verdeeld en heten dan deels geschat.
- **Volgorde van opslaan:** eerst de nieuwe route, dan de ritten, pas daarna wordt een oude route ingekort of verwijderd.
  Een fout onderweg laat hooguit een stuk route dubbel achter.
- **Sluitcontrole** kijkt naar standen van ritten, tankbeurten en metingen en stelt voor een gat een rit voor. Die wordt pas bewaard als jij hem hebt gecontroleerd.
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
- **Nakijken:** één lijst met bij elke rit het voorstel. *Alles klopt* bevestigt ze in één keer. In de rit zelf kan het ook.
- **Bewaren:** in `plekken.json`, en in elke back-up als optioneel veld. Oude back-ups blijven leesbaar.

## Voertuigkaart en terugroepacties
- **Bronnen:** open data van de RDW zonder sleutel: voertuig, brandstof, status en uitleg van terugroepacties.
  De verzoeken lopen tegelijk. Mislukt een deel, dan blijft dat deel van de vorige keer staan of is het onbekend.
- **Bewaren** in `voertuig.json`, zodat het zonder internet zichtbaar is. Bij een ander kenteken vervalt het.
- **Wanneer:** op verzoek, of bij het openen van de app als *Controleer elke maand bij de RDW* aan staat (standaard uit)
  en de laatste keer meer dan 30 dagen geleden is. Er is geen achtergrondtaak. Een nieuwe terugroepactie of andere APK-datum geeft een melding.
- **Startschatting:** zolang er geen eigen verbruik uit volle tanken is, rekent de app met het WLTP-cijfer en zegt erbij
  dat het een schatting volgens fabrieksopgave is.

## Reischecklist
Vaste tekst in de app, per punt met bron en één datum van controle. Regels veranderen; de link is leidend.
Vinkjes staan in de instellingen van de app.

## Onderhoud
- **Bewaren:** `garage.json`, met een eigen `GarageController`, zodat de ritcode niet groeit. Na een leesfout wordt er niets overschreven.
- **Bijlagen** staan in `documenten/` en zijn alleen leesbaar bij een ontgrendelde iPhone. Foto's worden verkleind tot 2000 punten,
  een PDF is hooguit 15 MB. In de back-up staan ze als optioneel veld en daar zijn ze niet extra beveiligd; de app zegt dat erbij.
  De automatische back-up neemt een bijlage over uit de vorige, omdat hij bij een vergrendeld scherm niet te lezen is.
- **Meldingen** (standaard uit, aan te zetten bij Onderhoud): APK 60 en 30 dagen vooraf, onderhoud 30 dagen voor de datum, om 10:00.
  Bij nog 1500 km of minder volgt één melding per ingevulde kilometerstand. Ze worden opnieuw gepland bij openen, sluiten en
  wijzigen van de auto.
- **Tegels** tonen de stand in kleur en tekst: Goed, Binnenkort (APK 60 dagen, beurt 30 dagen of 1500 km) of Te laat.

## Widgets en knoppen
- **Twee widgets:** *Rit* (klein, ook in CarPlay, altijd donker) en *Auto* (middel, groot en toegangsscherm).
- **Gegevens** gaan via dezelfde stand in de App Group. De cijfers van de auto en het thema zijn optionele velden.
  Ze worden bijgewerkt bij een wijziging van ritten, tankbeurten, auto of thema, en tijdens een rit mee met de rit.
- **Privacy:** geen kenteken, adressen of naam van je stop. Ook niet op het toegangsscherm.
- **Bedieningspaneel:** *Start rit* en *Getankt* openen de app. *Start rit* doet daarna hetzelfde als de opdracht,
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
| Sluitcontrole (alleen na een wijziging) | 1,1 ms | 0,2 ms |
| Rapport met alleen geschatte standen | 326 ms | 6,5 ms |
| Route lezen (buiten het hoofdscherm) | 2,5 ms | 1,1 ms |

In release blijft alles onder 16 ms, dus er wordt geen uitkomst bewaard. Ritdata wordt nergens per opbouw van schijf gelezen.
De kaart in de rit tekent een vereenvoudigde lijn (Douglas-Peucker, hier 49 van 500 punten). De grote kaart houdt alle punten.

## Zoeken en rapport
- **Zoeken** kijkt in adressen, namen van vaste plekken, notitie en afwijkende route. Hoofdletters en accenten tellen niet mee.
  Met een filter aan volgen de totalen de lijst; de CSV onder *Delen* geeft altijd alle ritten. In het filter kies je ook een maand.
- **Reizen** staan nog in `reizen.json` met de id's van de ritten. Een id wordt bij samenvoegen en splitsen alleen toegevoegd,
  nooit weggehaald.
- **Hoogte** blijft een optioneel zesde veld per routepunt, alleen bij een geldige verticale nauwkeurigheid. De app toont het niet.
- **Zakelijke kilometers** zijn de ritafstand min de privé omgereden kilometers, ook in de statistiek.
- **Lijst:** bovenaan deze week (vanaf maandag) en wat er privé over is, daaronder vandaag, gisteren en per maand, met tijden.
- **Geschatte stand** in het rapport: de laatste echte stand plus wat er daarna is gereden, altijd met `±`.
- **CSV:** nieuwe kolommen komen achteraan, zoals *Privé omgereden km*.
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

## Autodata uit het portaal (proef)
- **Formaat:** een ZIP met JSON (`Data` met `dataFieldName`, `value`, `timestampUtc`), afgeleid uit
  [deze open koppeling](https://github.com/mikrohard/CarConnectivity-connector-vw-eu-data-act) en het voorbeeld van een Caddy diesel.
  Met een echt bestand van deze Polo geprobeerd.
- **Velden:** `mileage`, `fuel_level_current_level` en de vier `maintenance_interval`-velden. Daarbij is negatief wat je nog hebt.
- **Alle velden** met een waarde staan op het scherm, per groep, ook als de app ze niet kent. Een onbekend veld toont zijn eigen naam en geen verzonnen eenheid.
- **Eenheden:** verbruik komt in tienden (`58` is 5,8 l/100 km), de buitentemperatuur in tienden van een kelvin en rijtijd in minuten.
  Het verbruik en de temperatuur volgen de [connector van de community](https://github.com/mikrohard/CarConnectivity-connector-vw-eu-data-act);
  tijd, afstand en snelheid kloppen onderling in een echt bestand. Volkswagen zelf legt de velden niet uit. In mijlen blijft de eenheid weg.
- **Ritcijfers:** `short_term_data` is *Sinds vertrek*, `cycle_data` *Sinds tanken* en `long_term_data` *Lange termijn*. Nullen van een
  andere aandrijving staan onder *Overig*.
- **Overnemen:** kilometerstand, tankinhoud en actieradius meteen na het kiezen, onderhoud pas na een tik. De stand mag niet lager zijn dan de laatst genoteerde en telt daarna mee als meting.
  Tankinhoud en actieradius (`cruising_range_combined`, anders `cruising_range_primary_engine`) gaan samen,
  niet als er daarna al is getankt. Een latere tankbeurt telt erbij; na een volle tank rekent de app vanaf die tank. Van inspectie en olie
  neemt één knop over wat het eerst komt.
- **Meer bestanden tegelijk:** per veld wint de nieuwste meting. Lege en onleesbare bestanden worden geteld. Horen de
  chassisnummers niet bij elkaar, dan wordt er niets overgenomen. Ze worden alleen in het geheugen vergeleken.
- **Niet bewaard:** het bestand, het chassisnummer en de gebruiker. Velden met een chassisnummer, account of lange code vallen weg.
- **Wel bewaard:** de nieuwste meting per veld in `volkswagen.json`, alleen op de iPhone en niet in de back-up. Je kunt ze op het scherm wissen.
- **Grenzen:** ZIP tot 20 MB, inhoud tot 10 MB, samen hooguit 50 bestanden, 60 MB aan ZIP en 40 MB inhoud.
  Geen uitpakken naar schijf.

## Auto van de zaak
- **Eigen auto blijft de standaard.** Twee schakelaars bij *Mijn auto*: auto van de zaak en 500 km privé bewaken. Ze staan uit in oude bestanden.
- **Privékilometers** zijn wat `Trip.personalKm` zegt, dus ook de privé omgereden kilometers. Een rit telt in het jaar waarin hij begon. Heb je de auto een deel van het jaar, dan is de grens naar verhouding lager ([Belastingdienst](https://www.belastingdienst.nl/wps/wcm/connect/nl/personeel-en-loon/content/verklaring-geen-privegebruik-auto-500-privekilometers)). Waarschuwen vanaf 80%, precies op de grens mag nog. Niet nagekeken ritten tellen mee zoals ze nu staan.
- **Meldingen** bij 80% en boven de grens komen per kalenderjaar hooguit één keer, alleen als een bewaarde of gewijzigde rit de grens passeert. Breng je het totaal met een correctie weer onder de grens, dan kan de melding later opnieuw komen.
- **Geen bedrag per kilometer.** Het onbelaste tarief geldt niet voor een auto van de zaak. Woon-werkverkeer telt als zakelijk ([Belastingdienst](https://www.belastingdienst.nl/wps/wcm/connect/nl/auto-van-de-werkgever/content/hoe-houd-ik-een-sluitende-rittenregistratie-bij)).
- **Checklist:** punten die naar je werkgever of leasemaatschappij verwijzen hebben geen bron. Waarschuwingen voor snelheidscontroles staan bij Duitsland, Zwitserland en Frankrijk; in Oostenrijk mag een app volgens de ANWB.

## Automatisch ophalen bij Volkswagen (proef)
- **Sessie:** het koekje `access_token` (een JWT) geldt hooguit ongeveer een uur en de website kan het niet verlengen.
  Daarom bewaart de app, als jij dat kiest, je e-mailadres en wachtwoord in de sleutelhanger en logt hij zelf weer in. Er is geen server.
- **Inloggen in de app:** je vult de gegevens zelf in. De app volgt de stappen van de website, uitsluitend via https naar het portaal,
  `identity.vwgroup.io` en `group.identity.vwgroup.io`. Het wachtwoord gaat alleen naar die laatste twee, hooguit één keer per poging.
  De gegevens worden pas bewaard als het inloggen lukt.
- **Op de website inloggen** kan ook, in een webvenster met het adres in beeld. De app leest niet mee en bewaart geen wachtwoord;
  na ongeveer een uur log je opnieuw in.
- **Je account niet op slot:** bij een geweigerd wachtwoord wist de app de gegevens meteen. Vraagt Volkswagen een captcha, code,
  voorwaarden, toestemming of iets onbekends, dan probeert de app het niet meer vanzelf tot het met *Ververs* of via de website lukt.
  De app klikt daar niets weg. Na een storing wacht hij 5, 10, 20, 40 en dan 60 minuten, of zo lang als Volkswagen vraagt.
- **Nog te proeven op de iPhone:** of zelf inloggen werkt, ook met een vergrendelde iPhone, en of Volkswagen dat blijft toestaan.
- **Ophalen:** auto, aanvraag (`partial`), lijst en dan de nieuwe ZIP's, hooguit 10 per keer. Het inlezen is hetzelfde als bij een gekozen ZIP.
- **Wanneer:** bij het openen van de app, tijdens een rit en na een rit, vanzelf hooguit elk kwartier, en met *Ververs*.
  Na een mislukte keer probeert de app het vanzelf pas na 5 minuten weer.
- **Tijdens een rit:** de klok van de opname vraagt het mee, ook bij een vergrendelde iPhone en in de 30 minuten na *Auto verlaten*.
- **Na een rit:** iOS mag de app vanaf 20 minuten later even wekken (`BGAppRefreshTask`). Dat herhaalt tot de meting van aankomst binnen is,
  hooguit 3 uur. Het echte moment bepaalt iOS, en wie de app wegveegt of verversen op de achtergrond uitzet, krijgt het niet.
- **Wat de auto doorgeeft:** er staat elk kwartier een bestand klaar, maar tijdens een lange rit veranderden stand en tank maar een paar keer,
  steeds kort na (opnieuw) verbinden met de auto. Het scherm toont daarom ook van wanneer de kilometerstand is, en het logboek per keer of er
  een nieuwere meting in zat en hoe oud die is, zonder de waarden.
- **Midden in een rit gemeten:** de rit houdt bij wanneer welke afstand is gereden (`progress`), zodat alleen telt wat daarna is gereden.
  Na samenvoegen, splitsen of een ander vertrek vervalt dat en telt weer de tijd.
- **Zonder bewaarde gegevens** toont het scherm na uitloggen door Volkswagen van wanneer tot wanneer de sessie werkte.
- **Bewaard:** in de sleutelhanger de sessie en eventueel je inloggegevens; verder het tijdstip van de laatste controle, het tijdstempel van het laatste bestand en tot de meting binnen is het einde
  van de laatste rit, en of en wanneer de app weer mag inloggen. Geen chassisnummer.
- **Sleutelhanger:** leesbaar na de eerste ontgrendeling, anders kan het niet met een vergrendelde iPhone.
- **Niet volgen:** een doorverwijzing telt als uitgelogd, zodat de sessie nooit naar een ander adres gaat. Bij 429 wacht de app zolang Volkswagen vraagt.
- **Geen officiële koppeling.** De adressen komen van de
  [connector van de community](https://github.com/mikrohard/CarConnectivity-connector-vw-eu-data-act). Werkt het niet meer, dan blijft een ZIP kiezen over.
- **Voorwaarden:** het [contract bij artikel 4](https://eu-data-act.vwgroup-datahub.com/content/dam/b2c/documents/trade-secrets-agreement/vw-cv/DE_Volkswagen_NFZ_PKW_EUDA_Art.%204.1.pdf)
  verbiedt concurrerend gebruik en het misbruiken van lekken in de beveiliging. Over automatisch ophalen staat er niets in.

## Privacy
- Log je in bij Volkswagen, dan staat je sessie in de sleutelhanger van deze iPhone. Vul je je gegevens in de app in, dan ook je
  e-mailadres en wachtwoord: alleen op dit toestel, niet in een back-up van de app of het logboek. Uitloggen wist alles, ook wat de website bewaarde.
- Het kenteken staat alleen op de iPhone en gaat alleen naar de RDW op verzoek, of maandelijks als je dat zelf aanzet. Het hoort niet in deze repo.
- De route staat alleen op de iPhone, is uit te zetten en verdwijnt samen met de rit, 30 dagen na het verwijderen.
- Een back-up is één JSON-bestand met ritten, routes, reizen, tankbeurten, vaste plekken, auto, kenteken, foto, onderhoud, uitgaven en documenten, zonder de lopende rit. Jij kiest waar het blijft.
- Bij het noteren van een tankbeurt zoekt Apple Kaarten het tankstation waar je staat.
- Adressen worden opgezocht via Apple. Tankprijzen worden alleen op verzoek opgehaald, met een afgerond zoekpunt.
- Kenteken, sleutels en certificaten horen niet in deze openbare repo.

## Buiten versie 1.0
Een route tekenen langs tankstations en OBD2.
