package com.example.mybrev_flutter

import android.content.Context
import android.content.Intent
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.DataInputStream
import java.io.File
import java.io.FileNotFoundException
import java.security.KeyStore
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterActivity() {
    private val reminders = ReadingChannel(this)

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        reminders.consume(intent)
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        if (!reminders.permissionResult(code)) super.onRequestPermissionsResult(code, permissions, results)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        reminders.register(flutterEngine.dartExecutor.binaryMessenger)
        LegacyPersonalData.register(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mybrev/protected-catalog")
            .setMethodCallHandler { call, result ->
                if (call.method != "directory") {
                    result.notImplemented()
                } else {
                    val target = File(noBackupFilesDir, "protected-prayers-v1")
                    if (target.isDirectory || target.mkdirs()) result.success(target.absolutePath)
                    else result.error("STORAGE", null, null)
                }
            }
        BiblePlanPrivateStorage.register(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
    }
}

private object BiblePlanPrivateStorage {
    private const val KEYSTORE = "AndroidKeyStore"
    private const val TRANSFORMATION = "AES/GCM/NoPadding"
    private const val KEY_FILE = "hive-key.sealed"
    private const val KEY_BYTES = 32
    private const val IV_BYTES = 12
    private const val TAG_BITS = 128

    fun register(context: Context, messenger: BinaryMessenger) {
        MethodChannel(
            messenger,
            "mybrev/bible-plans-private",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).setMethodCallHandler { call, result ->
            if (call.method != "resolve" && call.method != "hasRecords") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            try {
                val name = when (call.argument<String>("environment")) {
                    "default" -> "bible-plans-private-v1"
                    "dev" -> "malitounik-dev-bible-plans-private-v1"
                    else -> error("Invalid storage environment")
                }
                if (call.method == "hasRecords") {
                    result.success(File(context.noBackupFilesDir, "$name/bibleplanrecordsv1.hive").isFile)
                } else {
                    result.success(resolve(context, name))
                }
            } catch (_: Exception) {
                result.error("STORAGE", null, null)
            }
        }
    }

    // Serialize first open across engines in the process. Return the key only
    // after its wrapped copy can be read back from persistent storage.
    @Synchronized
    private fun resolve(context: Context, name: String): Map<String, Any> {
        val root = context.noBackupFilesDir.canonicalFile
        val directory = File(root, name)
        check(directory.canonicalFile == directory)
        check(directory.isDirectory || directory.mkdir())

        val keyFile = File(directory, KEY_FILE)
        check(keyFile.canonicalFile == keyFile)
        val wrappedKey = AtomicFile(keyFile)
        val keystore = KeyStore.getInstance(KEYSTORE).apply { load(null) }
        val alias = "mybrev/$name"
        val stored = readWrappedKey(wrappedKey)
        val key = if (stored != null) {
            val wrappingKey = checkNotNull(keystore.getKey(alias, null) as? SecretKey)
            unwrap(wrappingKey, stored)
        } else {
            // A missing key next to existing data is a storage error. Only a
            // pending AtomicFile write may remain after interrupted creation.
            check(checkNotNull(directory.list()).all { it == "$KEY_FILE.new" })
            val wrappingKey = if (keystore.containsAlias(alias)) {
                checkNotNull(keystore.getKey(alias, null) as? SecretKey)
            } else {
                createWrappingKey(alias)
            }
            createHiveKey(wrappedKey, wrappingKey)
        }
        check(key.size == KEY_BYTES)
        return mapOf("path" to directory.path, "key" to key)
    }

    private fun createWrappingKey(alias: String): SecretKey =
        KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE).run {
            init(
                KeyGenParameterSpec.Builder(
                    alias,
                    KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
                )
                    .setKeySize(256)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .build(),
            )
            generateKey()
        }

    private fun readWrappedKey(file: AtomicFile): ByteArray? {
        val stream = try {
            file.openRead()
        } catch (_: FileNotFoundException) {
            return null
        }
        return DataInputStream(stream).use { input ->
            val bytes = ByteArray(IV_BYTES + KEY_BYTES + TAG_BITS / 8)
            input.readFully(bytes)
            check(input.read() == -1)
            bytes
        }
    }

    private fun unwrap(wrappingKey: SecretKey, stored: ByteArray): ByteArray =
        Cipher.getInstance(TRANSFORMATION).run {
            init(Cipher.DECRYPT_MODE, wrappingKey, GCMParameterSpec(TAG_BITS, stored, 0, IV_BYTES))
            doFinal(stored, IV_BYTES, stored.size - IV_BYTES)
        }

    private fun createHiveKey(file: AtomicFile, wrappingKey: SecretKey): ByteArray {
        val key = ByteArray(KEY_BYTES).also(SecureRandom()::nextBytes)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, wrappingKey)
        val iv = cipher.iv
        check(iv.size == IV_BYTES)
        val stored = iv + cipher.doFinal(key)

        val stream = file.startWrite()
        try {
            stream.write(stored)
            stream.fd.sync()
            file.finishWrite(stream)
        } catch (error: Exception) {
            file.failWrite(stream)
            throw error
        }
        check(checkNotNull(readWrappedKey(file)).contentEquals(stored))
        return key
    }
}
