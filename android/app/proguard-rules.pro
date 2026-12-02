# Flutter & Plugin R8 / ProGuard rules
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn io.flutter.embedding.**
-keepclassmembers class * {
    @androidx.annotation.Keep *;
}

# Audio plugins (record_android / audioplayers_android)
-keep class com.llfbandit.record.** { *; }
-keep class xyz.luan.audioplayers.** { *; }
