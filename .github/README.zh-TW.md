# Haze

[English](README.md)

**一顆按鈕的語音輸入鍵盤。** 按一下，說話，再按一下，文字直接打進目前的 App。唯一的設定是登入 ChatGPT。

<img src="../docs/images/haze-keyboard.png" width="720" alt="Haze 鍵盤：待命，以及錄音中上方顯示草稿">

> [!WARNING]
> **非官方專案。** Haze 是個人作品，並非由 OpenAI 或 Apple 製作、認可或支援。「ChatGPT」「OpenAI」為 OpenAI 的商標。
>
> 登入方式與 OpenAI 開源的 [Codex CLI](https://github.com/openai/codex) 相同，使用同一組未公開說明的介面，隨時可能失效；這樣使用也可能違反 [OpenAI 的使用條款](https://openai.com/policies/terms-of-use/)。請使用自己的帳號，風險自負。

## 功能

- **說話變文字**：輸出你說的語言。中文一律輸出繁體，除非手機本身設為簡體中文。說話時顯示 Apple 在手機上辨識的草稿，最後打進去的是 ChatGPT 的版本。
- **沒人說話，不送出。**
- **整理文字**：去掉贅字、補上標點。可以只整理上一句，也可以每次自動整理，按一下改回原文。
- **翻譯**：14 種語言。
- **介面**：13 種語言。繁體中文以外由 AI 翻譯，歡迎指正。
- **ChatGPT 剩餘額度**：與 Codex 的用量共用。

## 你的聲音去了哪裡

- 按下完成後，錄音才會傳到 OpenAI。草稿只在手機上產生。
- 登入資料存在手機的鑰匙圈，只有 Haze App 和鍵盤讀得到。密碼在 OpenAI 的網頁輸入，Haze 看不到。
- 沒有自己的伺服器，不收集使用資料。

鍵盤需要「允許完整取用」，才能使用網路、麥克風與登入資料。

## 自行編譯

需要 Xcode 27、[XcodeGen](https://github.com/yonaskolb/XcodeGen)，以及 iOS 26 以上的 iPhone。在專案最上層執行：

```sh
cp Config/Local.example.xcconfig Config/Local.xcconfig   # 填入自己的 Team ID 與識別碼開頭
xcodegen generate
open StickDictation.xcodeproj
```

選擇 `Pill` scheme 執行。OpenAI 的網頁不接受代碼時，先到 ChatGPT 的安全性設定開啟裝置代碼登入。

## Stick

Haze 是從 [M5Stick Dictation](../README.zh-TW.md) 發展出來的，那是用 M5Stack StickS3 錄音、另有打字鍵盤的版本，程式碼也在這個專案裡。

## 授權

MIT，見 [LICENSE](../LICENSE)。第三方程式碼列在 [NOTICE.md](../Keyboard/Dictus/NOTICE.md)。
