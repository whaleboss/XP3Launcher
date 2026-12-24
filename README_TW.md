# XP3Launcher

**繁體中文** | [English](README.md)

專為 iOS 平台 **XP3Player（Kirikiroid2 核心）** 打造的輕量級 URL Scheme 自動啟動插件（`.dylib` Tweak）。

透過在 **LiveContainer** 等非越獄容器中注入此動態庫，可實現從 iOS 主畫面捷徑（Shortcuts）、網頁前端或外部 URL 傳入遊戲資料夾名稱，一鍵直達目標吉里吉里（KRKR / KRKR2）遊戲畫面，並自動實現多遊戲存檔隔離。

---

## 一、 應用場景

* **多款 KRKR 遊戲一鍵直達**：在 `Documents` 底下存放多部作品時，無需每次打開模擬器後手動層層翻找資料夾。
* **iOS 主畫面獨立圖示啟動**：搭配 iOS「捷徑（Shortcuts）」加入主畫面功能，為每款遊戲建立專屬封面圖示，點擊直接進入遊戲畫面。
* **整合網頁版 / 啟動器目錄**：配合本地 HTML 啟動器或遊戲管理頁面，透過 `livecontainer://` 喚起並自動載入指定遊戲。
* **無參數啟動完全無感**：直接點擊 XP3Player 原生圖示開啟時，插件不進行任何攔截，完整保留預設的資料夾瀏覽選單。

---

## 二、 核心原理與技術邏輯

1. **延遲映像檔監聽（`_dyld_register_func_for_add_image`）**：
   * 在 LiveContainer 容器環境中，客體主程式（`Kirikiroid2`）晚於宿主載入記憶體。插件透過註冊 Dyld 回調，等待 `Kirikiroid2` 載入後才進行符號指標替換與 Method Swizzling，徹底避免啟動時序競爭。
2. **動態虛擬根目錄與記憶體層路徑映射**：
   * 收到 `xp3player://launch?game=<資料夾名稱>` 參數時，將引擎查詢的 `NSDocumentDirectory` 動態指向目標遊戲資料夾，使各遊戲的 `savedata` 存檔自然隔離在各自資料夾內，同時保持原始目錄純淨無多餘檔案。
   * 引擎預設尋找 `data.xp3`；若資料夾內使用非標準主封包名稱，插件會在記憶體層動態完成路徑映射，無需修改或重新命名實體檔案。
3. **安全虛擬觸控派發（`CCEAGLView` + `UITouch` 座標攔截）**：
   * 偵測到 OpenGL 畫布（`CCEAGLView`）完成橫屏旋轉（`width > height`）並渲染穩定後，向畫布派發一次虛擬點擊事件，並透過攔截 `[UITouch locationInView:]` 回傳左側「啟動」按鈕的固定相對比例座標，兼容所有 iPhone 螢幕解析度且避開私有 API 閃退風險。

---

## 三、 安裝與配置步驟

### 1. 取得 `XP3Launcher.dylib`
前往本儲存庫的 **Releases** 頁面，直接下載最新編譯好的 `XP3Launcher.dylib`。

### 2. 放入 LiveContainer Tweak 資料夾
1. 打開 iOS「檔案」App，進入 `LiveContainer/Tweaks/` 目錄。
2. 建立專用資料夾（建議命名為 **`XP3Player`**），將 **`XP3Launcher.dylib`** 放入其中：
   ```text
   LiveContainer/Tweaks/XP3Player/XP3Launcher.dylib
   ```
3. 開啟 LiveContainer，長按 **XP3Player** 圖示 ➔ **Settings** ➔ **Tweak Folder**，指定為 **`XP3Player`**。

### 3. 準備遊戲目錄結構
將遊戲資料夾放入 XP3Player 沙盒的 `Documents` 根目錄下：
```text
XP3Player/Documents/
├── ef - the first tale/
│   ├── 运行游戏.xp3
│   └── ...
└── ef - the latter tale/
    ├── data.xp3
    └── ...
```

### 4. 可選外部配置 (`xp3launcher.txt`)
插件內建通用預設值（預設座標針對 **iPhone** 螢幕比例校準），**無特殊需求無需建立此檔案**。若有以下調整需求，可直接將範本 **`xp3launcher.txt`** 放入 `XP3Player/Documents/` 根目錄下修改：

```ini
# 點擊相對比例座標 (0.0 ~ 1.0)，預設對應 iPhone 橫屏左側「啟動」按鈕
tap_x=0.105
tap_y=0.432

# 橫屏畫布就緒後的點擊延遲（秒），範圍 0.1 ~ 10.0
delay=0.7

# 自訂主封包辨識清單（以空格分隔多個檔名）
boot=data.xp3 运行游戏.xp3

# 偵錯日誌開關（0 = 關閉，1 = 開啟並輸出至 Documents/xp3_debug.log）
debug=0
```

#### 常見裝置螢幕比例與建議座標參考 (`tap_x`, `tap_y`)
由於 XP3Player 左側選單欄寬度在橫屏下為固定像素，不同螢幕長寬比的裝置會影響按鈕的水平相對比例（`tap_x`），可參考下表設定：

| 裝置類型 | 螢幕長寬比 | 建議 `tap_x` | 建議 `tap_y` | 說明 |
| :--- | :---: | :---: | :---: | :--- |
| **iPhone（劉海 / 動態島全螢幕機型）** | 約 19.5:9 | `0.105` *(預設)* | `0.432` *(預設)* | 無需建立配置檔即可直接精準點擊 |
| **iPhone（實體 Home 鍵機型，如 SE）** | 16:9 | `0.125` | `0.432` | 橫屏較短，左側選單相對比例略寬 |
| **iPad mini（第 6 / 7 代）** | 約 3:2 (1.52:1) | `0.145` | `0.435` | 需建立 `xp3launcher.txt` 調整比例 |
| **iPad Air / iPad Pro（11 吋 / 13 吋）** | 約 4:3 (1.33–1.43:1) | `0.160` | `0.435` | 需建立 `xp3launcher.txt` 調整比例 |

> **微調技巧**：若 iPad 機型因解析度差異仍有微小偏差，可先在配置檔加入 `debug=1` 啟動一次，查看 `Documents/xp3_debug.log` 中記錄的畫布寬高（`CCEAGLView landscape ready`）與實際點擊像素座標來進行微調。

#### 其他適用調整場景：
* **較舊機型或大型封包載入較慢（調整 `delay`）**：若橫屏切換後尚未渲染出按鈕就觸發點擊，可適度調高延遲秒數（例如改為 `1.0` 或 `1.2`）。
* **非標準主封包名稱（調整 `boot`）**：若漢化版或特定遊戲的主封包名稱不是 `data.xp3` 或 `运行游戏.xp3`（例如 `patch3.xp3`），可將該檔名加入清單（以空格分隔），無需手動改名即可直接啟動。
* **異常排查（開啟 `debug`）**：將 `debug=1` 設為開啟後，會在 `Documents/xp3_debug.log` 記錄配置載入數值、點擊座標與封包重定向路徑，方便排查問題。

---

## 四、 URL 協議格式與轉發規範

### 1. 插件內部喚起協議
```text
xp3player://launch?game=<URL編碼後的資料夾名稱>
```
* **原始網址範例**（目標資料夾為 `ef - the first tale`）：
  ```text
  xp3player://launch?game=ef%20-%20the%20first%20tale
  ```

### 2. LiveContainer 外部轉發格式
從外部（捷徑、瀏覽器或啟動器）喚起時，需將上述 `xp3player://...` 完整網址進行 **Base64 編碼（無換行）**，帶入 `livecontainer://` 的 `open-url` 參數中：

```text
livecontainer://livecontainer-launch?bundle-name=tvp.XP3Player.free.app&container-folder-name=<你的容器UUID>&open-url=<內部網址的Base64編碼>
```
> **如何取得 `<你的容器UUID>`**：打開 **LiveContainer** ➔ 長按 **XP3Player** ➔ **Settings** ➔ 點擊複製 **Container Folder Name**（或至「檔案」App 查看 `LiveContainer/Data/Application/` 下的資料夾名稱）。

---

## 五、 外部啟動整合教學（iOS 捷徑 / 本地網頁）

### 方式一：iOS 捷徑（Shortcuts）主畫面一鍵啟動
透過 iOS 內建「捷徑」App，無需手動進行網站 Base64 轉碼，即可為每款遊戲建立主畫面獨立封面捷徑：

```text
┌───────────────────────────────────────────────────────────┐
│ 1. [文字]                                                 │
│    ef - the first tale                                    │
│    （輸入 Documents 內的遊戲資料夾完整名稱）              │
├───────────────────────────────────────────────────────────┤
│ 2. [URL 編碼]                                             │
│    將 [文字] 進行編碼                                     │
├───────────────────────────────────────────────────────────┤
│ 3. [文字]                                                 │
│    xp3player://launch?game=[URL 編碼後的文字]             │
├───────────────────────────────────────────────────────────┤
│ 4. [Base64 編碼]                                          │
│    將 [文字] 以 Base64 編碼                               │
│    ⚠️ 點開「顯示更多」➔ 換行符號：務必設為 [無]           │
├───────────────────────────────────────────────────────────┤
│ 5. [URL]                                                  │
│    livecontainer://livecontainer-launch?bundle-name=      │
│    tvp.XP3Player.free.app&container-folder-name=          │
│    <你的容器UUID>&open-url=[Base64 編碼]                  │
├───────────────────────────────────────────────────────────┤
│ 6. [打開 URL]                                             │
│    打開 [URL]                                             │
└───────────────────────────────────────────────────────────┘
```

> **重要提醒**：第 **4 步（Base64 編碼）** 一定要展開選項並將「換行符號」改為 **無（None）**，否則當遊戲資料夾名稱較長時，iOS 預設每 76 字元插入換行會導致最終網址失效。

* **加入主畫面**：點擊捷徑底部中間的 **分享圖示（或資訊 `ⓘ`）** ➔ **加入主畫面**，輸入遊戲名稱並從相簿選取封面圖即可完成。

### 方式二：本地網頁（HTML）啟動器呼叫範例
若您使用本地 HTML 遊戲目錄（例如搭配 WebDAV 伺服器或 Vnite 網頁版），可直接使用以下 JavaScript 範本自動處理中文 / 特殊字元編碼與 Base64 轉換：

```html
<!DOCTYPE html>
<html lang="zh-Hant">
<head>
  <meta charset="UTF-8">
  <title>XP3 網頁啟動器</title>
</head>
<body>
  <button onclick="launchXP3('ef - the first tale')">啟動：ef - the first tale</button>

  <script>
    function launchXP3(folderName) {
      const containerUUID = 'XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX'; // 替換為你的容器 UUID
      const bundleName = 'tvp.XP3Player.free.app';

      // 1. 組合內部喚起網址並對資料夾名稱進行 URL 編碼
      const internalUrl = `xp3player://launch?game=${encodeURIComponent(folderName)}`;

      // 2. 支援中文與 UTF-8 字元的標準 Base64 編碼（無換行）
      const bytes = new TextEncoder().encode(internalUrl);
      const binString = Array.from(bytes, (b) => String.fromCodePoint(b)).join('');
      const base64Url = btoa(binString);

      // 3. 跳轉至 LiveContainer 啟動遊戲
      const lcUrl = `livecontainer://livecontainer-launch?bundle-name=${encodeURIComponent(bundleName)}&container-folder-name=${encodeURIComponent(containerUUID)}&open-url=${encodeURIComponent(base64Url)}`;
      window.location.href = lcUrl;
    }
  </script>
</body>
</html>
```

---

## 六、 常見問題 (FAQ)

* **Q：透過 `livecontainer://` 啟動時只打開了 XP3Player，卻沒有跳轉到指定遊戲？**
  * 舊版 LiveContainer 存在無法正確轉發 `open-url` 參數給客體 App 的問題。請務必將 LiveContainer 更新至最新的 **Nightly 版本（`3.8.15` 或更高版本）** 即可正常接收參數並自動啟動。
* **Q：如何針對 iPad 自訂點擊位置、調整延遲時間或兼容 `patch3.xp3` 等非標準封包名稱？**
  * 請參考上方 **「三、安裝與配置步驟 4（可選外部配置 `xp3launcher.txt`）」** 建立配置檔進行覆蓋，無需重新編譯插件。
* **Q：原本在 `Documents/savedata/` 的舊存檔怎麼辦？**
  * 啟用插件後，存檔會讀取並寫入至 `Documents/<遊戲資料夾>/savedata/`。只需將舊 `savedata` 內的檔案搬移進對應的遊戲資料夾即可繼承進度。
* **Q：需要手動修改 XP3Player 的 `Info.plist` 註冊 URL Scheme 嗎？**
  * 在 LiveContainer 環境下透過 `open-url` 參數轉發啟動時，**無需註冊系統級 URL Scheme** 即可正常運作；唯有將 XP3Player 獨立簽名安裝於主畫面且希望直接呼叫 `xp3player://` 時，才需在 `Info.plist` 中宣告 `CFBundleURLSchemes`。

---

## 七、 致謝與相關專案 (Related Projects)

本專案的設計與使用生態受惠於以下優秀的開源工具與 iOS 模擬器社群專案：

* [Kirikiroid2](https://github.com/zeas2/Kirikiroid2) — 跨平台吉里吉里（KiriKiri）引擎開源實作（XP3Player 底層核心）。
* [LiveContainer](https://github.com/LiveContainer/LiveContainer) — 無需越獄即可在單一容器中動態載入與執行多個 iOS 應用程式與 `.dylib` 插件。
* [SideStore](https://github.com/SideStore/SideStore) — 專為 iOS 打造的免電腦自簽名側載工具。
* [StikDebug](https://github.com/StikDebug/StikDebug) — 支援 iOS 裝置本機端一鍵啟用 JIT 編譯的輕量級除錯工具。
* [Vnite](https://github.com/ximu3/vnite) — 現代化視覺小說與遊戲管理啟動器，支援自訂啟動腳本與外部 URL 喚起。
* [Manic EMU](https://github.com/Manic-EMU/ManicEMU) — 支援多平台主機與掌機的 iOS 全能復古遊戲模擬器。
* [ARMSX2](https://github.com/ARMSX2/ARMSX2) — 專為 ARM64 平台打造的原生 JIT PlayStation 2 模擬器。
