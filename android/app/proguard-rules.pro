# ML Kit / Google Play services text recognition. ML Kit discovers its components by
# reflection (manifest meta-data -> registrar classes), so R8 must not strip or rename them.
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.** { *; }
-keep class com.google_mlkit_text_recognition.** { *; }
-keep class com.google_mlkit_commons.** { *; }
-keepattributes *Annotation*, Signature, InnerClasses, EnclosingMethod

# Only the Latin recogniser is used; the other scripts are compileOnly in the plugin.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**

# v2.0 video plugins (compression, thumbnails, playback) – keep classes so R8 can't break them.
-keep class com.example.video_compress.** { *; }
-keep class com.otaliastudios.transcoder.** { *; }
-keep class com.rocksti.get_thumbnail_video.** { *; }
-keep class io.flutter.plugins.videoplayer.** { *; }
-keep class androidx.media3.** { *; }
-dontwarn com.otaliastudios.transcoder.**
-dontwarn androidx.media3.**
# v2.0 voice (recording, speech recogniser, audio playback)
-keep class com.llfbandit.record.** { *; }
-keep class com.csdcorp.speech_to_text.** { *; }
-keep class com.ryanheise.just_audio.** { *; }
# v2.0 sharing
-keep class com.pkmnapps.nearby_connections.** { *; }
-keep class com.google.android.gms.nearby.** { *; }
-keep class com.baseflow.permissionhandler.** { *; }
-keep class uk.demo.fix_it.EmuHost { *; }
