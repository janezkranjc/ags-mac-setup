# Running the Adventure Game Studio Editor on Apple Silicon macOS (2026)

*A complete, working recipe — including all the parts the existing guides leave out.*

I wanted to run the **AGS Editor** (`AGSEditor.exe`, v3.6.2) on an Apple Silicon Mac (M1). Every guide online says "install Wine + `winetricks dotnet46` and you're done." On a current Mac in 2026, that **does not work** — the editor silently fails to start, or installs but never shows a window. This is the recipe that actually works.

---

## TL;DR

Stock Homebrew Wine (10/11) is **wow64-only** and cannot run 32-bit .NET apps. The AGS Editor is a **32-bit .NET Framework 4.5 WinForms app with a native C++ core**, so you need:

1. A **32-bit-capable Wine** (CrossOver/Wineskin engine with `wine32on64`) — *not* Homebrew Wine.
2. A **32-bit (`win32`) Wine prefix**.
3. The **real .NET Framework** runtime (installed via the offline installer, with the real `mscoree.dll` shim added by hand).
4. The **real Visual C++ 2015–2022 runtime** (`msvcp140.dll`) — this is the piece every other guide misses, and it's what `AGS.Native.dll` needs.

---

## Why the usual instructions fail

The AGS Editor is unusual: it's a **32-bit** .NET WinForms GUI **with a native C++ DLL** (`AGS.Native.dll`) doing the heavy lifting (compiling, sprites, etc.).

- **Homebrew Wine (10.0, 11.0) is wow64-only.** It refuses to create a 32-bit prefix (`WINEARCH=win32` → *"not supported in wow64 mode"*), and its experimental wow64 layer can't deliver hardware exceptions to 32-bit .NET JIT code. The result: the CLR loads, then **deadlocks the instant the JIT runs** (`err:virtual:virtual_setup_exception nested exception on signal stack`). The process sits at 0% CPU with no window.
- **Wine-Mono is not a substitute.** If you let Wine use its bundled Mono, the editor crashes immediately in `AGS.Native.dll` (*"fatal error in the mono runtime"*). You need the **real** Microsoft .NET Framework.
- **`winetricks dotnet46/dotnet48` can't complete** on these engines: the .NET 4.0 base installer bails trying to install `.msu` Windows-Update prerequisites (Wine can't service those), and the 4.5+ verbs are flagged "broken" on the older CrossOver engine.

The fix for all of this is to use an engine that still has **real 32-bit support**.

---

## Prerequisites

```bash
# Homebrew (https://brew.sh) and Rosetta 2
softwareupdate --install-rosetta --agree-to-license

# Tools we'll need
brew install winetricks cabextract sevenzip
```

You'll also need three Microsoft downloads (all free):

| File | Purpose | URL |
|------|---------|-----|
| `WS11WineCX32Bit21.2.0.tar.xz` | 32-bit-capable Wine engine | https://github.com/Sikarugir-App/Engines/releases/download/v1.0/WS11WineCX32Bit21.2.0.tar.xz |
| `ndp48-x86-x64-allos-enu.exe` | .NET Framework offline installer | https://go.microsoft.com/fwlink/?linkid=2088631 |
| `dotNetFx40_Full_x86_x64.exe` | source of the real `mscoree.dll` shim | https://download.microsoft.com/download/9/5/A/95A9616B-7A37-4AF6-BC36-D6EA96C8DAAE/dotNetFx40_Full_x86_x64.exe |
| `vc_redist.x86.exe` | Visual C++ 2015–2022 runtime (32-bit) | https://aka.ms/vs/17/release/vc_redist.x86.exe |

> The Wine engine comes from the **Sikarugir** project (the maintained successor to Wineskin/Kegworks). It bundles a CrossOver-based Wine built with `wine32on64`, which is the 32-bit support Homebrew Wine dropped.

---

## Step 1 — Install the 32-bit Wine engine

```bash
mkdir -p ~/wine-cx && cd ~/wine-cx
curl -L -o engine.tar.xz \
  "https://github.com/Sikarugir-App/Engines/releases/download/v1.0/WS11WineCX32Bit21.2.0.tar.xz"
tar xf engine.tar.xz          # creates ~/wine-cx/wswine.bundle
chmod +x wswine.bundle/bin/*

# Point your shell at this engine for the rest of the setup:
export WINE="$HOME/wine-cx/wswine.bundle/bin/wine"
export WINESERVER="$HOME/wine-cx/wswine.bundle/bin/wineserver"
export PATH="$HOME/wine-cx/wswine.bundle/bin:$PATH"
"$WINE" --version              # -> wine-6.0.2 (WineskinCX 21.2.0)
```

## Step 2 — Create a 32-bit prefix

```bash
export WINEPREFIX="$HOME/.wine-agscx"
export WINEARCH=win32
export WINEDEBUG=-all

"$WINE" wineboot -i
"$WINESERVER" -w
grep -m1 '#arch' "$WINEPREFIX/system.reg"   # -> #arch=win32   ✅
```

If you see `#arch=win32`, the hard part is done — you have a real 32-bit prefix.

## Step 3 — Set Windows 7 mode and remove Wine-Mono

```bash
winetricks -q win7 remove_mono
```

(Win7 mode is required or the .NET installer thinks the OS already includes a newer .NET and refuses. Removing Mono prevents the native crash.)

## Step 4 — Install the real .NET Framework runtime

The `winetricks dotnet*` verbs won't complete on this engine, so run the **offline installer directly** (use the full Windows path — this engine resolves bare filenames from `system32`):

```bash
# adjust the path to wherever you downloaded ndp48
cp ~/Downloads/ndp48-x86-x64-allos-enu.exe "$WINEPREFIX/drive_c/ndp48.exe"
"$WINE" 'C:\ndp48.exe' /q /norestart
"$WINESERVER" -w

# verify the runtime landed:
ls "$WINEPREFIX/drive_c/windows/Microsoft.NET/Framework/v4.0.30319/clr.dll"   # should exist
```

## Step 5 — Add the real `mscoree.dll` shim

The offline installer ships the runtime but **not** `mscoree.dll` (on real Windows it's an OS file). Without it you get *"mscoree.dll not found, IL-only binary cannot be loaded."* Extract the genuine one from the .NET 4.0 redistributable:

```bash
cd /tmp
7zz x -y -onfx ~/Downloads/dotNetFx40_Full_x86_x64.exe          # outer self-extractor
7zz e -y -omsc nfx/netfx_Core.mzz _003_mscoree_dll_x86 _017_mscorees_dll_x86

cp msc/_003_mscoree_dll_x86  "$WINEPREFIX/drive_c/windows/system32/mscoree.dll"
cp msc/_017_mscorees_dll_x86 "$WINEPREFIX/drive_c/windows/system32/mscorees.dll"

# tell the CLR where the framework lives, and use the real shim:
"$WINE" reg add 'HKLM\Software\Microsoft\.NETFramework' /v InstallRoot \
  /t REG_SZ /d 'C:\windows\Microsoft.NET\Framework\' /f
"$WINE" reg add 'HKCU\Software\Wine\DllOverrides' /v mscoree /d native /f
```

## Step 6 — Install the Visual C++ 2015–2022 runtime (the missing piece!)

`AGS.Native.dll` is compiled against `msvcp140.dll`, and Wine's built-in version is incomplete — the editor aborts with:

```
unimplemented function msvcp140.dll.?_Throw_Cpp_error@std@@YAXH@Z, aborting
```

Install the real one:

```bash
cp ~/Downloads/vc_redist.x86.exe "$WINEPREFIX/drive_c/vc_redist.x86.exe"
"$WINE" 'C:\vc_redist.x86.exe' /q /norestart
"$WINESERVER" -w

# prefer the real DLLs over Wine's builtins:
for d in msvcp140 msvcp140_1 msvcp140_2 vcruntime140 concrt140; do
  "$WINE" reg add 'HKCU\Software\Wine\DllOverrides' /v "$d" /d native /f
done
```

## Step 7 — Install AGS and run it

```bash
# put the AGS folder inside the prefix's C: drive
mkdir -p "$WINEPREFIX/drive_c/AGS"
cp -R ~/Downloads/AGS-3.6.2.19-P9 "$WINEPREFIX/drive_c/AGS/"

"$WINE" 'C:\AGS\AGS-3.6.2.19-P9\AGSEditor.exe'
```

The editor window should appear. 🎉

---

## A reusable launcher

Save this as `run-ags.sh`, `chmod +x` it, and double-click or run it any time:

```bash
#!/bin/zsh
export WINE="$HOME/wine-cx/wswine.bundle/bin/wine"
export WINESERVER="$HOME/wine-cx/wswine.bundle/bin/wineserver"
export WINEPREFIX="$HOME/.wine-agscx"
export WINEARCH=win32
export WINEDEBUG=-all
exec "$WINE" 'C:\AGS\AGS-3.6.2.19-P9\AGSEditor.exe' "$@"
```

---

## Troubleshooting

| Symptom | Cause / fix |
|---------|-------------|
| `WINEARCH ... not supported in wow64 mode` | You're using Homebrew Wine. Use the CrossOver/Sikarugir engine (Step 1). |
| Editor starts, 0% CPU, **no window**, log shows `nested exception on signal stack` | wow64 Wine running 32-bit .NET. You need the 32-bit engine + `win32` prefix. |
| `fatal error in the mono runtime` | Wine-Mono is being used. Run `winetricks remove_mono` and install real .NET. |
| `mscoree.dll not found ... IL-only binary cannot be loaded` | Do Step 5 (add the real `mscoree.dll`). |
| Dialog: *"must install .NET Framework v4.5"* | The runtime didn't register. Make sure Step 4 succeeded (`clr.dll` exists) and you're in Win7 mode. |
| `unimplemented function msvcp140.dll....` | Do Step 6 (install the VC++ 2015–2022 runtime). |
| An installer exits with status **53** | The engine resolved a bare filename from `system32`. Always pass a **full** `C:\...` path to `.exe` installers. |

---

## What's in the working setup

- **Engine:** `wine-6.0.2 (WineskinCX 21.2.0)` with `wine32on64` — at `~/wine-cx/wswine.bundle`
- **Prefix:** `~/.wine-agscx` — `win32`, Win7 mode, Mono removed
- **.NET:** real Microsoft .NET Framework 4.x runtime + extracted `mscoree.dll`/`mscorees.dll`, `InstallRoot` set, `mscoree=native`
- **VC++:** real `msvcp140.dll` & friends from the VC++ 2015–2022 x86 redistributable, set to `native`
- **App:** `C:\AGS\AGS-3.6.2.19-P9\`

Tested on macOS (Apple M1 Max) in June 2026 with AGS Editor 3.6.2.
