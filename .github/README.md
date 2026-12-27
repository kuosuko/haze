# Haze

[繁體中文](README.zh-TW.md)

**A dictation keyboard with one button.** Tap, talk, tap again, and the words are typed into whatever app you are in. Signing in to ChatGPT is the only setup.

<img src="../docs/images/haze-keyboard-en.png" width="720" alt="The Haze keyboard: ready, and while recording with a live draft on top">

> [!WARNING]
> **Unofficial.** Haze is a personal project. It is not made, endorsed or supported by OpenAI or Apple. "ChatGPT" and "OpenAI" are OpenAI's trademarks.
>
> It signs in the way OpenAI's open-source [Codex CLI](https://github.com/openai/codex) does and talks to the same private endpoints. They are undocumented and can stop working any day, and using them this way may go against [OpenAI's terms](https://openai.com/policies/terms-of-use/). Use your own account, at your own risk.

## What it does

- **Types what you say**, in the language you speak. Chinese always comes out in Traditional characters, unless the phone itself is set to Simplified. A draft from Apple's on-device transcriber shows while you talk; ChatGPT's version is what gets typed.
- **Sends nothing when nobody speaks.**
- **Tidies on request.** Filler words out and punctuation in, for the last sentence or always, and back to the original with one tap.
- **Translates** into 14 languages.
- **Speaks 13 itself**: English, Traditional and Simplified Chinese, Japanese, Korean, Vietnamese, Indonesian, Thai, Spanish, French, German, Italian and Portuguese. Machine-translated, apart from Traditional Chinese; corrections welcome.
- **Shows how much of your ChatGPT plan is left.** It is shared with your use of Codex.

## Where your words go

- A recording goes to OpenAI when you finish it. The draft never leaves the phone.
- The sign-in is in the phone's keychain, shared only between the app and its keyboard. Your password is typed on OpenAI's own page; Haze never sees it.
- There is no server of ours, no analytics and no account with us.

The keyboard needs **Allow Full Access** for the network, the microphone and the sign-in.

## Build

Needs Xcode 27, [XcodeGen](https://github.com/yonaskolb/XcodeGen) and an iPhone with iOS 26 or later. From the top of the repository:

```sh
cp Config/Local.example.xcconfig Config/Local.xcconfig   # your team ID and bundle prefix
xcodegen generate
open StickDictation.xcodeproj
```

Run the `Pill` scheme. If OpenAI's page won't take the code, turn on device code login in ChatGPT's security settings first.

## Layout

| Folder | What it is |
|---|---|
| `Pill/App/` | The welcome and the home page |
| `Pill/Keyboard/` | The keyboard |
| `Pill/Guide/` | The way through Settings, in the Dynamic Island |
| `Pill/Shared/` | The clouds, the live draft and the usage text |
| `Pill/Words/` | The text, in 13 languages |
| `Pill/Icon/` | Draws the icon and the character |

The microphone, transcription and sign-in code is shared with Stick, in `Keyboard/`, `KeyboardShared/` and `iOS/Dictation/`.

## Stick

Haze grew out of [M5Stick Dictation](../README.md), which records with an M5Stack StickS3 and brings its own typing keyboard. It lives in this repository too.

## License

MIT, see [LICENSE](../LICENSE). Third-party code is listed in [NOTICE.md](../Keyboard/Dictus/NOTICE.md).
