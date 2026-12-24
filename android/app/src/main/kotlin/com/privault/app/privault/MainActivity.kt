package com.privault.app.privault

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.DocumentsContract
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private val channelName = "com.privault.app/android_usb"
    private val pickTreeRequestCode = 9481
    private var methodChannel: MethodChannel? = null
    private var pendingTreePickResult: MethodChannel.Result? = null
    private var usbReceiver: BroadcastReceiver? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Prevent screenshots and hide vault preview in Android Recents
        window.setFlags(
            WindowManager.LayoutParams.FLAG_SECURE,
            WindowManager.LayoutParams.FLAG_SECURE
        )
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        methodChannel?.setMethodCallHandler { call, result ->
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

        registerUsbReceiver()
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
                        methodChannel?.invokeMethod("onUsbConnected", null)
                    }
                } else if (action == UsbManager.ACTION_USB_DEVICE_DETACHED) {
                    runOnUiThread {
                        methodChannel?.invokeMethod("onUsbDisconnected", null)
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
