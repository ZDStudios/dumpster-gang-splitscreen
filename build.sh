#!/bin/bash
# build.sh : make dist/ and the zip from the sources
cd "$(dirname "$0")"; rm -rf dist; M=dist/ue4ss/Mods; mkdir -p $M/SplitScreen/Scripts
cp tools/ue4ss/dwmapi.dll dist/; cp tools/ue4ss/ue4ss/{UE4SS.dll,LICENSE,UE4SS-settings.ini} dist/ue4ss/; cp -r tools/ue4ss/ue4ss/UE4SS_SDK_Backends dist/ue4ss/; cp -r tools/ue4ss/ue4ss/Mods/shared $M/
: > $M/mods.txt; cp mod/SplitScreen/config.lua mod/SplitScreen/card.png mod/SplitScreen/card_grey.png native/SplitCore.dll $M/SplitScreen/; cp mod/SplitScreen/Scripts/main.lua $M/SplitScreen/Scripts/; touch $M/SplitScreen/enabled.txt; cp README.md dist/
rm -f DumpsterSplitScreen.zip; (cd dist && powershell -NoProfile -c "Compress-Archive -Path * -DestinationPath ../DumpsterSplitScreen.zip")
# the one-click installer, with the same files inside
MSYS_NO_PATHCONV=1 /c/Windows/Microsoft.NET/Framework64/v4.0.30319/csc.exe /nologo /target:winexe /optimize+ /out:DumpsterSplitScreen-Setup.exe /win32icon:installer\\icon.ico /win32manifest:installer\\app.manifest \
  /resource:DumpsterSplitScreen.zip,payload.zip /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll /r:System.Windows.Forms.dll /r:System.Drawing.dll "installer\Installer.cs"
