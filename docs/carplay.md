# CarPlay-scherm (categorie driving task)

De code staat in `apple/PoloPilot/CarPlay/CarPlaySceneDelegate.swift`. Ze wordt meegebouwd maar niet gebruikt:
zonder toestemming van Apple staan er bewust geen entitlement en geen CarPlay-scene in de app, want dan mislukt het ondertekenen.

Het scherm is één informatiescherm met de rit (stand, afstand, duur, bereik) en de knoppen *Start*, *Pauze*, *Rond af* en *Getankt*.
Er is geen kaart en geen lijst met tankstations. Het ververst hooguit elke 10 seconden en alleen als er iets verandert.

## Aanvragen (doe je zelf)
1. Ga naar [developer.apple.com/contact/carplay](https://developer.apple.com/contact/carplay) en log in met je ontwikkelaarsaccount.
2. Kies de categorie **Driving task**.
3. Plak de Engelse tekst hieronder en vul de plekken tussen [haken] in.
4. Ga akkoord met het CarPlay Entitlement Addendum en verstuur.
5. Wacht op antwoord van Apple. Hoe lang dat duurt, is niet bekend.

```text
App name: Polo Pilot
Bundle ID: nl.polopilot.app
Category requested: Driving task (com.apple.developer.carplay-driving-task)
Contact: [your name], [your email]
Distribution: [TestFlight only / App Store]

Polo Pilot is a driving log and trip companion for one's own car. In CarPlay it helps the driver with tasks
that belong to the current drive:
- start a trip,
- pause and resume it at a break,
- finish it on arrival,
- see the distance, driving duration and estimated remaining range,
- mark that the car was refuelled, so the receipt can be entered later, after driving.

The CarPlay interface uses only system templates (an information template with at most three buttons, and alerts
for confirmation). It has no custom map, no point of interest search, no account setup and no settings.
Data is refreshed at most once every 10 seconds, and only when something changed.
Trip data stays on the device.

Why CarPlay: the driver should not have to pick up the iPhone to start, pause or finish a trip.

[Optional: screenshots from the CarPlay simulator]
```

## Na toestemming
1. Zet in het Apple Developer-portaal de CarPlay-mogelijkheid aan bij `nl.polopilot.app` en vernieuw het provisioningprofiel.
2. Voeg in `apple/project.yml` bij de entitlements van `PoloPilot` toe:

```yaml
        com.apple.developer.carplay-driving-task: true
```

3. Voeg bij de `info.properties` van `PoloPilot` toe:

```yaml
        UIApplicationSceneManifest:
          UIApplicationSupportsMultipleScenes: true
          UISceneConfigurations:
            CPTemplateApplicationSceneSessionRoleApplication:
              - UISceneClassName: CPTemplateApplicationScene
                UISceneConfigurationName: CarPlay
                UISceneDelegateClassName: $(PRODUCT_MODULE_NAME).CarPlaySceneDelegate
```

4. Probeer in de CarPlay-simulator en in de auto. Let vooral op: openen terwijl de app op de iPhone niet draait,
   en met vergrendeld scherm. Controleer ook of het iPhone-scherm nog normaal opent met het scene-manifest.

## Bron
[CarPlay Developer Guide](https://developer.apple.com/carplay/documentation/CarPlay-App-Programming-Guide.pdf) van Apple, versie oktober 2026:
toegestane sjablonen, hooguit eens per 10 seconden verversen, geen app die vooral plekken zoekt en nooit vragen om de iPhone te pakken.
