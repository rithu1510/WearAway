# Wardrobe Outfit Recommender — App Design

## Screens

```
┌──────────────────────┐   ┌──────────────────────┐   ┌──────────────────────┐
│      👕 Wardrobe      │   │ Welcome, Rithesh 👋  │   │   Confirm tags  Save │
│                      │   │ Let's build your     │   │ ┌────┐ ✨ Looks like  │
│ What should we call  │   │ digital wardrobe.    │   │ │img │   Jeans · 82%  │
│ you? [__________]    │──▶│ ┌──────────────────┐ │──▶│ │    │ Type   [Jeans▾]│
│                      │   │ │Get started:      │ │   │ └────┘ Colour [Navy▾] │
│     [ Continue ]     │   │ │ 📷 upload        │ │   │        Style [Smart▾] │
│                      │   │ │ ✨ we suggest    │ │   │        Warmth ●●●○○  │
└──────────────────────┘   │ │ ✅ confirm       │ │   │ ┌────┐ ❓ Not sure —  │
   1. Name (first run)     │ └──────────────────┘ │   │ │img │   pick a type  │
                           │ [ Add/upload photos ]│   └──────────────────────┘
                           └──────────────────────┘     3. Tag review sheet
                             2. Home / Welcome

┌──────────────────────┐   ┌──────────────────────┐   ┌──────────────────────┐
│ Wardrobe          +  │   │ Good morning ☀️ 72°F │   │ Today's pick         │
│ [All][Tops][Bottoms] │   │ How's your mood?     │   │ ┌──┐┌──┐┌──┐         │
│ ┌───┐┌───┐┌───┐      │   │ 😌Chill 💼Focused    │   │ │👕││👖││👟│          │
│ │   ││   ││   │      │   │ 🔥Bold  🥶Cosy       │   │ └──┘└──┘└──┘         │
│ └───┘└───┘└───┘      │   │ Where to?            │   │ Why this outfit?     │
│ ●Navy Jeans  ●White… │   │ [Work][Date][Gym]…   │   │ "72°F, no rain, casual│
│ ┌───┐┌───┐           │   │ 📍 Dallas            │   │  → light top + jeans"│
│ └───┘└───┘           │   │ [ Style me ✨ ]       │   │ [Wear it][Shuffle][👎]│
└──────────────────────┘   └──────────────────────┘   └──────────────────────┘
   4. Wardrobe grid           5. Mood chat (next)        6. Outfit card (next)
```

## Data model (SwiftData)

`ClothingItem`: name, category → slot (top/bottom/onePiece/outerwear/shoes/accessory),
colour, formality (1–4), warmth (1–5), favourite, timesWorn, lastWornDate,
**suggestedCategory + confidence** (kept so corrections become training data),
full image (≤1600px JPEG) + thumbnail (≤400px), both in external storage.

## Pipeline

PhotosPicker → downscale (ImageIO) → `WardrobeTagger`
(Vision `ClassifyImageRequest` mapped to categories, or `ClothingClassifier.mlmodel`
if present) + centre-crop average colour (Core Image) → user confirms → saved.

## Feature ideas

- **Mood chat**: 3–4 tap-only bubbles (mood → occasion → destination → "anything to avoid?").
  Could use the on-device FoundationModels LLM to phrase the "Why this outfit?" text.
- **Outfit calendar**: log what you wore; never repeat yesterday; "you haven't worn X in 30 days".
- **Pack for a trip**: destination + dates → weather forecast → a capsule packing list.
- **Calendar-aware**: read today's events (EventKit) to pre-select the occasion.
- **Laundry mode**: mark items as in the wash so they're skipped.
- **Background removal**: `VNGenerateForegroundInstanceMaskRequest` to cut garments out for clean flat-lay cards.
- **Colour harmony scoring**: neutral + one accent; complementary pairs.
- **Cost-per-wear and "closet gaps"**: suggest what to buy next (e.g. no rain-proof shoes).
- **Widget / Lock Screen**: today's outfit at a glance; App Intent "What should I wear?" for Siri.
- **Share an outfit** as an image for a second opinion.
