package com.example.mybrev_flutter

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

/** The two SQLiteOpenHelper files of com.prayerbook.app 4.5.2 (71).
 * Never run the old helper's onCreate/onUpgrade or the default corruption
 * handler (which can delete the source). Only selected personal fields cross
 * the channel, in bounded pages on a background task queue.
 */
internal object LegacyPersonalData {
    private const val PRAYERS = """
        SELECT id, title, text, tag FROM prayers
        WHERE added = 1 AND id > ? ORDER BY id LIMIT 128
    """
    private const val BIBLE = """
        SELECT rowid AS id, bible_v_book_title AS book,
               bible_v_chapter_title AS chapter, bible_v_number AS verse,
               bible_v_bookmarks AS bookmark, bible_v_bookmarks_time AS bookmarkTime,
               bible_v_text_comment AS note, bible_v_comments_date AS noteTime,
               bible_v_text_color AS color, bible_v_colormark_date AS colorTime
        FROM bible_verse_table
        WHERE rowid > ? AND (bible_v_bookmarks = 1 OR
            length(trim(bible_v_text_comment)) > 0 OR length(trim(bible_v_text_color)) > 0)
        ORDER BY rowid LIMIT 128
    """

    fun register(context: Context, messenger: BinaryMessenger) {
        if (context.packageName != "com.prayerbook.app") return
        MethodChannel(messenger, "mybrev/android-personal-v71",
            StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue()
        ).setMethodCallHandler { call, result ->
            val (filename, sql) = when (call.method) {
                "prayers" -> "prayer.db" to PRAYERS
                "bible" -> "prayer.bible.db" to BIBLE
                else -> return@setMethodCallHandler result.notImplemented()
            }
            try {
                val file = context.getDatabasePath(filename)
                if (!file.exists()) {
                    result.success(null)
                    return@setMethodCallHandler
                }
                check(file.isFile && file.length() > 0)
                val after = (call.arguments as Number).toLong()
                val rows = ArrayList<Map<String, String?>>()
                SQLiteDatabase.openDatabase(
                    file.absolutePath, null,
                    SQLiteDatabase.OPEN_READONLY or SQLiteDatabase.NO_LOCALIZED_COLLATORS,
                    { /* Leave corrupted databases untouched for recovery. */ }
                ).use { db ->
                    db.rawQuery(sql, arrayOf(after.toString())).use { cursor ->
                        val names = cursor.columnNames
                        while (cursor.moveToNext()) {
                            rows.add(names.indices.associate { names[it] to cursor.getString(it) })
                        }
                    }
                }
                result.success(rows)
            } catch (_: Exception) {
                result.error("LEGACY_READ", "Could not read personal records", null)
            }
        }
    }
}
