<p align="center">
  <a href="https://wemiller.com/apps/ridgeshot/"><img src="docs/readme/icon.png" width="128" height="128" alt="Ridgeshot's app icon"></a>
</p>

<h1 align="center">Ridgeshot</h1>

<p align="center"><b>Press. Settle. Break.</b></p>

<p align="center">
  <a href="https://apps.apple.com/app/id6774483008"><img src="docs/readme/app-store.png" height="44" alt="Get Ridgeshot on the App Store"></a>&nbsp;
  <a href="https://wemiller.com/apps/ridgeshot/"><img src="docs/readme/website.png" height="44" alt="See more on the website"></a>
</p>

<p align="center">
  <img src="docs/readme/hero.webp" width="100%" alt="Ridgeshot on three devices: the menu on iPhone, a paper target 128 yards away through the scope on iPad, and a finished match on iPhone">
</p>

Ridgeshot is a game about doing almost nothing, very well. You breathe out. You watch the flag. You wait for the wobble to settle. Then, very gently, you do one small thing.

It's long-range target shooting for iPhone and iPad, from 100 out to 800 yards, in calm mountain country with nobody in a hurry.

## What you'll practice

- **Reading the scope.** The marks run from 100 to 800 yards. Pick the one that fits your distance and hold it on the target.
- **Reading the wind.** Past 300 yards the shot drops, and a crosswind carries it sideways. The flag on the range tells you how much.
- **Waiting.** Nobody holds perfectly still. The longer you hold, the more you drift, so find the pause between two breaths.
- **Picking a target.** Paper rings, steel plates and bottles are open to everyone. A wildlife mode appears only after a one-time adult age check.
- **Taking turns.** Your friend shoots right inside the iMessage bubble. You can also pass the phone, meet someone on Game Center, or send a link that opens in any web browser.

## Free, with optional extras

Ridgeshot is free, with no ads and no tracking. Optional packs add rifle stocks, tracer colors and special ranges. You buy a pack once, and you can pick one to keep for free. An optional Player Won subscription opens every pack while you're subscribed. The game plays fully without any of it.

## Get it

[Download Ridgeshot from the App Store](https://apps.apple.com/app/id6774483008). It runs on iPhone and iPad with iOS or iPadOS 17 or later. Pass-and-play works offline, so a cabin with no signal is no excuse.

## Build it yourself

You need a Mac with a current version of Xcode. Two more open-source projects have to sit next to Ridgeshot, one of them in a folder called `_shared`:

```sh
mkdir ridge && cd ridge
git clone https://github.com/blaineam/Tether.git
git clone https://github.com/blaineam/ark.git _shared
git clone https://github.com/blaineam/Ridgeshot.git
open Ridgeshot/Ridgeshot.xcodeproj
```

Choose your own team under Signing, then press Run. After a change to `project.yml`, run `xcodegen generate` to make the project file again.

Every hill, tree and gust of wind is made in code. [How Ridgeshot works](docs/HOW-IT-WORKS.md) shows how the shot flies, how the ranges are built, and how the tests run.

## Join us on the ridge

Bugs, ideas and pull requests are all welcome. [Open an issue](https://github.com/blaineam/Ridgeshot/issues), or read [how to contribute](CONTRIBUTING.md) first. We keep things friendly here, and the [code of conduct](CODE_OF_CONDUCT.md) says how. For a security problem, please use **Report a vulnerability** on the Security tab.

## License

Ridgeshot's code is free software under the [GNU AGPL, version 3 or later](LICENSE). Read it, learn from it, change it and share it, as long as you pass the same freedoms on.

The name, icon and artwork stay with Ridgeshot, and [TRADEMARKS.md](TRADEMARKS.md) explains what that means for a fork. Parts made by other people keep [their own licenses](THIRD-PARTY-NOTICES.md).

<p align="center"><sub>Made by <a href="https://wemiller.com">Blaine Miller</a>, along with <a href="https://wemiller.com/apps/">a whole family of apps</a>.</sub></p>
