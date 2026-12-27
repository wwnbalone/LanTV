package com.lantv.lan_iptv_player

import android.Manifest
import android.app.Activity
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.app.UiModeManager
import android.content.ActivityNotFoundException
import android.content.BroadcastReceiver
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.drawable.Icon
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.OpenableColumns
import android.util.Rational
import android.view.HapticFeedbackConstants
import android.view.textclassifier.TextClassifier
import androidx.annotation.RequiresApi
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.view.WindowCompat
import androidx.lifecycle.Lifecycle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.net.Inet4Address
import java.util.LinkedList
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL_NAME = "lan_iptv/platform"
        private const val ACTION_PIP_CONTROL = "com.lantv.lan_iptv_player.PIP_ACTION"
        private const val EXTRA_PIP_COMMAND = "command"
        private const val REQ_POST_NOTIFICATIONS = 4001
        private const val REQ_PICK_PLAYLIST = 4002
        private const val REQ_PIP_PREV = 5001
        private const val REQ_PIP_TOGGLE = 5002
        private const val REQ_PIP_NEXT = 5003
        private const val MAX_PLAYLIST_BYTES = 20L * 1024L * 1024L
    }

    private var platformChannel: MethodChannel? = null
    private var autoEnterPip: Boolean = false
    private var pipIsPlaying: Boolean = false
    private var pipAspectW: Int = 16
    private var pipAspectH: Int = 9
    private var requestedNotificationPermissionThisSession: Boolean = false
    private var pipReceiverRegistered: Boolean = false
    private var pendingOpenPlayerRequest: Boolean = false
    private var pendingSharedSource: Map<String, String>? = null
    private var flutterReadyForOpenPlayer: Boolean = false
    private var flutterReadyForPlatformEvents: Boolean = false

    private var pendingFilePickerResult: MethodChannel.Result? = null
    private val ioExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    private var activeNsdManager: NsdManager? = null
    private var activeNsdListener: NsdManager.DiscoveryListener? = null
    private val activeNsdCallbacks = mutableListOf<Any>()
    private var activeNsdFinishRunnable: Runnable? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        configureEdgeToEdge()
        handleIncomingIntent(intent, fromNewIntent = false)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingIntent(intent, fromNewIntent = true)
    }

    private fun configureEdgeToEdge() {
        WindowCompat.setDecorFitsSystemWindows(window, false)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isNavigationBarContrastEnforced = false
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.VANILLA_ICE_CREAM) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                @Suppress("DEPRECATION")
                window.isStatusBarContrastEnforced = false
            }
            @Suppress("DEPRECATION")
            window.statusBarColor = Color.TRANSPARENT
            @Suppress("DEPRECATION")
            window.navigationBarColor = Color.TRANSPARENT
        }
    }

    private fun handleIncomingIntent(intent: Intent?, fromNewIntent: Boolean) {
        if (intent == null) return
        if ((intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) {
            return
        }
        if (isOpenPlayerIntent(intent)) {
            clearOpenPlayerIntent(intent)
            if (fromNewIntent && flutterReadyForOpenPlayer && platformChannel != null) {
                platformChannel?.invokeMethod("onOpenPlayerRequested", null)
            } else {
                pendingOpenPlayerRequest = true
            }
            return
        }
        handleSharedSourceIntent(intent, fromNewIntent)
    }

    private fun isOpenPlayerIntent(intent: Intent): Boolean {
        return intent.action == MediaPlaybackService.ACTION_OPEN_PLAYER ||
            intent.getBooleanExtra(MediaPlaybackService.EXTRA_OPEN_PLAYER, false)
    }

    private fun clearOpenPlayerIntent(intent: Intent) {
        intent.removeExtra(MediaPlaybackService.EXTRA_OPEN_PLAYER)
        if (intent.action == MediaPlaybackService.ACTION_OPEN_PLAYER) {
            intent.action = Intent.ACTION_MAIN
        }
    }

    private fun handleSharedSourceIntent(intent: Intent, fromNewIntent: Boolean) {
        val action = intent.action ?: return
        if (action == Intent.ACTION_SEND) {
            val sharedText = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim()
            if (!sharedText.isNullOrEmpty()) {
                intent.removeExtra(Intent.EXTRA_TEXT)
                intent.action = Intent.ACTION_MAIN
                deliverSharedSource(
                    mapOf("kind" to "url", "value" to sharedText, "name" to ""),
                    fromNewIntent = fromNewIntent,
                )
                return
            }
            val streamUri = readParcelableUri(intent, Intent.EXTRA_STREAM)
            if (streamUri != null) {
                intent.removeExtra(Intent.EXTRA_STREAM)
                intent.action = Intent.ACTION_MAIN
                processSharedUri(streamUri, fromNewIntent)
            }
        } else if (action == Intent.ACTION_VIEW) {
            val dataUri = intent.data ?: return
            val scheme = dataUri.scheme?.lowercase() ?: ""
            if (scheme == "content" || scheme == "file" || scheme == "http" || scheme == "https") {
                intent.data = null
                intent.action = Intent.ACTION_MAIN
                processSharedUri(dataUri, fromNewIntent)
            }
        }
    }

    private fun readParcelableUri(intent: Intent, key: String): Uri? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(key, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(key)
        }
    }

    private fun processSharedUri(uri: Uri, fromNewIntent: Boolean) {
        val scheme = uri.scheme?.lowercase() ?: ""
        if (scheme == "http" || scheme == "https") {
            deliverSharedSource(
                mapOf("kind" to "url", "value" to uri.toString(), "name" to ""),
                fromNewIntent = fromNewIntent,
            )
            return
        }
        if (scheme == "content" || scheme == "file") {
            ioExecutor.execute {
                val copied = runCatching { copyPlaylistUriToPrivateDir(uri, "shared") }.getOrNull()
                if (copied != null) {
                    val payload = mapOf(
                        "kind" to "file",
                        "value" to (copied["path"] as String),
                        "name" to (copied["name"] as String),
                    )
                    mainHandler.post {
                        deliverSharedSource(payload, fromNewIntent = fromNewIntent)
                    }
                }
            }
        }
    }

    private fun deliverSharedSource(payload: Map<String, String>, fromNewIntent: Boolean) {
        if (fromNewIntent && flutterReadyForPlatformEvents && platformChannel != null) {
            platformChannel?.invokeMethod("onSharedSourceReceived", payload)
        } else if (flutterReadyForPlatformEvents && platformChannel != null) {
            platformChannel?.invokeMethod("onSharedSourceReceived", payload)
        } else {
            pendingSharedSource = payload
        }
    }

    private fun sanitizeFileName(raw: String): String {
        val cleaned = raw
            .replace(Regex("""[\\/:*?"<>|\s]+"""), "_")
            .trim('_')
            .take(80)
        return if (cleaned.isEmpty()) "playlist.m3u" else cleaned
    }

    private fun queryDisplayName(uri: Uri): String {
        if (uri.scheme == "content") {
            runCatching {
                contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                    ?.use { cursor ->
                        if (cursor.moveToFirst()) {
                            val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                            if (idx >= 0) {
                                val name = cursor.getString(idx)
                                if (!name.isNullOrBlank()) return name
                            }
                        }
                    }
            }
        }
        val last = uri.lastPathSegment?.substringAfterLast('/')
        return if (!last.isNullOrBlank()) last else "playlist.m3u"
    }

    private fun copyPlaylistUriToPrivateDir(uri: Uri, prefix: String): Map<String, Any> {
        val displayName = queryDisplayName(uri)
        val safeName = sanitizeFileName(displayName)
        val dir = File(filesDir, "playlists")
        if (!dir.exists()) {
            dir.mkdirs()
        }
        val dest = File(dir, "${prefix}_${System.currentTimeMillis()}_$safeName")
        var totalBytes = 0L
        contentResolver.openInputStream(uri)?.use { input ->
            dest.outputStream().use { output ->
                val buffer = ByteArray(16 * 1024)
                while (true) {
                    val read = input.read(buffer)
                    if (read <= 0) break
                    totalBytes += read
                    if (totalBytes > MAX_PLAYLIST_BYTES) {
                        output.close()
                        dest.delete()
                        throw IllegalStateException("文件过大，最大支持 20 MB")
                    }
                    output.write(buffer, 0, read)
                }
            }
        } ?: throw IllegalStateException("无法读取所选文件")
        return mapOf(
            "path" to dest.absolutePath,
            "name" to displayName,
            "size" to totalBytes,
        )
    }

    private val pipActionReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action != ACTION_PIP_CONTROL) return
            val cmd = intent.getStringExtra(EXTRA_PIP_COMMAND) ?: return
            platformChannel?.invokeMethod("onMediaAction", mapOf("action" to cmd))
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterReadyForOpenPlayer = false
        flutterReadyForPlatformEvents = false
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
        platformChannel = channel

        MediaPlaybackBridge.actionHandler = { action ->
            platformChannel?.invokeMethod("onMediaAction", mapOf("action" to action))
        }

        if (!pipReceiverRegistered) {
            ContextCompat.registerReceiver(
                this,
                pipActionReceiver,
                IntentFilter(ACTION_PIP_CONTROL),
                ContextCompat.RECEIVER_NOT_EXPORTED,
            )
            pipReceiverRegistered = true
        }

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "isAndroidTv" -> result.success(detectAndroidTv())
                "getAppVersion" -> result.success(getAppVersionInfo())
                "openUrl" -> result.success(openExternalUrl(call.argument<String>("url")))
                "isPipSupported" -> result.success(isPipSupported())
                "setPipConfig" -> {
                    autoEnterPip = call.argument<Boolean>("autoEnter") ?: false
                    pipIsPlaying = call.argument<Boolean>("isPlaying") ?: false
                    pipAspectW = (call.argument<Number>("aspectWidth")?.toInt() ?: 16).coerceAtLeast(1)
                    pipAspectH = (call.argument<Number>("aspectHeight")?.toInt() ?: 9).coerceAtLeast(1)
                    applyPipParamsIfSupported()
                    result.success(null)
                }

                "enterPip" -> {
                    call.argument<Boolean>("isPlaying")?.let { pipIsPlaying = it }
                    call.argument<Number>("aspectWidth")?.let { pipAspectW = it.toInt().coerceAtLeast(1) }
                    call.argument<Number>("aspectHeight")?.let { pipAspectH = it.toInt().coerceAtLeast(1) }
                    result.success(enterPipMode())
                }

                "updateMediaNotification" -> {
                    if (!detectAndroidTv()) {
                        val title = call.argument<String>("title") ?: "LanTV"
                        val subtitle = call.argument<String>("subtitle") ?: ""
                        val quality = call.argument<String>("quality") ?: ""
                        val logoUrl = call.argument<String>("logoUrl") ?: ""
                        val isPlaying = call.argument<Boolean>("isPlaying") ?: false
                        val isBuffering = call.argument<Boolean>("isBuffering") ?: false
                        MediaPlaybackService.update(
                            context = applicationContext,
                            title = title,
                            subtitle = subtitle,
                            quality = quality,
                            logoUrl = logoUrl,
                            isPlaying = isPlaying,
                            isBuffering = isBuffering,
                        )
                    }
                    result.success(null)
                }

                "stopMediaNotification" -> {
                    MediaPlaybackService.stop(applicationContext)
                    result.success(null)
                }

                "requestNotificationPermission" -> {
                    requestNotificationPermissionIfNeeded()
                    result.success(null)
                }

                "consumePendingOpenPlayerRequest" -> {
                    flutterReadyForOpenPlayer = true
                    val pending = pendingOpenPlayerRequest
                    pendingOpenPlayerRequest = false
                    result.success(pending)
                }

                "consumePendingSharedSource" -> {
                    flutterReadyForPlatformEvents = true
                    val pending = pendingSharedSource
                    pendingSharedSource = null
                    result.success(pending)
                }

                "getDynamicSeedColor" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        val colorInt = runCatching {
                            ContextCompat.getColor(this, android.R.color.system_accent1_500)
                        }.getOrNull()
                        result.success(colorInt)
                    } else {
                        result.success(null)
                    }
                }

                "inspectClipboardUrlHint" -> result.success(inspectClipboardUrlHint())

                "getLanNetworkInfo" -> result.success(getLanNetworkInfo())

                "discoverLanMdnsServices" -> {
                    val timeoutMs = (call.argument<Number>("timeoutMs")?.toLong() ?: 1600L)
                        .coerceIn(400L, 3000L)
                    discoverLanMdnsServices(timeoutMs, result)
                }

                "pickPlaylistFile" -> launchPlaylistFilePicker(result)

                "performHaptic" -> {
                    val type = call.argument<String>("type") ?: "click"
                    performSemanticHaptic(type)
                    result.success(null)
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun inspectClipboardUrlHint(): Map<String, Any> {
        val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
        // Read ONLY primaryClipDescription — never primaryClip — so Android 13+ never shows a paste toast.
        val desc = runCatching { cm?.primaryClipDescription }.getOrNull()
            ?: return mapOf(
                "hasClip" to false,
                "hasUrl" to false,
                "isPending" to false,
                "timestamp" to 0L,
            )

        val hasUriMime = desc.hasMimeType(ClipDescription.MIMETYPE_TEXT_URILIST)
        var hasUrl = hasUriMime
        var isPending = false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val status = desc.classificationStatus
            isPending = status == ClipDescription.CLASSIFICATION_NOT_COMPLETE
            if (status == ClipDescription.CLASSIFICATION_COMPLETE) {
                val score = runCatching {
                    desc.getConfidenceScore(TextClassifier.TYPE_URL)
                }.getOrDefault(0f)
                if (score >= 0.5f) {
                    hasUrl = true
                }
            }
        }
        val timestamp = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            desc.timestamp
        } else {
            0L
        }
        return mapOf(
            "hasClip" to true,
            "hasUrl" to hasUrl,
            "isPending" to isPending,
            "timestamp" to timestamp,
        )
    }

    private fun getLanNetworkInfo(): Map<String, Any> {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            ?: return mapOf(
                "gateways" to emptyList<String>(),
                "localIps" to emptyList<String>(),
                "dnsServers" to emptyList<String>(),
                "isWifi" to false,
            )

        val gateways = LinkedHashSet<String>()
        val localIps = LinkedHashSet<String>()
        val dnsServers = LinkedHashSet<String>()
        var isWifi = false

        val candidateNetworks = mutableListOf<android.net.Network>()
        runCatching {
            @Suppress("DEPRECATION")
            candidateNetworks.addAll(cm.allNetworks)
        }
        cm.activeNetwork?.let { active ->
            if (!candidateNetworks.contains(active)) {
                candidateNetworks.add(active)
            }
        }

        for (network in candidateNetworks) {
            val caps = cm.getNetworkCapabilities(network) ?: continue
            if (caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) continue
            val isLanTransport = caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
            if (!isLanTransport) continue
            if (caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) {
                isWifi = true
            }
            val props = cm.getLinkProperties(network) ?: continue
            for (route in props.routes) {
                if (route.isDefaultRoute && route.hasGateway()) {
                    val gw = route.gateway
                    if (gw is Inet4Address && !gw.isLoopbackAddress && !gw.isAnyLocalAddress) {
                        gw.hostAddress?.let { gateways.add(it) }
                    }
                }
            }
            for (linkAddr in props.linkAddresses) {
                val addr = linkAddr.address
                if (addr is Inet4Address && !addr.isLoopbackAddress && !addr.isLinkLocalAddress) {
                    addr.hostAddress?.let { localIps.add(it) }
                }
            }
            for (dns in props.dnsServers) {
                if (dns is Inet4Address && !dns.isLoopbackAddress && !dns.isAnyLocalAddress) {
                    dns.hostAddress?.let { dnsServers.add(it) }
                }
            }
        }

        return mapOf(
            "gateways" to gateways.toList(),
            "localIps" to localIps.toList(),
            "dnsServers" to dnsServers.toList(),
            "isWifi" to isWifi,
        )
    }

    private fun discoverLanMdnsServices(timeoutMs: Long, result: MethodChannel.Result) {
        stopActiveMdnsDiscovery()
        val nsdManager = getSystemService(Context.NSD_SERVICE) as? NsdManager
        if (nsdManager == null) {
            result.success(emptyList<Map<String, Any>>())
            return
        }
        activeNsdManager = nsdManager

        val finished = AtomicBoolean(false)
        val servicesLock = Any()
        val discovered = LinkedHashMap<String, Map<String, Any>>()
        val resolveQueue = LinkedList<NsdServiceInfo>()
        var resolving = false

        fun finishDiscovery() {
            if (!finished.compareAndSet(false, true)) return
            stopActiveMdnsDiscovery()
            val snapshot = synchronized(servicesLock) { discovered.values.toList() }
            mainHandler.post {
                runCatching { result.success(snapshot) }
            }
        }

        fun recordService(name: String, host: String?, port: Int) {
            if (host.isNullOrBlank() || port <= 0) return
            val key = "$host:$port"
            synchronized(servicesLock) {
                if (!discovered.containsKey(key)) {
                    discovered[key] = mapOf(
                        "name" to name,
                        "host" to host,
                        "port" to port,
                    )
                }
            }
        }

        fun drainResolveQueue() {
            if (finished.get() || Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                return
            }
            val next = synchronized(servicesLock) {
                if (resolving || resolveQueue.isEmpty()) return
                resolving = true
                resolveQueue.removeFirst()
            }
            try {
                @Suppress("DEPRECATION")
                nsdManager.resolveService(
                    next,
                    object : NsdManager.ResolveListener {
                        override fun onResolveFailed(serviceInfo: NsdServiceInfo?, errorCode: Int) {
                            synchronized(servicesLock) { resolving = false }
                            drainResolveQueue()
                        }

                        override fun onServiceResolved(serviceInfo: NsdServiceInfo) {
                            @Suppress("DEPRECATION")
                            val ipv4 = serviceInfo.host?.takeIf { it is Inet4Address }?.hostAddress
                            recordService(serviceInfo.serviceName ?: "HTTP", ipv4, serviceInfo.port)
                            synchronized(servicesLock) { resolving = false }
                            drainResolveQueue()
                        }
                    },
                )
            } catch (_: Throwable) {
                synchronized(servicesLock) { resolving = false }
                drainResolveQueue()
            }
        }

        val listener = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(regType: String?) {}
            override fun onDiscoveryStopped(serviceType: String?) {}
            override fun onStartDiscoveryFailed(serviceType: String?, errorCode: Int) {
                finishDiscovery()
            }

            override fun onStopDiscoveryFailed(serviceType: String?, errorCode: Int) {}

            override fun onServiceFound(serviceInfo: NsdServiceInfo?) {
                if (serviceInfo == null || finished.get()) return
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                    val cb = object : NsdManager.ServiceInfoCallback {
                        override fun onServiceInfoCallbackRegistrationFailed(errorCode: Int) {}

                        override fun onServiceUpdated(updated: NsdServiceInfo) {
                            val ipv4 = updated.hostAddresses
                                .firstOrNull { it is Inet4Address }
                                ?.hostAddress
                            recordService(updated.serviceName ?: "HTTP", ipv4, updated.port)
                        }

                        override fun onServiceLost() {}
                        override fun onServiceInfoCallbackUnregistered() {}
                    }
                    synchronized(activeNsdCallbacks) {
                        activeNsdCallbacks.add(cb)
                    }
                    runCatching {
                        nsdManager.registerServiceInfoCallback(serviceInfo, ioExecutor, cb)
                    }
                } else {
                    synchronized(servicesLock) {
                        if (resolveQueue.size < 24) {
                            resolveQueue.add(serviceInfo)
                        }
                    }
                    drainResolveQueue()
                }
            }

            override fun onServiceLost(serviceInfo: NsdServiceInfo?) {}
        }

        activeNsdListener = listener
        val timeoutRunnable = Runnable { finishDiscovery() }
        activeNsdFinishRunnable = timeoutRunnable

        try {
            nsdManager.discoverServices("_http._tcp.", NsdManager.PROTOCOL_DNS_SD, listener)
            mainHandler.postDelayed(timeoutRunnable, timeoutMs)
        } catch (_: Throwable) {
            finishDiscovery()
        }
    }

    private fun stopActiveMdnsDiscovery() {
        activeNsdFinishRunnable?.let { mainHandler.removeCallbacks(it) }
        activeNsdFinishRunnable = null
        val manager = activeNsdManager
        if (manager != null) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                val cbs = synchronized(activeNsdCallbacks) {
                    val copy = activeNsdCallbacks.toList()
                    activeNsdCallbacks.clear()
                    copy
                }
                for (cb in cbs) {
                    runCatching {
                        manager.unregisterServiceInfoCallback(cb as NsdManager.ServiceInfoCallback)
                    }
                }
            }
            activeNsdListener?.let { listener ->
                runCatching { manager.stopServiceDiscovery(listener) }
            }
        }
        activeNsdListener = null
        activeNsdManager = null
    }

    private fun launchPlaylistFilePicker(result: MethodChannel.Result) {
        pendingFilePickerResult?.let { previous ->
            runCatching { previous.success(null) }
        }
        pendingFilePickerResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(
                Intent.EXTRA_MIME_TYPES,
                arrayOf(
                    "audio/x-mpegurl",
                    "audio/mpegurl",
                    "application/vnd.apple.mpegurl",
                    "application/x-mpegURL",
                    "text/plain",
                    "application/json",
                    "application/octet-stream",
                ),
            )
        }
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQ_PICK_PLAYLIST)
        } catch (e: Throwable) {
            pendingFilePickerResult = null
            result.error("PICKER_FAILED", e.message, null)
        }
    }

    @Deprecated("Deprecated in Android Activity API")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_PICK_PLAYLIST) return
        val callback = pendingFilePickerResult ?: return
        pendingFilePickerResult = null
        val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (uri == null) {
            callback.success(null)
            return
        }
        ioExecutor.execute {
            try {
                val info = copyPlaylistUriToPrivateDir(uri, "imported")
                mainHandler.post { callback.success(info) }
            } catch (e: Throwable) {
                mainHandler.post { callback.error("IMPORT_FAILED", e.message ?: "导入失败", null) }
            }
        }
    }

    private fun performSemanticHaptic(type: String) {
        val constant = when (type) {
            "confirm" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                HapticFeedbackConstants.CONFIRM
            } else {
                HapticFeedbackConstants.VIRTUAL_KEY
            }

            "reject" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                HapticFeedbackConstants.REJECT
            } else {
                HapticFeedbackConstants.LONG_PRESS
            }

            "segmentTick" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                HapticFeedbackConstants.SEGMENT_FREQUENT_TICK
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                HapticFeedbackConstants.TEXT_HANDLE_MOVE
            } else {
                HapticFeedbackConstants.CLOCK_TICK
            }

            else -> HapticFeedbackConstants.CONTEXT_CLICK
        }
        runCatching { window.decorView.performHapticFeedback(constant) }
    }

    override fun onDestroy() {
        flutterReadyForOpenPlayer = false
        flutterReadyForPlatformEvents = false
        stopActiveMdnsDiscovery()
        pendingFilePickerResult?.let { runCatching { it.success(null) } }
        pendingFilePickerResult = null
        mainHandler.removeCallbacksAndMessages(null)
        ioExecutor.shutdownNow()
        MediaPlaybackBridge.actionHandler = null
        if (pipReceiverRegistered) {
            try {
                unregisterReceiver(pipActionReceiver)
            } catch (_: Throwable) {}
            pipReceiverRegistered = false
        }
        platformChannel?.setMethodCallHandler(null)
        platformChannel = null
        super.onDestroy()
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (Build.VERSION.SDK_INT in Build.VERSION_CODES.O until Build.VERSION_CODES.S) {
            if (autoEnterPip && isPipSupported() && !isInPictureInPictureMode) {
                enterPipMode()
            }
        }
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration,
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        val isInteractive = (getSystemService(Context.POWER_SERVICE) as? PowerManager)?.isInteractive ?: true
        val dismissed = !isInPictureInPictureMode &&
            !lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED) &&
            isInteractive
        platformChannel?.invokeMethod(
            "onPipModeChanged",
            mapOf(
                "inPip" to isInPictureInPictureMode,
                "dismissed" to dismissed,
            ),
        )
    }

    private fun isPipSupported(): Boolean {
        return Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !detectAndroidTv() &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
    }

    private fun safeAspectRational(): Rational {
        val raw = if (pipAspectW > 0 && pipAspectH > 0) {
            pipAspectW.toDouble() / pipAspectH.toDouble()
        } else {
            16.0 / 9.0
        }
        val clamped = raw.coerceIn(0.42, 2.38)
        val num = (clamped * 1000).toInt().coerceAtLeast(1)
        return Rational(num, 1000)
    }

    @RequiresApi(Build.VERSION_CODES.O)
    private fun buildPipParams(): PictureInPictureParams {
        val builder = PictureInPictureParams.Builder()
            .setAspectRatio(safeAspectRational())
            .setActions(buildPipActions())
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setAutoEnterEnabled(autoEnterPip && isPipSupported())
            builder.setSeamlessResizeEnabled(true)
        }
        return builder.build()
    }

    @RequiresApi(Build.VERSION_CODES.O)
    private fun buildPipActions(): List<RemoteAction> {
        val prevIntent = PendingIntent.getBroadcast(
            this,
            REQ_PIP_PREV,
            Intent(ACTION_PIP_CONTROL).setPackage(packageName).putExtra(EXTRA_PIP_COMMAND, "previous"),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val toggleIntent = PendingIntent.getBroadcast(
            this,
            REQ_PIP_TOGGLE,
            Intent(ACTION_PIP_CONTROL).setPackage(packageName).putExtra(EXTRA_PIP_COMMAND, "toggle_play_pause"),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val nextIntent = PendingIntent.getBroadcast(
            this,
            REQ_PIP_NEXT,
            Intent(ACTION_PIP_CONTROL).setPackage(packageName).putExtra(EXTRA_PIP_COMMAND, "next"),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val toggleIcon = if (pipIsPlaying) R.drawable.ic_media_pause else R.drawable.ic_media_play
        val toggleTitle = if (pipIsPlaying) "暂停" else "播放"
        return listOf(
            RemoteAction(
                Icon.createWithResource(this, R.drawable.ic_media_prev),
                "上一台",
                "切换到上一台",
                prevIntent,
            ),
            RemoteAction(
                Icon.createWithResource(this, toggleIcon),
                toggleTitle,
                toggleTitle,
                toggleIntent,
            ),
            RemoteAction(
                Icon.createWithResource(this, R.drawable.ic_media_next),
                "下一台",
                "切换到下一台",
                nextIntent,
            ),
        )
    }

    private fun applyPipParamsIfSupported() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || !isPipSupported()) return
        try {
            setPictureInPictureParams(buildPipParams())
        } catch (_: Throwable) {}
    }

    private fun enterPipMode(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || !isPipSupported()) return false
        return try {
            enterPictureInPictureMode(buildPipParams())
        } catch (_: Throwable) {
            false
        }
    }

    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        if (detectAndroidTv() || requestedNotificationPermissionThisSession) return
        if (ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        requestedNotificationPermissionThisSession = true
        try {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                REQ_POST_NOTIFICATIONS,
            )
        } catch (_: Throwable) {}
    }

    private fun detectAndroidTv(): Boolean {
        val uiModeManager = getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
        val isTvMode = uiModeManager?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION
        val hasLeanback = packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
        return isTvMode || hasLeanback
    }

    private fun getAppVersionInfo(): Map<String, Any> {
        val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.getPackageInfo(
                packageName,
                PackageManager.PackageInfoFlags.of(0)
            )
        } else {
            @Suppress("DEPRECATION")
            packageManager.getPackageInfo(packageName, 0)
        }
        val versionName = pkgInfo.versionName ?: ""
        val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            pkgInfo.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            pkgInfo.versionCode.toLong()
        }
        return mapOf(
            "version" to versionName,
            "buildNumber" to versionCode.toString(),
            "supportedAbis" to Build.SUPPORTED_ABIS.toList()
        )
    }

    private fun openExternalUrl(url: String?): Boolean {
        val trimmed = url?.trim() ?: return false
        if (!trimmed.startsWith("https://") && !trimmed.startsWith("http://")) {
            return false
        }
        return try {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(trimmed)).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: Exception) {
            false
        }
    }
}
