# Third-party code in this folder

The typing keyboard, suggestions and autocorrect come from
[Dictus for iOS](https://github.com/getdictus/dictus-ios) (MIT, © 2026 PIVI
Solutions; see `LICENSE-Dictus`), trimmed to English typing only.

Dictus in turn vendors:

- `Vendored/`: key grid from [giellakbd-ios](https://github.com/divvun/giellakbd-ios),
  Apache License 2.0.
- `AOSPTrie/`: dictionary trie and scorer modelled on the Android Open Source
  Project's LatinIME, Apache License 2.0.

Outside this folder, `Keyboard/SwipeDecoder.swift` (swipe typing) is ported
from [FlorisBoard](https://github.com/florisboard/florisboard)'s
`StatisticalGlideTypingClassifier`, © The FlorisBoard Contributors, Apache
License 2.0; the changes are listed at the top of that file. The swipe
detection in `Vendored/Views/KeyboardView.swift` follows FlorisBoard's
`GlideTypingGesture` rule (distance over a key's width, speed over 0.1 pt/ms).
