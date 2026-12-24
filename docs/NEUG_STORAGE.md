# How NeuG Gallery stores and searches photos

The system photo library holds the original files. NeuG Gallery uses a photo identifier to connect each item in the library to its record in the local graph database. Android uses the system media identifier. On iOS, the app prefixes the PhotoKit local identifier with `ph://`. Each device has its own database. Names and tags do not sync automatically across devices.

## Find photos of two people together

During a scan, OpenCV uses YuNet to locate faces and SFace to compute a numeric representation of each face. The app groups similar faces and saves the relationships in NeuG. Once you name two groups Alex and Sam, a photo of both people has two paths through the graph.

```text
Photo ── HAS_FACE ──> Face 1 ── IDENTIFIES ──> Alex
  └───── HAS_FACE ──> Face 2 ── IDENTIFIES ──> Sam
```

The [face index](../lib/model/face/face_index.dart) handles scanning, naming, and merging groups. The [search repository](../lib/model/explore/photo_search_repository.dart) reads the relationships from NeuG and checks each accessible photo for all requested names. A photo of Alex alone fails the second check, so it stays out of the results.

A place filter also checks the photo's address. If only coordinates are available, the app may need a network connection to look up the place name.

## Search tags and captions

NeuG links a photo to its tags through `HAS_TAG` and to its caption through `HAS_CAPTION`. The [caption store](../lib/model/explore/photo_labels.dart) distinguishes manual captions from automatically generated ones.

The caption search uses NeuG's full-text search extension (FTS) with the Jieba tokenizer. The tokenizer splits a caption into searchable terms. The search ranks matching captions and returns only current results for photos the app can still access.

## Write related changes in one transaction

[NeugStore](../lib/model/db/neug_store.dart) manages the schema, queries, and transactions. The [Dart SDK](https://github.com/neug-ai/neug-dart) calls the NeuG C API, manages native resources, and runs database operations in the background. The database lives in a folder named `neug` under the app's private database directory.

The following example finds or creates a photo record and replaces its tags. If either operation fails, the transaction rolls back both changes.

```dart
import 'package:aves/model/db/neug_store.dart';

Future<void> tagCoastalPhoto(String uri) async {
  await neugStore.init();
  await neugStore.transaction(() async {
    await neugStore.query(
      r'MERGE (p:Photo {uri:$uri})',
      params: {'uri': uri},
    );
    await neugStore.replacePhotoTags(uri, ['coast']);
  });
}
```

The app splits long values, such as serialized face features, into chunks of up to 200 bytes. Use `readTransaction()` to read all chunks from a consistent snapshot. Helpers called inside a transaction reuse it. Opening a nested write transaction raises an error.

## Choose the native library

Follow the [project setup instructions](../README.md#set-up-the-project) to install the mobile SDK. Flutter selects the appropriate native library at build time.

| Target | Directory under `../neug-dart/native/` |
| --- | --- |
| Android ARM64, the architecture packaged by the `china` flavor | `android_arm64/` |
| Physical iPhone | `ios_arm64_device/` |
| ARM64 iPhone simulator | `ios_arm64_simulator/` |

Running `./flutterw test` on your computer also requires a desktop NeuG library. The mobile SDK archive contains only mobile libraries. On an Apple silicon Mac, place the macOS build of `libneug.dylib` with the matching version and extensions in `../neug-dart/native/macos_arm64/`. The iOS simulator library cannot run as a macOS library.

You can run the mobile app and the [iOS integration test](IOS.md#run-the-integration-test) without a desktop library.

If you are modifying the engine, see the [Android build guide](https://github.com/alibaba/neug/blob/main/scripts/README.android.md) and the [iOS build script](https://github.com/alibaba/neug/blob/main/scripts/build_ios.sh). Back up the database before changing engine versions.
