package com.privault.app.privault

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbManager
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.provider.DocumentsContract
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterFragmentActivity() {
    private val usbChannelName = "com.privault.app/android_usb"
    private val keystoreChannelName = "com.privault.app/android_keystore"
    private val keystoreAlias = "privault_android_master_key_v1"
    private val prefsName = "privault_secure_prefs"
    private val pickTreeRequestCode = 9481

    private var usbChannel: MethodChannel? = null
    private var pendingTreePickResult: MethodChannel.Result? = null
    private var usbReceiver: BroadcastReceiver? = null
    private var multicastLock: WifiManager.MulticastLock? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Prevent screenshots and hide vault preview in Android Recents
        window.setFlags(
            WindowManager.LayoutParams.FLAG_SECURE,
            WindowManager.LayoutParams.FLAG_SECURE
        )
        // Allow receiving UDP broadcast packets on Android Wi-Fi chips for LAN sync
        try {
            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            multicastLock = wifi?.createMulticastLock("privault_lan_sync")?.apply {
                setReferenceCounted(false)
                acquire()
            }
        } catch (_: Exception) {
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        setupKeystoreChannel(flutterEngine)
        setupUsbChannel(flutterEngine)
        registerUsbReceiver()
    }

    private fun setupKeystoreChannel(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, keystoreChannelName)
            .setMethodCallHandler { call, result ->
                val prefs = getSharedPreferences(prefsName, Context.MODE_PRIVATE)
                when (call.method) {
                    "read" -> {
                        val key = call.argument<String>("key")
                        if (key.isNullOrEmpty()) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        try {
                            val stored = prefs.getString(key, null)
                            if (stored == null) {
                                result.success(null)
                            } else {
                                result.success(decryptWithAndroidKeystore(stored))
                            }
                        } catch (_: Exception) {
                            result.success(null)
                        }
                    }

                    "write" -> {
                        val key = call.argument<String>("key")
                        val value = call.argument<String>("value")
                        if (key.isNullOrEmpty() || value == null) {
                            result.error("INVALID_ARGS", "Missing key or value", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val encrypted = encryptWithAndroidKeystore(value)
                            prefs.edit().putString(key, encrypted).apply()
                            result.success(null)
                        } catch (e: Exception) {
                            result.error("KEYSTORE_WRITE_ERROR", e.message, null)
                        }
                    }

                    "delete" -> {
                        val key = call.argument<String>("key")
                        if (!key.isNullOrEmpty()) {
                            prefs.edit().remove(key).apply()
                        }
                        result.success(null)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun getOrCreateAndroidKeystoreKey(): SecretKey {
        val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val existing = keyStore.getEntry(keystoreAlias, null) as? KeyStore.SecretKeyEntry
        if (existing != null) {
            return existing.secretKey
        }
        val keyGen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        val spec = KeyGenParameterSpec.Builder(
            keystoreAlias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        keyGen.init(spec)
        return keyGen.generateKey()
    }

    private fun encryptWithAndroidKeystore(plaintext: String): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateAndroidKeystoreKey())
        val iv = cipher.iv
        val cipherBytes = cipher.doFinal(plaintext.toByteArray(Charsets.UTF_8))
        val combined = ByteArray(1 + iv.size + cipherBytes.size)
        combined[0] = iv.size.toByte()
        System.arraycopy(iv, 0, combined, 1, iv.size)
        System.arraycopy(cipherBytes, 0, combined, 1 + iv.size, cipherBytes.size)
        return Base64.encodeToString(combined, Base64.NO_WRAP)
    }

    private fun decryptWithAndroidKeystore(encoded: String): String {
        val combined = Base64.decode(encoded, Base64.NO_WRAP)
        val ivLen = combined[0].toInt() and 0xFF
        val iv = combined.copyOfRange(1, 1 + ivLen)
        val cipherBytes = combined.copyOfRange(1 + ivLen, combined.size)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(
            Cipher.DECRYPT_MODE,
            getOrCreateAndroidKeystoreKey(),
            GCMParameterSpec(128, iv)
        )
        return String(cipher.doFinal(cipherBytes), Charsets.UTF_8)
    }

    private fun setupUsbChannel(flutterEngine: FlutterEngine) {
        usbChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, usbChannelName)
        usbChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "pickExternalFolder" -> {
                    if (pendingTreePickResult != null) {
                        result.error("BUSY", "Folder picker already open", null)
                        return@setMethodCallHandler
                    }
                    pendingTreePickResult = result
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                        addFlags(
                            Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                                Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
                        )
                    }
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, pickTreeRequestCode)
                }

                "isTreeUriAccessible" -> {
                    val uriStr = call.argument<String>("treeUri")
                    if (uriStr.isNullOrEmpty()) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    result.success(checkTreeAccessible(Uri.parse(uriStr)))
                }

                "writeBackupToTreeUri" -> {
                    val uriStr = call.argument<String>("treeUri")
                    val fileName = call.argument<String>("fileName") ?: "privault_backup.privault"
                    val backupFileName = call.argument<String>("backupFileName") ?: "privault_backup.privault.bak"
                    val bytes = call.argument<ByteArray>("bytes")
                    if (uriStr.isNullOrEmpty() || bytes == null) {
                        result.error("INVALID_ARGS", "Missing treeUri or bytes", null)
                        return@setMethodCallHandler
                    }
                    try {
                        writeAtomicToTree(Uri.parse(uriStr), fileName, backupFileName, bytes)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("WRITE_FAILED", e.message, null)
                    }
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun registerUsbReceiver() {
        val filter = IntentFilter().apply {
            addAction(UsbManager.ACTION_USB_DEVICE_ATTACHED)
            addAction(UsbManager.ACTION_USB_DEVICE_DETACHED)
        }
        val mediaFilter = IntentFilter().apply {
            addAction(Intent.ACTION_MEDIA_MOUNTED)
            addDataScheme("file")
        }
        usbReceiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                val action = intent?.action ?: return
                if (action == UsbManager.ACTION_USB_DEVICE_ATTACHED ||
                    action == Intent.ACTION_MEDIA_MOUNTED
                ) {
                    runOnUiThread {
                        usbChannel?.invokeMethod("onUsbConnected", null)
                    }
                } else if (action == UsbManager.ACTION_USB_DEVICE_DETACHED) {
                    runOnUiThread {
                        usbChannel?.invokeMethod("onUsbDisconnected", null)
                    }
                }
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(usbReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
            registerReceiver(usbReceiver, mediaFilter, Context.RECEIVER_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            registerReceiver(usbReceiver, filter)
            @Suppress("UnspecifiedRegisterReceiverFlag")
            registerReceiver(usbReceiver, mediaFilter)
        }
    }

    override fun onDestroy() {
        usbReceiver?.let {
            try {
                unregisterReceiver(it)
            } catch (_: Exception) {
            }
        }
        try {
            if (multicastLock?.isHeld == true) {
                multicastLock?.release()
            }
        } catch (_: Exception) {
        }
        super.onDestroy()
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == pickTreeRequestCode) {
            val pending = pendingTreePickResult
            pendingTreePickResult = null
            if (resultCode == Activity.RESULT_OK && data?.data != null) {
                val treeUri = data.data!!
                val flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                try {
                    contentResolver.takePersistableUriPermission(treeUri, flags)
                } catch (_: Exception) {
                }
                pending?.success(treeUri.toString())
            } else {
                pending?.success(null)
            }
        }
    }

    private fun checkTreeAccessible(treeUri: Uri): Boolean {
        return try {
            val docId = DocumentsContract.getTreeDocumentId(treeUri)
            val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
            contentResolver.query(
                docUri,
                arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID),
                null,
                null,
                null
            )?.use { cursor ->
                cursor.moveToFirst()
            } ?: false
        } catch (_: Exception) {
            false
        }
    }

    private fun findChildDocumentUri(treeUri: Uri, parentDocId: String, displayName: String): Uri? {
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentDocId)
        contentResolver.query(
            childrenUri,
            arrayOf(
                DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                DocumentsContract.Document.COLUMN_DISPLAY_NAME
            ),
            null,
            null,
            null
        )?.use { cursor ->
            while (cursor.moveToNext()) {
                val id = cursor.getString(0)
                val name = cursor.getString(1)
                if (name == displayName) {
                    return DocumentsContract.buildDocumentUriUsingTree(treeUri, id)
                }
            }
        }
        return null
    }

    private fun writeAtomicToTree(
        treeUri: Uri,
        fileName: String,
        backupFileName: String,
        bytes: ByteArray
    ) {
        val parentDocId = DocumentsContract.getTreeDocumentId(treeUri)
        val parentDocUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, parentDocId)

        // Rotate existing main backup into .bak before replacing
        val existingMain = findChildDocumentUri(treeUri, parentDocId, fileName)
        if (existingMain != null) {
            val oldBytes = contentResolver.openInputStream(existingMain)?.use { it.readBytes() }
            if (oldBytes != null && oldBytes.isNotEmpty()) {
                val existingBak = findChildDocumentUri(treeUri, parentDocId, backupFileName)
                    ?: DocumentsContract.createDocument(
                        contentResolver,
                        parentDocUri,
                        "application/octet-stream",
                        backupFileName
                    )
                if (existingBak != null) {
                    contentResolver.openOutputStream(existingBak, "wt")?.use { out ->
                        out.write(oldBytes)
                        out.flush()
                    }
                }
            }
        }

        // Write new encrypted vault payload
        val targetUri = existingMain ?: DocumentsContract.createDocument(
            contentResolver,
            parentDocUri,
            "application/octet-stream",
            fileName
        ) ?: throw IllegalStateException("Could not create backup file in external folder")

        contentResolver.openOutputStream(targetUri, "wt")?.use { out ->
            out.write(bytes)
            out.flush()
        }
    }
}
