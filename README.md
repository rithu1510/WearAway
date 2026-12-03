# WearAway

**What to wear today — and what to pack for away.**

*Wear* for every day, *Away* for trips. WearAway is an iOS app that picks what to wear from the clothes you already own — based on the occasion, today's weather where you'll be, what's in the laundry, and what you've told it you don't like — and packs your suitcase for trips.

Everything runs on device. There's no account, no backend, and no API keys.

## Screenshots

| Home | Today's outfit | Wardrobe | Trip packing |
|:---:|:---:|:---:|:---:|
| <img src="docs/screenshots/home.png" width="200" alt="Home screen — greeting, occasion and today's outfit"> | <img src="docs/screenshots/outfit.png" width="200" alt="Today's outfit with 'Why this outfit?' reasons, Wear it and Shuffle"> | <img src="docs/screenshots/wardrobe.png" width="200" alt="Wardrobe grid with category filters"> | <img src="docs/screenshots/trip.png" width="200" alt="Trip packing for Seattle — what to wear on the travel day and carry-on progress"> |

| Welcome | Plan a trip | Trips | Packing checklist |
|:---:|:---:|:---:|:---:|
| <img src="docs/screenshots/welcome.png" width="200" alt="Welcome screen — WearAway, what to wear today and what to pack for away"> | <img src="docs/screenshots/plan-trip.png" width="200" alt="Plan a trip — destination, dates, season, transport and bags"> | <img src="docs/screenshots/trips.png" width="200" alt="Trips list with a saved Seattle trip and packing progress"> | <img src="docs/screenshots/packing-list.png" width="200" alt="Packing checklist — clothes and travel essentials"> |

<!-- Demo: docs/demo.gif -->

## Features

**Today's outfit**
- Scores every top + bottom (or dress) combination, plus shoes and a layer when they help, and shows the best few with a plain-English **"Why this outfit?"** for each — the recommender is rule-based and fully explainable, not a black box.
- **Occasions**: work, evening, weekend, date, party, formal event, gym & sports, outdoors. Picked automatically from the time of day, or typed in free text ("dinner date on Friday", "job interview").
- **Weather-aware**: matches warmth to the "feels like" temperature, adds a jacket or coat below ~55°F, drops layers in the heat, and avoids sandals and shorts when rain is likely. Uses the current location, a destination you pick for the day, or a saved home city when location is off.
- **Learns what you don't like**: "Not for me" strongly avoids that exact combination and gently avoids its colour pairing; undo, or review and clear dislikes later.
- **Rotation**: never repeats yesterday's clothes and nudges forgotten pieces back in.
- **Laundry mode**: items in the wash are never suggested until they're back.

**Wardrobe**
- Add photos and they're **auto-tagged** — type, colour, pattern, style and warmth — using Apple Intelligence (on-device Foundation Models, iOS 27) with a Vision image-classifier fallback. Colours come from pixel analysis.
- **Background removal**: garments are lifted out of the photo with Vision's foreground segmentation and placed on white.
- 24 clothing types, including sportswear, three kinds of shorts and sleepwear (which is never suggested as a daytime outfit).
- Edit any tag later; changes are confirmed before they're saved because they change the suggestions.

**Trips**
- Enter dates, season, road trip or flight, activities, laundry access and **any combination of bags** (personal bag, carry-on, checked).
- Builds a packing list sized to the bags' space, splits it across them (spare outfit and toiletries in the cabin bag when there's a checked bag), picks a comfortable travel-day outfit, and adds an essentials checklist.
- With Apple Intelligence available, the on-device model picks the specific pieces and writes trip-specific tips; a rule-based planner sets the targets, validates the model's answer and fills any gaps. Without Apple Intelligence the rules build the whole list.

**Training-data export**
- Exports tagged photos as a Create ML image-classifier dataset (`Images/<category>/…` plus a `labels.csv` recording what the tagger guessed and what you corrected it to). Corrections are exactly the cases the current tagger gets wrong.

## Tech stack

| Area | Used for |
|---|---|
| **SwiftUI** | All UI, including Liquid Glass on iOS 26+ (with a material fallback on iOS 18–25) |
| **SwiftData** | Wardrobe items, trips and dislikes, stored on device |
| **Vision** | Image classification fallback for tagging; foreground instance masks for background removal |
| **Foundation Models** | On-device Apple Intelligence for photo tagging and trip packing (iOS 27, supported devices) |
| **Core ML** | Hook for a custom `ClothingClassifier` model — see [Status](#status) |
| **Core Location** | Approximate location for local weather |
| **Open-Meteo** | Forecast and city search ([open-meteo.com](https://open-meteo.com), free, no API key) |
| **ImageIO / Core Image** | Downscaling, colour detection, compositing cut-outs |
| **Swift Testing** | Unit tests for the recommender, weather, trips, tagging edits and export |

Swift 5 language mode with main-actor default isolation and approachable concurrency; no third-party dependencies.

## Status

Honest notes on what is and isn't there:

- **No trained Core ML model is included.** `WardrobeTagger` will use a `ClothingClassifier.mlmodel` if one is added to the target (its labels should match the category names), and the app exports exactly the dataset needed to train one in Create ML — but that model hasn't been trained yet. Today, tagging uses Apple Intelligence where available and Vision's built-in classifier otherwise.
- **Vision and Apple Intelligence don't run in the iOS Simulator.** There, photos aren't auto-tagged or cut out (only colours are detected), and trips use the rule-based planner. Use a real device to see those features.
- **Weather is Open-Meteo**, behind a `WeatherProvider` protocol so it can be swapped for WeatherKit (which needs a paid developer account).

## Running it

**Requirements:** Xcode 27 or later. The app runs on iOS 18+; Liquid Glass needs iOS 26+, and Apple Intelligence features need iOS 27 on a supported device.

1. Clone the repo and open `WearAway.xcodeproj`.
2. Select the **WearAway** target → **Signing & Capabilities**, choose your own **Team**, and change the **Bundle Identifier** to something unique (e.g. `com.yourname.WearAway`).
3. Choose a simulator or your iPhone and press **⌘R**.
4. Allow location when asked (or set a home city from the weather badge), then add a few photos of clothes to get started.

**Tests:** press **⌘U**, or from the command line:

```sh
xcodebuild test \
  -project WearAway.xcodeproj \
  -scheme WearAway \
  -destination "platform=iOS Simulator,name=iPhone 17"
```

The suite has 45 tests in 8 suites (73 runs including parameterized cases), covering occasion and dress-code rules, laundry, rotation, colour harmony, weather and rain, dislikes, the outing text matcher, Open-Meteo parsing and the location fallback order, trip packing across bag combinations, tag-edit drafts, and the training-data export.

## Project layout

```
WearAway/
  Models/      ClothingItem, Trip, DislikedOutfit (SwiftData)
  Services/    OutfitRecommender, TripPlanner, Weather, WardrobeTagger,
               AppleIntelligenceTagger, AppleIntelligencePacker,
               BackgroundRemover, ImageProcessor, TrainingDataExporter
  Views/       Home, Today's outfit, Wardrobe, Trips, sheets, Theme
WearAwayTests/ Swift Testing suite
DESIGN.md      Original screen sketches and feature ideas
```

## Privacy

Photos and wardrobe data never leave the device. The only network requests are to Open-Meteo: the forecast (sent the coordinates of where you are, your chosen destination or your home city) and city search (sent the name you type).
