# Rhino (used by NewPipeExtractor) references optional java.beans APIs that
# are not part of Android.
-dontwarn java.beans.**
-dontwarn javax.script.**
-dontwarn jdk.dynalink.**

# Keep Rhino and NewPipeExtractor intact: both are used by the YouTube
# resolver and NewPipeExtractor loads parts of Rhino/its services reflectively.
-keep class org.mozilla.javascript.** { *; }
-keep class org.schabi.newpipe.extractor.** { *; }
-keep class com.grack.nanojson.** { *; }
-keep class org.jsoup.** { *; }

# Keep youtubedl-android, its bundled FFmpeg wrapper, and the libraries it
# invokes reflectively (Commons Compress ZipFile/ExtraFieldUtils, Commons IO,
# and Jackson). Without these rules, R8 breaks AsiExtraField and crashes
# background video downloads with ExceptionInInitializerError in release APKs.
-keep class com.yausername.youtubedl_android.** { *; }
-keep class com.yausername.ffmpeg.** { *; }
-keep class org.apache.commons.compress.** { *; }
-keep class org.apache.commons.io.** { *; }
-keep class com.fasterxml.jackson.** { *; }
-dontwarn org.apache.commons.compress.**
-dontwarn org.apache.commons.io.**
-dontwarn com.fasterxml.jackson.**
-dontwarn com.yausername.**
