# Run NeuG Gallery on iOS

NeuG Gallery uses Apple PhotoKit to read the photos you allow it to access. The Android and iOS apps share the code for face grouping, people albums, Explore, caption search, and database access. On iOS, you can pick a place on Apple Maps and save changes to dates and coordinates in the system photo library. The metadata in the original file may differ from the values shown in Photos.

## Start an iPhone simulator

Use an Apple silicon Mac with Xcode, an iOS Simulator runtime, and CocoaPods. Follow the [project setup instructions](../README.md#set-up-the-project) to install Flutter dependencies and the NeuG SDK.

From the repository root, run the following command. Replace the sample paths with photos on your Mac.

```sh
bash scripts/run_ios_simulator.sh '/path/to/group.jpg' '/path/to/lighthouse.jpg'
```

The script looks for a running iPhone simulator first. If necessary, it starts an available simulator or creates one. It imports the files into the simulator's Photos library and launches NeuG Gallery. On subsequent runs, omit the file paths to avoid importing duplicates.

```sh
bash scripts/run_ios_simulator.sh
```

## Run on a specific device

To select a simulator, run `xcrun simctl list devices available`. Copy the long identifier in parentheses after the name of the iPhone you want to use. Replace `SIMULATOR_ID` below with that identifier.

```sh
IOS_SIMULATOR_UDID=SIMULATOR_ID bash scripts/run_ios_simulator.sh
```

If the simulator is already running, you can also start the app directly with Flutter. Run `./flutterw devices` and replace `DEVICE_ID` with the ID in the iPhone's row.

```sh
./flutterw run -t lib/main_china.dart -d DEVICE_ID
```

For optional cloud chat, [configure your credentials](../README.md#data-and-optional-services) and append `--dart-define-from-file=.env` to the Flutter command. To install the app on a physical iPhone, select your signing team for the Runner target in Xcode.

## Native dependencies

On the first build, Xcode downloads OpenCV and verifies the checksum specified in [GalleryVision's package manifest](../ios/GalleryVision/Package.swift). To prepare OpenCV for an offline build, download the ZIP linked in that file, verify its SHA-256 checksum, and extract `opencv2.xcframework` into `ios/GalleryVision/`.

Both platforms use the same [bundled face models](../android/app/src/china/assets/face_models/SOURCES.md).

## Check the main features

- **Photo access.** Choose which photos to share with the app. After changing the permission in Settings, return to the app to refresh the library. If an original exists only in iCloud, download it in Photos before running local analysis.
- **People.** In the middle tab, scan faces and name two people who appear together. In Explore, tap the filter icon and enter both names separated by a comma. The results should contain only photos of both people. The iOS people view also shows groups with a single face.
- **Captions.** Save a tag and the caption `A red lighthouse by the sea` in a photo's details. Reopen the app, tap the magnifying glass in the Photos tab, and search for `lighthouse`.
- **Batch edits.** Long-press a photo to start selecting multiple items. You can change the capture time, pick a location on the map, copy coordinates from another photo, or delete selected items. These actions affect the system library. Use test photos and recover deleted items from **Recently Deleted** in Photos if needed.

## Troubleshoot place searches

A photo can have GPS coordinates even when Apple returns no place name. Tap the map icon in the Photos tab and confirm that you want to enable the fallback lookup. When Apple cannot resolve a place, the app sends the coordinates to Photon. Tap the icon again to turn this off. The setting also resets when you restart the app.

Try the municipality in the returned address. For example, Portland Head Light is in Cape Elizabeth, Maine.

## Run the integration test

Provide at least one group photo with two clearly visible faces. Add individual portraits to check that the search excludes photos of either person alone.

```sh
bash scripts/test_ios_gallery.sh '/path/to/group.jpg' '/path/to/portrait.jpg'
```

The script creates a temporary simulator, imports the photos, and grants photo access. The test names two people, saves a tag and a caption, and reopens the database. It checks that the two-person search returns the exact intersection of their photos, that restricted photos stay hidden, and that Chinese full-text search works. It also exercises the Library and Explore screens.

The test runs without a cloud model or API key. The script deletes its temporary simulator when it exits. Run `bash scripts/run_ios_simulator.sh` to return to the regular app.
