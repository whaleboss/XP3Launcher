專為 iOS / iPadOS 平台 **XP3Player（Kirikiroid2 核心）** 打造的輕量級 URL Scheme 自動啟動插件（`.dylib` Tweak），支援透過 LiveContainer 外部轉發一鍵直達指定吉里吉里遊戲。

A lightweight URL Scheme auto-launcher tweak (`.dylib`) for **XP3Player (Kirikiroid2)** on iOS / iPadOS, enabling one-tap game launching via LiveContainer URL forwarding.

---

### ✨ 主要功能 / Key Features
* **一鍵直達指定遊戲 / Direct Game Boot**：支援透過 `livecontainer://` 夾帶 Base64 編碼的 `xp3player://launch?game=<FolderName>` 參數自動載入目標資料夾。
* **無修改封包啟動 / In-Memory Boot Mapping**：支援自訂主封包名稱（預設兼容 `data.xp3` 與 `运行游戏.xp3`），無需重新命名實體檔案。
* **自適應橫屏自動點擊 / Auto-Tap Dispatch**：等待 OpenGL 畫布完成橫屏旋轉後自動點擊啟動按鈕，支援透過外部配置檔微調座標與延遲。
* **原生啟動零干擾 / Zero Interference**：未帶入 URL 參數時不進行任何攔截，完整保留預設資料夾瀏覽選單。

---

### 📦 快速安裝 / Quick Install
1. 下載本頁面的 **`XP3Launcher.dylib`**，放入 `LiveContainer/Tweaks/XP3Player/` 資料夾。
2. 打開 **LiveContainer** ➔ 長按 **XP3Player** ➔ **Settings** ➔ **Tweak Folder**，選擇 **`XP3Player`**。
3. **（iPad 用戶可選）** 若需調整點擊位置或延遲時間，可下載 **`xp3launcher.txt`** 放入 `XP3Player/Documents/` 根目錄並修改參數；iPhone 用戶無需建立此檔案即可直接使用。

---

### ⚠️ 環境需求 / Requirements
* **LiveContainer**：建議使用 **Nightly `3.8.16` 或更高版本**，以確保完整支援 `open-url` 參數轉發與新版 iPadOS 相容性。
* 詳細捷徑（Shortcuts）設定與本地網頁啟動器範例請參閱儲存庫首頁說明文件（`README_TW.md` / `README.md`）。
