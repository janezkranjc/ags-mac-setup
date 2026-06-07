#!/bin/zsh
#
# install.sh — Set up the Adventure Game Studio editor on Apple Silicon macOS.
#
# Installs everything needed to run AGSEditor.exe under a 32-bit-capable
# (CrossOver-based) Wine engine, and downloads AGS itself.
#
# Safe to re-run: each step is skipped if it's already done.
#
# Usage:  ./install.sh
#
set -u
setopt NO_NOMATCH 2>/dev/null || true

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
AGS_VERSION_TAG="v3.6.2.19"
AGS_ZIP_NAME="AGS-3.6.2.19-P9.zip"
AGS_FOLDER_NAME="AGS-3.6.2.19-P9"          # folder name inside the zip

WINE_DIR="$HOME/wine-cx"                     # where the Wine engine lives
WINE_BUNDLE="$WINE_DIR/wswine.bundle"
PREFIX="$HOME/.wine-agscx"                   # the win32 Wine prefix
CACHE="$HOME/.cache/ags-mac-setup"           # downloads cache

WINE="$WINE_BUNDLE/bin/wine"
WINESERVER="$WINE_BUNDLE/bin/wineserver"

# Download URLs (all verified June 2026)
URL_ENGINE="https://github.com/Sikarugir-App/Engines/releases/download/v1.0/WS11WineCX32Bit21.2.0.tar.xz"
URL_NDP48="https://go.microsoft.com/fwlink/?linkid=2088631"
URL_DOTNET40="https://download.microsoft.com/download/9/5/A/95A9616B-7A37-4AF6-BC36-D6EA96C8DAAE/dotNetFx40_Full_x86_x64.exe"
URL_VCREDIST="https://aka.ms/vs/17/release/vc_redist.x86.exe"
URL_AGS="https://github.com/adventuregamestudio/ags/releases/download/${AGS_VERSION_TAG}/${AGS_ZIP_NAME}"

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
say()  { print -P "%F{cyan}==>%f $*"; }
ok()   { print -P "%F{green}  ok%f $*"; }
warn() { print -P "%F{yellow}  !!%f $*"; }
die()  { print -P "%F{red}error:%f $*"; exit 1; }

w_env() {
  export WINE WINESERVER
  export WINEPREFIX="$PREFIX"
  export WINEARCH=win32
  export WINEDEBUG=-all
  export PATH="$WINE_BUNDLE/bin:$PATH"
}

download() {  # download <url> <dest>
  local url="$1" dest="$2"
  if [[ -f "$dest" && -s "$dest" ]]; then ok "already downloaded: ${dest:t}"; return 0; fi
  say "downloading ${dest:t} ..."
  curl -L --fail --progress-bar -o "$dest.part" "$url" || die "download failed: $url"
  mv "$dest.part" "$dest"
  ok "downloaded ${dest:t}"
}

# ---------------------------------------------------------------------------
# 0. Sanity checks
# ---------------------------------------------------------------------------
[[ "$(uname)" == "Darwin" ]] || die "This script is for macOS."
if [[ "$(uname -m)" != "arm64" ]]; then warn "Not Apple Silicon — this is tuned for arm64, continuing anyway."; fi
mkdir -p "$CACHE"

# ---------------------------------------------------------------------------
# 1. Rosetta 2
# ---------------------------------------------------------------------------
say "Checking Rosetta 2 ..."
if /usr/bin/pgrep -q oahd || arch -x86_64 /usr/bin/true 2>/dev/null; then
  ok "Rosetta 2 present"
else
  say "Installing Rosetta 2 (may prompt) ..."
  softwareupdate --install-rosetta --agree-to-license || die "Rosetta install failed"
fi

# ---------------------------------------------------------------------------
# 2. Homebrew tools
# ---------------------------------------------------------------------------
say "Checking Homebrew tools ..."
command -v brew >/dev/null || die "Homebrew not found. Install it from https://brew.sh first."
for pkg in winetricks cabextract sevenzip; do
  if brew list "$pkg" >/dev/null 2>&1; then ok "$pkg installed"; else say "installing $pkg ..."; brew install "$pkg" || die "brew install $pkg failed"; fi
done
SEVENZ="$(command -v 7zz || command -v 7z)"; [[ -n "$SEVENZ" ]] || die "7-zip not found after install"

# ---------------------------------------------------------------------------
# 3. 32-bit-capable Wine engine
# ---------------------------------------------------------------------------
say "Setting up the 32-bit Wine engine ..."
if [[ -x "$WINE" ]]; then
  ok "Wine engine present ($("$WINE" --version 2>/dev/null))"
else
  download "$URL_ENGINE" "$CACHE/engine.tar.xz"
  mkdir -p "$WINE_DIR"
  say "extracting engine ..."
  tar xf "$CACHE/engine.tar.xz" -C "$WINE_DIR" || die "engine extract failed"
  chmod +x "$WINE_BUNDLE"/bin/* 2>/dev/null
  [[ -x "$WINE" ]] || die "engine extracted but $WINE missing"
  ok "Wine engine ready ($("$WINE" --version 2>/dev/null))"
fi

# ---------------------------------------------------------------------------
# 4. Create the win32 prefix
# ---------------------------------------------------------------------------
w_env
if [[ -f "$PREFIX/system.reg" ]] && grep -q '#arch=win32' "$PREFIX/system.reg"; then
  ok "win32 prefix already exists"
else
  say "creating win32 prefix at $PREFIX ..."
  rm -rf "$PREFIX"
  "$WINE" wineboot -i >/dev/null 2>&1
  "$WINESERVER" -w
  grep -q '#arch=win32' "$PREFIX/system.reg" || die "failed to create a win32 prefix"
  ok "win32 prefix created"
  say "configuring Win7 mode and removing Wine-Mono (this takes a moment) ..."
  winetricks -q win7 remove_mono >/dev/null 2>&1
  "$WINESERVER" -w
  ok "Win7 mode set, Mono removed"
fi

CLR="$PREFIX/drive_c/windows/Microsoft.NET/Framework/v4.0.30319/clr.dll"

# ---------------------------------------------------------------------------
# 5. .NET Framework runtime (offline installer, run directly)
# ---------------------------------------------------------------------------
say "Installing the .NET Framework runtime ..."
if [[ -f "$CLR" ]]; then
  ok ".NET runtime already installed"
else
  download "$URL_NDP48" "$CACHE/ndp48.exe"
  cp "$CACHE/ndp48.exe" "$PREFIX/drive_c/ndp48.exe"
  say "running .NET installer (a few minutes, no window expected) ..."
  "$WINE" 'C:\ndp48.exe' /q /norestart >/dev/null 2>&1 || true
  "$WINESERVER" -w
  [[ -f "$CLR" ]] || die ".NET runtime did not install (clr.dll missing)"
  ok ".NET runtime installed"
fi

# ---------------------------------------------------------------------------
# 6. Real mscoree.dll / mscorees.dll shim (extracted from the .NET 4.0 redist)
# ---------------------------------------------------------------------------
SYS32="$PREFIX/drive_c/windows/system32"
say "Installing the mscoree.dll bootstrap shim ..."
if [[ -f "$SYS32/mscoree.dll" ]] && [[ "$(stat -f%z "$SYS32/mscoree.dll" 2>/dev/null)" -gt 200000 ]]; then
  ok "mscoree.dll already present"
else
  download "$URL_DOTNET40" "$CACHE/dotNetFx40.exe"
  rm -rf "$CACHE/nfx" "$CACHE/msc"
  say "extracting mscoree from the .NET 4.0 redistributable ..."
  "$SEVENZ" x -y -o"$CACHE/nfx" "$CACHE/dotNetFx40.exe" >/dev/null 2>&1 || die "could not extract dotNetFx40"
  "$SEVENZ" e -y -o"$CACHE/msc" "$CACHE/nfx/netfx_Core.mzz" _003_mscoree_dll_x86 _017_mscorees_dll_x86 >/dev/null 2>&1 \
    || die "could not extract mscoree from netfx_Core.mzz"
  cp "$CACHE/msc/_003_mscoree_dll_x86"  "$SYS32/mscoree.dll"  || die "copy mscoree failed"
  cp "$CACHE/msc/_017_mscorees_dll_x86" "$SYS32/mscorees.dll" || die "copy mscorees failed"
  ok "mscoree.dll / mscorees.dll installed"
fi

say "Registering .NET InstallRoot and DLL overrides ..."
"$WINE" reg add 'HKLM\Software\Microsoft\.NETFramework' /v InstallRoot /t REG_SZ /d 'C:\windows\Microsoft.NET\Framework\' /f >/dev/null 2>&1
"$WINE" reg add 'HKCU\Software\Wine\DllOverrides' /v mscoree /d native /f >/dev/null 2>&1
"$WINESERVER" -w
ok "registry configured"

# ---------------------------------------------------------------------------
# 7. Visual C++ 2015-2022 runtime (needed by AGS.Native.dll)
# ---------------------------------------------------------------------------
say "Installing the Visual C++ 2015-2022 runtime ..."
if [[ -f "$SYS32/msvcp140_2.dll" ]]; then
  ok "VC++ runtime already present"
else
  download "$URL_VCREDIST" "$CACHE/vc_redist.x86.exe"
  cp "$CACHE/vc_redist.x86.exe" "$PREFIX/drive_c/vc_redist.x86.exe"
  say "running VC++ installer ..."
  "$WINE" 'C:\vc_redist.x86.exe' /q /norestart >/dev/null 2>&1 || true
  "$WINESERVER" -w
  [[ -f "$SYS32/msvcp140.dll" ]] || die "VC++ runtime did not install"
  ok "VC++ runtime installed"
fi
say "Setting VC++ DLL overrides to native ..."
for d in msvcp140 msvcp140_1 msvcp140_2 vcruntime140 concrt140; do
  "$WINE" reg add 'HKCU\Software\Wine\DllOverrides' /v "$d" /d native /f >/dev/null 2>&1
done
"$WINESERVER" -w
ok "VC++ overrides set"

# ---------------------------------------------------------------------------
# 8. Download and install AGS
# ---------------------------------------------------------------------------
say "Installing AGS ${AGS_VERSION_TAG} ..."
AGS_DEST="$PREFIX/drive_c/AGS/$AGS_FOLDER_NAME"
if [[ -f "$AGS_DEST/AGSEditor.exe" ]]; then
  ok "AGS already installed"
else
  download "$URL_AGS" "$CACHE/$AGS_ZIP_NAME"
  mkdir -p "$PREFIX/drive_c/AGS"
  say "extracting AGS ..."
  if unzip -tq "$CACHE/$AGS_ZIP_NAME" 2>/dev/null | grep -q "$AGS_FOLDER_NAME/"; then
    unzip -oq "$CACHE/$AGS_ZIP_NAME" -d "$PREFIX/drive_c/AGS/"
  else
    # zip has files at its root -> extract into the target folder
    mkdir -p "$AGS_DEST"; unzip -oq "$CACHE/$AGS_ZIP_NAME" -d "$AGS_DEST"
  fi
  [[ -f "$AGS_DEST/AGSEditor.exe" ]] || die "AGSEditor.exe not found after extraction"
  ok "AGS installed to C:\\AGS\\$AGS_FOLDER_NAME"
fi

# ---------------------------------------------------------------------------
# 9. Done
# ---------------------------------------------------------------------------
print
say "%F{green}Setup complete!%f"
print "  Wine engine : $("$WINE" --version 2>/dev/null)"
print "  Prefix      : $PREFIX (win32)"
print "  AGS Editor  : C:\\AGS\\$AGS_FOLDER_NAME\\AGSEditor.exe"
print
print "Launch it with:   ./run-ags.sh"
