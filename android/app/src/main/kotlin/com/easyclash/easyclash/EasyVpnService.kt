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
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.util.Patterns
import androidx.core.app.NotificationCompat
import mobile.Mobile
import java.io.BufferedReader
import java.io.File
import java.io.FileOutputStream
import java.io.InputStreamReader
import java.net.InetSocketAddress
import java.net.Socket
import java.util.concurrent.atomic.AtomicBoolean

class EasyVpnService : VpnService() {

    companion object {
        const val ACTION_START = "com.easyclash.easyclash.START_VPN"
        const val ACTION_STOP = "com.easyclash.easyclash.STOP_VPN"

        const val EXTRA_MODE = "mode"
        const val EXTRA_SERVER = "server"
        const val EXTRA_USERNAME = "username"
        const val EXTRA_PASSWORD = "password"
        const val EXTRA_PROFILE_NAME = "profileName"
        const val EXTRA_DNS_SERVERS = "dnsServers"
        const val EXTRA_DEBUG_MODE = "debugMode"
        const val EXTRA_CLASH_CONFIG = "clashConfig"
        const val EXTRA_CLASH_CONFIG_PATH = "clashConfigPath"
        const val EXTRA_MIHOMO_PORT = "mihomoPort"
        const val EXTRA_AUTO_EASYCONNECT_RULES = "autoEasyConnectRules"

        const val MODE_EASYCONNECT = "easyconnect"
        const val MODE_CLASH = "clash"
        const val MODE_DUAL = "dual"

        const val AUTO_RULES_PLACEHOLDER = "#__AUTO_EASYCONNECT_RULES__"

        private const val CHANNEL_ID = "easyclash_vpn_channel"
        private const val NOTIFICATION_ID = 1001
        private const val TUN_MTU = 1400
        private const val MIHOMO_DNS_ADDR = "127.0.0.1:1053"
        private const val EASYCONNECT_SOCKS_ADDR = "127.0.0.1:1080"
    }

    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var tunInterface: ParcelFileDescriptor? = null

    @Volatile
    private var workerThread: Thread? = null

    @Volatile
    private var stackThread: Thread? = null

    @Volatile
    private var mihomoProcess: Process? = null

    @Volatile
    private var lastMihomoErrorLine: String = ""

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
                val mode = intent.getStringExtra(EXTRA_MODE)?.trim()?.ifEmpty { MODE_EASYCONNECT }
                    ?: MODE_EASYCONNECT
                val server = intent.getStringExtra(EXTRA_SERVER)?.trim().orEmpty()
                val username = intent.getStringExtra(EXTRA_USERNAME)?.trim().orEmpty()
                val password = intent.getStringExtra(EXTRA_PASSWORD).orEmpty()
                val profileName = intent.getStringExtra(EXTRA_PROFILE_NAME)?.trim().orEmpty()
                val dnsServers = intent.getStringExtra(EXTRA_DNS_SERVERS)?.trim().orEmpty()
                val debugMode = intent.getBooleanExtra(EXTRA_DEBUG_MODE, false)
                val clashConfigPath = intent.getStringExtra(EXTRA_CLASH_CONFIG_PATH).orEmpty()
                val inlineClashConfig = intent.getStringExtra(EXTRA_CLASH_CONFIG).orEmpty()
                val mihomoPort = intent.getIntExtra(EXTRA_MIHOMO_PORT, 7890).coerceIn(1024, 65535)
                val autoEasyConnectRules = intent.getBooleanExtra(EXTRA_AUTO_EASYCONNECT_RULES, true)

                val clashConfig = when {
                    clashConfigPath.isNotEmpty() -> {
                        try {
                            File(clashConfigPath).readText(Charsets.UTF_8)
                        } catch (_: Throwable) {
                            inlineClashConfig
                        }
                    }
                    else -> inlineClashConfig
                }

                val needsEasyConnect = mode == MODE_EASYCONNECT || mode == MODE_DUAL
                val needsClash = mode == MODE_CLASH || mode == MODE_DUAL

                if (needsEasyConnect && (server.isEmpty() || username.isEmpty() || password.isEmpty())) {
                    VpnStateHolder.updateState(
                        newState = VpnState.ERROR,
                        errorMessage = "EasyConnect 服务器地址、账号或密码不能为空",
                    )
                    stopSelf()
                    return START_NOT_STICKY
                }
                if (needsClash && clashConfig.isBlank()) {
                    VpnStateHolder.updateState(
                        newState = VpnState.ERROR,
                        errorMessage = "Clash 配置文件不能为空",
                    )
                    stopSelf()
                    return START_NOT_STICKY
                }

                startForegroundCompat(
                    buildNotification(
                        title = "EasyClash 正在连接",
                        content = profileName.ifEmpty { server.ifEmpty { "Clash Meta" } },
                    )
                )

                startVpn(
                    mode = mode,
                    server = server,
                    username = username,
                    password = password,
                    profileName = profileName.ifEmpty { server.ifEmpty { "EasyClash" } },
                    dnsServers = dnsServers,
                    debugMode = debugMode,
                    clashConfig = clashConfig,
                    mihomoPort = mihomoPort,
                    autoEasyConnectRules = autoEasyConnectRules,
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
        mode: String,
        server: String,
        username: String,
        password: String,
        profileName: String,
        dnsServers: String,
        debugMode: Boolean,
        clashConfig: String,
        mihomoPort: Int,
        autoEasyConnectRules: Boolean,
    ) {
        cleanupNativeSession()
        isStopping.set(false)
        lastMihomoErrorLine = ""

        val displayServer = when (mode) {
            MODE_CLASH -> "Clash Meta"
            MODE_DUAL -> "$server + Clash Meta"
            else -> server
        }

        VpnStateHolder.updateState(
            newState = VpnState.CONNECTING,
            server = displayServer,
            profileName = profileName,
            clientIp = "",
            connectedAtMs = 0L,
            errorMessage = "",
        )

        val thread = Thread({
            try {
                when (mode) {
                    MODE_EASYCONNECT -> startEasyConnectOnly(
                        server = server,
                        username = username,
                        password = password,
                        profileName = profileName,
                        dnsServers = dnsServers,
                        debugMode = debugMode,
                    )

                    MODE_CLASH -> startClashMode(
                        profileName = profileName,
                        clashConfig = clashConfig,
                        mihomoPort = mihomoPort,
                        clientIp = "198.18.0.1",
                        modeLabel = "Clash Meta",
                    )

                    MODE_DUAL -> startDualMode(
                        server = server,
                        username = username,
                        password = password,
                        profileName = profileName,
                        debugMode = debugMode,
                        clashConfig = clashConfig,
                        mihomoPort = mihomoPort,
                        autoEasyConnectRules = autoEasyConnectRules,
                    )

                    else -> failStart("不支持的连接模式: $mode")
                }
            } catch (t: Throwable) {
                VpnStateHolder.appendGoLogcat()
                failStart("连接过程异常: ${t.message ?: t.javaClass.simpleName}")
            }
        }, "easyclash-vpn-worker")

        workerThread = thread
        thread.start()
    }

    private fun startEasyConnectOnly(
        server: String,
        username: String,
        password: String,
        profileName: String,
        dnsServers: String,
        debugMode: Boolean,
    ) {
        VpnStateHolder.addLog("开始连接 EasyConnect: $server (账号: $username)")
        val clientIp = loginEasyConnect(server, username, password, debugMode) ?: return

        VpnStateHolder.addLog("认证成功，分配虚拟 IP: $clientIp")
        val serverRoutes = Mobile.getRoutes().orEmpty().trim()
        val serverDns = Mobile.getDNSServers().orEmpty().trim()
        val resourceSummary = Mobile.getResourceSummary().orEmpty().trim()
        if (resourceSummary.isNotEmpty()) {
            VpnStateHolder.addLog(resourceSummary)
        }

        val pfd = establishSplitTunnelInterface(
            profileName = profileName,
            clientIp = clientIp,
            serverRoutes = serverRoutes,
            serverDns = serverDns,
            customDnsServers = dnsServers,
        ) ?: run {
            failStart("无法创建 VPN TUN 接口，请确认已授予 VPN 权限")
            return
        }

        tunInterface = pfd
        updateNotification(
            title = "EasyClash 已连接 ($profileName)",
            content = "EasyConnect: $clientIp • $server",
        )
        VpnStateHolder.updateState(
            newState = VpnState.CONNECTED,
            clientIp = clientIp,
            connectedAtMs = System.currentTimeMillis(),
            errorMessage = "",
        )
        VpnStateHolder.addLog("VPN 隧道已启动 (MTU=$TUN_MTU)")
        VpnStateHolder.appendGoLogcat()

        val tunFd = pfd.fd.toLong()
        launchStackThread {
            Mobile.startStack(tunFd)
        }
    }

    private fun startDualMode(
        server: String,
        username: String,
        password: String,
        profileName: String,
        debugMode: Boolean,
        clashConfig: String,
        mihomoPort: Int,
        autoEasyConnectRules: Boolean,
    ) {
        VpnStateHolder.addLog("[融合模式] 第一步：登录 EasyConnect $server (账号: $username)")
        val clientIp = loginEasyConnect(server, username, password, debugMode) ?: return
        VpnStateHolder.addLog("EasyConnect 认证成功，虚拟 IP: $clientIp")

        val serverRoutes = Mobile.getRoutes().orEmpty().trim()
        val domainResources = Mobile.getDomainResources().orEmpty().trim()
        val resourceSummary = Mobile.getResourceSummary().orEmpty().trim()
        if (resourceSummary.isNotEmpty()) {
            VpnStateHolder.addLog(resourceSummary)
        }

        val proxyErr = Mobile.startProxy(EASYCONNECT_SOCKS_ADDR).orEmpty().trim()
        if (proxyErr.isNotEmpty()) {
            failStart("启动 EasyConnect SOCKS5 代理失败: $proxyErr")
            return
        }
        if (!waitForTcpPort("127.0.0.1", 1080, 4000L, null)) {
            failStart("EasyConnect 本地 SOCKS5 (127.0.0.1:1080) 未就绪")
            return
        }
        VpnStateHolder.addLog("EasyConnect SOCKS5 已就绪: $EASYCONNECT_SOCKS_ADDR")

        val resolvedConfig = injectAutoEasyConnectRules(
            clashConfig = clashConfig,
            autoEnabled = autoEasyConnectRules,
            serverRoutes = serverRoutes,
            domainResources = domainResources,
        )

        startClashMode(
            profileName = profileName,
            clashConfig = resolvedConfig,
            mihomoPort = mihomoPort,
            clientIp = "$clientIp / 198.18.0.1",
            modeLabel = "融合双核",
        )
    }

    private fun startClashMode(
        profileName: String,
        clashConfig: String,
        mihomoPort: Int,
        clientIp: String,
        modeLabel: String,
    ) {
        if (isStopping.get()) return

        VpnStateHolder.addLog("[$modeLabel] 准备 GeoIP/GeoSite 数据库并启动 Clash Meta (mihomo)...")
        val proc = startMihomoProcess(clashConfig) ?: return
        mihomoProcess = proc

        if (!waitForTcpPort("127.0.0.1", mihomoPort, 15000L, proc)) {
            val detail = lastMihomoErrorLine.ifBlank {
                if (!proc.isAlive) "内核已退出 (code=${proc.exitValue()})" else "127.0.0.1:$mihomoPort 未监听"
            }
            failStart("Clash Meta 启动失败: $detail")
            return
        }
        VpnStateHolder.addLog("Clash Meta 已就绪 (mixed-port: 127.0.0.1:$mihomoPort, DNS: $MIHOMO_DNS_ADDR)")

        if (isStopping.get()) return

        val pfd = establishClashTunInterface(profileName) ?: run {
            failStart("无法创建 VPN TUN 接口，请确认已授予 VPN 权限")
            return
        }

        tunInterface = pfd
        updateNotification(
            title = "EasyClash 已连接 ($modeLabel)",
            content = "$profileName • $clientIp",
        )
        VpnStateHolder.updateState(
            newState = VpnState.CONNECTED,
            clientIp = clientIp,
            connectedAtMs = System.currentTimeMillis(),
            errorMessage = "",
        )
        VpnStateHolder.addLog("[$modeLabel] TUN 桥接已启动 (MTU=$TUN_MTU)")
        VpnStateHolder.appendGoLogcat()

        val tunFd = pfd.fd.toLong()
        val socksAddr = "127.0.0.1:$mihomoPort"
        launchStackThread {
            Mobile.startTun2Socks(tunFd, socksAddr, MIHOMO_DNS_ADDR)
        }
    }

    private fun loginEasyConnect(
        server: String,
        username: String,
        password: String,
        debugMode: Boolean,
    ): String? {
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
            return null
        }

        if (clientIp.isNullOrBlank()) {
            VpnStateHolder.appendGoLogcat()
            failStart("EasyConnect 登录失败，请检查服务器地址/端口、账号密码或网络连接")
            return null
        }
        return clientIp.trim()
    }

    private fun ensureGeoAssets(workDir: File) {
        val assetNames = listOf("geoip.metadb", "geosite.dat")
        for (name in assetNames) {
            val dest = File(workDir, name)
            if (dest.exists() && dest.length() > 1024L) continue
            val tmp = File(workDir, "$name.tmp")
            try {
                assets.open("mihomo/$name").use { input ->
                    FileOutputStream(tmp).use { output ->
                        input.copyTo(output)
                        output.flush()
                    }
                }
                if (dest.exists()) {
                    dest.delete()
                }
                if (!tmp.renameTo(dest)) {
                    tmp.copyTo(dest, overwrite = true)
                    tmp.delete()
                }
                VpnStateHolder.addLog("已初始化内置数据库: $name (${dest.length()} bytes)")
            } catch (t: Throwable) {
                tmp.delete()
                VpnStateHolder.addLog("复制数据库 $name 失败: ${t.message}")
            }
        }
    }

    private fun startMihomoProcess(clashConfig: String): Process? {
        val binary = File(applicationInfo.nativeLibraryDir, "libmihomo.so")
        if (!binary.exists()) {
            failStart("未找到 Clash Meta 内核文件: ${binary.absolutePath}")
            return null
        }
        if (!binary.canExecute()) {
            try {
                binary.setExecutable(true)
            } catch (_: Throwable) {
            }
        }

        val workDir = File(filesDir, "mihomo").apply { mkdirs() }
        ensureGeoAssets(workDir)

        val configFile = File(workDir, "config.yaml")
        configFile.writeText(clashConfig, Charsets.UTF_8)

        val process = ProcessBuilder(
            binary.absolutePath,
            "-d",
            workDir.absolutePath,
            "-f",
            configFile.absolutePath,
        )
            .directory(workDir)
            .redirectErrorStream(true)
            .start()

        Thread({
            try {
                BufferedReader(InputStreamReader(process.inputStream)).use { reader ->
                    var line = reader.readLine()
                    while (line != null) {
                        val trimmed = line.trim()
                        if (trimmed.isNotEmpty()) {
                            if (trimmed.contains("error", ignoreCase = true) ||
                                trimmed.contains("fatal", ignoreCase = true)
                            ) {
                                lastMihomoErrorLine = trimmed
                            }
                            VpnStateHolder.addLog("[mihomo] $trimmed")
                        }
                        line = reader.readLine()
                    }
                }
            } catch (_: Throwable) {
            }
            if (!isStopping.get()) {
                val exitCode = try {
                    process.exitValue()
                } catch (_: Throwable) {
                    -1
                }
                if (exitCode != 0 && VpnStateHolder.currentState() == VpnState.CONNECTED) {
                    VpnStateHolder.addLog("[mihomo] 进程意外退出 (code=$exitCode)")
                    stopVpn(reason = "Clash Meta 内核意外退出 (code=$exitCode)", isError = true)
                }
            }
        }, "easyclash-mihomo-log").start()

        return process
    }

    private fun injectAutoEasyConnectRules(
        clashConfig: String,
        autoEnabled: Boolean,
        serverRoutes: String,
        domainResources: String,
    ): String {
        if (!clashConfig.contains(AUTO_RULES_PLACEHOLDER)) {
            return clashConfig
        }
        if (!autoEnabled) {
            return clashConfig.replace(AUTO_RULES_PLACEHOLDER, "")
        }

        val generated = mutableListOf<String>()
        if (domainResources.isNotBlank()) {
            for (raw in domainResources.split(',')) {
                var domain = raw.trim().lowercase()
                if (domain.isEmpty()) continue
                if (domain.startsWith("*.")) {
                    domain = domain.substring(2)
                } else if (domain.startsWith(".")) {
                    domain = domain.substring(1)
                }
                if (domain.isNotEmpty() && !domain.contains('*')) {
                    generated.add("  - DOMAIN-SUFFIX,$domain,EASYCONNECT")
                }
            }
        }
        if (serverRoutes.isNotBlank()) {
            for (raw in serverRoutes.split(',')) {
                val cidr = raw.trim()
                if (cidr.isNotEmpty()) {
                    val normalized = if (cidr.contains('/')) cidr else "$cidr/32"
                    generated.add("  - IP-CIDR,$normalized,EASYCONNECT,no-resolve")
                }
            }
        }

        VpnStateHolder.addLog("已生成 ${generated.size} 条 EasyConnect 自动分流规则")
        return clashConfig.replace(AUTO_RULES_PLACEHOLDER, generated.joinToString("\n"))
    }

    private fun waitForTcpPort(
        host: String,
        port: Int,
        timeoutMs: Long,
        watchedProcess: Process?,
    ): Boolean {
        val deadline = System.currentTimeMillis() + timeoutMs
        while (System.currentTimeMillis() < deadline && !isStopping.get()) {
            if (watchedProcess != null && !watchedProcess.isAlive) {
                try {
                    Thread.sleep(150)
                } catch (_: InterruptedException) {
                }
                return false
            }
            try {
                Socket().use { socket ->
                    socket.connect(InetSocketAddress(host, port), 300)
                    return true
                }
            } catch (_: Throwable) {
                try {
                    Thread.sleep(150)
                } catch (_: InterruptedException) {
                    return false
                }
            }
        }
        return false
    }

    private fun launchStackThread(runner: () -> Unit) {
        val stack = Thread({
            try {
                runner()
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
                    stopServiceSafely()
                }
            }
        }, "easyclash-tun-stack")
        stackThread = stack
        stack.start()
    }

    private fun failStart(message: String) {
        VpnStateHolder.addLog(message)
        cleanupNativeSession()
        VpnStateHolder.updateState(
            newState = VpnState.ERROR,
            clientIp = "",
            connectedAtMs = 0L,
            errorMessage = message,
        )
        stopServiceSafely()
    }

    private fun establishSplitTunnelInterface(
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

    private fun establishClashTunInterface(profileName: String): ParcelFileDescriptor? {
        val builder = Builder()
            .setSession(profileName)
            .setMtu(TUN_MTU)
            .addAddress("198.18.0.1", 30)
            .addRoute("0.0.0.0", 0)
            .addDnsServer("198.18.0.2")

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
            stopServiceSafely()
        }, "easyclash-vpn-stop").start()
    }

    private fun cleanupNativeSession() {
        try {
            mihomoProcess?.destroy()
        } catch (_: Throwable) {
        } finally {
            mihomoProcess = null
        }
        try {
            Mobile.stopTun2Socks()
        } catch (_: Throwable) {
        }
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

    private fun stopServiceSafely() {
        mainHandler.post {
            try {
                stopForegroundCompat()
            } catch (_: Throwable) {
            }
            try {
                stopSelf()
            } catch (_: Throwable) {
            }
        }
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java) ?: return
            val channel = NotificationChannel(
                CHANNEL_ID,
                "EasyClash VPN 状态",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "显示 EasyClash VPN 连接状态"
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
