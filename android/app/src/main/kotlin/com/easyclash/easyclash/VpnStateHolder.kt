package com.easyclash.easyclash

import android.os.Handler
import android.os.Looper
import android.os.Process
import io.flutter.plugin.common.EventChannel
import java.io.BufferedReader
import java.io.InputStreamReader
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

enum class VpnState(val wireValue: String) {
    DISCONNECTED("disconnected"),
    CONNECTING("connecting"),
    CONNECTED("connected"),
    DISCONNECTING("disconnecting"),
    ERROR("error"),
}

object VpnStateHolder {
    private const val MAX_LOG_LINES = 300

    private val mainHandler = Handler(Looper.getMainLooper())
    private val lock = Any()
    private val logs = ArrayDeque<String>(MAX_LOG_LINES)
    private val seenGoLogLines = HashSet<String>()
    private val timeFormat = SimpleDateFormat("HH:mm:ss", Locale.US)

    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    private var state: VpnState = VpnState.DISCONNECTED
    private var clientIp: String = ""
    private var server: String = ""
    private var profileName: String = ""
    private var connectedAtMs: Long = 0L
    private var errorMessage: String = ""

    fun setEventSink(sink: EventChannel.EventSink?) {
        eventSink = sink
        if (sink != null) {
            emitSnapshot()
        }
    }

    fun currentState(): VpnState {
        synchronized(lock) {
            return state
        }
    }

    fun updateState(
        newState: VpnState,
        server: String? = null,
        profileName: String? = null,
        clientIp: String? = null,
        connectedAtMs: Long? = null,
        errorMessage: String? = null,
    ) {
        synchronized(lock) {
            state = newState
            if (server != null) this.server = server
            if (profileName != null) this.profileName = profileName
            if (clientIp != null) this.clientIp = clientIp
            if (connectedAtMs != null) this.connectedAtMs = connectedAtMs
            if (errorMessage != null) this.errorMessage = errorMessage
        }
        emitSnapshot()
    }

    fun addLog(message: String) {
        val clean = message.trim()
        if (clean.isEmpty()) return
        val timestamp = synchronized(lock) {
            val line = "[${timeFormat.format(Date())}] $clean"
            appendLogLocked(line)
            line
        }
        if (timestamp.isNotEmpty()) {
            emitSnapshot()
        }
    }

    fun clearLogs() {
        synchronized(lock) {
            logs.clear()
            seenGoLogLines.clear()
        }
        emitSnapshot()
    }

    fun appendGoLogcat() {
        val pid = Process.myPid()
        val captured = mutableListOf<String>()
        var process: java.lang.Process? = null
        try {
            process = Runtime.getRuntime().exec(
                arrayOf("logcat", "-d", "-t", "50", "--pid=$pid", "GoLog:V", "*:S")
            )
            BufferedReader(InputStreamReader(process.inputStream)).use { reader ->
                reader.lineSequence().forEach { line ->
                    if (line.contains("GoLog") && !line.startsWith("---")) {
                        captured.add(line.trim())
                    }
                }
            }
            process.waitFor()
        } catch (_: Throwable) {
            // Best-effort logcat capture; ignore if unavailable.
        } finally {
            process?.destroy()
        }

        if (captured.isEmpty()) return

        var added = false
        synchronized(lock) {
            for (raw in captured) {
                if (seenGoLogLines.add(raw)) {
                    val idx = raw.indexOf("GoLog")
                    val content = if (idx >= 0) raw.substring(idx) else raw
                    appendLogLocked(content)
                    added = true
                }
            }
            if (seenGoLogLines.size > MAX_LOG_LINES * 2) {
                seenGoLogLines.clear()
            }
        }
        if (added) {
            emitSnapshot()
        }
    }

    fun snapshotMap(): Map<String, Any> {
        synchronized(lock) {
            return hashMapOf(
                "state" to state.wireValue,
                "clientIp" to clientIp,
                "server" to server,
                "profileName" to profileName,
                "connectedAtMs" to connectedAtMs,
                "error" to errorMessage,
                "logs" to logs.toList(),
            )
        }
    }

    private fun appendLogLocked(line: String) {
        if (logs.size >= MAX_LOG_LINES) {
            logs.removeFirst()
        }
        logs.addLast(line)
    }

    private fun emitSnapshot() {
        val sink = eventSink ?: return
        val snapshot = snapshotMap()
        mainHandler.post {
            try {
                sink.success(snapshot)
            } catch (_: Throwable) {
            }
        }
    }
}
