# Balls Adventure (iOS)

Native iOS port of the Android game in `/Volumes/Work/Raj/Android/Game-BallsAdventure-master`.
This folder is a complete, independent Xcode project. It shares nothing with the other games.

| | |
|---|---|
| Bundle ID | `com.ngstudio.ballsadventure` |
| Platform | iPhone, iOS 17+ |
| Status | **Port in progress.** Currently a placeholder screen. |

## Run it
1. Open `BallsAdventure.xcodeproj` in Xcode.
2. Pick an iPhone simulator (or your iPhone) and press **Run**.
3. For the App Store: in *Signing & Capabilities*, choose your Team once.

## What's inside
- `BallsAdventure/`: app code, art, sounds (`Resources/Audio`, 48 kHz), fonts, icon.
- `BallsAdventureTests/`: unit tests, including "same level as Android" checks.
- `Packages/GameKit/`: this game's own copy of the engine code (sound, haptics, saving, game loop, exact Android random numbers).
- `Reference/Android/`: screenshots of the Android version, used to compare the look.

## Port plan
- **Game.** A ball rolls on wooden sky-tracks over a lagoon; drag to steer.
  - 3,000 seeded levels and 16 mechanics (slope at 3 through bounce at 38), 19 piece classes, checkpoints.
  - 32 procedural ball skins; respawns on levels 1–10.
  - Stars from coin share: 3 at ≥ 80% (≥ 50% on easy levels), 2 at ≥ 45%, else 1.
- **Port.**
  - Shaders: all 7 GLSL passes → Metal:
    - lit: fog, tone curve, shadow map, derivative bump, wet band, clip plane;
    - ball: environment reflection, clearcoat, sheen;
    - depth (shadow pass), sky, water (planar reflection at quarter resolution, fresnel, glint, glitter), unlit FX, point-sprite particles.
  - Pipeline: texel-snapped shadow map; render-scale offscreen targets with 4× MSAA; auto quality tiers (85/75/70% scale, shadows and reflection on or off) plus the Auto/Low/High setting.
  - Geometry and textures: procedural (`LevelMesh`, `TextureGen`, `BallSkins`), generated at the splash on background threads and cached to disk.
  - Physics: dt capped at 0.05 s and split into ceil(dt·120) substeps. Track space s/u/y, quaternion ball rotation.
  - Audio: roll loop pitch and volume follow speed, with lagoon ambience under the music.
- **Must match.** The xorshift `Rng(n·7919+104729)` and the hash noise, operation for operation.
- **iOS specific.** Bundle ID `com.ngstudio.ballsadventure`.
- **Simulator pass.**
  - Levels 1, 3, 5, 7, 11 (first fail-on-fall), 13, 19, 23, 29, 38. Fall into the water (splash cam), complete a level (orbit cam + confetti).
  - Store with the 3D ball preview; quality tiers; map vs grid toggle on the Levels screen.

---

## Upgrades over Android
- **Fixes:** Coins are collected but can't be spent
- **New features:** Ball shop: coins buy balls, priced by rarity (ads still unlock them, as on Android). 7-day daily reward. "Tilt to steer" option. Controller support.
