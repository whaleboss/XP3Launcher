# XP3Launcher

**繁體中文** | [English](README_EN.md)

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
插件內建通用預設值，若無特殊需求可跳過此步。如需自訂點擊位置、延遲時間或兼容非標準主封包名稱，可在 `XP3Player/Documents/` 根目錄下手動建立純文字檔 **`xp3launcher.txt`**：

```ini
# 點擊相對比例座標 (0.0 ~ 1.0)，預設對應橫屏左側「啟動」按鈕
tap_x=0.105
tap_y=0.432

# 橫屏畫布就緒後的點擊延遲（秒），範圍 0.1 ~ 10.0
delay=0.7

# 自訂主封包辨識清單（以空格分隔多個檔名）
boot=data.xp3 运行游戏.xp3
```

---

## 四、 URL 參數格式與啟動範例

### 1. 內部喚起格式
```text
xp3player://launch?game=<URL編碼後的資料夾名稱>
```
* **範例**（目標資料夾為 `ef - the first tale`）：
  ```text
  xp3player://launch?game=ef%20-%20the%20first%20tale
  ```

### 2. 搭配 LiveContainer 外部喚起（iOS 捷徑 / 瀏覽器）
將上述 `xp3player://...` 網址進行 **Base64 編碼（無換行）**，帶入 `open-url` 參數中：

```text
livecontainer://livecontainer-launch?bundle-name=tvp.XP3Player.free.app&container-folder-name=<你的容器UUID>&open-url=<Base64編碼字串>
```
* **實際範例（啟動 `ef - the first tale`）**：
  ```text
  livecontainer://livecontainer-launch?bundle-name=tvp.XP3Player.free.app&container-folder-name=XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX&open-url=eHAzcGxheWVyOi8vbGF1bmNoP2dhbWU9ZWYlMjAtJTIwdGhlJTIwZmlyc3QlMjB0YWxl
  ```

---

## 五、 常見問題 (FAQ)

* **Q：透過 `livecontainer://` 啟動時只打開了 XP3Player，卻沒有跳轉到指定遊戲？**
  * 舊版 LiveContainer 存在無法正確轉發 `open-url` 參數給客體 App 的問題。請務必將 LiveContainer 更新至最新的 **Nightly 版本（`3.8.15` 或更高版本）** 即可正常接收參數並自動啟動。
* **Q：如何自訂點擊位置、延遲時間或兼容 `patch3.xp3` 等非標準封包名稱？**
  * 請參考上方 **「三、安裝與配置步驟 4（可選外部配置 `xp3launcher.txt`）」** 建立配置檔進行覆蓋，無需重新編譯插件。
* **Q：原本在 `Documents/savedata/` 的舊存檔怎麼辦？**
  * 啟用插件後，存檔會讀取並寫入至 `Documents/<遊戲資料夾>/savedata/`。只需將舊 `savedata` 內的檔案搬移進對應的遊戲資料夾即可繼承進度。
* **Q：需要手動修改 XP3Player 的 `Info.plist` 註冊 URL Scheme 嗎？**
  * 在 LiveContainer 環境下透過 `open-url` 參數轉發啟動時，**無需註冊系統級 URL Scheme** 即可正常運作；唯有將 XP3Player 獨立簽名安裝於主畫面且希望直接呼叫 `xp3player://` 時，才需在 `Info.plist` 中宣告 `CFBundleURLSchemes`。

---

## 六、 致謝與相關專案 (Related Projects)

本專案的設計與使用生態受惠於以下優秀的開源工具與 iOS 模擬器社群專案：

* [Kirikiroid2](https://github.com/zeas2/Kirikiroid2) — 跨平台吉里吉里（KiriKiri）引擎開源實作（XP3Player 底層核心）。
* [LiveContainer](https://github.com/LiveContainer/LiveContainer) — 無需越獄即可在單一容器中動態載入與執行多個 iOS 應用程式與 `.dylib` 插件。
* [SideStore](https://github.com/SideStore/SideStore) — 專為 iOS 打造的免電腦自簽名側載工具。
* [StikDebug](https://github.com/StikDebug/StikDebug) — 支援 iOS 裝置本機端一鍵啟用 JIT 編譯的輕量級除錯工具。
* [Vnite](https://github.com/ximu3/vnite) — 現代化視覺小說與遊戲管理啟動器，支援自訂啟動腳本與外部 URL 喚起。
* [Manic EMU](https://github.com/Manic-EMU/ManicEMU) — 支援多平台主機與掌機的 iOS 全能復古遊戲模擬器。
* [ARMSX2](https://github.com/ARMSX2/ARMSX2) — 專為 ARM64 平台打造的原生 JIT PlayStation 2 模擬器。

