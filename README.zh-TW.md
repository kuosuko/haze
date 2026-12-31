<div align="center">

<img src="docs/images/haze-banner.png" width="840" alt="Haze。你說，我打字。">

**一顆按鈕的 iPhone 語音輸入鍵盤。** 按一下，說話，再按一下，文字直接打進目前的 App。<br>
使用你現有的 ChatGPT 帳號，沒有帳號則用 Apple 聽寫，或接上自己的語音轉文字服務。不需 API key，不另外收費。

[![授權：MIT](https://img.shields.io/badge/license-MIT-8fb4de?style=flat-square)](LICENSE)
[![iOS 26+](https://img.shields.io/badge/iOS-26%2B-14263d?style=flat-square&logo=apple&logoColor=white)](#自行編譯)
[![Swift 6](https://img.shields.io/badge/Swift-6-f05138?style=flat-square&logo=swift&logoColor=white)](#專案結構)
[![13 種語言](https://img.shields.io/badge/%E4%BB%8B%E9%9D%A2-13%20%E7%A8%AE%E8%AA%9E%E8%A8%80-8fb4de?style=flat-square)](#常見問題)
[![非官方](https://img.shields.io/badge/OpenAI-%E9%9D%9E%E5%AE%98%E6%96%B9-999999?style=flat-square)](#已知問題)

[English](README.md) · [繁體中文](README.zh-TW.md)

<img src="docs/images/haze-demo.gif" width="430" alt="示範：按一下雲，說一句話，上方顯示草稿，文字打進聊天室，再按一下整理，送出">

<sub>由 App 的程式碼直接繪製，內容為示範句。</sub>

</div>

> [!WARNING]
> **非官方專案。** Haze 是個人作品，並非由 OpenAI 或 Apple 製作、認可或支援。「ChatGPT」「OpenAI」為 OpenAI 的商標。
>
> ChatGPT 可以不登入。登入方式與 OpenAI 開源的 [Codex CLI](https://github.com/openai/codex) 相同，使用同一組未公開說明的介面，隨時可能失效；這樣使用也可能違反 [OpenAI 的使用條款](https://openai.com/policies/terms-of-use/)。請使用自己的帳號，風險自負。

## 目前狀態

| 項目 | 狀態 |
|---|---|
| **用 ChatGPT 聽寫** | 可以使用。在一支 iPhone Duo（iOS 27）上用過 |
| **用 Apple 聽寫，不登入** | 可以使用。在 iPhone 上用過 |
| **用自訂端點聽寫** | 已完成。只在模擬器與測試伺服器上試過 |
| **整理與翻譯** | 兩種方式都已完成。譯文尚未經母語者檢查 |
| **13 種介面語言** | 已完成。繁體中文以外由 AI 翻譯 |
| **下載** | 尚未提供，需用 Xcode [自行編譯](#自行編譯) |

## 為什麼做 Haze

一句話夾雜中英文時，iPhone 內建的聽寫常聽錯；好用的語音輸入 App 要訂閱，或要自備 API key。ChatGPT 聽得準，很多人也早有帳號。Haze 把它放進只有一顆按鈕的鍵盤，全家人都能用。

## 功能

| 功能 | 說明 |
|---|---|
| **說話變文字** | 輸出你說的語言。說話時顯示 Apple 在手機上辨識的草稿，最後打進去的是 ChatGPT 的版本 |
| **沒有帳號也能用** | 沒登入時由 Apple 在手機上轉成文字，錄音不離開手機。這時整理與翻譯需要支援 Apple Intelligence 的 iPhone |
| **自訂端點** | 可以改用自己的伺服器，或任何與 OpenAI 相容的語音轉文字服務。見[自訂端點](#自訂端點) |
| **整理文字** | 去掉贅字、補上標點。可以只整理上一句，也可以每句自動整理。再按一下，改回原文 |
| **翻譯** | 說一種語言，打出另一種，共 14 種可選 |
| **換語氣** | 正式、文言文、中二病，或自己的。跟 Haze 說想要什麼樣子，它會寫好做法，先用那個語氣說一句給你聽，滿意再存。可以和翻譯一起用 |
| **沒人說話，不送出** | 沒聽到說話的錄音不會上傳 |
| **錄音不遺失** | 中斷或傳送失敗的錄音留在手機上，可以再試一次 |
| **一律繁體** | 中文自動輸出繁體，沒有開關。手機本身設為簡體中文，或使用自訂端點時除外 |
| **剩餘額度** | 顯示 ChatGPT 方案還剩多少、何時恢復。與 Codex 的用量共用 |

<img src="docs/images/haze-states.png" width="840" alt="鍵盤的三種狀態：改成中二病的語氣、同時選了語氣和語言、深色模式">

## 開箱影片

https://github.com/user-attachments/assets/ec5cb9f0-a799-40b0-acd8-533d39315b9c

這段示範沒有登入 ChatGPT。

## 開始使用

App Store 沒有上架。先用 Xcode [自行編譯](#自行編譯)，打開 Haze，接著照畫面完成設定：

<img src="docs/images/haze-setup.png" width="840" alt="四個設定頁面：麥克風、加入鍵盤、登入 ChatGPT、試說一句">

1. **麥克風**：允許後說句話，雲會隨聲音升高。
2. **鍵盤**：在「設定」打開 Haze 和「允許完整取用」，動態島會顯示步驟。
3. **ChatGPT**：在 OpenAI 的網頁登入，完成後自動回到 Haze。也可以略過，改用 Apple 聽寫。
4. **換你說**：按住 🌐 選 Haze，按一下雲，開始說話。

網頁登入不了時，關掉它，Haze 會改給你一組代碼。用代碼登入，要先到 ChatGPT 的安全性設定開啟裝置代碼登入。

## 自訂端點

點首頁的雲打開設定，在「語音轉文字」加入端點：

| 欄位 | 內容 |
|---|---|
| **網址** | 到 `/v1` 為止，例如 `https://api.groq.com/openai/v1` 或 `http://192.168.1.10:8080/v1` |
| **API key** | 不需要就留空。存在手機的鑰匙圈 |
| **模型** | 留空時使用 `whisper-1` |

- 伺服器須支援 OpenAI 的 `POST /v1/audio/transcriptions`：以 multipart 接收 `file`（16 kHz 單聲道 WAV）、`model`、`response_format=json`、`temperature`，回傳 `{"text": "…"}`。
- 「測試連線」會送出一秒的靜音，確認網址、key 和模型可用。
- 區域網路內可以用 `http`，其他網址須使用 `https`。
- 文字照伺服器傳回的內容輸入，不轉成繁體。
- 開啟後，所有錄音都送到這個端點，失敗時不會改送 ChatGPT。整理、翻譯和換語氣仍由 ChatGPT 或 Apple 智慧處理。

## 運作方式

```mermaid
flowchart LR
    mic["鍵盤的麥克風"] --> draft["Apple 語音辨識<br/>手機上的即時草稿"]
    mic --> check{"有人說話？"}
    draft --> check
    check -- "沒有" --> drop["不送出"]
    check -- "有，已設自訂端點" --> own["自訂端點<br/>轉成文字"]
    check -- "有，已登入" --> gpt["ChatGPT<br/>轉成文字"]
    check -- "有，沒登入" --> apple["Apple 語音辨識<br/>在手機上轉成文字"]
    apple --> tidy
    own --> tidy
    gpt --> tidy["整理、翻譯或換語氣<br/>（可選）"]
    tidy --> field["目前的文字欄位"]
```

- **鍵盤直接錄音**，不必跳到 App 再跳回來。
- **兩邊一起聽**：Apple 的辨識即時，且只在手機上執行，負責顯示草稿、判斷有沒有人說話；ChatGPT 較準確，登入後由它負責最後的文字。
- **上傳前剪掉頭尾的靜音**，單次錄音最長 5 分鐘。
- **整理與翻譯**使用 Codex 提供的最小模型。結果偏離原意時，保留原文。

## 你的聲音去了哪裡

- **錄音**：登入 ChatGPT 時，按下「完成」後從手機直接傳到 OpenAI。沒登入時，錄音不離開手機。使用自訂端點時，錄音只傳到你填的網址。即時草稿一律只留在手機上。
- **密碼**：在 OpenAI 的網頁輸入，Haze 看不到。
- **登入資料**：存在手機的鑰匙圈，只有 Haze App 和鍵盤讀得到。
- **沒有第三方**：沒有自己的伺服器，不收集使用資料，不需註冊。

## 常見問題

**一定要有 ChatGPT 嗎？** 不用。沒登入時由 Apple 在手機上聽寫，以手機設定的語言為準。ChatGPT 聽得更準，尤其是一句話夾雜兩種語言時。

**需要 ChatGPT Plus 嗎？** 不用，免費帳號就可以，我自己用的也是免費的。要留意的是改寫的額度（整理、翻譯、換語氣都算），免費帳號每 30 天才恢復一次。

**為什麼要「允許完整取用」？** 不開啟的話，iOS 不讓鍵盤使用網路、麥克風和鑰匙圈，無法聽寫。鍵盤只會送出你錄下的話。

**可以說哪些語言？** ChatGPT 會自行判斷，一句話夾雜兩種語言也可以。即時草稿依手機的語言設定，Apple 的語音辨識支援時才會顯示。

**介面有哪些語言？** 繁體中文、簡體中文、英文、日文、韓文、越南文、印尼文、泰文、西班牙文、法文、德文、義大利文、葡萄牙文。繁體中文以外由 AI 翻譯，歡迎指正。

**可以打字嗎？** 不行，只有空格、刪除和換行。按住 🌐 可切回平常的鍵盤。

**會上架 App Store 嗎？** 沒有計畫。Apple 要求鍵盤不開「允許完整取用」也能使用，App 使用的服務也須取得授權。

## 已知問題

- 只在一支 iPhone 上用過：iPhone Duo，iOS 27。最低支援版本設為 iOS 26，尚未試過。
- iPhone Duo 內側螢幕的版面只在 Mac 上繪製檢查過，尚未在手機上確認。
- Apple 聽寫常把「回」寫成「迴」，Haze 目前不會修正。
- OpenAI 可能隨時更動介面。聽寫若突然全面失效，多半是這個原因。

## 自行編譯

需要 Xcode 27、[XcodeGen](https://github.com/yonaskolb/XcodeGen)、Apple 開發者帳號，以及 iOS 26 以上的 iPhone。

```sh
git clone https://github.com/kuosuko/haze.git && cd haze
cp Config/Local.example.xcconfig Config/Local.xcconfig   # 填入自己的 Team ID 與識別碼開頭
xcodegen generate
open Haze.xcodeproj
```

選擇 **Pill** scheme（Haze 開發時的名稱），在 iPhone 上執行。

## 專案結構

| 資料夾 | 內容 |
|---|---|
| `Pill/App/` | 歡迎頁與首頁 |
| `Pill/Keyboard/` | 鍵盤與麥克風 |
| `Pill/Guide/` | 動態島上的設定步驟 |
| `Pill/Shared/` | 雲、即時草稿、額度文字 |
| `Pill/Words/` | 13 種語言的介面文字 |
| `Pill/Icon/` | 圖示 |
| `KeyboardShared/` | 登入、轉文字、整理 |

## 致謝

- [Codex CLI](https://github.com/openai/codex)：登入方式參考其開源程式碼。

## 授權

MIT，見 [LICENSE](LICENSE)。ChatGPT 標誌屬於 OpenAI，不在此授權範圍內。

<sub>Haze 的前身是 <a href="https://github.com/kuosuko/m5stick-dictation">M5Stick Dictation</a>。</sub>
