# WorkManager (pulled in by the ads SDK) creates its Room database by reflection;
# R8 full mode stripped the generated WorkDatabase_Impl and release builds crashed at launch.
-keep class * extends androidx.room.RoomDatabase { <init>(...); }
-keep class androidx.work.impl.WorkDatabase_Impl { *; }
