<div align="center">

<img src="docs/images/haze-banner-en.png" width="840" alt="Haze. You talk, I type.">

**A dictation keyboard for iPhone with one button.** Tap, talk, tap again: the words are in whatever app you are using.<br>
It runs on the ChatGPT account you already have, on Apple's dictation without one, or on a speech-to-text server of your choice. No API key needed, no subscription of its own.

[![License: MIT](https://img.shields.io/badge/license-MIT-8fb4de?style=flat-square)](LICENSE)
[![iOS 26+](https://img.shields.io/badge/iOS-26%2B-14263d?style=flat-square&logo=apple&logoColor=white)](#build-it)
[![Swift 6](https://img.shields.io/badge/Swift-6-f05138?style=flat-square&logo=swift&logoColor=white)](#project-layout)
[![13 languages](https://img.shields.io/badge/interface-13%20languages-8fb4de?style=flat-square)](#faq)
[![Unofficial](https://img.shields.io/badge/OpenAI-unofficial-999999?style=flat-square)](#known-issues)

[English](README.md) · [繁體中文](README.zh-TW.md)

<img src="docs/images/haze-demo-en.gif" width="430" alt="Demo: a tap on the cloud, a spoken sentence with a live draft, the text typed into a chat, tidied with one more tap, and sent">

<sub>Drawn by the app's own code, with a sample sentence.</sub>

</div>

> [!WARNING]
> **Unofficial.** Haze is a personal project, not made, endorsed or supported by OpenAI or Apple. "ChatGPT" and "OpenAI" are OpenAI's trademarks.
>
> Signing in to ChatGPT is optional. If you do, Haze signs in the way OpenAI's open-source [Codex CLI](https://github.com/openai/codex) does and talks to the same private endpoints. They are undocumented and can stop working any day, and using them this way may go against [OpenAI's terms](https://openai.com/policies/terms-of-use/). Use your own account, at your own risk.

## Status

| Part | State |
|---|---|
| **Dictation with ChatGPT** | Works. Used on one iPhone Duo with iOS 27 |
| **Dictation with Apple, no account** | Works. Used on an iPhone |
| **Dictation with a custom endpoint** | Built. Tried only in the simulator, against a test server |
| **Tidying and translating** | Built for both ways. The translations have not been checked by native speakers |
| **Interface in 13 languages** | Done. All but Traditional Chinese translated by AI |
| **Download** | None yet. [Build it](#build-it) with Xcode |

## Why

The iPhone's own dictation often trips when a sentence mixes two languages, and the good dictation apps want a subscription or an API key. ChatGPT already hears speech very well, and many people already have an account. Haze puts it on a keyboard with a single button, simple enough for the whole family.

## What it does

| Feature | What you get |
|---|---|
| **Types what you say** | In the language you speak. A draft from Apple's on-device transcriber appears while you talk; ChatGPT's version is what gets typed |
| **Works without an account** | Not signed in, Apple's transcriber writes the text and nothing leaves the phone. Tidying and translating then need an iPhone with Apple Intelligence |
| **Custom endpoint** | Use your own server, or any speech-to-text service compatible with OpenAI's API. See [Custom endpoint](#custom-endpoint) |
| **Tidies** | Filler words out, punctuation in. One tap for the last sentence, or a style that does all of them. One more tap brings back what you said |
| **Translates** | Speak one language, type another: 14 to choose from |
| **Changes your style** | Formal, Classical Chinese, or like an anime hero with a dark power sealed inside. Tell Haze what you want to sound like; it words the instruction and shows you an example before you keep it. Works together with a translation |
| **Keeps quiet** | Nothing is sent when nobody speaks |
| **Loses nothing** | A recording that was cut off or failed to send stays on the phone, ready to try again |
| **Writes Traditional Chinese** | Always, with no switch to find, unless the phone itself is set to Simplified or you use a custom endpoint |
| **Shows what's left** | How much of your ChatGPT plan remains, and when it resets. It is shared with your use of Codex |

<img src="docs/images/haze-states-en.png" width="840" alt="Three states of the keyboard: rewriting a sentence in the Chosen One style, a style and a language chosen together, and dark mode">

## Watch it being set up

https://github.com/user-attachments/assets/ec5cb9f0-a799-40b0-acd8-533d39315b9c

This demo is without a ChatGPT account.

## Quick start

There is no App Store version. [Build it](#build-it) with Xcode, open Haze, and it walks you through the rest:

<img src="docs/images/haze-setup-en.png" width="840" alt="The four setup pages: microphone, adding the keyboard, signing in to ChatGPT, and a first try">

1. **Microphone.** Allow it, say something, and the clouds rise with your voice.
2. **Keyboard.** Turn on Haze and **Allow Full Access** in Settings. A guide in the Dynamic Island shows the way.
3. **ChatGPT.** Sign in on OpenAI's own page, which brings you back by itself. Or skip this and use Apple Dictation.
4. **Your turn.** Hold 🌐, choose Haze, tap the cloud and talk.

If OpenAI's page gets you nowhere, close it and Haze offers a code to enter instead. That way needs device code login turned on in ChatGPT's security settings.

## Custom endpoint

Tap the cloud on the home page for settings, then add the endpoint under **Speech to text**:

| Field | What goes in it |
|---|---|
| **Address** | Up to and including `/v1`, such as `https://api.groq.com/openai/v1` or `http://192.168.1.10:8080/v1` |
| **API key** | Empty if the server needs none. Kept in the phone's keychain |
| **Model** | `whisper-1` when left empty |

- The server has to speak OpenAI's `POST /v1/audio/transcriptions`: a multipart form with `file` (16 kHz mono WAV), `model`, `response_format=json` and `temperature`, answered with `{"text": "…"}`.
- **Test connection** sends one second of silence, to check the address, key and model.
- Plain `http` works on your local network. Any other address needs `https`.
- The text is typed as the server returns it. Chinese is not converted to Traditional.
- While it is switched on, every recording goes to this endpoint, and never to ChatGPT instead if it fails. Tidying, translating and styles still use ChatGPT or Apple Intelligence.

## How it works

```mermaid
flowchart LR
    mic["Microphone<br/>in the keyboard"] --> draft["Apple's transcriber<br/>live draft, on the phone"]
    mic --> check{"Any speech?"}
    draft --> check
    check -- "no" --> drop["Nothing is sent"]
    check -- "yes, custom endpoint" --> own["Your endpoint<br/>transcribes"]
    check -- "yes, signed in" --> gpt["ChatGPT<br/>transcribes"]
    check -- "yes, no account" --> apple["Apple's transcriber<br/>on the phone"]
    apple --> tidy
    own --> tidy
    gpt --> tidy["Tidy, translate or restyle<br/>(optional)"]
    tidy --> field["The text field<br/>you are in"]
```

- **The keyboard records by itself.** No jumping to the app and back.
- **Two listeners.** Apple's transcriber is instant and private, so it draws the draft and decides whether anyone spoke. ChatGPT is more accurate, so it writes the text when you are signed in.
- **Silence is cut** from both ends before anything is uploaded, and one recording lasts up to five minutes.
- **Tidying and translating** use the smallest model Codex offers. If its answer drifts from what you said, the original stays.

## Your words, and where they go

- **Recordings** go from your phone straight to OpenAI when you tap Done, if you are signed in. Without a sign-in they never leave the phone. With a custom endpoint they go only to the address you entered. The live draft always stays on the phone.
- **Your password** is typed on OpenAI's page. Haze never sees it.
- **The sign-in** is kept in the phone's keychain, shared only between the app and its keyboard.
- **No one else is involved.** No server of ours, no analytics, no account with us.

## FAQ

**Do I need ChatGPT?** No. Without it, Apple's on-device dictation does the work, in the one language your phone is set to. ChatGPT hears better, above all when languages mix.

**Do I need ChatGPT Plus?** No. A free account works, and it is what I use myself. Just mind the allowance for rewriting, which covers tidying, translating and styles: on a free account it comes back only once every 30 days.

**Why does it need Full Access?** Without it, iOS gives a keyboard no network, no microphone and no keychain, which is everything dictation needs. The keyboard only sends what you record.

**Which languages can I speak?** ChatGPT works out the language by itself, including two in one sentence. The live draft follows your phone's languages and appears where Apple's transcriber supports them.

**Which languages is the app in?** English, Traditional and Simplified Chinese, Japanese, Korean, Vietnamese, Indonesian, Thai, Spanish, French, German, Italian and Portuguese. All but Traditional Chinese were translated by AI. Corrections are welcome.

**Can I type letters on it?** No. It has space, delete and return. Hold 🌐 for your usual keyboard.

**Will it be on the App Store?** Not planned. Apple expects a keyboard to work without Full Access and an app to have permission for the services it uses.

## Known issues

- It has only run on one iPhone, an iPhone Duo with iOS 27. iOS 26 is the build target but has not been tried.
- The layout for the Duo's inner screen has been drawn and checked on a Mac, not on the phone.
- Apple's dictation often writes 回 as 迴 in Traditional Chinese, and Haze does not correct it yet.
- OpenAI can change the endpoints without notice. When dictation stops working for everyone, that is the likely reason.

## Build it

You need Xcode 27, [XcodeGen](https://github.com/yonaskolb/XcodeGen), an Apple developer account and an iPhone with iOS 26 or later.

```sh
git clone https://github.com/kuosuko/haze.git && cd haze
cp Config/Local.example.xcconfig Config/Local.xcconfig   # your team ID and bundle prefix
xcodegen generate
open Haze.xcodeproj
```

Choose the **Pill** scheme (Haze's working name) and run it on your iPhone.

## Project layout

| Folder | What it is |
|---|---|
| `Pill/App/` | The welcome and the home page |
| `Pill/Keyboard/` | The keyboard and its microphone |
| `Pill/Guide/` | The way through Settings, in the Dynamic Island |
| `Pill/Shared/` | The clouds, the live draft and the usage text |
| `Pill/Words/` | The interface text, in 13 languages |
| `Pill/Icon/` | The icon |
| `KeyboardShared/` | Sign-in, transcription and tidying |

## Acknowledgements

- [Codex CLI](https://github.com/openai/codex), whose open source shows how the sign-in works.

## License

MIT, see [LICENSE](LICENSE). The ChatGPT mark belongs to OpenAI and is not covered by it.

<sub>Haze grew out of <a href="https://github.com/kuosuko/m5stick-dictation">M5Stick Dictation</a>.</sub>
