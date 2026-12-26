Dumpster Gang split-screen 1.1 for Linux and Steam Deck
=======================================================

Dumpster Gang runs on Linux through Steam's Proton. This installer adds the
split-screen mod to it. It needs no root access and does not use the internet.

INSTALL
1. Start Dumpster Gang once from Steam, then close it.
2. Extract this whole download.
3. Open a terminal in the extracted folder and run:

       bash install.sh

   On a Steam Deck, do this in Desktop Mode. In the Dolphin file manager you can
   open a terminal in the folder with F4.
4. Start the game from Steam and choose Play, Play With Friends, Local Multiplayer.

You do not need a Steam launch option. If the mod does not load, set this one in
the game's Properties:

    WINEDLLOVERRIDES="dwmapi=n,b" %command%

SETTINGS AND UNINSTALL
Run the same command again and choose from the menu, or use:

    bash install.sh --settings
    bash install.sh --uninstall

If the game is not found:  bash install.sh --dir "/path/to/Dumpster Gang"

TESTED
The installer was tested. With Wine from Proton 11, the mod loader starts in the
game and finds the mod, but the test had no Steam, so the game closed before the
menu. Playing split-screen on Linux has NOT been tested. Please report how it goes:
https://github.com/ZDStudios/dumpster-gang-splitscreen/issues
Include RaccoonGame/Binaries/Win64/ue4ss/UE4SS.log from the game folder.

Unofficial fan mod. The code was written with AI (Claude). Includes UE4SS by the
RE-UE4SS team (MIT licence): https://github.com/UE4SS-RE/RE-UE4SS
