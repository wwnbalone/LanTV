package com.lantv.lan_iptv_player

import android.Manifest
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.app.UiModeManager
import android.content.ActivityNotFoundException
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.util.Rational
import androidx.annotation.RequiresApi
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL_NAME = "lan_iptv/platform"
        private const val ACTION_PIP_CONTROL = "com.lantv.lan_iptv_player.PIP_ACTION"
        private const val EXTRA_PIP_COMMAND = "command"
        private const val REQ_POST_NOTIFICATIONS = 4001
        private const val REQ_PIP_PREV = 5001
        private const val REQ_PIP_TOGGLE = 5002
        private const val REQ_PIP_NEXT = 5003
    }

    private var platformChannel: MethodChannel? = null
    private var autoEnterPip: Boolean = false
    private var pipIsPlaying: Boolean = false
    private var pipAspectW: Int = 16
    private var pipAspectH: Int = 9
    private var requestedNotificationPermissionThisSession: Boolean = false
    private var pipReceiverRegistered: Boolean = false
    private var pendingOpenPlayerRequest: Boolean = false
    private var flutterReadyForOpenPlayer: Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        handleOpenPlayerIntent(intent, fromNewIntent = false)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleOpenPlayerIntent(intent, fromNewIntent = true)
    }

    private fun isOpenPlayerIntent(intent: Intent?): Boolean {
        if (intent == null) return false
        if ((intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) {
            return false
        }
        return intent.action == MediaPlaybackService.ACTION_OPEN_PLAYER ||
            intent.getBooleanExtra(MediaPlaybackService.EXTRA_OPEN_PLAYER, false)
    }

    private fun clearOpenPlayerIntent(intent: Intent) {
        intent.removeExtra(MediaPlaybackService.EXTRA_OPEN_PLAYER)
        if (intent.action == MediaPlaybackService.ACTION_OPEN_PLAYER) {
            intent.action = Intent.ACTION_MAIN
        }
    }

    private fun handleOpenPlayerIntent(intent: Intent?, fromNewIntent: Boolean) {
        if (!isOpenPlayerIntent(intent)) return
        clearOpenPlayerIntent(intent!!)
        if (fromNewIntent && flutterReadyForOpenPlayer && platformChannel != null) {
            platformChannel?.invokeMethod("onOpenPlayerRequested", null)
        } else {
            pendingOpenPlayerRequest = true
        }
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

                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        flutterReadyForOpenPlayer = false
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
