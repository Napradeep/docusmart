# Tesseract4Android calls back into Java from native code (JNI): it looks up
# fields such as mNativeData and progress callbacks by name. R8 must not
# rename or remove them. The library ships no rules of its own.
-keep class com.googlecode.tesseract.android.** { *; }
-keep class com.googlecode.leptonica.android.** { *; }

# ML Kit finds its parts through registrars named in the manifest and
# creates them by reflection with their no-argument constructor. R8 in full
# mode removes constructors nothing calls directly, so text recognition got
# no recognizer factory and failed with a NullPointerException in release
# builds only.
-keep class * implements com.google.firebase.components.ComponentRegistrar {
    <init>();
}
