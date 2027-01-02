# 34OS

[日本語](README.md) / [Official site](https://34os.nekomimi0128.com)

**Absurdly light OS.**

34OS is a personal lightweight Linux distribution, built out of spite toward how bloated modern operating systems have become.
The name comes from "Sanyon = 3 · 4".

![Astro desktop](docs/screenshot-astro.png)

v2.2 "TopNumber" was released on December 25, 2026. The ISO is 613.31 MiB.
Download: https://github.com/nekomimi0128/34OS/releases/tag/v2.2
It was featured at the top of the December 25 digest on Mado no Mori (Forest Watch, Impress): https://forest.watch.impress.co.jp/docs/digest/2168311.html

## What only 34OS has

- **Front stage and back stage commands** — only everyday commands are on the PATH. The rest stay installed but hidden. Typing a back-stage command explains in Japanese that it is not on the front stage and that `sudo` can pull it out. Commands installed with apt join the front stage automatically
- **A stop screen when you pull the USB stick** — removing the USB medium during a live session brings up a black stop screen with the reason and an error code
- **Errors in Japanese** — missing commands, back-stage commands, and typo suggestions are all explained in Japanese
- **34man** — a custom manual reader that shows man pages as a quick-reference sheet
- **Astro, a custom desktop** — an in-house window manager with a column of icons and Japanese labels on the left and a steam locomotive wallpaper. Fluxbox is still available behind a flag
- **Everything included at 613.31 MiB** — Firefox, a custom typewriter, a calculator, an archive tool, a settings app, and Mozc Japanese input, all in this size

![Stop screen](docs/screenshot-bsod.png)

## Specifications

| Item | Details |
|---|---|
| Base | Ubuntu 24.04 (noble) minbase, created with debootstrap |
| ISO size | 613.31 MiB (v2.2, ISO file 34os-v2.1ab.iso) |
| GUI | Astro, a window manager built for 34OS, is the standard session. Fluxbox is included and can be started with a flag |
| GUI / CLI | Both supported. `gogui` starts the GUI, `gocli` returns to the CLI |
| Installation | Three forms: normal, CLI-only, and GUI-only. The installer removes itself after installation |
| Boot | UEFI and BIOS. Boots with Secure Boot left enabled (Microsoft-signed shim and signed GRUB) |
| Browser | Firefox (official Mozilla .deb, no snap) |
| Language | Japanese locale only. Mozc Japanese input included (fcitx5-mozc) |
| Packages | apt, with the same command feel as Ubuntu |

The weight is saved not by removing commands, but by trimming locales, documentation, and other extras, then compressing the file system with SquashFS.

## Download and boot

1. Download an ISO from [Releases](https://github.com/nekomimi0128/34OS/releases). Each release lists its SHA256
2. Write it to a USB stick with Rufus in DD mode, or with Ventoy
3. Boot from USB. Secure Boot can stay enabled
4. Run the installer from the live desktop to install to HDD or SSD

Live session login: username `user`, password `live`.

Do not remove the USB stick during a live session until you shut down. Removing it brings up the stop screen. That is by design.

## Requirements

- x86_64 PC (UEFI or BIOS)
- Confirmed on real hardware: dynabook T350/56AB (first-generation Core i5-460M, 4 GB RAM), NEC CoBoC (8th-generation Intel Core, Secure Boot ON), Mouse Computer MB-C100E2N-S64
- A 32-bit (i386) edition is planned after the v2.2 release. An experimental build is on Releases

## Known issues

- On some machines, removing the USB stick may not bring up the stop screen (being worked on)
- In the stable v2.2, Wi-Fi may not be detected on machines with Intel Wi-Fi (see the workaround below). v2.3d, which restores the direct firmware links and adds connection guidance via the `wifi` command, is available as a Pre-release. If you are having Wi-Fi trouble, please consider trying it, keeping in mind that it is not a stable release. SSID listing and connection checks on the CF-S8 are still ongoing. Workaround: copying the matching iwlwifi-*.ucode.zst from /lib/firmware/intel/iwlwifi/ directly under /lib/firmware/ and reloading iwlwifi made the device recognized as Wi-Fi hardware on a Let's note CF-S8 (iwlwifi-5000-5.ucode.zst). Some Wi-Fi dongles may also be missing firmware (being worked on)
- NTP may not run, so the clock may need to be set by hand (being worked on)

Please report bugs in [Issues](https://github.com/nekomimi0128/34OS/issues). The machine model helps a lot.

## Commands

Everyday commands are a curated set shown on the front stage.

```
cd / ls / cat / man / nano / history / sudo / apt / help
mkdir / rm / mv / cp / grep ...
```

Custom commands:

| Command | Meaning |
|---|---|
| `gogui` | Start the GUI (Astro by default, or Fluxbox if `~/.34os-fluxbox` exists) |
| `gocli` | Stop the GUI and return to the CLI |
| `browser` | Open the browser |
| `img` | Display an image (feh) |
| `play` | Play a video (mpv) |
| `help` | List the available commands with explanations |
| `install34` | Install from the live session to HDD or SSD |

Commands used internally by the system are not deleted, because deleting them would break booting and apt. Hiding them is done purely through PATH control.

## Status

v2.2 "TopNumber" is out (December 25, 2026). The ISO is 613.31 MiB.
Download: https://github.com/nekomimi0128/34OS/releases/tag/v2.2
It was featured at the top of the December 25 digest on Mado no Mori (Forest Watch, Impress): https://forest.watch.impress.co.jp/docs/digest/2168311.html

The first branded release, **v2.2 "TopNumber"** (34OS Hachiroku-Rail TopNumber), is the final 2.1x development build (v2.1ab) promoted as-is. Astro is the standard session; Fluxbox starts only with the `~/.34os-fluxbox` flag file.

History so far:

- **v1**: booted successfully on real hardware
- **v1.1**: completed. Passed the full QEMU verification
- **v1.2**: added the `install34` installer
- **v2**: implemented the GUI pack
- **v2.0.6**: fixes from real-hardware testing
- **v2.1b to v2.1e**: Astro improvements, Recovery screen, black stop screen, and Secure Boot support (v2.1e)
- **v2.1f to v2.1g**: fixes for five issues found in real-hardware testing
- **v2.1h to v2.1m**: stronger stop-screen detection, Astro USB warning fix, slimming to 675 MiB, GUI-only form fix
- **v2.1n**: new settings app, five stop-screen types, slimmed to 562 MiB
- **v2.1o to v2.1q**: explicit linux-firmware installation, custom typewriter bundled, installer removes itself after installation
- **v2.2 "TopNumber"**: released December 25, 2026 at 20:34 JST

Details for each version are on [Releases](https://github.com/nekomimi0128/34OS/releases). Versions whose ISO no longer exists are published as records only.

## About version notation

A trailing letter (b, c, d…) marks a fix release of the same version. It is not a new version. The unmarked release is the first one (an implicit "a"), and fixes advance the letter. After z comes aa.

For the numbers, x is a generational change or a compatibility-breaking change, and y is a new-feature milestone. y is a plain integer, so 10 comes after 9 (for example v2.9 to v2.10). If a new feature causes a serious problem, an emergency rollback release that republishes the previous good build gets an "-r" suffix (for example v2.1e-r).

## Roadmap

- **i386 edition**: after the v2.2 release
- **Portable edition (2go)**: the first candidate after the official release
- Further ahead: installation on a home server, remote operation via DWService

## Building

The ISO is generated on Ubuntu 24.04 using debootstrap, squashfs-tools, GRUB, and xorriso.
Per-version build scripts such as `build-v2.1q.sh` are in the repository.

## Contributors welcome (PRs welcome)

This is a personal project, but contributors are welcome. Especially wanted:

- **Real-hardware tests**: reports from booting and installing on your own PC. The machine model helps
- **An English locale**: currently Japanese only, and English is left to volunteers by policy
- **Lightening**: reducing the ISO size (v2.2 is 613.31 MiB). Cutting drivers breaks real hardware, so judging what can be cut is the challenge

The workflow is fork, then Pull Request. Questions and bug reports in Issues are welcome too.

## Credits

- Specification and final decisions: N3 (nekomimi)
- Co-development: Hakuho
- Implementation: Muse
- Real-hardware testing: Tommy Production

License: 34OS itself is WTFPL with a copyleft clause. If you distribute a modified version, publish it under the same terms. ©MximizR/Nekomimi/sdsmyg

## Details

See [SPEC.md](SPEC.md) for the detailed specification (Japanese).
