# XP3Launcher

[繁體中文](README_TW.md) | **English**

A lightweight URL Scheme auto-launcher tweak (`.dylib`) designed for **XP3Player (Kirikiroid2 core)** on iOS.

By injecting this dynamic library inside non-jailbroken containers like **LiveContainer**, you can pass a target game folder name via iOS Shortcuts, local web launchers, or external URLs to boot directly into your KiriKiri (KRKR / KRKR2) games with automatic save-data isolation.

---

## 1. Use Cases

* **One-Tap Game Launch**: Jump straight into specific titles inside `Documents` without manually navigating through nested folders.
* **Custom Home Screen Icons**: Pair with iOS Shortcuts ("Add to Home Screen") to create dedicated game icons that launch directly into the title screen.
* **Web / Frontend Launcher Integration**: Trigger specific games from local HTML catalogs using `livecontainer://` URL schemes.
* **Zero Interference on Normal Launch**: Launching XP3Player directly without URL parameters leaves the native file browser completely untouched.

---

## 2. How It Works

1. **Delayed Image Listener (`_dyld_register_func_for_add_image`)**:
   * In LiveContainer, the guest binary (`Kirikiroid2`) is mapped into memory after the host app. By registering a Dyld callback, the tweak waits until `Kirikiroid2` is loaded before performing symbol rebinding and method swizzling, avoiding startup race conditions.
2. **Virtual Documents Root & In-Memory Path Mapping**:
   * Intercepts `NSDocumentDirectory` queries when `xp3player://launch?game=<FolderName>` is received, redirecting the engine's root directory to the target game folder so `savedata` is naturally isolated per game without cluttering your directories.
   * While the engine looks for `data.xp3` by default, custom main archive names are dynamically mapped in memory without modifying or renaming any files on disk.
3. **Safe Virtual Touch Dispatch (`CCEAGLView` + `UITouch` Coordinate Hook)**:
   * Once the OpenGL canvas (`CCEAGLView`) finishes rotating to landscape (`width > height`) and stabilizes, dispatches a simulated tap and hooks `[UITouch locationInView:]` to return the relative coordinates of the left-side launch button—supporting all screen resolutions without touching private KVC APIs.

---

## 3. Installation & Setup

### Step 1: Download `XP3Launcher.dylib`
Download the pre-compiled `XP3Launcher.dylib` from the **Releases** page.

### Step 2: Configure LiveContainer Tweak Folder
1. Open the iOS **Files** app and navigate to `LiveContainer/Tweaks/`.
2. Create a folder named **`XP3Player`** and place **`XP3Launcher.dylib`** inside:
   ```text
   LiveContainer/Tweaks/XP3Player/XP3Launcher.dylib
   ```
3. In LiveContainer, long-press **XP3Player** ➔ **Settings** ➔ **Tweak Folder** ➔ select **`XP3Player`**.

### Step 3: Place Game Folders
Place your game directories inside `XP3Player/Documents/`:
```text
XP3Player/Documents/
├── ef - the first tale/
│   ├── 运行游戏.xp3
│   └── ...
└── ef - the latter tale/
    ├── data.xp3
    └── ...
```

### Step 4: Optional Configuration (`xp3launcher.txt`)
The tweak works out of the box with built-in defaults. If you need to adjust the tap position, delay, or support renamed main archives, manually create a plain text file named **`xp3launcher.txt`** inside `XP3Player/Documents/`:

```ini
# Relative tap coordinates (0.0 ~ 1.0) targeting the left-side launch button in landscape
tap_x=0.105
tap_y=0.432

# Delay in seconds after landscape layout is ready (0.1 ~ 10.0)
delay=0.7

# Space-separated list of custom boot archive names
boot=data.xp3 运行游戏.xp3
```
---

## 4. URL Format & Examples

### Internal Scheme
```text
xp3player://launch?game=<URL_Encoded_Folder_Name>
```
* **Example** (`ef - the first tale`):
  ```text
  xp3player://launch?game=ef%20-%20the%20first%20tale
  ```

### LiveContainer External Launch (Base64 Encoded)
Encode the `xp3player://...` string in **Base64 (no line breaks)** and pass it to `open-url`:

```text
livecontainer://livecontainer-launch?bundle-name=tvp.XP3Player.free.app&container-folder-name=<YOUR_CONTAINER_UUID>&open-url=<BASE64_STRING>
```
* **Example (`ef - the first tale`)**:
  ```text
  livecontainer://livecontainer-launch?bundle-name=tvp.XP3Player.free.app&container-folder-name=XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX&open-url=eHAzcGxheWVyOi8vbGF1bmNoP2dhbWU9ZWYlMjAtJTIwdGhlJTIwZmlyc3QlMjB0YWxl
  ```

---

## 5. FAQ

* **Q: Launching via `livecontainer://` opens XP3Player, but stays on the main folder list instead of launching the game?**
  * Older versions of LiveContainer had an issue where `open-url` parameters were not forwarded to the guest app. Please update LiveContainer to the latest **Nightly version (`3.8.15` or newer)** to ensure URL parameters are properly received.
* **Q: How do I customize the tap coordinates, delay, or support renamed archives like `patch3.xp3`?**
  * Please refer to **Step 4: Optional Configuration (`xp3launcher.txt`)** in Section 3 above to override the defaults without recompiling the tweak.
* **Q: Where are my existing saves?**
  * Saves are stored in `Documents/<GameFolder>/savedata/`. Move any old files from `Documents/savedata/` into the specific game folder to restore progress.
* **Q: Do I need to register the URL scheme in `Info.plist`?**
  * Not when launching through LiveContainer's `open-url` forwarding. Only register `CFBundleURLSchemes` if installing XP3Player standalone outside LiveContainer.

---

## 6. Credits & Related Projects

This project is built to work alongside the following open-source tools and iOS emulation ecosystem:

* [Kirikiroid2](https://github.com/zeas2/Kirikiroid2) — Open-source cross-platform KiriKiri engine (underlying core of XP3Player).
* [LiveContainer](https://github.com/LiveContainer/LiveContainer) — Run unsigned iOS apps and inject `.dylib` tweaks inside a single container without jailbreaking.
* [SideStore](https://github.com/SideStore/SideStore) — Untethered on-device sideloading solution for iOS.
* [StikDebug](https://github.com/StikDebug/StikDebug) — Lightweight on-device JIT enabler and debugger for iOS.
* [Vnite](https://github.com/ximu3/vnite) — Modern visual novel and game library manager supporting custom URL scheme launches.
* [Manic EMU](https://github.com/Manic-EMU/ManicEMU) — All-in-one multi-system retro game emulator for iOS.
* [ARMSX2](https://github.com/ARMSX2/ARMSX2) — Native ARM64 JIT PlayStation 2 emulator based on PCSX2.

