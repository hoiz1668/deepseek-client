# SQLCipher is loaded through JNI/reflection; keep all of its classes.
-keep class net.sqlcipher.** { *; }
-keep class net.sqlcipher.database.** { *; }
