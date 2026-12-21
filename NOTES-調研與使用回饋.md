# 調研與使用回饋筆記

> 這個檔案是新建立的紀錄檔，沒有修改專案裡任何既有檔案（`main.swift`、`README.md` 等都維持原狀）。
> 日期：2026-12-21。網路資料來自搜尋結果摘要，**多數是第三方介紹頁與商店頁，不是開發者官方文件，功能細節未逐一驗證**。

---

## 1. 使用回饋（使用者）

- 選單列圖示一直常駐、**佔用選單列空間**，感覺不太好。
- 目前**所有設定都只能從選單列圖示進入**，沒有其他入口，所以不能直接把圖示拿掉。
- 想知道有沒有辦法改。

## 2. 目前程式的實際做法（讀 `main.swift` 得到，非網路資料）

| 項目 | 位置 | 現況 |
| --- | --- | --- |
| 選單列圖示 | `setupStatusItem()`，約第 1424 行 | 一律建立 `NSStatusItem`，沒有開關可以隱藏 |
| 所有設定項 | `menuNeedsUpdate(_:)`，約第 1431 行 | 熱角、觸發速度/範圍、動畫、Liquid Glass、背景、模糊、登入啟動、結束，全部只在這個選單裡 |
| 啟動方式 | 檔案最後，`setActivationPolicy(.accessory)` | 無 Dock 圖示、無一般視窗 |
| 重新開啟（relaunch） | 全檔搜尋 | **沒有實作** `applicationShouldHandleReopen`，所以再次點開 App 不會有任何反應 |
| Launchpad 畫面內 | `Launchpad` 控制器 | 沒有設定按鈕；設定與主畫面完全分開 |
| 設定儲存 | `UserDefaults`（`Pref` 列舉） | 設定值本身已經獨立於選單，要換入口不用動資料層 |

結論：「只能從選單列進設定」是程式的**設計選擇**，不是系統限制，可以改。

## 3. 同類 App 的設計（網路調查）

背景：macOS 26 Tahoe 把 Launchpad 換成 Spotlight 內的「App」檢視，並移除了資料夾與重新排列，所以出現一批替代品。

| App | 已查到的特色（未驗證） |
| --- | --- |
| LaunchOS | 仿原生 Launchpad、可調圖示格數、可自訂的設定面板、熱角、手勢、F4 與快捷鍵、隱藏 App、透明度 |
| AppHub | 免費；觸控板手勢、格線自訂、熱角、深色模式、隱藏 App、鍵盤操作、透明度 |
| LaunchNext | 免費、開源、需 macOS 26；設定齒輪內可「匯入 Launchpad」版面；熱角；實驗性的四/五指手勢；全螢幕與精簡兩種顯示模式各自有設定；可選擇全螢幕時隱藏選單列；拖到 Dock（限特定模式） |
| Launchie | 免費增值；全螢幕格狀、拖放、可匯入版面、傳統/Liquid Glass 兩種外觀；有快捷鍵錄製；**有「隱藏選單列圖示」設定，App 仍在背景執行，快捷鍵、熱角、從 Dock 啟動照常運作** |
| AppGrid | 核心免費，Pro 版有熱角、多選操作、AI 輔助排列 |
| LaunchDeck / LaunchMe | 付費或免費增值，強調鍵盤快速進入、自訂版面、桌布 |

可以歸納出的共通設計：

1. **匯入原本 Launchpad 版面**是常見賣點。
2. **多種觸發方式並存**（快捷鍵、熱角、手勢、Dock），選單列圖示只是其中一種。
3. **設定有獨立面板**（齒輪或設定視窗），不是只靠選單。
4. 至少有一個同類 App（Launchie）提供「隱藏選單列圖示」。

Raycast、Alfred 屬於鍵盤式啟動器，沒有格狀畫面，不是直接對手。

## 4. 「選單列圖示佔位置」可以怎麼改（建議方案，尚未實作）

這些都需要修改 `main.swift`，**目前依指示沒有動它**。

### 方案 A：加「顯示選單列圖示」開關（建議）
- 新增 `Pref.showMenuBar`，預設為開。
- `statusItem.isVisible` 依設定切換。
- 關掉之後，快捷鍵 ⌃⌥Space 與熱角仍可呼叫 Launchpad，所以日常使用不受影響。
- **前提：必須先有「回到設定」的路**，否則會把自己鎖在外面（見方案 B、C）。

### 方案 B：從 Launchpad 畫面內進設定
- 在全螢幕畫面角落放一個齒輪，或在空白處按右鍵出現設定。
- 這樣設定入口變成「已經會用的那個畫面」，不再依賴選單列。
- 缺點：要改 SwiftUI/AppKit 兩邊的畫面程式，工作量最大。

### 方案 C：再次開啟 App 時顯示設定（安全網）
- 實作 `applicationShouldHandleReopen`：已在執行時，從 Finder / Spotlight 再點一次 App，就彈出設定或暫時恢復選單列圖示。
- 注意：搜尋到的資料指出 Apple 開發者論壇有人回報這個方法在某些情況下沒被呼叫，另一個 App（Loop）的使用者也遇過「隱藏圖示後從 Spotlight 再開不出設定」的問題。**必須在你的 macOS 版本上實測**，不能只靠它。
- 另有資料指出：沒有 Dock 圖示的 App 開設定視窗時，視窗可能無法成為作用中視窗；常見做法是開設定時暫時切換為 `.regular`，關閉後再切回 `.accessory`。

### 方案 D：獨立設定視窗
- 把現在選單裡那一長串改成一個設定視窗（SwiftUI），選單只留「顯示 Launchpad / 設定… / 結束」。
- 選單變短，也順便解決選單過長的問題。

### 方案 E：不改程式的替代做法
- 用系統的選單列管理方式或第三方選單列整理工具把圖示收起來。我沒有查證這些在你的 macOS 版本上的實際表現，僅列為想法。

### 建議的組合
**A + C 為最小可行**（開關 + 再次開啟時顯示設定）；之後有餘力再做 **D**，最後才考慮 **B**。

## 5. 風險與待驗證

- 隱藏圖示後的「找回設定」流程，要實際在 macOS 14 與 26 各測一次。
- 隱藏圖示後，使用者可能忘記怎麼進設定；README 與選單裡需要寫明「再開一次 App 即可」。
- 關掉選單列圖示也會失去「結束」入口，需要另外提供結束方式（例如設定視窗內的結束按鈕）。
- 本筆記的網路資料未經開發者官方頁面核對。

## 6. 資料來源

- [LaunchOS 替代品列表（AlternativeTo）](https://alternativeto.net/software/launchos/)
- [LaunchNext README](https://raw.githubusercontent.com/RoversX/LaunchNext/main/README.md)
- [Launchie（App Store）](https://apps.apple.com/us/app/id6752657468)
- [AppGrid Launcher 替代品（AlternativeTo）](https://alternativeto.net/software/appgrid-launcher/)
- [7 Launchpad alternatives for Mac on macOS Tahoe 26（iDownloadBlog）](https://www.idownloadblog.com/2025/11/25/launchpad-alternatives-for-mac/)
- [Launchpad macOS Tahoe 26 alternative（9to5Mac）](https://9to5mac.com/2025/09/15/launchpad-macos-tahoe-26-alternative/)
- [Showing settings from macOS menu bar items（steipete.me）](https://steipete.me/posts/2025/showing-settings-from-macos-menu-bar-items/)
- [Loop 的相關議題：隱藏圖示後無法開設定](https://git.tdem.in/MrKai77/Loop/issues/345)
- [SaneBar 更新紀錄（再次開啟即可進設定）](https://raw.githubusercontent.com/sane-apps/SaneBar/main/CHANGELOG.md)
