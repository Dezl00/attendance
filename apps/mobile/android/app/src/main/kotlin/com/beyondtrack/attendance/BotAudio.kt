package com.beyondtrack.attendance

import android.Manifest
import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioTrack
import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler
import android.media.audiofx.NoiseSuppressor
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Base64
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.RandomAccessFile
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.sqrt

/**
 * Android twin of the iPhone bot audio channels in AppDelegate.swift
 * (beyond/bot_audio + beyond/bot_audio_events). Same method contract,
 * same generation/wanted-owner semantics, same error codes and events:
 *  - startRecording{generation} -> bool, WAV 16kHz mono PCM16 file
 *  - stopRecording{generation} -> {path,duration,mime,bytes} | null
 *  - cancelRecording{generation}, setMuted{muted}
 *  - playAudio{data base64} -> bool, completes when playback ends
 *  - stopAudio
 *  - liveStart{generation} -> bool, liveStop{generation}, livePlay{data},
 *    liveFlush, liveTurnEnd (Gemini Live: 16kHz PCM up, 24kHz PCM down)
 *  - events: {level}, {live_pcm, level}, {interrupted: true}
 *
 * Raw microphone capture only: all understanding and voice output happen
 * on the server with Gemini. No device speech recognition or TTS.
 *
 * All state is confined to the main thread; capture/writer threads only
 * read volatile flags and post events/results back to main.
 */
class BotAudio(private val activity: Activity) : EventChannel.StreamHandler {

    companion object {
        const val RECORD_PERMISSION_REQUEST = 7041
        private const val RECORD_RATE = 16000
        private const val LIVE_PLAY_RATE = 24000
        // 16800 bytes = 350ms at 24kHz Int16 mono (same jitter buffer as iOS).
        private const val LIVE_JITTER_BYTES = 16800
        private const val LIVE_JITTER_TIMER_MS = 450L
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val audioManager =
        activity.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    private var eventSink: EventChannel.EventSink? = null
    private var receiverRegistered = false
    private var disposed = false

    // Dart generation tokens (same as Swift): a start whose token was
    // superseded by a stop/close while the permission prompt was up must
    // not start the mic, and a stale stop must not kill a newer
    // take/session.
    private var recordOwnerGeneration = 0
    private var recordWanted = false
    private var liveOwnerGeneration = 0
    private var liveWanted = false
    private var liveTurnStarted = false
    private var startingRecording = false

    @Volatile
    private var muted = false

    private data class PendingStart(
        val live: Boolean,
        val generation: Int?,
        val result: MethodChannel.Result
    )

    private val pendingStarts = mutableListOf<PendingStart>()
    private var permissionInFlight = false

    // ---- recording session -------------------------------------------------

    private class RecordSession(
        val recorder: AudioRecord,
        val file: File,
        val output: RandomAccessFile,
        val startedAtMs: Long
    ) {
        @Volatile var running = true
        @Volatile var dataBytes = 0L
        var thread: Thread? = null
    }

    private var recordSession: RecordSession? = null

    // ---- one-shot playback session ------------------------------------------

    private class PlaySession(
        val track: AudioTrack,
        val frames: Int,
        val result: MethodChannel.Result
    ) {
        @Volatile var stopped = false
        var thread: Thread? = null
    }

    private var playSession: PlaySession? = null

    // ---- live session ---------------------------------------------------------

    private data class QueuedChunk(val flushGeneration: Int, val data: ByteArray)

    private class LiveSession(
        val recorder: AudioRecord,
        val track: AudioTrack,
        val echoCanceler: AcousticEchoCanceler?,
        val noiseSuppressor: NoiseSuppressor?
    ) {
        @Volatile var running = true
        @Volatile var flushGeneration = 0
        val queue = LinkedBlockingQueue<QueuedChunk>()
        val counterLock = Any()
        var writtenFrames = 0L // guarded by counterLock
        var captureThread: Thread? = null
        var writerThread: Thread? = null
    }

    private var liveSession: LiveSession? = null

    // Jitter buffer for Live playback (same as iOS): hold the first
    // ~350ms of a turn, then play; a short tail is released by a 450ms
    // timer instead of being held hostage to the threshold. Once a turn
    // has started, later chunks schedule at once so a network hiccup
    // does not chop the reply.
    private val livePending = ByteArrayOutputStream()

    @Volatile
    private var livePlaying = false
    private var liveBufferTimer: Runnable? = null

    // ---- audio focus / communication mode ------------------------------------

    private var focusHeld = false
    private var focusRequest: Any? = null // AudioFocusRequest on API 26+
    private var commModeActive = false
    private var previousAudioMode: Int? = null
    private var previousSpeakerOn: Boolean? = null

    private val focusListener = AudioManager.OnAudioFocusChangeListener { change ->
        mainHandler.post {
            when (change) {
                AudioManager.AUDIOFOCUS_LOSS,
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> handleInterruption()
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> setDucked(true)
                AudioManager.AUDIOFOCUS_GAIN -> setDucked(false)
            }
        }
    }

    // Headphones unplugged: stop playback instead of blasting the speaker
    // (iOS route-change oldDeviceUnavailable equivalent).
    private val noisyReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY) {
                finishPlayback(completed = false)
                liveFlush()
            }
        }
    }

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "beyond/bot_audio")
            .setMethodCallHandler { call, result -> handle(call, result) }
        EventChannel(messenger, "beyond/bot_audio_events")
            .setStreamHandler(this)
        if (!receiverRegistered) {
            receiverRegistered = true
            val filter = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                activity.registerReceiver(
                    noisyReceiver, filter, Context.RECEIVER_NOT_EXPORTED
                )
            } else {
                activity.registerReceiver(noisyReceiver, filter)
            }
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    private fun emit(event: Map<String, Any>) {
        mainHandler.post { eventSink?.success(event) }
    }

    // ---- method dispatch -------------------------------------------------------

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val generation = call.argument<Number>("generation")?.toInt()
        when (call.method) {
            "startRecording" -> startRecording(generation, result)
            "stopRecording" -> {
                if (generation != null && generation < recordOwnerGeneration) {
                    result.success(null)
                } else {
                    result.success(stopRecordingTake())
                }
            }
            "cancelRecording" -> {
                if (generation != null && generation < recordOwnerGeneration) {
                    result.success(null)
                    return
                }
                if (generation != null) recordOwnerGeneration = generation
                recordWanted = false
                val file = recordSession?.file
                stopRecordingTake()
                file?.delete()
                result.success(null)
            }
            "setMuted" -> {
                muted = call.argument<Boolean>("muted") ?: false
                result.success(null)
            }
            "playAudio" -> playAudio(call.argument<String>("data") ?: "", result)
            "stopAudio" -> {
                finishPlayback(completed = false)
                result.success(null)
            }
            "liveStart" -> liveStart(generation, result)
            "liveStop" -> {
                if (generation != null && generation < liveOwnerGeneration) {
                    result.success(null)
                    return
                }
                if (generation != null) liveOwnerGeneration = generation
                liveWanted = false
                liveStopInternal()
                result.success(null)
            }
            "livePlay" -> {
                livePlay(call.argument<String>("data") ?: "")
                result.success(null)
            }
            "liveFlush" -> {
                liveFlush()
                result.success(null)
            }
            "liveTurnEnd" -> {
                liveFlushPending()
                liveTurnStarted = false
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    // ---- lifecycle / interruptions ----------------------------------------------

    /**
     * Called from MainActivity.onPause. A phone call, leaving the app, or
     * the screen turning off must never leave a dead recorder that Dart
     * still believes is recording, or a player whose completion callback
     * never arrives. The permission dialog also pauses the activity, so
     * it is explicitly not an interruption.
     */
    fun onPause() {
        if (permissionInFlight || disposed) return
        handleInterruption()
    }

    private fun handleInterruption() {
        // The Live session holds the microphone too, so it stops here as
        // well — a dead Live session must never keep the mic or be
        // reused afterwards.
        val wasRecording = recordSession != null
        val wasLive = liveSession != null || liveWanted
        recordWanted = false
        liveWanted = false
        if (wasRecording) {
            val file = recordSession?.file
            stopRecordingTake()
            file?.delete()
        }
        if (liveSession != null) liveStopInternal()
        finishPlayback(completed = false)
        if (wasRecording || wasLive) {
            emit(mapOf("interrupted" to true))
        }
    }

    fun dispose() {
        if (disposed) return
        disposed = true
        recordWanted = false
        liveWanted = false
        val file = recordSession?.file
        stopRecordingTake()
        file?.delete()
        liveStopInternal()
        finishPlayback(completed = false)
        val pending = pendingStarts.toList()
        pendingStarts.clear()
        permissionInFlight = false
        for (start in pending) {
            start.result.error(
                "beyond_bot_microphone", "Audio session closed", null
            )
        }
        if (receiverRegistered) {
            receiverRegistered = false
            try {
                activity.unregisterReceiver(noisyReceiver)
            } catch (e: RuntimeException) {
                // Already unregistered by the system; nothing to undo.
            }
        }
        eventSink = null
    }

    // ---- microphone permission ---------------------------------------------------
    // Requested only when a recording/live start actually needs the mic,
    // never up front.

    /** Returns true when the start was parked behind the permission prompt. */
    private fun parkBehindPermission(
        live: Boolean,
        generation: Int?,
        result: MethodChannel.Result
    ): Boolean {
        val granted = activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED
        if (granted) return false
        pendingStarts.add(PendingStart(live, generation, result))
        if (!permissionInFlight) {
            permissionInFlight = true
            activity.requestPermissions(
                arrayOf(Manifest.permission.RECORD_AUDIO),
                RECORD_PERMISSION_REQUEST
            )
        }
        return true
    }

    fun onRequestPermissionsResult(
        requestCode: Int,
        @Suppress("UNUSED_PARAMETER") permissions: Array<out String>,
        grantResults: IntArray
    ): Boolean {
        if (requestCode != RECORD_PERMISSION_REQUEST) return false
        permissionInFlight = false
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        val pending = pendingStarts.toList()
        pendingStarts.clear()
        for (start in pending) {
            if (!granted) {
                start.result.error(
                    "beyond_bot_mic_denied",
                    "Microphone permission denied",
                    null
                )
            } else if (start.live) {
                proceedLiveStart(start.generation, start.result)
            } else {
                proceedStartRecording(start.generation, start.result)
            }
        }
        return true
    }

    // ---- recording -----------------------------------------------------------------

    private fun startRecording(generation: Int?, result: MethodChannel.Result) {
        if (generation != null) {
            if (generation < recordOwnerGeneration) {
                result.error(
                    "beyond_bot_mic_stale", "Stale recording generation", null
                )
                return
            }
            recordOwnerGeneration = generation
        }
        recordWanted = true
        if (parkBehindPermission(false, generation, result)) return
        proceedStartRecording(generation, result)
    }

    private fun proceedStartRecording(generation: Int?, result: MethodChannel.Result) {
        // Closed/cancelled while the permission prompt was up.
        if (generation != null &&
            (generation != recordOwnerGeneration || !recordWanted)
        ) {
            result.success(false)
            return
        }
        try {
            beginRecording()
            result.success(true)
        } catch (e: Exception) {
            result.error(
                "beyond_bot_microphone",
                e.message ?: "Microphone unavailable",
                null
            )
        }
    }

    @Suppress("DEPRECATION") // AudioRecord constructor: works on every API level.
    private fun beginRecording() {
        // Already recording (double tap / restart race): keep the live
        // take instead of tearing it down and starting over.
        if (recordSession != null) return
        if (liveSession != null) {
            throw IllegalStateException("Live session is active")
        }
        if (startingRecording) {
            throw IllegalStateException("Recording is already starting")
        }
        startingRecording = true
        var recorder: AudioRecord? = null
        var output: RandomAccessFile? = null
        var file: File? = null
        try {
            // Playback left running would be heard by the take.
            finishPlayback(completed = false)
            val minBuffer = AudioRecord.getMinBufferSize(
                RECORD_RATE,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT
            )
            if (minBuffer <= 0) {
                throw IllegalStateException("No microphone input format")
            }
            val created = AudioRecord(
                MediaRecorder.AudioSource.MIC,
                RECORD_RATE,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                max(minBuffer, 8192)
            )
            recorder = created
            if (created.state != AudioRecord.STATE_INITIALIZED) {
                throw IllegalStateException("Microphone unavailable")
            }
            val takeFile = File(activity.filesDir, "beyond-bot-voice.wav")
            file = takeFile
            if (takeFile.exists()) takeFile.delete()
            val raf = RandomAccessFile(takeFile, "rw")
            output = raf
            raf.write(wavHeader(RECORD_RATE, 0))

            muted = false
            val session = RecordSession(
                created, takeFile, raf, System.currentTimeMillis()
            )
            recordSession = session
            updateAudioFocus()
            created.startRecording()
            if (created.recordingState != AudioRecord.RECORDSTATE_RECORDING) {
                throw IllegalStateException("Microphone did not start")
            }
            session.thread = Thread({ recordLoop(session) }, "beyond-bot-record")
                .apply {
                    isDaemon = true
                    start()
                }
        } catch (e: Exception) {
            // Never leave a running recorder, an open file, or a stale
            // take behind after a failed start.
            recordSession = null
            try {
                recorder?.stop()
            } catch (ignored: RuntimeException) {
            }
            recorder?.release()
            try {
                output?.close()
            } catch (ignored: Exception) {
            }
            file?.delete()
            updateAudioFocus()
            if (e is IllegalStateException) throw e
            throw IllegalStateException(e.message ?: "Microphone unavailable", e)
        } finally {
            startingRecording = false
        }
    }

    private fun recordLoop(session: RecordSession) {
        val buffer = ByteArray(2048) // 64ms at 16kHz mono PCM16
        try {
            while (session.running) {
                val read = session.recorder.read(buffer, 0, buffer.size)
                if (read > 0) {
                    // Muted buffers are dropped whole, exactly like the
                    // iOS tap: no level event, no silence written.
                    if (!muted) {
                        emit(mapOf("level" to levelOf(buffer, read)))
                        session.output.write(buffer, 0, read)
                        session.dataBytes += read
                    }
                } else if (read < 0) {
                    // Mic died mid-take (not our own stop, which clears
                    // running first): surface it as an interruption so
                    // Dart never waits on a dead recorder.
                    if (session.running) {
                        mainHandler.post {
                            if (recordSession === session) handleInterruption()
                        }
                    }
                    break
                }
            }
        } catch (e: Exception) {
            if (session.running) {
                mainHandler.post {
                    if (recordSession === session) handleInterruption()
                }
            }
        } finally {
            try {
                val data = session.dataBytes
                session.output.seek(4)
                writeLeInt(session.output, (36 + data).toInt())
                session.output.seek(40)
                writeLeInt(session.output, data.toInt())
                session.output.close()
            } catch (ignored: Exception) {
            }
        }
    }

    private fun stopRecordingTake(): Map<String, Any>? {
        // Nothing recording: return null instead of the previous take's
        // file, so a stale recording can never be sent as if it were new.
        val session = recordSession ?: return null
        recordSession = null
        session.running = false
        try {
            session.recorder.stop()
        } catch (ignored: RuntimeException) {
        }
        joinQuietly(session.thread, 1500)
        session.recorder.release()
        updateAudioFocus()
        val duration = (System.currentTimeMillis() - session.startedAtMs) / 1000.0
        if (!session.file.exists()) return null
        return mapOf(
            "path" to session.file.absolutePath,
            "duration" to duration,
            "mime" to "audio/wav",
            "bytes" to session.file.length().toInt()
        )
    }

    // ---- one-shot playback -----------------------------------------------------------

    private data class ParsedWav(
        val sampleRate: Int,
        val channels: Int,
        val pcmOffset: Int,
        val pcmLength: Int
    )

    private fun playAudio(base64: String, result: MethodChannel.Result) {
        // Never play under a live recording/live session: the mic would
        // hear the reply and the take/session would be ruined.
        if (recordSession != null || liveSession != null || startingRecording) {
            result.success(false)
            return
        }
        finishPlayback(completed = false)
        val bytes = try {
            Base64.decode(base64, Base64.DEFAULT)
        } catch (e: IllegalArgumentException) {
            null
        }
        if (bytes == null || bytes.size < 1000) {
            result.success(false)
            return
        }
        val parsed = parseWav(bytes)
        if (parsed == null || parsed.sampleRate <= 0 ||
            parsed.channels !in 1..2 || parsed.pcmLength < 2
        ) {
            result.success(false)
            return
        }
        val channelMask = if (parsed.channels == 2) {
            AudioFormat.CHANNEL_OUT_STEREO
        } else {
            AudioFormat.CHANNEL_OUT_MONO
        }
        val minBuffer = AudioTrack.getMinBufferSize(
            parsed.sampleRate, channelMask, AudioFormat.ENCODING_PCM_16BIT
        )
        if (minBuffer <= 0) {
            result.success(false)
            return
        }
        val track = AudioTrack(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build(),
            AudioFormat.Builder()
                .setSampleRate(parsed.sampleRate)
                .setChannelMask(channelMask)
                .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .build(),
            max(minBuffer, 16384),
            AudioTrack.MODE_STREAM,
            AudioManager.AUDIO_SESSION_ID_GENERATE
        )
        if (track.state != AudioTrack.STATE_INITIALIZED) {
            track.release()
            result.success(false)
            return
        }
        val frames = parsed.pcmLength / (2 * parsed.channels)
        val session = PlaySession(track, frames, result)
        playSession = session
        updateAudioFocus()
        try {
            track.play()
        } catch (e: RuntimeException) {
            finishPlayback(completed = false, only = session)
            return
        }
        session.thread = Thread(
            { playLoop(session, bytes, parsed) }, "beyond-bot-play"
        ).apply {
            isDaemon = true
            start()
        }
    }

    private fun playLoop(session: PlaySession, bytes: ByteArray, parsed: ParsedWav) {
        var completed = false
        try {
            var offset = parsed.pcmOffset
            val end = parsed.pcmOffset + parsed.pcmLength
            while (!session.stopped && offset < end) {
                val chunk = minOf(8192, end - offset)
                val written = session.track.write(bytes, offset, chunk)
                if (written < 0) break
                if (written == 0) {
                    Thread.sleep(5)
                } else {
                    offset += written
                }
            }
            // The result completes only when the last frame has actually
            // played, not when it was queued.
            while (!session.stopped && offset >= end &&
                session.track.playbackHeadPosition < session.frames
            ) {
                Thread.sleep(20)
            }
            completed = !session.stopped && offset >= end
        } catch (e: Exception) {
            completed = false
        }
        if (!session.stopped) {
            mainHandler.post { finishPlayback(completed, only = session) }
        }
    }

    private fun finishPlayback(completed: Boolean, only: PlaySession? = null) {
        if (Looper.myLooper() != Looper.getMainLooper()) {
            mainHandler.post { finishPlayback(completed, only) }
            return
        }
        val session = playSession ?: return
        // A stale player finishing late must not resolve a newer playback.
        if (only != null && only !== session) return
        playSession = null
        session.stopped = true
        try {
            session.track.pause()
            session.track.flush()
            session.track.stop()
        } catch (ignored: RuntimeException) {
        }
        session.track.release()
        updateAudioFocus()
        session.result.success(completed)
    }

    /** WAV container from the server; raw PCM16 24kHz mono as a fallback. */
    private fun parseWav(bytes: ByteArray): ParsedWav? {
        if (bytes.size < 44 ||
            !bytes.tagEquals(0, "RIFF") || !bytes.tagEquals(8, "WAVE")
        ) {
            return ParsedWav(LIVE_PLAY_RATE, 1, 0, bytes.size - (bytes.size % 2))
        }
        var sampleRate = 0
        var channels = 0
        var bits = 0
        var format = 0
        var offset = 12
        while (offset + 8 <= bytes.size) {
            val size = readLeInt(bytes, offset + 4)
            when {
                bytes.tagEquals(offset, "fmt ") -> {
                    if (offset + 24 > bytes.size) return null
                    format = readLeShort(bytes, offset + 8)
                    channels = readLeShort(bytes, offset + 10)
                    sampleRate = readLeInt(bytes, offset + 12)
                    bits = readLeShort(bytes, offset + 22)
                }
                bytes.tagEquals(offset, "data") -> {
                    if (format != 1 || bits != 16) return null
                    val start = offset + 8
                    // Some writers leave the data size at 0xFFFFFFFF.
                    val length = if (size < 0) {
                        bytes.size - start
                    } else {
                        minOf(size, bytes.size - start)
                    }
                    if (length < 0) return null
                    return ParsedWav(
                        sampleRate, channels, start, length - (length % 2)
                    )
                }
            }
            if (size < 0 || size > bytes.size) return null
            offset += 8 + size + (size % 2)
        }
        return null
    }

    // ---- live --------------------------------------------------------------------------

    private fun liveStart(generation: Int?, result: MethodChannel.Result) {
        if (generation != null) {
            if (generation < liveOwnerGeneration) {
                result.error(
                    "beyond_bot_mic_stale", "Stale live generation", null
                )
                return
            }
            liveOwnerGeneration = generation
        }
        liveWanted = true
        if (parkBehindPermission(true, generation, result)) return
        proceedLiveStart(generation, result)
    }

    private fun proceedLiveStart(generation: Int?, result: MethodChannel.Result) {
        // Closed/interrupted while the permission prompt was up: the mic
        // must not start after the user already left.
        if (generation != null &&
            (generation != liveOwnerGeneration || !liveWanted)
        ) {
            result.error(
                "beyond_bot_mic_stale", "Live start superseded", null
            )
            return
        }
        try {
            beginLive()
            result.success(true)
        } catch (e: Exception) {
            liveStopInternal()
            result.error(
                "beyond_bot_microphone",
                e.message ?: "Microphone unavailable",
                null
            )
        }
    }

    @Suppress("DEPRECATION") // AudioRecord constructor: works on every API level.
    private fun beginLive() {
        muted = false
        // Already live: keep the session. A dead session is never reused
        // because interruptions tear it down completely.
        if (liveSession != null) return
        if (recordSession != null) {
            throw IllegalStateException("Recording is active")
        }
        finishPlayback(completed = false)
        // VOICE_COMMUNICATION capture + communication mode gives system
        // echo cancellation (the .voiceChat equivalent), so the model
        // does not hear itself.
        enterCommunicationMode()
        var recorder: AudioRecord? = null
        var track: AudioTrack? = null
        var echoCanceler: AcousticEchoCanceler? = null
        var noiseSuppressor: NoiseSuppressor? = null
        try {
            val minRecordBuffer = AudioRecord.getMinBufferSize(
                RECORD_RATE,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT
            )
            if (minRecordBuffer <= 0) {
                throw IllegalStateException("No microphone input format")
            }
            val createdRecorder = AudioRecord(
                MediaRecorder.AudioSource.VOICE_COMMUNICATION,
                RECORD_RATE,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                max(minRecordBuffer, 8192)
            )
            recorder = createdRecorder
            if (createdRecorder.state != AudioRecord.STATE_INITIALIZED) {
                throw IllegalStateException("Microphone unavailable")
            }
            if (AcousticEchoCanceler.isAvailable()) {
                echoCanceler = try {
                    AcousticEchoCanceler.create(createdRecorder.audioSessionId)
                        ?.apply { enabled = true }
                } catch (e: RuntimeException) {
                    null
                }
            }
            if (NoiseSuppressor.isAvailable()) {
                noiseSuppressor = try {
                    NoiseSuppressor.create(createdRecorder.audioSessionId)
                        ?.apply { enabled = true }
                } catch (e: RuntimeException) {
                    null
                }
            }
            val minPlayBuffer = AudioTrack.getMinBufferSize(
                LIVE_PLAY_RATE,
                AudioFormat.CHANNEL_OUT_MONO,
                AudioFormat.ENCODING_PCM_16BIT
            )
            if (minPlayBuffer <= 0) {
                throw IllegalStateException("Speaker unavailable")
            }
            val createdTrack = AudioTrack(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build(),
                AudioFormat.Builder()
                    .setSampleRate(LIVE_PLAY_RATE)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .build(),
                max(minPlayBuffer, LIVE_PLAY_RATE), // >= 0.5s of 24kHz PCM16
                AudioTrack.MODE_STREAM,
                AudioManager.AUDIO_SESSION_ID_GENERATE
            )
            track = createdTrack
            if (createdTrack.state != AudioTrack.STATE_INITIALIZED) {
                throw IllegalStateException("Speaker unavailable")
            }
            val session = LiveSession(
                createdRecorder, createdTrack, echoCanceler, noiseSuppressor
            )
            liveSession = session
            updateAudioFocus()
            createdRecorder.startRecording()
            if (createdRecorder.recordingState !=
                AudioRecord.RECORDSTATE_RECORDING
            ) {
                throw IllegalStateException("Microphone did not start")
            }
            createdTrack.play()
            session.captureThread = Thread(
                { liveCaptureLoop(session) }, "beyond-bot-live-capture"
            ).apply {
                isDaemon = true
                start()
            }
            session.writerThread = Thread(
                { liveWriterLoop(session) }, "beyond-bot-live-play"
            ).apply {
                isDaemon = true
                start()
            }
        } catch (e: Exception) {
            liveSession = null
            try {
                recorder?.stop()
            } catch (ignored: RuntimeException) {
            }
            recorder?.release()
            try {
                track?.stop()
            } catch (ignored: RuntimeException) {
            }
            track?.release()
            echoCanceler?.release()
            noiseSuppressor?.release()
            exitCommunicationMode()
            updateAudioFocus()
            if (e is IllegalStateException) throw e
            throw IllegalStateException(e.message ?: "Microphone unavailable", e)
        }
    }

    private fun liveCaptureLoop(session: LiveSession) {
        // 2560 bytes = 80ms at 16kHz mono PCM16, aggregated before it
        // crosses the channel; Dart aggregates further for the socket.
        val buffer = ByteArray(2560)
        try {
            while (session.running) {
                val read = session.recorder.read(buffer, 0, buffer.size)
                if (read > 0) {
                    if (muted) {
                        emit(mapOf("level" to 0.0))
                    } else {
                        val level = levelOf(buffer, read)
                        val encoded = Base64.encodeToString(
                            buffer.copyOf(read), Base64.NO_WRAP
                        )
                        emit(mapOf("live_pcm" to encoded, "level" to level))
                    }
                } else if (read < 0) {
                    if (session.running) {
                        mainHandler.post {
                            if (liveSession === session) handleInterruption()
                        }
                    }
                    break
                }
            }
        } catch (e: Exception) {
            if (session.running) {
                mainHandler.post {
                    if (liveSession === session) handleInterruption()
                }
            }
        }
    }

    private fun liveWriterLoop(session: LiveSession) {
        while (session.running) {
            val chunk = try {
                session.queue.poll(50, TimeUnit.MILLISECONDS)
            } catch (e: InterruptedException) {
                break
            }
            if (chunk == null) {
                // Queue drained and the track played everything written:
                // the next turn re-buffers through the jitter buffer.
                // (Mid-turn this changes nothing: liveTurnStarted keeps
                // later chunks scheduling at once.)
                if (livePlaying) {
                    val written = synchronized(session.counterLock) {
                        session.writtenFrames
                    }
                    val head = session.track.playbackHeadPosition.toLong() and
                        0xFFFFFFFFL
                    if (head >= written) {
                        mainHandler.post {
                            if (liveSession === session &&
                                session.queue.isEmpty()
                            ) {
                                livePlaying = false
                            }
                        }
                    }
                }
                continue
            }
            if (chunk.flushGeneration != session.flushGeneration) continue
            writeLiveChunk(session, chunk)
        }
    }

    private fun writeLiveChunk(session: LiveSession, chunk: QueuedChunk) {
        var offset = 0
        // Small slices so a barge-in flush is honored within ~20ms even
        // while the track buffer is full.
        while (session.running &&
            chunk.flushGeneration == session.flushGeneration &&
            offset < chunk.data.size
        ) {
            val slice = minOf(960, chunk.data.size - offset)
            val written = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                session.track.write(
                    chunk.data, offset, slice, AudioTrack.WRITE_NON_BLOCKING
                )
            } else {
                session.track.write(chunk.data, offset, slice)
            }
            when {
                written < 0 -> return
                written == 0 -> {
                    try {
                        Thread.sleep(5)
                    } catch (e: InterruptedException) {
                        return
                    }
                }
                else -> {
                    offset += written
                    synchronized(session.counterLock) {
                        if (chunk.flushGeneration == session.flushGeneration) {
                            session.writtenFrames += written / 2
                        }
                    }
                }
            }
        }
    }

    private fun liveSchedule(data: ByteArray) {
        val session = liveSession ?: return
        val trimmed = if (data.size % 2 == 0) data else data.copyOf(data.size - 1)
        if (trimmed.isEmpty()) return
        session.queue.offer(QueuedChunk(session.flushGeneration, trimmed))
    }

    private fun liveFlushPending() {
        liveBufferTimer?.let { mainHandler.removeCallbacks(it) }
        liveBufferTimer = null
        if (livePending.size() == 0) return
        val data = livePending.toByteArray()
        livePending.reset()
        livePlaying = true
        liveTurnStarted = true
        liveSchedule(data)
    }

    private fun livePlay(base64: String) {
        if (liveSession == null) return
        val data = try {
            Base64.decode(base64, Base64.DEFAULT)
        } catch (e: IllegalArgumentException) {
            null
        } ?: return
        if (data.size < 2) return
        if (livePlaying || liveTurnStarted) {
            liveSchedule(data)
            return
        }
        livePending.write(data)
        if (livePending.size() >= LIVE_JITTER_BYTES) {
            liveFlushPending()
        } else if (liveBufferTimer == null) {
            // Short reply tail: never hold it hostage to the threshold.
            val timer = Runnable { liveFlushPending() }
            liveBufferTimer = timer
            mainHandler.postDelayed(timer, LIVE_JITTER_TIMER_MS)
        }
    }

    private fun liveFlush() {
        // Barge-in: drop everything queued so the model stops mid-sentence.
        liveBufferTimer?.let { mainHandler.removeCallbacks(it) }
        liveBufferTimer = null
        livePending.reset()
        livePlaying = false
        liveTurnStarted = false
        val session = liveSession ?: return
        session.queue.clear()
        synchronized(session.counterLock) {
            session.flushGeneration++
            try {
                session.track.pause()
                session.track.flush()
                session.track.play()
            } catch (ignored: RuntimeException) {
            }
            // Re-baseline the drain counter to wherever the head is now,
            // whether or not flush reset it.
            session.writtenFrames =
                session.track.playbackHeadPosition.toLong() and 0xFFFFFFFFL
        }
    }

    private fun liveStopInternal() {
        liveBufferTimer?.let { mainHandler.removeCallbacks(it) }
        liveBufferTimer = null
        livePending.reset()
        livePlaying = false
        liveTurnStarted = false
        val session = liveSession ?: return
        liveSession = null
        session.running = false
        session.flushGeneration++
        session.queue.clear()
        try {
            session.recorder.stop()
        } catch (ignored: RuntimeException) {
        }
        try {
            session.track.pause()
            session.track.flush()
            session.track.stop()
        } catch (ignored: RuntimeException) {
        }
        joinQuietly(session.captureThread, 1000)
        joinQuietly(session.writerThread, 500)
        session.recorder.release()
        session.track.release()
        session.echoCanceler?.release()
        session.noiseSuppressor?.release()
        exitCommunicationMode()
        updateAudioFocus()
    }

    // ---- communication mode / focus -----------------------------------------------------

    private fun enterCommunicationMode() {
        if (commModeActive) return
        commModeActive = true
        previousAudioMode = audioManager.mode
        audioManager.mode = AudioManager.MODE_IN_COMMUNICATION
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Prefer a headset the user is wearing, else the loudspeaker
            // (communication mode alone would route to the earpiece).
            val devices = audioManager.availableCommunicationDevices
            val chosen = devices.firstOrNull {
                it.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO
            } ?: devices.firstOrNull {
                it.type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                    it.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
                    it.type == AudioDeviceInfo.TYPE_USB_HEADSET
            } ?: devices.firstOrNull {
                it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
            }
            if (chosen != null) audioManager.setCommunicationDevice(chosen)
        } else {
            @Suppress("DEPRECATION")
            previousSpeakerOn = audioManager.isSpeakerphoneOn
            @Suppress("DEPRECATION")
            audioManager.isSpeakerphoneOn = true
        }
    }

    private fun exitCommunicationMode() {
        if (!commModeActive) return
        commModeActive = false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            audioManager.clearCommunicationDevice()
        } else {
            @Suppress("DEPRECATION")
            audioManager.isSpeakerphoneOn = previousSpeakerOn ?: false
        }
        previousSpeakerOn = null
        audioManager.mode = previousAudioMode ?: AudioManager.MODE_NORMAL
        previousAudioMode = null
    }

    private fun updateAudioFocus() {
        val active = recordSession != null || liveSession != null ||
            playSession != null
        if (active && !focusHeld) {
            focusHeld = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val request = AudioFocusRequest.Builder(
                    AudioManager.AUDIOFOCUS_GAIN_TRANSIENT
                )
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                            .build()
                    )
                    .setOnAudioFocusChangeListener(focusListener, mainHandler)
                    .build()
                focusRequest = request
                audioManager.requestAudioFocus(request) ==
                    AudioManager.AUDIOFOCUS_REQUEST_GRANTED
            } else {
                @Suppress("DEPRECATION")
                audioManager.requestAudioFocus(
                    focusListener,
                    AudioManager.STREAM_MUSIC,
                    AudioManager.AUDIOFOCUS_GAIN_TRANSIENT
                ) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
            }
        } else if (!active && focusHeld) {
            focusHeld = false
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                (focusRequest as? AudioFocusRequest)?.let {
                    audioManager.abandonAudioFocusRequest(it)
                }
            } else {
                @Suppress("DEPRECATION")
                audioManager.abandonAudioFocus(focusListener)
            }
            focusRequest = null
        }
    }

    private fun setDucked(ducked: Boolean) {
        val volume = if (ducked) 0.3f else 1f
        try {
            playSession?.track?.setVolume(volume)
        } catch (ignored: RuntimeException) {
        }
        try {
            liveSession?.track?.setVolume(volume)
        } catch (ignored: RuntimeException) {
        }
    }

    // ---- helpers ---------------------------------------------------------------------------

    private fun joinQuietly(thread: Thread?, timeoutMs: Long) {
        if (thread == null) return
        try {
            thread.join(timeoutMs)
        } catch (e: InterruptedException) {
            Thread.currentThread().interrupt()
        }
    }

    /**
     * Decibel level, not linear RMS: normal speech RMS sits near
     * 0.02-0.05. -50dB..0dB maps speech to roughly 0.3-0.6 and silence
     * to 0 — the exact scale Dart's silence detection is tuned for.
     */
    private fun levelOf(buffer: ByteArray, bytes: Int): Double {
        val frames = bytes / 2
        if (frames == 0) return 0.0
        var sum = 0.0
        for (i in 0 until frames) {
            val lo = buffer[i * 2].toInt() and 0xFF
            val hi = buffer[i * 2 + 1].toInt()
            val sample = (hi shl 8) or lo
            val value = sample / 32768.0
            sum += value * value
        }
        val rms = sqrt(sum / frames)
        val db = if (rms > 0) 20 * log10(rms) else -50.0
        return ((db + 50) / 50).coerceIn(0.0, 1.0)
    }

    private fun wavHeader(sampleRate: Int, dataBytes: Int): ByteArray {
        val header = ByteArray(44)
        fun tag(offset: Int, value: String) {
            for (i in value.indices) header[offset + i] = value[i].code.toByte()
        }
        fun leInt(offset: Int, value: Int) {
            header[offset] = (value and 0xFF).toByte()
            header[offset + 1] = ((value shr 8) and 0xFF).toByte()
            header[offset + 2] = ((value shr 16) and 0xFF).toByte()
            header[offset + 3] = ((value shr 24) and 0xFF).toByte()
        }
        fun leShort(offset: Int, value: Int) {
            header[offset] = (value and 0xFF).toByte()
            header[offset + 1] = ((value shr 8) and 0xFF).toByte()
        }
        tag(0, "RIFF")
        leInt(4, 36 + dataBytes)
        tag(8, "WAVE")
        tag(12, "fmt ")
        leInt(16, 16)
        leShort(20, 1) // PCM
        leShort(22, 1) // mono
        leInt(24, sampleRate)
        leInt(28, sampleRate * 2)
        leShort(32, 2)
        leShort(34, 16)
        tag(36, "data")
        leInt(40, dataBytes)
        return header
    }

    private fun writeLeInt(output: RandomAccessFile, value: Int) {
        output.write(value and 0xFF)
        output.write((value shr 8) and 0xFF)
        output.write((value shr 16) and 0xFF)
        output.write((value shr 24) and 0xFF)
    }

    private fun readLeInt(bytes: ByteArray, offset: Int): Int {
        return (bytes[offset].toInt() and 0xFF) or
            ((bytes[offset + 1].toInt() and 0xFF) shl 8) or
            ((bytes[offset + 2].toInt() and 0xFF) shl 16) or
            ((bytes[offset + 3].toInt() and 0xFF) shl 24)
    }

    private fun readLeShort(bytes: ByteArray, offset: Int): Int {
        return (bytes[offset].toInt() and 0xFF) or
            ((bytes[offset + 1].toInt() and 0xFF) shl 8)
    }

    private fun ByteArray.tagEquals(offset: Int, tag: String): Boolean {
        if (offset + tag.length > size) return false
        for (i in tag.indices) {
            if (this[offset + i] != tag[i].code.toByte()) return false
        }
        return true
    }
}
