package com.caller.ai.telugu_call_assistant

import android.app.Activity
import android.content.Intent
import android.provider.ContactsContract
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CONTACT_CHANNEL = "com.caller.ai.telugu_call_assistant/contacts"
        private const val PICK_CONTACT_REQUEST = 4041
    }

    private var pendingResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CONTACT_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "pickPhoneContact") {
                    if (pendingResult != null) {
                        result.error("BUSY", "Contact picker is already open", null)
                        return@setMethodCallHandler
                    }
                    pendingResult = result
                    val intent = Intent(
                        Intent.ACTION_PICK,
                        ContactsContract.CommonDataKinds.Phone.CONTENT_URI
                    )
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, PICK_CONTACT_REQUEST)
                } else {
                    result.notImplemented()
                }
            }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICK_CONTACT_REQUEST) return

        val callback = pendingResult ?: return
        pendingResult = null

        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            callback.success(null)
            return
        }

        val contactUri = data.data!!
        val projection = arrayOf(
            ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
            ContactsContract.CommonDataKinds.Phone.NUMBER
        )

        try {
            contentResolver.query(contactUri, projection, null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val nameIdx = cursor.getColumnIndex(
                        ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME
                    )
                    val numIdx = cursor.getColumnIndex(
                        ContactsContract.CommonDataKinds.Phone.NUMBER
                    )
                    val name = if (nameIdx >= 0) cursor.getString(nameIdx) else ""
                    val number = if (numIdx >= 0) cursor.getString(numIdx) else ""
                    callback.success(mapOf("name" to (name ?: ""), "number" to (number ?: "")))
                } else {
                    callback.success(null)
                }
            } ?: callback.success(null)
        } catch (e: Exception) {
            callback.error("PICK_FAILED", e.message, null)
        }
    }
}
