# NeuG Gallery attribution and licenses

## Aves

NeuG Gallery is based on [Aves](https://github.com/deckerst/aves) by Thibault Deckers and the Aves contributors. The upstream revision is [`db3e15bbc13026074359b5bbdc291fed45c44498`](https://github.com/deckerst/aves/tree/db3e15bbc13026074359b5bbdc291fed45c44498). The [Aves commit history](https://github.com/deckerst/aves/commits/db3e15bbc13026074359b5bbdc291fed45c44498/) records the original contributions.

Copyright (c) 2020, Thibault Deckers. All rights reserved.

The repository's [LICENSE](LICENSE) preserves the [upstream BSD 3-Clause license](https://github.com/deckerst/aves/blob/db3e15bbc13026074359b5bbdc291fed45c44498/LICENSE). NeuG Gallery is independently maintained. References to Aves identify the source of the code and do not imply endorsement.

Aves provided the Android gallery, media viewer, metadata tools, map interface, translations, and related tests. NeuG Gallery adds the following features.

- An embedded NeuG database that uses the Dart SDK to link photos to people, tags, and captions.
- On-device face grouping, searches for people appearing together, full-text caption search, and optional cloud model services.
- Access to the iOS photo library through Apple PhotoKit, with shared search logic across Android and iOS.

Some packages and directories retain the original `aves` name. Please direct questions and suggestions about this version to [NeuG Gallery Issues](https://github.com/neug-ai/neug-gallery/issues).

## Third-party components

Each component retains its own copyright notices and license.

| Component | Source and license |
| --- | --- |
| World Atlas map data and code adapted by Aves from Flutter, draggable_scrollbar, photo_view, and flutter_highlight | See [third-party notices](assets/THIRD_PARTY_NOTICES.txt) and the Adaptations section of [pubspec.yaml](pubspec.yaml). |
| Modified AndroidX ExifInterface | See the [Apache License 2.0](android/exifinterface/LICENSE.txt) and the original copyright notices in the Java files. |
| YuNet and SFace models | See [model sources, checksums, and licenses](android/app/src/china/assets/face_models/SOURCES.md). |
| lib_llama_cpp plugin | See the [upstream project](https://github.com/gsmlg-app/lib_llama_cpp) and [MIT license](plugins/lib_llama_cpp/LICENSE). |
| NeuG Dart SDK | The [setup script](scripts/setup_neug.sh) downloads the SDK separately. Retain the LICENSE and NOTICE.txt files that accompany the version you use. This repository includes the [notices for version 0.4.1](assets/THIRD_PARTY_NOTICES.txt). |

## Redistribution

When redistributing source code, retain the copyright notice, conditions, and disclaimer in [LICENSE](LICENSE). When distributing binaries, reproduce them in the accompanying documentation or other materials. Obtain specific prior written permission before using the copyright holder's or contributors' names to endorse or promote a derived product.

On Android, open **About** to view the licenses. On iOS, tap the information icon in the upper left of the **Photos** tab. Before distributing a build, check the terms for the dependencies, models, and map services included in that build.
