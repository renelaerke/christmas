# JuleHygge 🎄

[Dansk](README.md) · [English](README.en.md) · [Svenska](README.sv.md) · [Deutsch](README.de.md) · [Nederlands](README.nl.md)

A small Christmas overlay for Windows, macOS and Linux: snow falls over your desktop and settles on the taskbar and on your windows, Santa flies past in his sleigh with reindeer (and Rudolph), little figures walk along the bottom of the screen and swap gifts, Christmas lights hang along the top, children build a snowman (and the snow plow runs it down), and there is an advent calendar with 24 doors.

![Santa flies across the screen in a snowstorm, and the snow plow clears the taskbar](docs/media/julehygge.gif)

| Snow on windows, walkers, snowman and lights | Advent calendar |
|---|---|
| ![Snow piles on the windows, walkers and a snowman on the taskbar](docs/media/overview.png) | ![The advent calendar on 14 December with 13 doors open](docs/media/calendar.png) |

## What it does

- The overlay is see-through and you click straight through it, so it does not get in the way of your work.
- It works on **all screens**. Santa flies across screens that stand side by side.
- **The menu:** right-click the snowflake icon by the clock on Windows and Linux, or click it in the menu bar on macOS, for the settings and the advent calendar. Everything can be switched on and off there. On Windows the menu has the quick things (the theme, sending Santa, pause), and *Settings...* opens a window with everything else.
- **Keyboard shortcuts (Windows and macOS):** a few keys work from any program, and can be changed in the settings window. `Ctrl+Alt+Shift+H` hides everything at once and mutes the sound until you press it again (handy when you share your screen); others send Santa or the snow plow, switch the sound, and open the settings. On macOS it is ⌃⌥⇧ instead of Ctrl+Alt+Shift, and for now the keys can only be changed in `settings.ini`.
- **Christmas lights (Windows):** choose their style in the settings: coloured bulbs, a warm white string, small warm lights, icicle lights, a spruce garland with lights and woven hearts, or an American string of large coloured bulbs with running light.
- **Advent calendar:** from 1 December you can open a new door every day. Behind the doors are jokes, cosy tips and Christmas facts, and some doors set off an effect: Santa, a blizzard, a party or a shower of stars.
- **Snowman:** three children build a snowman on the taskbar in about a quarter of an hour: they roll the balls, lift them onto each other and give it eyes, a carrot nose, buttons, arms, a smile, a scarf and a hat. When it is finished they cheer and have a snowball fight, and a few minutes later the snow plow comes by and runs it down. Then the children go somewhere else and start again.
- **Snow plow:** drives out and clears the snow when the pile gets high.
- **Sound** is off until you switch it on in the menu: sleigh bells and a tune for Santa, engine and horn for the snow plow.
- **Autumn theme:** the menu "Theme" swaps the snow for falling leaves, Santa for migrating geese and the snowman for a scarecrow.
- **Day of the Dead theme:** the same menu has "De dødes dag" (Día de los Muertos): marigold petals fall, skeletons in sombreros walk at the bottom, monarch butterflies fly over, paper flags hang along the top, and an altar is built one step for every hour the app runs.
- **Halloween theme:** the same menu has "Halloween": leaves fall, ghosts and children dressed up for trick or treat walk at the bottom, a witch flies over on her broom with bats after her, a string of small pumpkin lanterns hangs along the top, black cats sit on the windows, and three jack-o'-lanterns are carved one step for every hour the app runs.
- **New Year theme:** the same menu has "Nytår" (New Year): confetti and streamers fall, party guests in paper hats walk at the bottom, rockets burst along the top, pennants and paper lanterns hang there, and a large clock shows the time and is decorated one step for every hour the app runs. On New Year's Eve the app counts down to midnight (in the menu bar on macOS, in the tray icon's tooltip on Windows, in the menu on Linux), and at the stroke there is an extra burst.
- **Carnival theme:** the same menu has "Karneval": Rio's samba parade. Confetti and feathers fall, dancers, drummers and flag bearers walk at the bottom in time with the drums, a truck with a band on it drives by, toucans sit on the windows, and a carnival float is built one step for every hour the app runs.
- The animation pauses by itself while an app runs in full screen (games, films), and stops completely while the screen is locked or asleep.
- A released version keeps itself up to date.

## Your language, your figures

- **Language:** the menu is shown in your computer's language when there is a translation for it (Danish, English, Swedish, German, Dutch, Italian, Spanish (also Mexican), French, Portuguese (also Brazilian)), and in English otherwise. You can choose another under *Language* in the menu.
- **Who walks on your screen** follows your language and country: nisser in the Nordic countries, Wichtel in Germany, Austria and Switzerland, kabouters in the Netherlands, päkapikud in Estonia and Christmas elves everywhere else. You can choose another under *Gnomes or elves* in the menu.
- Still in Danish only: the advent calendar and its doors, and the notifications.

## Get it

Download the newest version from the [releases page](https://github.com/rkl1976/christmas/releases/latest).

| System | File | How |
|---|---|---|
| Windows | `JuleHygge.exe` | Run it. There is nothing to install. |
| macOS | `JuleHygge-macOS.zip` | Unpack it and move JuleHygge to Applications. The app is not notarized by Apple, so macOS may ask you to allow it the first time. |
| Linux (Ubuntu, Linux Mint) | `JuleHygge-linux-x86_64.tar.gz` | Unpack it and run `./install.sh` (no root needed). |

Quit from the menu: *Quit*.

## More

Building the app, test aids and how the code is laid out are described in the [Danish README](README.md) (partly in English), in [macos/README.md](macos/README.md) (Danish) and in [linux/README.md](linux/README.md) (English). To add a language, see [assets/sprog/README.md](assets/sprog/README.md).

*This page was translated by a language model and has not been read by a native speaker.*
