# room-runtime-2.2.5 (pulled in by WorkManager / google_mobile_ads) only keeps
# the class name (`-keep class * extends androidx.room.RoomDatabase`), so R8 in
# full mode strips the no-arg constructor of WorkDatabase_Impl and crashes at
# startup in release builds.
-keep class * extends androidx.room.RoomDatabase {
    <init>();
}
