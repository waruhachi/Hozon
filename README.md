<h1 align="center">Hozon</h1>

<p align="center">Download the videos you watch in Safari</p>

<p align="center">
  <img alt="Version" src="https://img.shields.io/badge/version-1.0.0-0a84ff?style=for-the-badge" />
  <img alt="Platform" src="https://img.shields.io/badge/platform-iOS%2014%E2%80%9326-111111?style=for-the-badge" />
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/badge/license-GPLv3-blue?style=for-the-badge" /></a>
  <img alt="Language" src="https://img.shields.io/badge/language-Objective--C%20%26%20Logos-2b2b2b?style=for-the-badge" />
</p>

## About

Hozon adds a download button to Safari's video player. It's made for iOS 14 through 26, on rootful, rootless and roothide jailbreaks.

Play a video fullscreen and tap the download button. For videos that stay in the page, open Safari's share sheet and choose Download Video.

## Features

- Asks which quality you want when a site offers more than one. You can also have it always pick the best or the smallest.
- Keeps downloading after you leave Safari. Closing Safari in the app switcher stops downloads until you open it again.
- Lets you pause a download and continue it later.
- Lists everything you've downloaded under Video Downloads in the share sheet. Tap a video to play it. Hold it to share it, or to save it to Photos or Files.
- Can add finished videos to Photos by itself, and can stay off mobile data. Both are in Settings > Hozon.

## Compatibility

So far Hozon has only run on an iPhone 8 with iOS 16.7.16 and a rootless jailbreak, next to [Tsumugi](https://github.com/waruhachi/Tsumugi). If something doesn't work on your device, [open an issue](https://github.com/waruhachi/Hozon/issues).

Hozon can't download:

- Copy protected videos, such as those on Netflix
- Live streams that haven't ended
- Videos that a site's script feeds to the player in pieces, unless the site also loads a playlist (`.m3u8`)

## Building

You need [Theos](https://theos.dev) with the iOS 16.5 SDK.

```sh
make clean
make package FINALPACKAGE=1                                   # rootful
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide
```

Run `make clean` before switching from one to another.

## Open source

Hozon is open source under the [GNU GPLv3 license](LICENSE). Pull requests are welcome, and so are [issue reports](https://github.com/waruhachi/Hozon/issues).

The idea comes from the media downloads in [Safari Plus](https://github.com/opa334/SafariPlus) by opa334.

## Download

Hozon is free. Once a version is released, you can download it from [GitHub](https://github.com/waruhachi/Hozon/releases).
