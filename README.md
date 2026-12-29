<div align="center">

# Slow Ember · 思缕

**A focus timer you build by hand, then burn.**

Press the ash, fill the mold, light the seal, and put your phone down until the incense is gone.

![iOS 18+](https://img.shields.io/badge/iOS-18%2B-8a5a2b?style=flat-square) ![Swift 6](https://img.shields.io/badge/Swift-6-c8742c?style=flat-square) ![RealityKit](https://img.shields.io/badge/RealityKit-3D-3d2a1c?style=flat-square) [![License: PolyForm Strict](https://img.shields.io/badge/license-PolyForm%20Strict-5b7f73?style=flat-square)](LICENSE.md)

<img src="Docs/hero.jpg" alt="Four incense seals burning: a lotus in bronze, a plum blossom in Ru ware, the character for fortune in gilt bronze, and colored fireworks in a petal-shaped Jun ware censer">

</div>

## About

*Xiāngzhuàn* (香篆) are incense seals: powdered incense pressed through a mold into one continuous line, which then burns from end to end. In Song dynasty China, they were also used to tell time.

Slow Ember turns that ritual into a focus timer. You prepare the seal yourself with touch, and the burning line is your countdown. Leave for another app and the incense goes out.

> The app's interface is currently in Simplified Chinese only. The project and repository keep the original name, XiangZhuan.

## The ritual

Nine steps, each with its own gesture, sound and haptics. The ash and powder respond to where your finger actually goes.

<div align="center">
<img src="Docs/ritual.jpg" width="720" alt="The nine steps: loosen the ash, press it flat, sweep the rim, set the mold, pour the powder, level it off, tap the mold, lift it away, light the incense">
</div>

The first time, a hand shows you the gesture for each step. Once you have burned three seals made by hand, you can skip ahead and just light the incense.

## How focus works

| While the incense burns | What happens |
|---|---|
| You stay in the app | The screen stays on and the ember follows the seal |
| You lock your phone | It keeps burning, with a countdown on the Lock Screen and in the Dynamic Island |
| You switch to another app | You get a warning and 15 seconds to come back |
| You stay away longer | The incense goes out, and the session does not count |

Locking only works this way if your iPhone has a passcode. Without one, iOS gives the app no way to tell locking from leaving.

While it burns, you can listen to burning incense, rain in the woods, a stream, a bamboo grove, summer crickets or white noise, or turn the background sound off. Background and ritual sounds have separate volumes.

## Records and stamps

<div align="center">
<img src="Docs/pages.jpg" width="720" alt="Three pages of the app: a newly earned jade stamp beside its red imprint, the stamp book, and a month of focus statistics">
</div>

- **Records:** a calendar of every seal you burned, with the mold, incense, censer and tools you used
- **Statistics:** focus time by week, month or year, compared with the period before
- **Tags:** mark each session as study, work, reading, writing or a tag of your own, then filter by it
- **Stamps:** 36 carved stone stamps to earn, for things like a week without a break, a seal at dawn, each month of the year and nine festivals

Records are stored on your iPhone. The app collects no data and has no tracking.

## The collection

The mold sets the time: larger seals burn longer, from 10 minutes to 3 hours. There are 73 pieces in all, and new ones are earned by practice:

- **Molds** by finishing seals with a simpler mold of the same size: brass first, then silver, then black copper
- **Tools** by finishing seals you made by hand
- **Censers and incense** by total time focused
- **Four special pieces** by earning a certain stamp

Two more molds only appear at festivals: fireworks at New Year and a lamb at Spring Festival, each with its own colored incense. Finish one seal during the festival to keep the mold.

<div align="center">
<img src="Docs/collection.jpg" width="720" alt="All 27 seal molds with their burn times, plus censers, incense, turntables and tools">
</div>

## Build it yourself

You need a Mac with Xcode. The project targets iOS 18 or later and was last built with Xcode 27.3.

```bash
git clone https://github.com/hukeer710/xiangzhuan.git
```

```bash
open xiangzhuan/XiangZhuan.xcodeproj
```

**On the simulator:** choose an iPhone simulator and press Run. No signing is needed.

**On your own iPhone:**

1. Create `Config/Signing.local.xcconfig` with your Apple development team ID. Git ignores this file, so your ID stays on your Mac.

   ```
   DEVELOPMENT_TEAM = YOUR_TEAM_ID
   ```

2. In Build Settings, change the *Any iOS SDK* bundle identifier of both targets to your own. The widget's must start with the app's, for example `com.yourname.incense` and `com.yourname.incense.widgets`.
3. Select your iPhone and press Run.

> [!TIP]
> Don't pick a team under *Signing & Capabilities*. Xcode would write your team ID into the project file, where it could be committed by accident.

**Run the tests** for the timer and geometry code. No simulator is required.

```bash
swift test --package-path Packages/FocusEngine
```

## Project layout

| Path | Contents |
|---|---|
| `XiangZhuan/` | The app: SwiftUI interface, RealityKit scene, sound and haptics |
| `XiangZhuanWidgets/` | Live Activity for the Lock Screen and Dynamic Island |
| `Packages/FocusEngine/` | Pure Swift logic: focus sessions, unlocks and seal geometry, with tests |
| `Shared/` | Code shared by the app and the widget |
| `Tools/` | Scripts that bake textures in Blender, cut sounds and shoot thumbnails |
| `Config/` | Version number and signing configuration |

## License

Copyright (c) 2026 Hu Keer

The source is available to read and run, but this is **not** open source software. It is licensed under the [PolyForm Strict License 1.0.0](LICENSE.md). In short:

- ✅ Build it and use it on your own devices, noncommercially
- ❌ Any commercial use
- ❌ Redistribution, including App Store releases and sharing builds
- ❌ Modifications or derivative works, except as permitted below

**Additional permission:** you may change build configuration (such as the signing team and bundle identifiers) solely to build and run the app on your own devices, for personal noncommercial use, without distributing the result.

This is a summary. Apart from the additional permission, the terms in [LICENSE.md](LICENSE.md) govern. For any other use, please contact the author first.

The source recordings from Freesound are CC0 and are not covered by these restrictions. See [sound sources](Tools/SoundSources/SOURCES.md).
