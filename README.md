# XP3Launcher

[繁體中文](README_TW.md) | **English**

A lightweight URL Scheme auto-launcher tweak (`.dylib`) designed for **XP3Player (Kirikiroid2 core)** on iOS / iPadOS.

By injecting this dynamic library inside non-jailbroken containers like **LiveContainer**, you can pass a target game folder name via iOS Shortcuts, local web launchers, or external URLs to boot directly into your KiriKiri (KRKR / KRKR2) games.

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
   * Once the OpenGL canvas (`CCEAGLView`) finishes rotating to landscape (`width > height`) and stabilizes, dispatches a simulated tap and hooks `[UITouch locationInView:]` to return the relative coordinates of the launch button without touching private KVC APIs.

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
The tweak works out of the box with built-in defaults (calibrated for **iPhone** screens). You do **not** need to create this file unless you are using an **iPad** or want to customize its behavior. If needed, drop **`xp3launcher.txt`** into `XP3Player/Documents/`:

```ini
# Relative tap coordinates (0.0 ~ 1.0) targeting the launch button in landscape
tap_x=0.105
tap_y=0.432

# Delay in seconds after landscape layout is ready (0.1 ~ 10.0)
delay=0.7

# Space-separated list of custom boot archive names
boot=data.xp3 运行游戏.xp3

# Enable debug logging to Documents/xp3_debug.log (0 = off, 1 = on)
debug=0
```

#### Verified Device Presets:
| Device | `tap_x` | `tap_y` | `delay` | Notes |
| :--- | :---: | :---: | :---: | :--- |
| **iPhone** | `0.105` | `0.432` | `0.7` | Built-in default (no config file needed) |
| **iPad 10** | `0.104` | `0.282` | `1` | Verified on iPad 10 (`1180x820` landscape) |

#### How to Calibrate Coordinates for Other Devices (`debug=1`):
If your device uses a different screen layout and the auto-tap misses the button, you can measure the exact coordinates directly on your device:
1. Create `XP3Player/Documents/xp3launcher.txt` with `debug=1`.
2. Launch XP3Player (normally or via URL) and **tap the target launch button with your finger**.
3. Open `XP3Player/Documents/xp3_debug.log` and find the `[Touch Began]` line:
   ```text
   [2026-12-25 13:33:11.866] [Touch Began] pixel=(121.5, 232.5) | ratio: tap_x=0.103, tap_y=0.284 (screen=1180x820, view=TVPEAGLView)
   ```
4. Copy the recorded `tap_x` and `tap_y` ratios into `xp3launcher.txt` and set `debug=0`.

#### Other Customization Scenarios:
* **Slower Devices or Large Archives (`delay`)**: If the screen hasn't finished rendering the menu before the tap occurs, increase `delay` (e.g., `1.0` or `1.2`).
* **Custom Main Archive Names (`boot`)**: Add any non-standard main `.xp3` filenames (e.g., `patch3.xp3` or `运行游戏.xp3`) separated by spaces so they boot without renaming files on disk.

---

## 4. URL Scheme Protocol & Forwarding Specification

Because `xp3player://` is not registered as a system-wide URL scheme inside LiveContainer, external callers (Shortcuts, Safari, or web launchers) **cannot invoke `xp3player://` directly**. Instead, you must wrap it inside LiveContainer's `open-url` parameter:

### 1. Target Payload URL (For Base64 Encoding)
Construct the internal command string with the URL-encoded folder name:
```text
xp3player://launch?game=<URL_Encoded_Folder_Name>
```
* **Example** (`ef - the first tale`):
  ```text
  xp3player://launch?game=ef%20-%20the%20first%20tale
  ```

### 2. Final External Launch URL (LiveContainer Wrapper)
Encode the complete URL from Step 1 into **Base64 (no line breaks)** and pass it to `open-url`. Use this final URL in Shortcuts or web launchers:

```text
livecontainer://livecontainer-launch?bundle-name=tvp.XP3Player.free.app&container-folder-name=<YOUR_CONTAINER_UUID>&open-url=<BASE64_OF_STEP_1_URL>
```
> **Finding `<YOUR_CONTAINER_UUID>`**: Open **LiveContainer** ➔ long-press **XP3Player** ➔ **Settings** ➔ tap **Copy Container Folder Name**.

---

## 5. Integration Examples (Shortcuts & Web Launcher)

### Method A: iOS Shortcuts (Home Screen One-Tap Launch)
Use Apple's built-in **Shortcuts** app to dynamically encode the folder name and create a standalone Home Screen game icon:

```text
┌───────────────────────────────────────────────────────────┐
│ 1. [Text]                                                 │
│    ef - the first tale                                    │
│    (Enter the exact folder name inside Documents)         │
├───────────────────────────────────────────────────────────┤
│ 2. [URL Encode]                                           │
│    Encode [Text]                                          │
├───────────────────────────────────────────────────────────┤
│ 3. [Text]                                                 │
│    xp3player://launch?game=[URL Encoded Text]             │
├───────────────────────────────────────────────────────────┤
│ 4. [Base64 Encode]                                        │
│    Encode [Text] with Base64                              │
│    ⚠️ Expand "Show More" ➔ Line Breaks: set to [None]     │
├───────────────────────────────────────────────────────────┤
│ 5. [URL]                                                  │
│    livecontainer://livecontainer-launch?bundle-name=      │
│    tvp.XP3Player.free.app&container-folder-name=          │
│    <YOUR_CONTAINER_UUID>&open-url=[Base64 Encoded]        │
├───────────────────────────────────────────────────────────┤
│ 6. [Open URLs]                                            │
│    Open [URL]                                             │
└───────────────────────────────────────────────────────────┘
```

> **Important**: In **Step 4 (Base64 Encode)**, set **Line Breaks** to **None**. Otherwise, long folder names will insert newline characters every 76 characters and break the link.

* **Add to Home Screen**: Tap the shortcut's **Share / Info (`ⓘ`)** icon ➔ **Add to Home Screen**, enter the game title, and select a cover image from Photos.

### Method B: Local Web / HTML Launcher (UTF-8 Safe)
If you host a local HTML game library (e.g., via WebDAV or Vnite), use the JavaScript snippet below to automatically handle UTF-8 / CJK folder names and Base64 encoding:

```html
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <title>XP3 Web Launcher</title>
</head>
<body>
  <button onclick="launchXP3('ef - the first tale')">Launch: ef - the first tale</button>

  <script>
    function launchXP3(folderName) {
      const containerUUID = 'XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX'; // Replace with your UUID
      const bundleName = 'tvp.XP3Player.free.app';

      // 1. Build internal URL with URL-encoded folder name
      const internalUrl = `xp3player://launch?game=${encodeURIComponent(folderName)}`;

      // 2. Encode to standard Base64 (UTF-8 safe, no line breaks)
      const bytes = new TextEncoder().encode(internalUrl);
      const binString = Array.from(bytes, (b) => String.fromCodePoint(b)).join('');
      const base64Url = btoa(binString);

      // 3. Jump to LiveContainer
      const lcUrl = `livecontainer://livecontainer-launch?bundle-name=${encodeURIComponent(bundleName)}&container-folder-name=${encodeURIComponent(containerUUID)}&open-url=${encodeURIComponent(base64Url)}`;
      window.location.href = lcUrl;
    }
  </script>
</body>
</html>
```

---

## 6. FAQ

* **Q: XP3Player fails to open or crashes immediately on launch in LiveContainer (especially on newer iPadOS)?**
  * LiveContainer `3.8.15` and earlier may fail to launch XP3Player on **iPadOS 26.5.2+**. Please update LiveContainer to the latest **Nightly version (`3.8.16` or newer)** to resolve compatibility issues.
* **Q: Launching via `livecontainer://` opens XP3Player, but stays on the main folder list instead of launching the game?**
  * Older versions of LiveContainer had an issue where `open-url` parameters were not forwarded to the guest app. Please update LiveContainer to the latest **Nightly version (`3.8.15` or newer)** so URL parameters are properly received.
* **Q: How do I customize the tap coordinates for iPad, adjust delay, or support renamed archives like `patch3.xp3`?**
  * Please refer to **Step 4: Optional Configuration (`xp3launcher.txt`)** in Section 3 above to override the defaults without recompiling the tweak.
* **Q: Do I need to register the URL scheme in `Info.plist`?**
  * Not when launching through LiveContainer's `open-url` forwarding. Only register `CFBundleURLSchemes` if installing XP3Player standalone outside LiveContainer.

---

## 7. Credits & Related Projects

This project is built to work alongside the following open-source tools and iOS emulation ecosystem:

* [Kirikiroid2](https://github.com/zeas2/Kirikiroid2) — Open-source cross-platform KiriKiri engine (underlying core of XP3Player).
* [LiveContainer](https://github.com/LiveContainer/LiveContainer) — Run unsigned iOS apps and inject `.dylib` tweaks inside a single container without jailbreaking.
* [SideStore](https://github.com/SideStore/SideStore) — Untethered on-device sideloading solution for iOS.
* [StikDebug](https://github.com/StikDebug/StikDebug) — Lightweight on-device JIT enabler and debugger for iOS.
* [Vnite](https://github.com/ximu3/vnite) — Modern visual novel and game library manager supporting custom URL scheme launches.
* [Manic EMU](https://github.com/Manic-EMU/ManicEMU) — All-in-one multi-system retro game emulator for iOS.
* [ARMSX2](https://github.com/ARMSX2/ARMSX2) — Native ARM64 JIT PlayStation 2 emulator based on PCSX2.
