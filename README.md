# Dumpster Gang split-screen

Split-screen for 2 to 4 players on one PC, with any mix of keyboard and controllers. This is an unofficial fan mod.

![Two players in a mission](screenshot.jpg)

## Install

1. Download `DumpsterSplitScreen-Setup.exe` from [Releases](https://github.com/ZDStudios/dumpster-gang-splitscreen/releases/latest).
2. Double-click it and click **Install**. It finds the game by itself.

The installer is not signed, so Windows may show a "Windows protected your PC" warning. Its source is in [installer/](installer/Installer.cs).
If you prefer not to run it, extract `DumpsterSplitScreen.zip` into `Dumpster Gang\RaccoonGame\Binaries\Win64`.

If you already use UE4SS for other mods, the installer keeps your version and only adds this mod. With the zip, copy only
the `ue4ss\Mods\SplitScreen` folder.

### Linux and Steam Deck

The game runs on Linux through Steam's Proton, and this version adds the mod to it. **Playing split-screen on Linux has not
been tested yet.** The installer is tested, and the mod loader starts under Proton's Wine and finds the mod, but that test
had no Steam, so the game closed before the menu.

1. Start Dumpster Gang once from Steam, then close it. On a Steam Deck, switch to Desktop Mode.
2. Download `DumpsterSplitScreen-Linux.tar.gz` from [Releases](https://github.com/ZDStudios/dumpster-gang-splitscreen/releases/latest) and extract it.
3. Open a terminal in the extracted folder and run `bash install.sh`. It finds the game by itself.

You do not need a Steam launch option. If the mod does not load, set `WINEDLLOVERRIDES="dwmapi=n,b" %command%`.
Run `bash install.sh` again to open the control settings or uninstall.

## Play

1. Connect the controllers, then start the game through Steam.
2. In the main menu, choose **Play**, **Play With Friends**, then **Local Multiplayer**. The other players join by themselves a few seconds later.
3. Everyone leaves the burrow with their own jump button (Space, or A on a controller).

![The Local Multiplayer card in the menu](menu.jpg)

The game only opens that menu when you are online. Offline, choose **Play Solo** and press F7 to add players, or set
`alwaysJoin = true` in the config so they join every game you host.

If you installed from the zip, start the game once, close it and start it again. The first start only sets up the controllers.

| Key | What it does |
| --- | --- |
| F7 | Add the next player from the config |
| F8 | Remove the last player |
| F9 | Reload the config |

## Choose the controls

Edit `RaccoonGame\Binaries\Win64\ue4ss\Mods\SplitScreen\config.lua` in the game folder, then restart the game.
The installer's **Open control settings** button opens it for you.

- `"keyboard"`: normal keyboard and mouse, player 1 only
- `"pad1"` to `"pad4"`: controllers, in the order Windows numbers them
- `"keys1"` to `"keys3"`: sets of keys that act as a controller. You can change every key. `keys3` needs a number pad.

Players on a key set see controller buttons on screen; the config lists which key is which button.
Controllers must be Xbox-compatible (XInput). For a PlayStation or Switch controller, turn on Steam Input for the game.

Layout, HUD size and player names are in the same file.

## Good to know

- The exterminator goes for the closest raccoon he can see, and switches when someone else gets closer. The original game
  makes him stick with the one he saw first; set `exterminatorPicksClosest = false` in the config to get that back.
  Boss fights are unchanged.
- All players share player 1's save, cosmetics and unlocks.
- More players means more work for the graphics card. Lower the graphics settings if it stutters.
- A game update can break the mod. If the game stops starting, uninstall the mod.

## What has been tested

This is version 1.1, tested with simulated input on game version 1.0.2.

- Two players: full missions, including pausing, getting caught, retrying and losing.
- Four players: starting a mission together, and the exterminator chasing, catching and jailing different players.
  Finishing a mission with three or four players is untested.
- Not tested yet: physical controllers, winning a mission, and the F7, F8 and F9 keys.
- Linux: the installer and the mod loader starting, not the menu or gameplay.
- Oven and coffee progress markers show only for player 1.

Please open an issue if something does not work. Include `ue4ss\UE4SS.log`.

## Uninstall

Open the installer again and click **Uninstall**. By hand: delete `ue4ss\Mods\SplitScreen`, and also `dwmapi.dll` and the
`ue4ss` folder if you have no other UE4SS mods.

## Build

`native/build.bat` builds `SplitCore.dll` (Visual Studio 2022 Build Tools). Extract the UE4SS v4.0.0-49 release zip into
`tools/ue4ss`, then run `build.sh` in Git Bash to make the zip, the installer and
the Linux version (needs Python).

## Credits

UE4SS is by the RE-UE4SS team (MIT licence, included in the download): https://github.com/UE4SS-RE/RE-UE4SS.

The code was written with AI (Claude). Not affiliated with the makers of Dumpster Gang.
