package be.heister.volleyace

import android.Manifest
import android.content.Intent
import android.database.Cursor
import android.net.Uri
import android.os.Bundle
import android.os.Build
import android.content.pm.PackageManager
import android.provider.OpenableColumns
import android.speech.SpeechRecognizer
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodChannel
import java.io.File

private const val vaceChannelName = "be.heister.volleyace/vace"
private const val vaceMimeType = "application/vnd.volleyace"

class MainActivity : FlutterActivity() {
	private var pendingVaceUri: Uri? = null
	private var vaceChannel: MethodChannel? = null
	private var pendingBluetoothPermissionResult: MethodChannel.Result? = null

	override fun onCreate(savedInstanceState: Bundle?) {
		val launchIntent = intent
		pendingVaceUri = launchIntent?.data?.takeIf { uri ->
			uri.lastPathSegment?.endsWith(".vace", ignoreCase = true) == true ||
				launchIntent.type == vaceMimeType
		}
		super.onCreate(savedInstanceState)
	}

	override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
		super.configureFlutterEngine(flutterEngine)
		MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "be.heister.volleyace/voice")
			.setMethodCallHandler { call, result ->
				when (call.method) {
					"isOnDeviceRecognitionAvailable" -> result.success(
						Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
							SpeechRecognizer.isOnDeviceRecognitionAvailable(this),
					)
					"requestBluetoothConnectPermission" -> requestBluetoothConnectPermission(result)
					else -> result.notImplemented()
				}
			}
		vaceChannel = MethodChannel(
			flutterEngine.dartExecutor.binaryMessenger,
			vaceChannelName,
		).also { channel ->
			channel.setMethodCallHandler { call, result ->
				if (call.method != "takeInitialVaceFile") {
					result.notImplemented()
					return@setMethodCallHandler
				}
				val uri = pendingVaceUri ?: intent?.data?.takeIf(::isVaceUri)
				pendingVaceUri = null
				if (uri == null) {
					result.success(null)
					return@setMethodCallHandler
				}
				try {
					result.success(readVacePayload(uri))
				} catch (error: Exception) {
					result.error("vace_read_failed", error.message, null)
				}
			}
		}
	}

	private fun requestBluetoothConnectPermission(result: MethodChannel.Result) {
		if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
			checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) ==
				PackageManager.PERMISSION_GRANTED
		) {
			result.success(true)
			return
		}
		if (pendingBluetoothPermissionResult != null) {
			result.error("permission_request_in_progress", "Bluetooth-Berechtigung wird bereits angefragt", null)
			return
		}
		pendingBluetoothPermissionResult = result
		requestPermissions(
			arrayOf(Manifest.permission.BLUETOOTH_CONNECT),
			bluetoothPermissionRequestCode,
		)
	}

	override fun onRequestPermissionsResult(
		requestCode: Int,
		permissions: Array<out String>,
		grantResults: IntArray,
	) {
		super.onRequestPermissionsResult(requestCode, permissions, grantResults)
		if (requestCode != bluetoothPermissionRequestCode) return
		pendingBluetoothPermissionResult?.success(
			grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED,
		)
		pendingBluetoothPermissionResult = null
	}

	override fun onNewIntent(intent: Intent) {
		super.onNewIntent(intent)
		setIntent(intent)
		val uri = intent.data?.takeIf(::isVaceUri) ?: return
		pendingVaceUri = uri
		val channel = vaceChannel ?: return
		try {
			val payload = readVacePayload(uri)
			pendingVaceUri = null
			channel.invokeMethod("openVaceFile", payload)
		} catch (_: Exception) {
			// Dart will show an import error when the pending file is requested.
		}
	}

	private fun isVaceUri(uri: Uri): Boolean =
		uri.lastPathSegment?.endsWith(".vace", ignoreCase = true) == true ||
			contentResolver.getType(uri) == vaceMimeType

	private fun readVacePayload(uri: Uri): Map<String, Any> {
		val fileName = contentResolver.query(
			uri,
			arrayOf(OpenableColumns.DISPLAY_NAME),
			null,
			null,
			null,
		)?.use { cursor: Cursor ->
			if (cursor.moveToFirst()) {
				cursor.getString(cursor.getColumnIndexOrThrow(OpenableColumns.DISPLAY_NAME))
			} else {
				null
			}
		} ?: uri.lastPathSegment ?: "volleyace.vace"
		val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
			?: if (uri.scheme == "file") File(uri.path!!).readBytes() else null
			?: throw IllegalArgumentException("Dateiinhalt nicht verfügbar")
		return mapOf("name" to fileName, "content" to bytes)
	}

	private companion object {
		const val bluetoothPermissionRequestCode = 9412
	}
}