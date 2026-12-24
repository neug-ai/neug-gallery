# cf https://developer.android.com/topic/performance/app-optimization/add-keep-rules

# e.g. com.drew.metadata.exif.ExifSubIFDDirectory
-keep class com.drew.metadata.**{ *; }

-keep class org.beyka.tiffbitmapfactory.**{ *; }

-keep class org.mp4parser.**{ *; }

# AMap SDK classes are looked up by the native map engine through JNI and by
# the location/search SDKs through reflection. Keep their names and members in
# minified release builds, as required by the AMap Android SDK documentation.
-keep class com.amap.api.maps.** { *; }
-keep class com.autonavi.** { *; }
-keep class com.amap.api.trace.** { *; }
-keep class com.amap.api.location.** { *; }
-keep class com.amap.location.** { *; }
-keep class com.amap.api.fence.** { *; }
-keep class com.loc.** { *; }
-keep class com.autonavi.aps.amapapi.model.** { *; }
-keep class com.amap.api.services.** { *; }

# referenced from: com.google.crypto.tink
-dontwarn com.google.errorprone.annotations.**
-dontwarn javax.annotation.**

# Optional AMap location enhancements are not shipped in the combined
# map/location/search SDK. Basic one-shot positioning does not use them.
-dontwarn com.amap.ams.gnss.GnssSoftLocator
-dontwarn net.jafama.FastMath
# Loaded by MainActivity only in the China flavor.
-keep class deckers.thibault.aves.face.FaceAnalysisHandler { public <init>(android.content.Context); *; }
# OpenCV Java wrappers call JNI methods by their original class and method names.
-keep class org.opencv.** { *; }
