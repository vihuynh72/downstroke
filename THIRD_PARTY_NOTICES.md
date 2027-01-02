# Third-party code

Downstroke is MIT licensed. It uses what is listed here.

## OsmoDive

Copyright (c) 2026 Shrey Vaughn. MIT License, with the same words as in [LICENSE](LICENSE). <https://github.com/shreyvaughn/osmodive>

`Sources/DictationKit/Desk/FieldReader.swift` is adapted from it: how the fields of other apps are read.

## FlashCUA

Copyright 2026 FlashCUA contributors. [Apache License 2.0](LICENSES/Apache-2.0.txt). <https://github.com/Pranjal2041/FlashCUA>

`Sources/DictationKit/Desk/Keys.swift` is adapted from it: how modifiers are held, and typing in pieces.

## ios-keyboard-dictation

Copyright (c) 2026 Stephan Cilliers. MIT License, with the same words as in [LICENSE](LICENSE). <https://github.com/stephancill/ios-keyboard-dictation>

`iPhone/Keyboard/WebMicrophone.swift` is adapted from it: how a keyboard gets the microphone through a web page.

## LocalFlow

Copyright (c) 2026 Zach Latta. MIT License, with the same words as in [LICENSE](LICENSE). <https://github.com/ajbarryiii/LocalFlow>

`iPhone/Keyboard/AppLauncher.swift` is adapted from it: how a keyboard brings its app to the front.

## FluidAudio

Copyright Fluid Inference. [Apache License 2.0](LICENSES/Apache-2.0.txt). <https://github.com/FluidInference/FluidAudio>

Built into the app to run the speech models.

## iroh

Copyright 2025 N0, INC. [Apache License 2.0](LICENSES/Apache-2.0.txt) or MIT License. <https://github.com/n0-computer/iroh-ffi>

Built into both apps to connect the iPhone to the Mac. It contains the Rust libraries that its `Cargo.lock` names.

## Cohere Transcribe 2 Nano

The speech model. The app downloads it at the first start; it is not part of this repository.

By Cohere, turned into Core ML by Fluid Inference. [Apache License 2.0](LICENSES/Apache-2.0.txt). <https://huggingface.co/FluidInference/cohere-transcribe-2.0-nano-coreml>

## mlx-audio-swift

Copyright (c) 2025 Prince Canuma. MIT License, with the same words as in [LICENSE](LICENSE). <https://github.com/Blaizzy/mlx-audio-swift>

`Sources/BigEars/Transcriber.swift` is adapted from it: how the large speech model computes.

## MLX

Copyright (c) 2023 ml-explore, Copyright © 2023 Apple Inc. MIT License, with the same words as in [LICENSE](LICENSE). <https://github.com/ml-explore/mlx-swift>

`build.sh` builds it into the app to run the large speech model on the GPU. It contains:

- {fmt}, Copyright (c) 2012 - present, Victor Zverovich and {fmt} contributors, MIT License
- JSON for Modern C++, Copyright (c) 2013-2022 Niels Lohmann, MIT License
- metal-cpp, Copyright Apple Inc., and Swift Numerics, Copyright Apple Inc. and the Swift Numerics project authors, [Apache License 2.0](LICENSES/Apache-2.0.txt)
- PocketFFT, Copyright (C) 2010-2018 Max-Planck-Society, [BSD License](LICENSES/PocketFFT.txt)

## Cohere Transcribe 2

The large speech model. The app downloads it on a Mac with 16 GB of memory or more; it is not part of this repository.

By Cohere, packed in 4 bits for MLX by Neywa Labs. [Apache License 2.0](LICENSES/Apache-2.0.txt). <https://huggingface.co/nativ-community/cohere-transcribe-2.0-4bit>

## Geist and Geist Mono

Copyright 2026 The Geist Project Authors. [SIL Open Font License 1.1](LICENSES/OFL-1.1.txt). <https://github.com/vercel/geist-font>

The typefaces of the app, in `Fonts/`.
