package com.easyclash.easyclash

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.VpnService
import android.os.Build
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    companion object {
        private const val METHOD_CHANNEL = "com.easyclash/vpn"
        private const val EVENT_CHANNEL = "com.easyclash/vpn_events"
        private const val REQ_VPN_PERMISSION = 9001
        private const val REQ_NOTIFICATION_PERMISSION = 9002
    }

    private var pendingConnectArgs: Map<String, Any?>? = null
    private var pendingConnectResult: MethodChannel.Result? = null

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
        val server = (args["server"] as? String)?.trim().orEmpty()
        val username = (args["username"] as? String)?.trim().orEmpty()
        val password = (args["password"] as? String).orEmpty()

        if (server.isEmpty() || username.isEmpty() || password.isEmpty()) {
            result.error("INVALID_ARGS", "服务器地址、账号和密码不能为空", null)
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
        val intent = Intent(this, EasyVpnService::class.java).apply {
            action = EasyVpnService.ACTION_START
            putExtra(EasyVpnService.EXTRA_SERVER, (args["server"] as? String)?.trim().orEmpty())
            putExtra(EasyVpnService.EXTRA_USERNAME, (args["username"] as? String)?.trim().orEmpty())
            putExtra(EasyVpnService.EXTRA_PASSWORD, (args["password"] as? String).orEmpty())
            putExtra(EasyVpnService.EXTRA_PROFILE_NAME, (args["profileName"] as? String)?.trim().orEmpty())
            putExtra(EasyVpnService.EXTRA_DNS_SERVERS, (args["dnsServers"] as? String)?.trim().orEmpty())
            putExtra(EasyVpnService.EXTRA_DEBUG_MODE, (args["debugMode"] as? Boolean) ?: false)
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
        }
    }
}
