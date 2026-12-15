# Tesseract4Android calls back into Java from native code (JNI): it looks up
# fields such as mNativeData and progress callbacks by name. R8 must not
# rename or remove them. The library ships no rules of its own.
-keep class com.googlecode.tesseract.android.** { *; }
-keep class com.googlecode.leptonica.android.** { *; }
