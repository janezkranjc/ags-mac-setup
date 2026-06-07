#!/bin/zsh
#
# run-ags.sh — Launch the AGS editor (after running ./install.sh once).
#
export WINE="$HOME/wine-cx/wswine.bundle/bin/wine"
export WINESERVER="$HOME/wine-cx/wswine.bundle/bin/wineserver"
export WINEPREFIX="$HOME/.wine-agscx"
export WINEARCH=win32
export WINEDEBUG=-all            # remove to see debug output

AGS_EXE='C:\AGS\AGS-3.6.2.19-P9\AGSEditor.exe'

[[ -x "$WINE" ]] || { echo "Wine engine missing — run ./install.sh first."; exit 1; }
exec "$WINE" "$AGS_EXE" "$@"
