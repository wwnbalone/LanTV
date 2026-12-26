package com.lantv.lan_iptv_player

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.support.v4.media.MediaMetadataCompat
import android.support.v4.media.session.MediaSessionCompat
import android.support.v4.media.session.PlaybackStateCompat
import android.util.LruCache
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import androidx.media.app.NotificationCompat.MediaStyle
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * Shared in-process bridge forwarding MediaSession / notification actions
 * back to the Flutter engine attached inside [MainActivity].
 */
object MediaPlaybackBridge {
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    var actionHandler: ((String) -> Unit)? = null

    @Volatile
    var isServiceRunning: Boolean = false

    fun dispatch(action: String) {
        mainHandler.post {
            actionHandler?.invoke(action)
        }
    }
}

/**
 * Foreground service hosting a modern [MediaSessionCompat] + [MediaStyle]
 * notification so Android 13-17 keeps live IPTV playback alive stably in
 * background and Picture-in-Picture modes.
 */
class MediaPlaybackService : Service() {
    companion object {
        const val CHANNEL_ID = "lantv_media_playback"
        const val NOTIFICATION_ID = 1001

        const val ACTION_UPDATE = "com.lantv.lan_iptv_player.media.UPDATE"
        const val ACTION_OPEN_PLAYER = "com.lantv.lan_iptv_player.media.OPEN_PLAYER"
        const val EXTRA_OPEN_PLAYER = "open_player"
        const val ACTION_PLAY = "com.lantv.lan_iptv_player.media.PLAY"
        const val ACTION_PAUSE = "com.lantv.lan_iptv_player.media.PAUSE"
        const val ACTION_TOGGLE = "com.lantv.lan_iptv_player.media.TOGGLE"
        const val ACTION_PREVIOUS = "com.lantv.lan_iptv_player.media.PREVIOUS"
        const val ACTION_NEXT = "com.lantv.lan_iptv_player.media.NEXT"
        const val ACTION_STOP = "com.lantv.lan_iptv_player.media.STOP"

        private const val EXTRA_TITLE = "title"
        private const val EXTRA_SUBTITLE = "subtitle"
        private const val EXTRA_QUALITY = "quality"
        private const val EXTRA_LOGO_URL = "logoUrl"
        private const val EXTRA_IS_PLAYING = "isPlaying"
        private const val EXTRA_IS_BUFFERING = "isBuffering"

        private const val REQ_CONTENT = 100
        private const val REQ_PREV = 101
        private const val REQ_PLAY_PAUSE = 102
        private const val REQ_NEXT = 103
        private const val REQ_STOP = 104

        fun update(
            context: Context,
            title: String,
            subtitle: String,
            quality: String,
            logoUrl: String,
            isPlaying: Boolean,
            isBuffering: Boolean,
        ) {
            val intent = Intent(context, MediaPlaybackService::class.java).apply {
                action = ACTION_UPDATE
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_SUBTITLE, subtitle)
                putExtra(EXTRA_QUALITY, quality)
                putExtra(EXTRA_LOGO_URL, logoUrl)
                putExtra(EXTRA_IS_PLAYING, isPlaying)
                putExtra(EXTRA_IS_BUFFERING, isBuffering)
            }
            val shouldRunForeground = isPlaying || isBuffering
            try {
                if (shouldRunForeground) {
                    ContextCompat.startForegroundService(context, intent)
                } else if (MediaPlaybackBridge.isServiceRunning) {
                    // Never call startForegroundService for paused state.
                    context.startService(intent)
                }
            } catch (_: Throwable) {
                // Ignore background-start restrictions gracefully.
            }
        }

        fun stop(context: Context) {
            if (!MediaPlaybackBridge.isServiceRunning) return
            try {
                context.stopService(Intent(context, MediaPlaybackService::class.java))
            } catch (_: Throwable) {}
        }
    }

    private lateinit var mediaSession: MediaSessionCompat
    private lateinit var notificationManager: NotificationManager
    private lateinit var audioManager: AudioManager
    private var audioFocusRequest: AudioFocusRequest? = null
    private var hasAudioFocus = false
    private var pausedByTransientLoss = false
    private var noisyReceiverRegistered = false
    private var fallbackArtwork: Bitmap? = null

    private val logoExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val logoCache = object : LruCache<String, Bitmap>(16) {}

    private var currentTitle: String = "LanTV"
    private var currentSubtitle: String = "局域网直播"
    private var currentQuality: String = ""
    private var currentLogoUrl: String = ""
    private var currentArtwork: Bitmap? = null
    private var currentIsPlaying: Boolean = false
    private var currentIsBuffering: Boolean = false

    private val noisyReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY && currentIsPlaying) {
                MediaPlaybackBridge.dispatch("pause")
            }
        }
    }

    private val audioFocusListener = AudioManager.OnAudioFocusChangeListener { focusChange ->
        when (focusChange) {
            AudioManager.AUDIOFOCUS_LOSS -> {
                pausedByTransientLoss = false
                hasAudioFocus = false
                if (currentIsPlaying) {
                    MediaPlaybackBridge.dispatch("pause")
                }
            }

            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                if (currentIsPlaying) {
                    pausedByTransientLoss = true
                    MediaPlaybackBridge.dispatch("pause")
                }
            }

            AudioManager.AUDIOFOCUS_GAIN -> {
                if (pausedByTransientLoss) {
                    pausedByTransientLoss = false
                    MediaPlaybackBridge.dispatch("play")
                }
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        MediaPlaybackBridge.isServiceRunning = true
        notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        createNotificationChannel()
        fallbackArtwork = runCatching { loadLauncherArtwork() }.getOrNull()
        currentArtwork = fallbackArtwork

        mediaSession = MediaSessionCompat(this, "LanTvMediaSession").apply {
            setSessionActivity(buildContentPendingIntent())
            setFlags(
                MediaSessionCompat.FLAG_HANDLES_MEDIA_BUTTONS or
                    MediaSessionCompat.FLAG_HANDLES_TRANSPORT_CONTROLS
            )
            setCallback(object : MediaSessionCompat.Callback() {
                override fun onPlay() {
                    pausedByTransientLoss = false
                    promoteToForegroundForUserResume()
                    MediaPlaybackBridge.dispatch("play")
                }

                override fun onPause() {
                    pausedByTransientLoss = false
                    MediaPlaybackBridge.dispatch("pause")
                }

                override fun onSkipToPrevious() {
                    MediaPlaybackBridge.dispatch("previous")
                }

                override fun onSkipToNext() {
                    MediaPlaybackBridge.dispatch("next")
                }

                override fun onStop() {
                    pausedByTransientLoss = false
                    MediaPlaybackBridge.dispatch("stop")
                    stopPlaybackService()
                }
            })
            isActive = true
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_UPDATE -> {
                currentTitle = intent.getStringExtra(EXTRA_TITLE)?.trim().takeUnless { it.isNullOrEmpty() } ?: "LanTV"
                currentQuality = intent.getStringExtra(EXTRA_QUALITY)?.trim() ?: ""
                val rawSubtitle = intent.getStringExtra(EXTRA_SUBTITLE)?.trim() ?: ""
                currentSubtitle = when {
                    rawSubtitle.isNotEmpty() -> rawSubtitle
                    currentQuality.isNotEmpty() -> "直播中 · $currentQuality"
                    else -> "LanTV 局域网直播"
                }
                val newLogoUrl = intent.getStringExtra(EXTRA_LOGO_URL)?.trim() ?: ""
                currentIsPlaying = intent.getBooleanExtra(EXTRA_IS_PLAYING, false)
                currentIsBuffering = intent.getBooleanExtra(EXTRA_IS_BUFFERING, false)

                if (newLogoUrl != currentLogoUrl) {
                    currentLogoUrl = newLogoUrl
                    val cached = if (newLogoUrl.isNotEmpty()) logoCache.get(newLogoUrl) else null
                    currentArtwork = cached ?: fallbackArtwork
                    if (newLogoUrl.isNotEmpty() && cached == null) {
                        loadLogoAsync(newLogoUrl)
                    }
                }

                syncAudioFocusAndNoisyReceiver()
                pushMetadataAndState()
                applyForegroundOrPausedNotification()
            }

            ACTION_PLAY -> {
                pausedByTransientLoss = false
                promoteToForegroundForUserResume()
                MediaPlaybackBridge.dispatch("play")
            }

            ACTION_PAUSE -> {
                pausedByTransientLoss = false
                MediaPlaybackBridge.dispatch("pause")
            }

            ACTION_TOGGLE -> {
                pausedByTransientLoss = false
                if (!currentIsPlaying) {
                    promoteToForegroundForUserResume()
                }
                MediaPlaybackBridge.dispatch("toggle_play_pause")
            }

            ACTION_PREVIOUS -> MediaPlaybackBridge.dispatch("previous")
            ACTION_NEXT -> MediaPlaybackBridge.dispatch("next")

            ACTION_STOP -> {
                pausedByTransientLoss = false
                MediaPlaybackBridge.dispatch("stop")
                stopPlaybackService()
            }
        }
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        MediaPlaybackBridge.dispatch("stop")
        stopPlaybackService()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        MediaPlaybackBridge.isServiceRunning = false
        abandonAudioFocus()
        unregisterNoisyReceiver()
        mainHandler.removeCallbacksAndMessages(null)
        logoExecutor.shutdownNow()
        if (::mediaSession.isInitialized) {
            mediaSession.isActive = false
            mediaSession.release()
        }
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "直播播放控制",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "在通知栏和锁屏界面控制 LanTV 直播播放"
                setShowBadge(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            notificationManager.createNotificationChannel(channel)
        }
    }

    private fun loadLauncherArtwork(): Bitmap? {
        val drawable = ContextCompat.getDrawable(this, R.mipmap.ic_launcher)
            ?: return BitmapFactory.decodeResource(resources, R.mipmap.ic_launcher)
        val size = 256
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        drawable.setBounds(0, 0, size, size)
        drawable.draw(canvas)
        return bitmap
    }

    private fun loadLogoAsync(urlString: String) {
        if (!urlString.startsWith("http://") && !urlString.startsWith("https://")) {
            return
        }
        logoExecutor.execute {
            val bitmap = try {
                val conn = (URL(urlString).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 3000
                    readTimeout = 3000
                    instanceFollowRedirects = true
                }
                try {
                    if (conn.responseCode == HttpURLConnection.HTTP_OK) {
                        conn.inputStream.use { BitmapFactory.decodeStream(it) }
                    } else {
                        null
                    }
                } finally {
                    conn.disconnect()
                }
            } catch (_: Throwable) {
                null
            } ?: return@execute

            val scaled = scaleBitmapIfNeeded(bitmap, 256)
            logoCache.put(urlString, scaled)
            mainHandler.post {
                if (currentLogoUrl == urlString && MediaPlaybackBridge.isServiceRunning) {
                    currentArtwork = scaled
                    pushMetadataAndState()
                    updateNotificationIfActive()
                }
            }
        }
    }

    private fun scaleBitmapIfNeeded(src: Bitmap, maxSize: Int): Bitmap {
        val w = src.width
        val h = src.height
        if (w <= maxSize && h <= maxSize) return src
        val ratio = maxSize.toFloat() / maxOf(w, h).toFloat()
        val dstW = (w * ratio).toInt().coerceAtLeast(1)
        val dstH = (h * ratio).toInt().coerceAtLeast(1)
        return Bitmap.createScaledBitmap(src, dstW, dstH, true)
    }

    private fun syncAudioFocusAndNoisyReceiver() {
        if (currentIsPlaying || currentIsBuffering) {
            requestAudioFocus()
        }
        if (currentIsPlaying) {
            registerNoisyReceiver()
        } else {
            unregisterNoisyReceiver()
        }
    }

    private fun requestAudioFocus() {
        if (hasAudioFocus) return
        val granted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
                .build()
            val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(attrs)
                .setOnAudioFocusChangeListener(audioFocusListener)
                .setWillPauseWhenDucked(false)
                .build()
            audioFocusRequest = req
            audioManager.requestAudioFocus(req) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        } else {
            @Suppress("DEPRECATION")
            audioManager.requestAudioFocus(
                audioFocusListener,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN,
            ) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        }
        hasAudioFocus = granted
    }

    private fun abandonAudioFocus() {
        if (!hasAudioFocus) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            audioFocusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
            audioFocusRequest = null
        } else {
            @Suppress("DEPRECATION")
            audioManager.abandonAudioFocus(audioFocusListener)
        }
        hasAudioFocus = false
    }

    private fun registerNoisyReceiver() {
        if (noisyReceiverRegistered) return
        try {
            val filter = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
            ContextCompat.registerReceiver(
                this,
                noisyReceiver,
                filter,
                ContextCompat.RECEIVER_NOT_EXPORTED,
            )
            noisyReceiverRegistered = true
        } catch (_: Throwable) {}
    }

    private fun unregisterNoisyReceiver() {
        if (!noisyReceiverRegistered) return
        try {
            unregisterReceiver(noisyReceiver)
        } catch (_: Throwable) {}
        noisyReceiverRegistered = false
    }

    private fun pushMetadataAndState() {
        val actions = PlaybackStateCompat.ACTION_PLAY or
            PlaybackStateCompat.ACTION_PAUSE or
            PlaybackStateCompat.ACTION_PLAY_PAUSE or
            PlaybackStateCompat.ACTION_SKIP_TO_PREVIOUS or
            PlaybackStateCompat.ACTION_SKIP_TO_NEXT or
            PlaybackStateCompat.ACTION_STOP

        val stateCode = when {
            currentIsBuffering -> PlaybackStateCompat.STATE_BUFFERING
            currentIsPlaying -> PlaybackStateCompat.STATE_PLAYING
            else -> PlaybackStateCompat.STATE_PAUSED
        }

        val playbackState = PlaybackStateCompat.Builder()
            .setActions(actions)
            .setState(
                stateCode,
                PlaybackStateCompat.PLAYBACK_POSITION_UNKNOWN,
                if (currentIsPlaying) 1.0f else 0.0f,
            )
            .build()
        mediaSession.setPlaybackState(playbackState)

        val metaBuilder = MediaMetadataCompat.Builder()
            .putString(MediaMetadataCompat.METADATA_KEY_TITLE, currentTitle)
            .putString(MediaMetadataCompat.METADATA_KEY_ARTIST, currentSubtitle)
            .putString(
                MediaMetadataCompat.METADATA_KEY_ALBUM,
                currentQuality.ifEmpty { "LanTV" },
            )
            .putLong(MediaMetadataCompat.METADATA_KEY_DURATION, -1L)

        currentArtwork?.let { bmp ->
            metaBuilder.putBitmap(MediaMetadataCompat.METADATA_KEY_ALBUM_ART, bmp)
            metaBuilder.putBitmap(MediaMetadataCompat.METADATA_KEY_DISPLAY_ICON, bmp)
        }
        mediaSession.setMetadata(metaBuilder.build())
        mediaSession.isActive = true
    }

    private fun buildContentPendingIntent(): PendingIntent {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            action = ACTION_OPEN_PLAYER
            putExtra(EXTRA_OPEN_PLAYER, true)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        return PendingIntent.getActivity(
            this,
            REQ_CONTENT,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun buildNotification(): Notification {
        val contentPendingIntent = buildContentPendingIntent()

        val prevAction = NotificationCompat.Action(
            R.drawable.ic_media_prev,
            "上一台",
            serviceActionIntent(ACTION_PREVIOUS, REQ_PREV),
        )
        val playPauseAction = if (currentIsPlaying) {
            NotificationCompat.Action(
                R.drawable.ic_media_pause,
                "暂停",
                serviceActionIntent(ACTION_PAUSE, REQ_PLAY_PAUSE),
            )
        } else {
            NotificationCompat.Action(
                R.drawable.ic_media_play,
                "播放",
                serviceActionIntent(ACTION_PLAY, REQ_PLAY_PAUSE),
            )
        }
        val nextAction = NotificationCompat.Action(
            R.drawable.ic_media_next,
            "下一台",
            serviceActionIntent(ACTION_NEXT, REQ_NEXT),
        )
        val closeAction = NotificationCompat.Action(
            R.drawable.ic_media_close,
            "关闭",
            serviceActionIntent(ACTION_STOP, REQ_STOP),
        )

        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_lantv)
            .setContentTitle(currentTitle)
            .setContentText(currentSubtitle)
            .setLargeIcon(currentArtwork)
            .setContentIntent(contentPendingIntent)
            .setDeleteIntent(serviceActionIntent(ACTION_STOP, REQ_STOP))
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setCategory(NotificationCompat.CATEGORY_TRANSPORT)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setOngoing(currentIsPlaying || currentIsBuffering)
            .addAction(prevAction)
            .addAction(playPauseAction)
            .addAction(nextAction)
            .addAction(closeAction)
            .setStyle(
                MediaStyle()
                    .setMediaSession(mediaSession.sessionToken)
                    .setShowActionsInCompactView(0, 1, 2)
            )

        if (currentQuality.isNotEmpty()) {
            builder.setSubText(currentQuality)
        }
        return builder.build()
    }

    private fun serviceActionIntent(action: String, requestCode: Int): PendingIntent {
        val intent = Intent(this, MediaPlaybackService::class.java).apply {
            this.action = action
        }
        return PendingIntent.getService(
            this,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun promoteToForegroundForUserResume() {
        currentIsPlaying = true
        syncAudioFocusAndNoisyReceiver()
        pushMetadataAndState()
        applyForegroundOrPausedNotification()
    }

    private fun applyForegroundOrPausedNotification() {
        val notification = buildNotification()
        if (currentIsPlaying || currentIsBuffering) {
            try {
                ServiceCompat.startForeground(
                    this,
                    NOTIFICATION_ID,
                    notification,
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
                    } else {
                        0
                    },
                )
            } catch (_: SecurityException) {
                notificationManager.notify(NOTIFICATION_ID, notification)
            } catch (_: IllegalStateException) {
                notificationManager.notify(NOTIFICATION_ID, notification)
            } catch (_: RuntimeException) {
                notificationManager.notify(NOTIFICATION_ID, notification)
            }
        } else {
            ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_DETACH)
            notificationManager.notify(NOTIFICATION_ID, notification)
        }
    }

    private fun updateNotificationIfActive() {
        try {
            notificationManager.notify(NOTIFICATION_ID, buildNotification())
        } catch (_: Throwable) {}
    }

    private fun stopPlaybackService() {
        abandonAudioFocus()
        unregisterNoisyReceiver()
        if (::mediaSession.isInitialized) {
            mediaSession.isActive = false
        }
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        notificationManager.cancel(NOTIFICATION_ID)
        stopSelf()
    }
}
