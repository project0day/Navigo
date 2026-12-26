# MapLibre native JNI
-keep class org.maplibre.** { *; }
# flutter_local_notifications
-keep class com.dexterous.** { *; }
# geolocator
-keep class com.baseflow.** { *; }
# TTS
-keep class com.tundem.** { *; }
# Offline routing: models are created by name
-keep class btools.** { *; }
-dontwarn btools.**
