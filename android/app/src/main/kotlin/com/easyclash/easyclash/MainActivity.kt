package com.easyclash.easyclash

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.net.VpnService
import android.os.Build
import android.provider.OpenableColumns
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {

    companion object {
        private const val METHOD_CHANNEL = "com.easyclash/vpn"
        private const val EVENT_CHANNEL = "com.easyclash/vpn_events"
        private const val REQ_VPN_PERMISSION = 9001
        private const val REQ_NOTIFICATION_PERMISSION = 9002
        private const val REQ_PICK_CLASH_FILE = 9003
        private const val MAX_CLASH_CONFIG_BYTES = 10 * 1024 * 1024
    }

    private var pendingConnectArgs: Map<String, Any?>? = null
    private var pendingConnectResult: MethodChannel.Result? = null
    private var pendingFilePickResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "connect" -> {
                        val args = call.arguments as? Map<*, *>
                        if (args == null) {
                            result.error("INVALID_ARGS", "缺少连接参数", null)
                            return@setMethodCallHandler
                        }
                        val typedArgs = args.entries.associate { (k, v) -> k.toString() to v }
                        handleConnect(typedArgs, result)
                    }

                    "disconnect" -> {
                        handleDisconnect(result)
                    }

                    "getStatus" -> {
                        result.success(VpnStateHolder.snapshotMap())
                    }

                    "clearLogs" -> {
                        VpnStateHolder.clearLogs()
                        result.success(true)
                    }

                    "refreshGoLogs" -> {
                        Thread({
                            VpnStateHolder.appendGoLogcat()
                        }, "easyclash-golog-reader").start()
                        result.success(true)
                    }

                    "pickClashConfigFile" -> {
                        handlePickClashConfigFile(result)
                    }

                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    VpnStateHolder.setEventSink(events)
                }

                override fun onCancel(arguments: Any?) {
                    VpnStateHolder.setEventSink(null)
                }
            })
    }

    private fun handleConnect(args: Map<String, Any?>, result: MethodChannel.Result) {
        val mode = (args["mode"] as? String)?.trim()?.ifEmpty { EasyVpnService.MODE_EASYCONNECT }
            ?: EasyVpnService.MODE_EASYCONNECT
        val server = (args["server"] as? String)?.trim().orEmpty()
        val username = (args["username"] as? String)?.trim().orEmpty()
        val password = (args["password"] as? String).orEmpty()
        val clashConfig = (args["clashConfig"] as? String).orEmpty()

        val needsEasyConnect = mode == EasyVpnService.MODE_EASYCONNECT || mode == EasyVpnService.MODE_DUAL
        val needsClash = mode == EasyVpnService.MODE_CLASH || mode == EasyVpnService.MODE_DUAL

        if (needsEasyConnect && (server.isEmpty() || username.isEmpty() || password.isEmpty())) {
            result.error("INVALID_ARGS", "EasyConnect 服务器地址、账号和密码不能为空", null)
            return
        }
        if (needsClash && clashConfig.isBlank()) {
            result.error("INVALID_ARGS", "Clash 配置不能为空，请先添加并拉取 Clash 订阅", null)
            return
        }

        requestNotificationPermissionIfNeeded()

        val prepareIntent = VpnService.prepare(this)
        if (prepareIntent != null) {
            pendingConnectResult?.error("CANCELLED", "被新的连接请求替代", null)
            pendingConnectArgs = args
            pendingConnectResult = result
            @Suppress("DEPRECATION")
            startActivityForResult(prepareIntent, REQ_VPN_PERMISSION)
            return
        }

        startVpnService(args)
        result.success(true)
    }

    private fun handleDisconnect(result: MethodChannel.Result) {
        if (VpnStateHolder.currentState() == VpnState.DISCONNECTED ||
            VpnStateHolder.currentState() == VpnState.ERROR
        ) {
            VpnStateHolder.updateState(
                newState = VpnState.DISCONNECTED,
                clientIp = "",
                connectedAtMs = 0L,
                errorMessage = "",
            )
            result.success(true)
            return
        }

        val stopIntent = Intent(this, EasyVpnService::class.java).apply {
            action = EasyVpnService.ACTION_STOP
        }
        startService(stopIntent)
        result.success(true)
    }

    private fun startVpnService(args: Map<String, Any?>) {
        val mode = (args["mode"] as? String)?.trim()?.ifEmpty { EasyVpnService.MODE_EASYCONNECT }
            ?: EasyVpnService.MODE_EASYCONNECT
        val clashConfig = (args["clashConfig"] as? String).orEmpty()
        val mihomoPort = (args["mihomoPort"] as? Number)?.toInt() ?: 7890

        var clashConfigPath = ""
        if (clashConfig.isNotBlank()) {
            val workDir = File(filesDir, "mihomo").apply { mkdirs() }
            val pendingFile = File(workDir, "pending_config.yaml")
            pendingFile.writeText(clashConfig, Charsets.UTF_8)
            clashConfigPath = pendingFile.absolutePath
        }

        val intent = Intent(this, EasyVpnService::class.java).apply {
            action = EasyVpnService.ACTION_START
            putExtra(EasyVpnService.EXTRA_MODE, mode)
            putExtra(EasyVpnService.EXTRA_SERVER, (args["server"] as? String)?.trim().orEmpty())
            putExtra(EasyVpnService.EXTRA_USERNAME, (args["username"] as? String)?.trim().orEmpty())
            putExtra(EasyVpnService.EXTRA_PASSWORD, (args["password"] as? String).orEmpty())
            putExtra(EasyVpnService.EXTRA_PROFILE_NAME, (args["profileName"] as? String)?.trim().orEmpty())
            putExtra(EasyVpnService.EXTRA_DNS_SERVERS, (args["dnsServers"] as? String)?.trim().orEmpty())
            putExtra(EasyVpnService.EXTRA_DEBUG_MODE, (args["debugMode"] as? Boolean) ?: false)
            putExtra(EasyVpnService.EXTRA_CLASH_CONFIG_PATH, clashConfigPath)
            putExtra(EasyVpnService.EXTRA_MIHOMO_PORT, mihomoPort)
            putExtra(
                EasyVpnService.EXTRA_AUTO_EASYCONNECT_RULES,
                (args["autoEasyConnectRules"] as? Boolean) ?: true,
            )
        }
        ContextCompat.startForegroundService(this, intent)
    }

    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) {
                ActivityCompat.requestPermissions(
                    this,
                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                    REQ_NOTIFICATION_PERMISSION,
                )
            }
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_VPN_PERMISSION) {
            val args = pendingConnectArgs
            val result = pendingConnectResult
            pendingConnectArgs = null
            pendingConnectResult = null

            if (result == null) return

            if (resultCode == Activity.RESULT_OK && args != null) {
                startVpnService(args)
                result.success(true)
            } else {
                VpnStateHolder.addLog("用户拒绝了 VPN 授权")
                result.error("PERMISSION_DENIED", "未授予系统 VPN 权限", null)
            }
        } else if (requestCode == REQ_PICK_CLASH_FILE) {
            val result = pendingFilePickResult
            pendingFilePickResult = null
            if (result == null) return

            val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (uri == null) {
                result.success(null)
                return
            }

            readPickedFileAsync(uri, result)
        }
    }

    private fun handlePickClashConfigFile(result: MethodChannel.Result) {
        pendingFilePickResult?.error("CANCELLED", "被新的文件选择请求替代", null)
        pendingFilePickResult = result

        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
        }
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQ_PICK_CLASH_FILE)
        } catch (t: Throwable) {
            pendingFilePickResult = null
            result.error("PICKER_ERROR", "无法打开系统文件选择器: ${t.message}", null)
        }
    }

    private fun readPickedFileAsync(uri: Uri, result: MethodChannel.Result) {
        Thread({
            try {
                val rawName = queryDisplayName(uri)
                val cleanName = rawName.replace(Regex("\\.(yaml|yml)$", RegexOption.IGNORE_CASE), "")
                val bytes = contentResolver.openInputStream(uri)?.use { stream ->
                    val buffer = ByteArray(MAX_CLASH_CONFIG_BYTES + 1)
                    var total = 0
                    while (total < buffer.size) {
                        val read = stream.read(buffer, total, buffer.size - total)
                        if (read <= 0) break
                        total += read
                    }
                    if (total > MAX_CLASH_CONFIG_BYTES) {
                        throw IllegalArgumentException("配置文件过大（超过 10 MB）")
                    }
                    buffer.copyOf(total)
                } ?: throw IllegalStateException("无法读取所选文件")

                val content = bytes.toString(Charsets.UTF_8)
                runOnUiThread {
                    result.success(
                        hashMapOf(
                            "name" to cleanName,
                            "content" to content,
                        )
                    )
                }
            } catch (t: Throwable) {
                runOnUiThread {
                    result.error("READ_ERROR", t.message ?: "读取配置文件失败", null)
                }
            }
        }, "easyclash-file-reader").start()
    }

    private fun queryDisplayName(uri: Uri): String {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) {
                val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (idx >= 0) {
                    val value = cursor.getString(idx)
                    if (!value.isNullOrBlank()) return value
                }
            }
        }
        return uri.lastPathSegment?.substringAfterLast('/') ?: "Clash 配置"
    }
}
