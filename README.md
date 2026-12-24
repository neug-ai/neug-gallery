# NeuG Gallery

NeuG Gallery is a Flutter photo gallery for Android and iOS. It is an independently maintained derivative of [Aves](https://github.com/deckerst/aves), the Android gallery and metadata explorer created by Thibault Deckers and the Aves contributors.

The app uses [NeuG](https://github.com/alibaba/neug) through the [NeuG Dart SDK](https://github.com/neug-ai/neug-dart) to store relationships between photos, people, tags, and captions on your device. Your original photos stay in the system photo library.

You can find photos of two people together or search captions for a word like `lighthouse`. Both searches run locally without a cloud account.

## Set up the project

We tested the app with Flutter 3.47.2. Install Flutter and run `flutter doctor` to check your development environment.

- **Android** requires the Android SDK, JDK 21, and an ARM64 phone or emulator.
- **iOS** requires an Apple silicon Mac, Xcode with an iOS Simulator runtime, and CocoaPods.

Clone the repository and run the setup commands from its root directory.

```sh
git clone https://github.com/neug-ai/neug-gallery.git
cd neug-gallery
bash scripts/setup_neug.sh
./flutterw pub get
```

The setup script downloads the [NeuG 0.4.1 mobile SDK](https://github.com/alibaba/neug/releases/tag/v0.4.1), verifies its SHA-256 checksum, and extracts it to `../neug-dart`, next to the gallery repository. If that directory already exists, the script leaves it untouched. Check that it contains `pubspec.yaml`, `lib/`, and the native libraries under `native/`.

## Run on Android

Connect an ARM64 phone with USB debugging enabled, or start an ARM64 emulator in Android Studio's Device Manager. List the connected devices.

```sh
./flutterw devices
```

Copy the ID from the Android device's row and use it in place of `emulator-5554`. The `china` build flavor includes the NeuG integration.

```sh
./flutterw run --flavor china -t lib/main_china.dart -d emulator-5554
```

To build a debug APK without launching the app, run the following command.

```sh
./flutterw build apk --debug --flavor china --target-platform android-arm64 -t lib/main_china.dart
```

The APK appears at `build/app/outputs/flutter-apk/app-china-debug.apk`.

## Run on iOS

```sh
bash scripts/run_ios_simulator.sh
```

The script starts an iPhone simulator or reuses one that is already running, then launches the app. You can pass local image paths to import photos into the simulator. The first build downloads OpenCV. See the [iOS guide](docs/IOS.md) for examples, device selection, and integration tests.

## Try two local searches

Some controls currently appear in Chinese. The steps below identify them by position or icon where possible.

### Find two people in the same photo

1. Grant access to a group photo with two clearly visible faces and a few individual portraits of the same people.
2. Open the middle tab, **Library**, and tap the face scan button in the upper right. The app groups similar faces. Open each person's album and give it a name, such as Alex or Sam. You can merge groups if one person appears in several albums.
3. Open the last tab, **Explore**, and tap the filter icon. Enter `Alex, Sam` in the people field and run the search. The results should include the group photo and exclude the individual portraits.

You can narrow the results by tag or place. Place searches need photos with coordinates and a matching address. Looking up a missing address may require a network connection.

### Search photo captions

Open a photo's details and save the caption `A red lighthouse by the sea`. In **Explore**, tap the magnifying glass and search for `lighthouse`. NeuG indexes words in the caption, so a partial word such as `light` may miss the photo.

## Data and optional services

- Face detection and recognition models ship with the app. Automatic tagging in **Library** requires a separate model download of about 330 MB. Uninstalling the app removes its private database, including local face groups and captions.
- Location lookups may send coordinates to a map service. Changing a photo's date or location and deleting a photo affect the system library. Use test photos when trying these actions.
- Optional cloud chat sends your question and relevant photo metadata to the configured model provider. Visual analysis and video generation can also send thumbnails after you confirm. The provider may charge for these requests. See the [data use and privacy notice](assets/terms_china.md).

To try chat locally, copy [`.env.example`](.env.example) to `.env` and set `QWEN_API_KEY`. Set `QWEN_BASE_URL` and `QWEN_MODEL` if your account requires different defaults. Append `--dart-define-from-file=.env` to the Android run command or use the [manual iOS command](docs/IOS.md#run-on-a-specific-device). For AMap on Android, set `AMAP_KEY` as needed.

**Keep credentials private.** Do not commit `.env` or distribute an app built with a personal API key.

## Development

Run `./flutterw analyze` for static analysis. To run `./flutterw test` on your computer, first install a matching desktop NeuG library as described in [How NeuG Gallery stores and searches photos](docs/NEUG_STORAGE.md).

Please report issues with this version in [NeuG Gallery Issues](https://github.com/neug-ai/neug-gallery/issues).

## Acknowledgments and license

Thank you to Thibault Deckers and the Aves community for sharing their work. NeuG Gallery is based on [this Aves revision](https://github.com/deckerst/aves/tree/db3e15bbc13026074359b5bbdc291fed45c44498).

Aves copyright (c) 2020, Thibault Deckers. All rights reserved.

See [LICENSE](LICENSE) for the full BSD 3-Clause license and disclaimer. [NOTICE.md](NOTICE.md) describes the upstream project, our changes, third-party components, and redistribution requirements.
