package com.easyclash.easyclash

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import android.util.Patterns
import androidx.core.app.NotificationCompat
import mobile.Mobile
import java.util.concurrent.atomic.AtomicBoolean

class EasyVpnService : VpnService() {

    companion object {
        const val ACTION_START = "com.easyclash.easyclash.START_VPN"
        const val ACTION_STOP = "com.easyclash.easyclash.STOP_VPN"

        const val EXTRA_SERVER = "server"
        const val EXTRA_USERNAME = "username"
        const val EXTRA_PASSWORD = "password"
        const val EXTRA_PROFILE_NAME = "profileName"
        const val EXTRA_DNS_SERVERS = "dnsServers"
        const val EXTRA_DEBUG_MODE = "debugMode"

        private const val CHANNEL_ID = "easyclash_vpn_channel"
        private const val NOTIFICATION_ID = 1001
        private const val TUN_MTU = 1400
    }

    @Volatile
    private var tunInterface: ParcelFileDescriptor? = null

    @Volatile
    private var workerThread: Thread? = null

    @Volatile
    private var stackThread: Thread? = null

    private val isStopping = AtomicBoolean(false)

    override fun onCreate() {
        super.onCreate()
        ensureNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopVpn(reason = "用户断开连接", isError = false)
                return START_NOT_STICKY
            }

            ACTION_START -> {
                val server = intent.getStringExtra(EXTRA_SERVER)?.trim().orEmpty()
                val username = intent.getStringExtra(EXTRA_USERNAME)?.trim().orEmpty()
                val password = intent.getStringExtra(EXTRA_PASSWORD).orEmpty()
                val profileName = intent.getStringExtra(EXTRA_PROFILE_NAME)?.trim().orEmpty()
                val dnsServers = intent.getStringExtra(EXTRA_DNS_SERVERS)?.trim().orEmpty()
                val debugMode = intent.getBooleanExtra(EXTRA_DEBUG_MODE, false)

                if (server.isEmpty() || username.isEmpty() || password.isEmpty()) {
                    VpnStateHolder.updateState(
                        newState = VpnState.ERROR,
                        errorMessage = "服务器地址、账号或密码不能为空",
                    )
                    stopSelf()
                    return START_NOT_STICKY
                }

                startForegroundCompat(
                    buildNotification(
                        title = "EasyClash 正在连接",
                        content = server,
                    )
                )

                startVpn(
                    server = server,
                    username = username,
                    password = password,
                    profileName = profileName.ifEmpty { server },
                    dnsServers = dnsServers,
                    debugMode = debugMode,
                )
                return START_NOT_STICKY
            }

            else -> {
                stopSelf()
                return START_NOT_STICKY
            }
        }
    }

    override fun onRevoke() {
        VpnStateHolder.addLog("系统已撤销 VPN 权限")
        stopVpn(reason = "VPN 权限被系统撤销", isError = false)
        super.onRevoke()
    }

    override fun onDestroy() {
        cleanupNativeSession()
        super.onDestroy()
    }

    private fun startVpn(
        server: String,
        username: String,
        password: String,
        profileName: String,
        dnsServers: String,
        debugMode: Boolean,
    ) {
        cleanupNativeSession()
        isStopping.set(false)

        VpnStateHolder.updateState(
            newState = VpnState.CONNECTING,
            server = server,
            profileName = profileName,
            clientIp = "",
            connectedAtMs = 0L,
            errorMessage = "",
        )
        VpnStateHolder.addLog("开始连接 EasyConnect: $server (账号: $username)")

        val thread = Thread({
            try {
                val clientIp = if (debugMode) {
                    VpnStateHolder.addLog("已启用调试日志模式")
                    Mobile.debugLogin(server, username, password)
                } else {
                    Mobile.login(server, username, password)
                }

                if (isStopping.get()) {
                    try {
                        Mobile.logout()
                    } catch (_: Throwable) {
                    }
                    return@Thread
                }

                if (clientIp.isNullOrBlank()) {
                    VpnStateHolder.appendGoLogcat()
                    val errMsg = "登录失败，请检查服务器地址/端口、账号密码或网络连接"
                    VpnStateHolder.addLog(errMsg)
                    VpnStateHolder.updateState(
                        newState = VpnState.ERROR,
                        clientIp = "",
                        connectedAtMs = 0L,
                        errorMessage = errMsg,
                    )
                    stopForegroundCompat()
                    stopSelf()
                    return@Thread
                }

                VpnStateHolder.addLog("认证成功，分配虚拟 IP: $clientIp")
                val serverRoutes = Mobile.getRoutes().orEmpty().trim()
                val serverDns = Mobile.getDNSServers().orEmpty().trim()
                val resourceSummary = Mobile.getResourceSummary().orEmpty().trim()
                if (resourceSummary.isNotEmpty()) {
                    VpnStateHolder.addLog(resourceSummary)
                }

                val pfd = establishTunInterface(
                    profileName = profileName,
                    clientIp = clientIp.trim(),
                    serverRoutes = serverRoutes,
                    serverDns = serverDns,
                    customDnsServers = dnsServers,
                )
                if (pfd == null) {
                    try {
                        Mobile.logout()
                    } catch (_: Throwable) {
                    }
                    val errMsg = "无法创建 VPN TUN 接口，请确认已授予 VPN 权限"
                    VpnStateHolder.addLog(errMsg)
                    VpnStateHolder.updateState(
                        newState = VpnState.ERROR,
                        clientIp = "",
                        connectedAtMs = 0L,
                        errorMessage = errMsg,
                    )
                    stopForegroundCompat()
                    stopSelf()
                    return@Thread
                }

                tunInterface = pfd
                updateNotification(
                    title = "EasyClash 已连接 ($profileName)",
                    content = "虚拟 IP: $clientIp • $server",
                )
                VpnStateHolder.updateState(
                    newState = VpnState.CONNECTED,
                    clientIp = clientIp.trim(),
                    connectedAtMs = System.currentTimeMillis(),
                    errorMessage = "",
                )
                VpnStateHolder.addLog("VPN 隧道已启动 (MTU=$TUN_MTU)")
                VpnStateHolder.appendGoLogcat()

                val tunFd = pfd.fd.toLong()
                val stack = Thread({
                    try {
                        Mobile.startStack(tunFd)
                    } catch (t: Throwable) {
                        if (!isStopping.get()) {
                            VpnStateHolder.addLog("隧道运行异常: ${t.message ?: t.javaClass.simpleName}")
                        }
                    } finally {
                        if (!isStopping.get()) {
                            VpnStateHolder.appendGoLogcat()
                            VpnStateHolder.addLog("VPN 隧道已意外停止")
                            cleanupNativeSession()
                            VpnStateHolder.updateState(
                                newState = VpnState.ERROR,
                                clientIp = "",
                                connectedAtMs = 0L,
                                errorMessage = "VPN 隧道已意外停止，请查看日志",
                            )
                            stopForegroundCompat()
                            stopSelf()
                        }
                    }
                }, "easyclash-tun-stack")
                stackThread = stack
                stack.start()
            } catch (t: Throwable) {
                VpnStateHolder.appendGoLogcat()
                val errMsg = "连接过程异常: ${t.message ?: t.javaClass.simpleName}"
                VpnStateHolder.addLog(errMsg)
                cleanupNativeSession()
                VpnStateHolder.updateState(
                    newState = VpnState.ERROR,
                    clientIp = "",
                    connectedAtMs = 0L,
                    errorMessage = errMsg,
                )
                stopForegroundCompat()
                stopSelf()
            }
        }, "easyclash-vpn-worker")

        workerThread = thread
        thread.start()
    }

    private fun establishTunInterface(
        profileName: String,
        clientIp: String,
        serverRoutes: String,
        serverDns: String,
        customDnsServers: String,
    ): ParcelFileDescriptor? {
        val builder = Builder()
            .setSession(profileName)
            .setMtu(TUN_MTU)
            .addAddress(clientIp, 32)

        val cidrRoutes = parseCidrRoutes(serverRoutes)
        if (cidrRoutes.isNotEmpty()) {
            for ((network, prefix) in cidrRoutes) {
                try {
                    builder.addRoute(network, prefix)
                } catch (t: Throwable) {
                    VpnStateHolder.addLog("忽略无效路由 $network/$prefix: ${t.message}")
                }
            }
            VpnStateHolder.addLog("已加载服务端分流路由 (${cidrRoutes.size} 条)")
        } else {
            builder.addRoute("0.0.0.0", 0)
            VpnStateHolder.addLog("服务端未下发分流路由，使用全局路由 0.0.0.0/0")
        }

        val activeDns = buildList {
            for (dns in parseDnsServers(serverDns)) {
                if (!contains(dns)) add(dns)
            }
            for (dns in parseDnsServers(customDnsServers)) {
                if (!contains(dns)) add(dns)
            }
        }.ifEmpty { listOf("223.5.5.5", "114.114.114.114") }

        for (dns in activeDns) {
            try {
                builder.addDnsServer(dns)
            } catch (t: Throwable) {
                VpnStateHolder.addLog("忽略无效 DNS $dns: ${t.message}")
            }
        }
        VpnStateHolder.addLog("TUN DNS: ${activeDns.joinToString(", ")}")

        // Prevent zju-connect's underlay sockets from routing back into the VPN TUN.
        try {
            builder.addDisallowedApplication(packageName)
        } catch (e: PackageManager.NameNotFoundException) {
            VpnStateHolder.addLog("addDisallowedApplication 失败: ${e.message}")
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            builder.setMetered(false)
        }

        return builder.establish()
    }

    private fun parseCidrRoutes(raw: String): List<Pair<String, Int>> {
        if (raw.isBlank()) return emptyList()
        val routes = mutableListOf<Pair<String, Int>>()
        for (item in raw.split(',')) {
            val trimmed = item.trim()
            if (trimmed.isEmpty()) continue
            val slash = trimmed.indexOf('/')
            val ip = if (slash >= 0) trimmed.substring(0, slash).trim() else trimmed
            val prefix = if (slash >= 0) trimmed.substring(slash + 1).trim().toIntOrNull() else 32
            if (prefix == null || prefix < 0 || prefix > 32) continue
            if (Patterns.IP_ADDRESS.matcher(ip).matches() && !ip.contains(':')) {
                routes.add(ip to prefix)
            }
        }
        return routes
    }

    private fun parseDnsServers(raw: String): List<String> {
        return raw
            .split(',', ';', ' ', '\n', '\t')
            .map { it.trim() }
            .filter { it.isNotEmpty() && Patterns.IP_ADDRESS.matcher(it).matches() && !it.contains(':') }
            .distinct()
    }

    private fun stopVpn(reason: String, isError: Boolean) {
        if (!isStopping.compareAndSet(false, true)) {
            return
        }

        VpnStateHolder.updateState(
            newState = VpnState.DISCONNECTING,
            errorMessage = "",
        )
        VpnStateHolder.addLog("正在断开连接: $reason")

        Thread({
            cleanupNativeSession()
            VpnStateHolder.appendGoLogcat()
            VpnStateHolder.updateState(
                newState = if (isError) VpnState.ERROR else VpnState.DISCONNECTED,
                clientIp = "",
                connectedAtMs = 0L,
                errorMessage = if (isError) reason else "",
            )
            VpnStateHolder.addLog("VPN 已断开")
            stopForegroundCompat()
            stopSelf()
        }, "easyclash-vpn-stop").start()
    }

    private fun cleanupNativeSession() {
        try {
            Mobile.logout()
        } catch (_: Throwable) {
        }
        try {
            tunInterface?.close()
        } catch (_: Throwable) {
        } finally {
            tunInterface = null
        }
        val stack = stackThread
        if (stack != null && stack !== Thread.currentThread() && stack.isAlive) {
            try {
                stack.join(1500)
            } catch (_: InterruptedException) {
            }
        }
        stackThread = null
        workerThread = null
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java) ?: return
            val channel = NotificationChannel(
                CHANNEL_ID,
                "EasyClash VPN 状态",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "显示 EasyConnect VPN 连接状态"
                setShowBadge(false)
            }
            manager.createNotificationChannel(channel)
        }
    }

    private fun buildNotification(title: String, content: String): Notification {
        val openAppIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openPendingIntent = PendingIntent.getActivity(
            this,
            0,
            openAppIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val stopIntent = Intent(this, EasyVpnService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPendingIntent = PendingIntent.getService(
            this,
            1,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(content)
            .setContentIntent(openPendingIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .addAction(0, "断开", stopPendingIntent)
            .build()
    }

    private fun updateNotification(title: String, content: String) {
        val manager = getSystemService(NotificationManager::class.java) ?: return
        manager.notify(NOTIFICATION_ID, buildNotification(title, content))
    }

    private fun startForegroundCompat(notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun stopForegroundCompat() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
    }
}
