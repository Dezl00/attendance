import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdfx/pdfx.dart';
import 'package:share_plus/share_plus.dart';

import '../data/api.dart';
import '../data/session.dart';
import '../i18n.dart';
import 'common.dart';

const _blue = Color(0xff0759ea);
// Reference design (Mohamed's HTML, 2026-12-26): exact palette.
const _refBlue = Color(0xff2457de);
const _refInk = Color(0xff171a22);
const _refMuted = Color(0xff4e586c);
Color _refBorder(BuildContext c) =>
    Theme.of(c).brightness == Brightness.dark
        ? const Color(0xff2c313d)
        : const Color(0xffe3e7f0);
Color _refText(BuildContext c) =>
    Theme.of(c).brightness == Brightness.dark ? Colors.white : _refInk;
Color _refSub(BuildContext c) =>
    Theme.of(c).brightness == Brightness.dark
        ? const Color(0xffa7b0c2)
        : _refMuted;

// Stronger muted text than the default variant: small gray labels (times,
// hints, before/after) stay readable in daylight and dark mode alike.
Color _mutedFor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? const Color(0xffc7c7cc)
        : const Color(0xff475569);

class _BotMessage {
  _BotMessage({
    required this.mine,
    required this.text,
    this.confirmation,
    this.pdf,
    this.options = const [],
    this.voiceSeconds,
    this.id,
    this.quote = '',
  });
  final bool mine;
  final String text;
  Json? confirmation;
  final Json? pdf;
  final List<dynamic> options;
  final int? voiceSeconds;
  String? id;
  final String quote;
  bool handled = false;
  bool modelFallback = false;
}

class BeyondBotPage extends StatefulWidget implements OwnPageHeader {
  const BeyondBotPage({super.key, required this.session});
  final Session session;
  @override
  State<BeyondBotPage> createState() => _BeyondBotPageState();
}

class _BeyondBotPageState extends State<BeyondBotPage>
    with WidgetsBindingObserver {
  static const _channel = MethodChannel('beyond/bot_audio');
  static const _events = EventChannel('beyond/bot_audio_events');
  final _input = TextEditingController();
  final _inputFocus = FocusNode();
  bool _inputFocused = false;
  int? _bubbleMenuIndex;
  final _scroll = ScrollController();
  final List<_BotMessage> _messages = [];
  StreamSubscription<dynamic>? _eventSub;
  bool _loading = false;
  bool _voiceMode = false;
  bool _recording = false;
  bool _muted = false;
  bool _speaking = false;
  String _voiceState = 'listening';
  bool _dictating = false;
  bool _dictationBusy = false;
  // High-frequency indicators live in notifiers so a level event (~47/s),
  // a reveal tick, or a dictation second rebuilds only its own small
  // widget, never the whole page with its message list.
  final _levelNotifier = ValueNotifier<double>(0);
  final _levelHistoryNotifier =
      ValueNotifier<List<double>>(List<double>.filled(24, 0));
  final _revealedNotifier = ValueNotifier<int>(0);
  final _dictationSecondsNotifier = ValueNotifier<int>(0);
  final _heardNotifier = ValueNotifier<String>('');
  Timer? _silenceTimer;
  DateTime? _recordStartedAt;
  DateTime? _lastLoudAt;
  DateTime? _lastStrongAt;
  DateTime? _speechStartedAt;
  bool _heardSpeech = false;
  int _loudFrames = 0;
  double _smoothedLevel = 0;
  // Adaptive silence threshold: ambient noise is sampled at the start of
  // each take and the speech bar rises above it, instead of one fixed
  // level that site noise crosses and quiet speech misses.
  double _noiseFloor = 0.10;
  double _speechThreshold = 0.22;
  int? _playingIndex;
  int? _listenLoadingIndex;
  Timer? _dictationTimer;
  String _dialect = 'egyptian';
  String _voice = 'female';
  // Apply-first settings: a pick lands locally in the same frame and is
  // authoritative for replies/speech at once; the server sync runs in
  // the background and retries quietly until it lands.
  static const _settingsStore = FlutterSecureStorage();
  bool _settingsPending = false;
  bool _settingsSyncing = false;
  Timer? _settingsRetry;
  String? _lastReplyAudio;
  // Shortened last reply shown inside the voice screen itself, so the
  // answer is visible there and not only back in the chat.
  String _voiceReplyText = '';
  // Gemini Live is the primary (only) voice conversation: one WebSocket,
  // mic PCM up and model PCM down, barge-in by speaking. The key stays on
  // the server, which mints a single-use token locked to the setup.
  WebSocket? _liveWs;
  StreamSubscription<dynamic>? _liveWsSub;
  bool _liveSetupDone = false;
  bool _liveStopping = false;
  Timer? _liveConnectTimer;
  final List<Map<String, String>> _liveTurns = [];
  String _livePendingUser = '';
  String _livePendingBot = '';
  Json? _liveConfirmation;
  bool _liveConfirming = false;
  DateTime? _liveSpeechEndedAt;
  int? _liveFirstAudioMs;
  bool _liveAwaitingFirstAudio = false;
  // Suggestions are frozen at first frame (see didChangeDependencies):
  // server lists arriving after entry used to swap the cards in a blink.
  List<String>? _frozenSuggestions;
  String? _conversationId;
  // Cached across entries so the last-conversation bar is present in the
  // first frame instead of inserting later and pushing the welcome down.
  static Map<String, dynamic>? _cachedLastConversation;
  Map<String, dynamic>? _lastConversation;
  bool _showScrollDown = false;
  _BotMessage? _quote;
  // Session cache of spoken replies keyed by text, so listening to the same
  // reply again never spends another TTS call (quota is the scarce part).
  final Map<String, String> _voiceCache = {};
  bool _quotaNotified = false;
  // Today's usage + last quota failure from the server (audit-based), so
  // the header never claims "ready" blindly while the quota is exhausted.
  Map<String, dynamic>? _usage;
  bool _quotaBlocked = false;
  DateTime? _lastSuccessAt;
  // Older-message pagination for the open conversation.
  bool _hasMoreOlder = false;
  bool _loadingOlder = false;
  int _totalMessages = 0;
  // Opening an old conversation switches to the chat in the same frame
  // (header/composer/buttons fixed); only the message area shows
  // skeleton bubbles until the rows arrive. Messages are cached across
  // entries (max 6 conversations) so a reopen is instant, then the
  // fresh copy swaps in underneath.
  bool _openingConversation = false;
  int _openGeneration = 0;
  static final Map<String, List<_BotMessage>> _cachedMessages = {};
  static final Map<String, bool> _cachedHasMore = {};
  static final Map<String, int> _cachedTotal = {};
  // History list cache: reopening the sheet shows rows instantly from
  // here and refreshes in the background instead of reloading (and
  // showing a loader) every single time.
  static List<Map<String, dynamic>>? _cachedHistoryRows;
  static int _cachedHistoryTotal = 0;
  static bool _cachedHistoryHasMore = false;
  Timer? _revealTimer;
  int _revealingIndex = -1;

  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';
  // Only interpolated strings stay inline: i18n.dart t() has no
  // placeholder support, so counts/times are composed here. Every static
  // Beyond Bot string lives in i18n.dart (phase 3 audit).
  String _s(String ar, String en) => _ar ? ar : en;

  // Native microphone failures arrive as PlatformException, never as
  // Failure, so they must be mapped here or the raw exception text would
  // be shown to the user.
  String _micError(Object error, {required bool dictation}) {
    if (error is PlatformException && error.code == 'beyond_bot_microphone') {
      return t(context, 'The microphone is not ready right now, try again');
    }
    if (error is Failure && error.code == 'beyond_bot_microphone') {
      return dictation
          ? t(context, 'Allow microphone access to dictate')
          : t(context, 'Allow microphone access to talk to Beyond Bot');
    }
    return issue(context, error);
  }

  @override
  void initState() {
    super.initState();
    _lastConversation = _cachedLastConversation;
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(_onScroll);
    _inputFocus.addListener(() {
      if (mounted && _inputFocused != _inputFocus.hasFocus) {
        setState(() => _inputFocused = _inputFocus.hasFocus);
      }
    });
    unawaited(_loadLocalSettings());
    unawaited(_loadLastConversation());
    _subscribeEvents();
  }

  // The Live page shared this EventChannel; its dispose cancelled the
  // native sink, so the normal voice screen stopped receiving levels
  // (no pulses, no silence detection, no reply). Live is removed, and
  // re-subscribing on every voice/dictation entry makes the level
  // stream self-healing regardless of who touched the channel.
  void _subscribeEvents() {
    _eventSub?.cancel();
    _eventSub = _events.receiveBroadcastStream().listen((event) {
      if (!mounted || event is! Map) return;
      if (event['interrupted'] == true) {
        _onAudioInterrupted();
        return;
      }
      if (event['live_pcm'] is String) {
        if (_voiceMode && _liveSetupDone && !_muted) {
          _liveWs?.add(jsonEncode({
            'realtimeInput': {
              'audio': {'data': event['live_pcm'], 'mimeType': 'audio/pcm;rate=16000'}
            }
          }));
        }
        // The same event carries the mic level: falling through (instead
        // of returning) is what makes the circles pulse with his voice,
        // including while still connecting.
      }
      if (event['level'] != null) {
        final raw = (event['level'] as num).toDouble().clamp(0.0, 1.0).toDouble();
        // Fast attack, slower decay: circles/waves jump with the voice and
        // settle smoothly in silence instead of flickering per buffer.
        _smoothedLevel = raw > _smoothedLevel
            ? _smoothedLevel * 0.35 + raw * 0.65
            : _smoothedLevel * 0.82 + raw * 0.18;
        final level = _smoothedLevel;
        _levelNotifier.value = level;
        final history = List<double>.of(_levelHistoryNotifier.value)
          ..removeAt(0)
          ..add(level);
        _levelHistoryNotifier.value = history;
        if (_recording && !_muted) {
          // The native level is a decibel scale (-50dB..0dB mapped to
          // 0..1), so the old 0.05-0.16 bar sat at about -47dB: ordinary
          // room noise crossed it every buffer, _lastLoudAt kept moving,
          // and the 1.2s silence never accumulated (the take sat at
          // "heard you (18.1s)" forever). Real speech RMS is roughly
          // -30..-20dB (level 0.4-0.6); room noise is nearer -45..-38dB
          // (0.1-0.24). The bar therefore starts at 0.22 and only adapts
          // within 0.20-0.34, learning the floor from samples below the
          // bar. Only clearly strong frames move the hard deadline, so
          // light noise after speech can never postpone sending forever.
          if (raw < _speechThreshold) {
            _noiseFloor = _noiseFloor * 0.96 + raw * 0.04;
            _speechThreshold =
                (_noiseFloor + 0.12).clamp(0.20, 0.34).toDouble();
          }
          if (raw >= _speechThreshold) {
            _loudFrames++;
            if (_loudFrames >= 3) {
              if (!_heardSpeech) _speechStartedAt = DateTime.now();
              _heardSpeech = true;
              _lastLoudAt = DateTime.now();
              if (raw >= _speechThreshold + 0.08) {
                _lastStrongAt = DateTime.now();
              }
            }
          } else {
            _loudFrames = 0;
          }
        }
      }
    }, onError: (_) {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Freeze the suggestion cards once, from the local time-of-day list,
    // so nothing swaps their content after the page appears.
    _frozenSuggestions ??= _localSuggestions();
  }

  List<String> _localSuggestions() {
    final hour = DateTime.now().hour;
    return hour < 11
        ? [
            t(context, 'Who is late today?'),
            t(context, 'Who has not checked in yet?'),
            t(context, 'Project attendance report'),
            t(context, 'Pending correction requests'),
          ]
        : hour < 22
            ? [
                t(context, "Today's attendance summary"),
                t(context, 'Who did not check out?'),
                t(context, 'Upcoming oil changes'),
                t(context, 'Pending leave requests'),
              ]
            : [
                t(context, "Today's attendance report"),
                t(context, 'Who was late today?'),
                t(context, 'Upcoming oil changes'),
                t(context, "Each employee's vehicle"),
              ];
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Leaving the app mid-take: native stops the engine, so mirror that in
    // the UI instead of showing a recording that no longer exists.
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _onAudioInterrupted(notifyUser: false);
    }
  }

  void _onAudioInterrupted({bool notifyUser = true}) {
    _silenceTimer?.cancel();
    _dictationTimer?.cancel();
    unawaited(_teardownLive(save: true));
    if (!mounted) return;
    final wasActive = _recording || _dictating || _voiceMode || _speaking;
    setState(() {
      _recording = false;
      _dictating = false;
      _dictationBusy = false;
      _voiceMode = false;
      _speaking = false;
    });
    _levelNotifier.value = 0;
    _heardNotifier.value = '';
    if (notifyUser && wasActive) {
      notify(context, t(context, 'Recording was interrupted, try again'));
    }
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _silenceTimer?.cancel();
    _dictationTimer?.cancel();
    _revealTimer?.cancel();
    _settingsRetry?.cancel();
    unawaited(_teardownLive(save: true));
    _eventSub?.cancel();
    _voiceCache.clear();
    _lastReplyAudio = null;
    _levelNotifier.dispose();
    _levelHistoryNotifier.dispose();
    _revealedNotifier.dispose();
    _dictationSecondsNotifier.dispose();
    _heardNotifier.dispose();
    _inputFocus.dispose();
    _input.dispose();
    _scroll.dispose();
    unawaited(_channel.invokeMethod('cancelRecording').catchError((_) => null));
    unawaited(_channel.invokeMethod('stopAudio').catchError((_) => null));
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final show = position.maxScrollExtent - position.pixels > 240;
    if (show != _showScrollDown && mounted) {
      setState(() => _showScrollDown = show);
    }
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 260), curve: Curves.easeOut);
      }
    });
  }

  List<Json> _history() => _messages
      .where((message) => message.text.trim().isNotEmpty)
      .toList()
      .reversed
      .take(12)
      .toList()
      .reversed
      .map((message) => {'role': message.mine ? 'user' : 'model', 'text': message.text.length > 1500 ? message.text.substring(0, 1500) : message.text})
      .toList();

  Future<Json> _call(Json body) async {
    final result = await widget.session.api.json('beyond-bot', method: 'POST', body: {
      'locale': _ar ? 'ar' : 'en',
      ...body,
    });
    return Map<String, dynamic>.from(result as Map);
  }

  _BotMessage _fromStored(Json data) {
    final message = _BotMessage(
      mine: data['role']?.toString() == 'user',
      text: data['text']?.toString() ?? '',
      confirmation: data['confirmation'] is Map
          ? Map<String, dynamic>.from(data['confirmation'] as Map)
          : null,
      pdf: data['pdf'] is Map ? Map<String, dynamic>.from(data['pdf'] as Map) : null,
      options: data['options'] is List ? data['options'] as List : const [],
      voiceSeconds: (data['voice_seconds'] as num?)?.round(),
      id: data['id']?.toString(),
      quote: data['quote']?.toString() ?? '',
    );
    message.handled = data['handled'] == true;
    return message;
  }

  _BotMessage _fromResponse(Json data) {
    final conversationId = data['conversation_id']?.toString();
    if (conversationId != null && conversationId.isNotEmpty) {
      _conversationId = conversationId;
    }
    _applyUsage(data['usage']);
    final replyText = data['reply']?.toString() ?? '';
    final replyAudio =
        data['audio'] is Map ? (data['audio'] as Map)['data']?.toString() : null;
    // Spoken audio is kept only in the bounded cache (keyed by the current
    // dialect/voice), never pinned to the message for the whole session.
    _lastReplyAudio = replyAudio;
    if (replyAudio != null && replyText.isNotEmpty) {
      _cacheVoice(replyText, replyAudio);
    }
    final message = _BotMessage(
      mine: false,
      text: data['reply']?.toString() ?? '',
      confirmation: data['confirmation'] is Map
          ? Map<String, dynamic>.from(data['confirmation'] as Map)
          : null,
      pdf: data['pdf'] is Map ? Map<String, dynamic>.from(data['pdf'] as Map) : null,
      options: data['options'] is List ? data['options'] as List : const [],
      id: data['message_id']?.toString(),
    );
    message.modelFallback = data['model_fallback'] == true;
    return message;
  }

  void _applyUsage(Object? raw) {
    if (raw is! Map) return;
    _usage = Map<String, dynamic>.from(raw);
    final failedAt = DateTime.tryParse(_usage?['quota_failed_at']?.toString() ?? '');
    // A quota failure inside the last hour with no success after it means
    // the header must say so instead of "ready".
    if (failedAt != null &&
        DateTime.now().difference(failedAt.toLocal()) <
            const Duration(minutes: 60) &&
        (_lastSuccessAt == null || failedAt.toLocal().isAfter(_lastSuccessAt!))) {
      _quotaBlocked = true;
    }
  }

  void _markSuccess() {
    _lastSuccessAt = DateTime.now();
    _quotaBlocked = false;
  }

  Future<void> _loadLocalSettings() async {
    try {
      final dialect = await _settingsStore.read(key: 'bot_dialect');
      final voice = await _settingsStore.read(key: 'bot_voice');
      _settingsPending =
          await _settingsStore.read(key: 'bot_settings_pending') == '1';
      if (mounted &&
          (dialect == 'egyptian' || dialect == 'saudi' || dialect == 'fusha')) {
        setState(() => _dialect = dialect!);
      }
      if (mounted && (voice == 'male' || voice == 'female')) {
        setState(() => _voice = voice!);
      }
    } catch (_) {}
    if (_settingsPending) {
      unawaited(_syncSettings());
    } else {
      unawaited(_refreshSettings());
    }
  }

  // Local pick first: tabs, replies and speech use it immediately; the
  // server copy catches up in the background.
  void _applySettingsLocally(String dialect, String voice) {
    if (mounted) {
      setState(() {
        _dialect = dialect;
        _voice = voice;
      });
    } else {
      _dialect = dialect;
      _voice = voice;
    }
    _settingsPending = true;
    unawaited(() async {
      try {
        await _settingsStore.write(key: 'bot_dialect', value: dialect);
        await _settingsStore.write(key: 'bot_voice', value: voice);
        await _settingsStore.write(key: 'bot_settings_pending', value: '1');
      } catch (_) {}
    }());
    unawaited(_syncSettings());
  }

  Future<void> _syncSettings() async {
    if (_settingsSyncing || !_settingsPending) return;
    _settingsSyncing = true;
    final dialect = _dialect;
    final voice = _voice;
    try {
      await _call(
          {'kind': 'save_settings', 'dialect': dialect, 'voice': voice});
      if (_dialect == dialect && _voice == voice) {
        _settingsPending = false;
        try {
          await _settingsStore.write(key: 'bot_settings_pending', value: '0');
        } catch (_) {}
      }
    } catch (_) {
      // Quiet retry later; the local choice stays in force meanwhile.
      _settingsRetry?.cancel();
      _settingsRetry =
          Timer(const Duration(seconds: 30), () => unawaited(_syncSettings()));
    } finally {
      _settingsSyncing = false;
      if (_settingsPending && _settingsRetry?.isActive != true) {
        unawaited(_syncSettings());
      }
    }
  }

  Future<void> _refreshSettings() async {
    // A pending local pick outranks the server copy until it syncs.
    if (_settingsPending) {
      unawaited(_syncSettings());
      return;
    }
    try {
      final data = await _call({'kind': 'settings'});
      final settings = data['settings'];
      if (settings is Map && !_settingsPending) {
        _dialect = settings['dialect']?.toString() ?? _dialect;
        _voice = settings['voice']?.toString() ?? _voice;
        try {
          await _settingsStore.write(key: 'bot_dialect', value: _dialect);
          await _settingsStore.write(key: 'bot_voice', value: _voice);
        } catch (_) {}
      }
      _applyUsage(data['usage']);
      if (mounted) setState(() {});
    } catch (_) {}
  }

  // Every entry opens a fresh chat; the last-conversation bar is only
  // an offer to resume, loaded in the background so entry never waits.
  Future<void> _loadLastConversation() async {
    try {
      final data = await _call({'kind': 'last_conversation'});
      final last = data['last_conversation'];
      if (!mounted) return;
      _cachedLastConversation =
          last is Map ? Map<String, dynamic>.from(last) : null;
      setState(() => _lastConversation = _cachedLastConversation);
    } catch (_) {}
  }

  bool get _showLastBar =>
      _messages.isEmpty && _conversationId == null && _lastConversation != null;

  // Fixed slot reserved from the first frame, so the welcome never
  // jumps when the bar data arrives. Reference: 11px label + 6 gap +
  // 56 bar = 73, plus 16 section gap handled by the column.
  Widget _lastConversationSlot() {
    if (_messages.isNotEmpty || _conversationId != null) {
      return const SizedBox.shrink();
    }
    return SizedBox(
        height: 73, child: _showLastBar ? _lastConversationBar() : null);
  }

  Widget _lastConversationBar() {
    final last = _lastConversation!;
    final title = last['title']?.toString() ?? '';
    final when = _historyTime(last['updated_at']?.toString() ?? '',
        timeOnly: true);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(t(context, 'Last conversation'),
            style: TextStyle(fontSize: 11, color: _refSub(context))),
      ),
      const SizedBox(height: 6),
      SizedBox(
        height: 56,
        child: Material(
          color: dark
              ? const Color(0x14ffffff)
              : const Color(0x0d4e586c),
          borderRadius: BorderRadius.circular(15),
          child: InkWell(
            borderRadius: BorderRadius.circular(15),
            onTap: _loading
                ? null
                : () {
                    final id = last['id']?.toString();
                    if (id != null) _loadConversation(id);
                  },
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 8, 6),
              child: Row(children: [
                Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                        color: _refBlue, shape: BoxShape.circle)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 13,
                                height: 1.4,
                                fontWeight: FontWeight.w600,
                                color: _refText(context))),
                        if (when.isNotEmpty)
                          Text(when,
                              style: TextStyle(
                                  fontSize: 11,
                                  height: 1.4,
                                  color: _refSub(context))),
                      ]),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                  decoration: BoxDecoration(
                      color: _refBlue,
                      borderRadius: BorderRadius.circular(14)),
                  child: Text(_s('عرض', 'View'),
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.white)),
                ),
              ]),
            ),
          ),
        ),
      ),
    ]);
  }

  // Quick counts are answered by the server from SQL with no Gemini
  // call; the reply still lands in a saved conversation like any chat.
  Future<void> _quickCount(String quick, String label) async {
    if (_loading) return;
    final mine = _BotMessage(mine: true, text: label);
    setState(() {
      _messages.add(mine);
      _loading = true;
    });
    _toBottom();
    try {
      final data = await _call({
        'kind': 'quick_count',
        'quick': quick,
        if (_conversationId != null) 'conversation_id': _conversationId,
      });
      if (!mounted) return;
      mine.id = data['user_message_id']?.toString();
      _markSuccess();
      _addReply(_fromResponse(data));
    } catch (error) {
      if (mounted) notify(context, issue(context, error));
    } finally {
      if (mounted) setState(() => _loading = false);
      _toBottom();
    }
  }

  String _voiceKey(String text) => '$_dialect/$_voice/$text';

  int _wordCount(String text) => text.trim().isEmpty ? 0 : text.trim().split(RegExp(r'\s+')).length;

  bool _isRevealing(int index) => index == _revealingIndex;

  String _visibleText(_BotMessage message, int index) {
    if (!_isRevealing(index)) return message.text;
    final words = message.text.trim().split(RegExp(r'\s+'));
    return words.take(_revealedNotifier.value.clamp(0, words.length)).join(' ');
  }

  void _finishReveal() {
    _revealTimer?.cancel();
    if (_revealingIndex >= 0 && mounted) {
      setState(() => _revealingIndex = -1);
      _revealedNotifier.value = 0;
      _toBottom();
    }
  }

  // Adds a bot reply and reveals its text word by word (about 40ms a word,
  // whole reply inside ~2.5s). Cards, confirmation and PDF appear only when
  // the text completes; tapping the bubble completes it at once.
  void _addReply(_BotMessage reply) {
    _finishReveal();
    setState(() => _messages.add(reply));
    final index = _messages.length - 1;
    final total = _wordCount(reply.text);
    if (total <= 1) return;
    final stepMs = (2500 ~/ total).clamp(18, 45);
    setState(() => _revealingIndex = index);
    _revealedNotifier.value = 1;
    _revealTimer = Timer.periodic(Duration(milliseconds: stepMs), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_revealedNotifier.value >= total) {
        _finishReveal();
        return;
      }
      // Only the bubble text listens to this; the page does not rebuild.
      _revealedNotifier.value++;
      if (_revealedNotifier.value >= total) _finishReveal();
    });
  }

  Future<void> _sendText(String raw) async {
    final text = raw.trim();
    if (text.isEmpty || _loading || _openingConversation) return;
    _input.clear();
    final history = _history();
    final quote = _quote;
    final mine = _BotMessage(mine: true, text: text, quote: quote?.text ?? '');
    setState(() {
      _messages.add(mine);
      _quote = null;
      _loading = true;
    });
    _toBottom();
    try {
      final data = await _call({'kind': 'chat', 'message': text, 'history': history, 'speak': false, 'dialect': _dialect, 'voice': _voice, if (_conversationId != null) 'conversation_id': _conversationId, if (quote != null) 'quote': quote.text});
      if (!mounted) return;
      mine.id = data['user_message_id']?.toString();
      _markSuccess();
      _addReply(_fromResponse(data));
    } catch (error) {
      if (mounted) notify(context, issue(context, error));
    } finally {
      if (mounted) setState(() => _loading = false);
      _toBottom();
    }
  }

  Future<void> _confirm(_BotMessage message, bool confirm) async {
    final id = message.confirmation?['id']?.toString();
    if (id == null || _loading) return;
    setState(() => _loading = true);
    try {
      final data = await _call({
        'kind': confirm ? 'confirm' : 'cancel',
        'confirmation_id': id,
        if (_conversationId != null) 'conversation_id': _conversationId,
      });
      if (!mounted) return;
      setState(() => message.handled = true);
      _markSuccess();
      _addReply(_fromResponse(data));
    } catch (error) {
      if (mounted) notify(context, issue(context, error));
    } finally {
      if (mounted) setState(() => _loading = false);
      _toBottom();
    }
  }

  void _cacheVoice(String text, String data) {
    _voiceCache[_voiceKey(text)] = data;
    // Bounded by count and by total base64 size (~9 MB of audio), oldest
    // first; cleared entirely on conversation change and page close.
    var total = _voiceCache.values.fold<int>(0, (sum, item) => sum + item.length);
    while (_voiceCache.length > 8 || total > 12000000) {
      final oldest = _voiceCache.keys.first;
      total -= _voiceCache[oldest]!.length;
      _voiceCache.remove(oldest);
    }
  }

  void _clearVoiceCache() {
    _voiceCache.clear();
    _lastReplyAudio = null;
  }

  void _notifyVoiceError(Object? voiceError) {
    if (!mounted) return;
    if (voiceError == 'quota') setState(() => _quotaBlocked = true);
    // The unavailable banner belongs to the voice screen only; it must
    // not pop over the chat.
    if (!_voiceMode) return;
    notify(context, t(context, 'Voice is unavailable right now; the reply is written above'));
  }

  // 16 kHz mono Int16 WAV is about 32 KB per second; anything under roughly
  // 0.35s (or a missing file) is an empty/corrupt take that must not be
  // sent to Gemini.
  bool _audioTooShort(List<int> bytes, num? durationSeconds) =>
      bytes.length < 12000 || (durationSeconds != null && durationSeconds < 0.35);

  // The take is uncompressed WAV (32 KB/s) and always carries leading
  // silence plus the auto-send silence tail. AAC encoding would need a
  // new native encode step in the exact path that crashed twice, with no
  // device to verify it, so instead the silence is trimmed here in pure
  // Dart (150 ms kept at each end): short messages shrink by roughly a
  // third to a half, and any parse surprise returns the original bytes.
  List<int> _trimWavSilence(List<int> bytes) {
    try {
      if (bytes.length < 44) return bytes;
      final data = ByteData.sublistView(Uint8List.fromList(bytes));
      String tag(int offset) =>
          String.fromCharCodes(bytes.sublist(offset, offset + 4));
      if (tag(0) != 'RIFF' || tag(8) != 'WAVE') return bytes;
      var offset = 12;
      var sampleRate = 16000;
      var channels = 1;
      var bits = 16;
      var dataStart = -1;
      var dataLength = 0;
      while (offset + 8 <= bytes.length) {
        final size = data.getUint32(offset + 4, Endian.little);
        if (tag(offset) == 'fmt ') {
          channels = data.getUint16(offset + 10, Endian.little);
          sampleRate = data.getUint32(offset + 12, Endian.little);
          bits = data.getUint16(offset + 22, Endian.little);
        } else if (tag(offset) == 'data') {
          dataStart = offset + 8;
          dataLength = math.min(size, bytes.length - dataStart);
          break;
        }
        if (size > bytes.length) return bytes;
        offset += 8 + size + (size % 2);
      }
      if (dataStart < 0 || bits != 16 || channels != 1 || sampleRate <= 0) {
        return bytes;
      }
      final frames = dataLength ~/ 2;
      if (frames < sampleRate ~/ 2) return bytes;
      int sampleAt(int frame) =>
          data.getInt16(dataStart + frame * 2, Endian.little).abs();
      var peak = 0;
      for (var frame = 0; frame < frames; frame += 16) {
        final value = sampleAt(frame);
        if (value > peak) peak = value;
      }
      if (peak < 200) return bytes;
      final threshold = math.max(240, (peak * 0.04).round());
      var first = 0;
      while (first < frames && sampleAt(first) < threshold) {
        first++;
      }
      var last = frames - 1;
      while (last > first && sampleAt(last) < threshold) {
        last--;
      }
      final pad = (sampleRate * 0.15).round();
      first = math.max(0, first - pad);
      last = math.min(frames - 1, last + pad);
      final keptFrames = last - first + 1;
      if (keptFrames >= frames - sampleRate ~/ 10) return bytes;
      if (keptFrames < sampleRate * 0.35) return bytes;
      final pcm = bytes.sublist(dataStart + first * 2, dataStart + (last + 1) * 2);
      final out = BytesBuilder();
      final header = ByteData(44);
      void writeTag(int at, String value) {
        for (var i = 0; i < 4; i++) {
          header.setUint8(at + i, value.codeUnitAt(i));
        }
      }

      writeTag(0, 'RIFF');
      header.setUint32(4, 36 + pcm.length, Endian.little);
      writeTag(8, 'WAVE');
      writeTag(12, 'fmt ');
      header.setUint32(16, 16, Endian.little);
      header.setUint16(20, 1, Endian.little);
      header.setUint16(22, 1, Endian.little);
      header.setUint32(24, sampleRate, Endian.little);
      header.setUint32(28, sampleRate * 2, Endian.little);
      header.setUint16(32, 2, Endian.little);
      header.setUint16(34, 16, Endian.little);
      writeTag(36, 'data');
      header.setUint32(40, pcm.length, Endian.little);
      out.add(header.buffer.asUint8List());
      out.add(pcm);
      return out.toBytes();
    } catch (_) {
      return bytes;
    }
  }

  Future<void> _playData(String data, {int? index}) async {
    if (!mounted || data.isEmpty) return;
    setState(() {
      _speaking = true;
      _playingIndex = index;
      if (_voiceMode) _voiceState = 'speaking';
    });
    try {
      await _channel.invokeMethod('playAudio', {'data': data});
    } catch (_) {
      if (mounted) notify(context, t(context, 'Could not play audio'));
    } finally {
      if (mounted) {
        setState(() {
          _speaking = false;
          _playingIndex = null;
        });
      }
    }
  }

  Future<void> _listen(_BotMessage message, int index) async {
    // One tap does it: the button becomes the loader immediately, with
    // no settings refresh eating the first tap (dialect/voice are kept
    // locally and applied instantly). Tapping the playing reply stops
    // it; tapping another reply stops the current one and plays the
    // new one in the same tap.
    if (_speaking && _playingIndex == index) {
      await _channel.invokeMethod('stopAudio').catchError((_) => null);
      return;
    }
    if (_listenLoadingIndex != null || _recording || _dictating) return;
    setState(() => _listenLoadingIndex = index);
    if (_speaking) {
      await _channel.invokeMethod('stopAudio').catchError((_) => null);
      if (!mounted) return;
    }
    unawaited(_refreshSettings());
    final cached = _voiceCache[_voiceKey(message.text)];
    if (cached != null) {
      if (mounted) setState(() => _listenLoadingIndex = null);
      await _playData(cached, index: index);
      return;
    }
    try {
      final data = await _call({'kind': 'speak', 'text': message.text, 'dialect': _dialect, 'voice': _voice});
      _applyUsage(data['usage']);
      final audio = data['audio'];
      if (audio is Map && audio['data'] != null) {
        final spoken = audio['data'].toString();
        _markSuccess();
        _cacheVoice(message.text, spoken);
        if (mounted) setState(() => _listenLoadingIndex = null);
        if (data['spoken_truncated'] == true && mounted) {
          notify(context, t(context, 'Long reply: I spoke the first part; the rest is written above'));
        }
        await _playData(spoken, index: index);
      } else if (mounted) {
        _notifyVoiceError(data['voice_error']);
      }
    } catch (error) {
      if (mounted) notify(context, issue(context, error));
    } finally {
      if (mounted) setState(() => _listenLoadingIndex = null);
    }
  }

  Future<void> _openPdf(Json pdf) async {
    setState(() => _loading = true);
    try {
      final rawQuery = pdf['query'] is Map ? pdf['query'] as Map : const {};
      final query = rawQuery.map((key, value) => MapEntry(key.toString(), value.toString()));
      final bytes = await widget.session.api.request('reports', query: query);
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => _BotPdfPreview(
          bytes: Uint8List.fromList(bytes),
          name: pdf['file_name']?.toString() ?? 'Beyond-Attendance.pdf',
        ),
      ));
    } catch (error) {
      if (mounted) notify(context, issue(context, error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _startVoice() async {
    if (_voiceMode || _recording || _dictating) return;
    _subscribeEvents();
    setState(() {
      _voiceMode = true;
      _voiceState = 'connecting';
      _muted = false;
      _voiceReplyText = '';
    });
    await _startLive();
  }

  int? _liveKeyIndex;
  int _liveAttempt = 0;

  Future<void> _startLive({bool retry = false, bool manual = false}) async {
    if (!retry || manual) _liveAttempt = 0;
    _liveStopping = false;
    _liveSetupDone = false;
    _liveTurns.clear();
    _livePendingUser = '';
    _livePendingBot = '';
    _liveConfirmation = null;
    _liveFirstAudioMs = null;
    _liveAwaitingFirstAudio = false;
    if (mounted) {
      setState(() {
        _voiceState = 'connecting';
        _voiceReplyText = '';
      });
    }
    _heardNotifier.value = '';
    _liveConnectTimer?.cancel();
    // The setup timer starts only after the setup frame is sent (see
    // below): mic + token + socket are sequential stages and a single
    // 15s budget from the start fired on slow networks before
    // setupComplete had a chance to arrive.
    try {
      // Mic first: circles pulse with his voice even while connecting.
      final micOk = await _channel
          .invokeMethod<bool>('liveStart')
          .timeout(const Duration(seconds: 5));
      if (micOk != true) throw const Failure('beyond_bot_microphone');
      await _channel.invokeMethod('setMuted', {'muted': false}).catchError((_) => null);
      final minted = await _call({
        'kind': 'live_token',
        'dialect': _dialect,
        'voice': _voice,
        // Retry mints with the NEXT key, never the one that just failed.
        if (retry && _liveKeyIndex != null) 'skip_key_index': _liveKeyIndex,
        if (_conversationId != null) 'conversation_id': _conversationId,
      }).timeout(const Duration(seconds: 12));
      _liveKeyIndex = (minted['key_index'] as num?)?.toInt();
      final token = minted['token']?.toString() ?? '';
      final url = minted['ws_url']?.toString() ?? '';
      if (token.isEmpty || url.isEmpty) throw const Failure('beyond_bot_unavailable');
      final ws = await WebSocket.connect(
              '$url?access_token=${Uri.encodeQueryComponent(token)}')
          .timeout(const Duration(seconds: 8));
      if (!_voiceMode || _liveStopping) {
        await ws.close();
        return;
      }
      _liveWs = ws;
      final setup = minted['setup'];
      ws.add(jsonEncode({
        'setup': setup is Map
            ? Map<String, dynamic>.from(setup)
            : {'model': 'models/${minted['model']}'}
      }));
      _liveConnectTimer = Timer(const Duration(seconds: 20), () {
        if (!_liveSetupDone && _voiceMode && _voiceState == 'connecting') {
          _retryOrFailLive(
              _s('الاتصال أخد وقت أطول من اللازم', 'Connection timed out'));
        }
      });
      _liveWsSub = ws.listen(_onLiveFrame,
          onError: (_) => _retryOrFailLive(
              _s('الاتصال اتقطع', 'Connection dropped')),
          onDone: () {
            if (!_liveStopping && _voiceMode && _voiceState != 'error') {
              final code = ws.closeCode;
              final reason = ws.closeReason ?? '';
              _retryOrFailLive(_s(
                  'الجلسة اتقفلت${code != null ? ' ($code)' : ''}${reason.isNotEmpty ? ': $reason' : ''}',
                  'Session closed${code != null ? ' ($code)' : ''}${reason.isNotEmpty ? ': $reason' : ''}'));
            }
          });
    } catch (error) {
      if (error is Failure && error.code == 'beyond_bot_microphone') {
        _failLive(_micError(error, dictation: false));
      } else {
        _retryOrFailLive(
            _s('غير متاح في الوقت الحالي', 'Unavailable right now'));
      }
    }
  }

  // One automatic retry with the next key before showing the error;
  // the manual retry button also skips the last key used.
  void _retryOrFailLive(String reason) {
    if (!_voiceMode || _liveStopping || _voiceState == 'error') return;
    if (!_liveSetupDone && _liveAttempt < 1) {
      _liveAttempt++;
      unawaited(() async {
        await _teardownLive(save: false);
        if (_voiceMode && !_liveStopping) {
          await _startLive(retry: true);
        }
      }());
      return;
    }
    _failLive(reason);
  }

  void _failLive(String reason) {
    if (!mounted || !_voiceMode || _voiceState == 'error') return;
    _liveConnectTimer?.cancel();
    unawaited(_teardownLive(save: true));
    setState(() {
      _voiceState = 'error';
      _voiceReplyText = reason;
      _speaking = false;
    });
    _levelNotifier.value = 0;
  }

  Future<void> _teardownLive({required bool save}) async {
    _liveConnectTimer?.cancel();
    _liveSetupDone = false;
    final sub = _liveWsSub;
    _liveWsSub = null;
    await sub?.cancel();
    final ws = _liveWs;
    _liveWs = null;
    await ws?.close().catchError((_) => null);
    await _channel.invokeMethod('liveStop').catchError((_) => null);
    if (_livePendingUser.trim().isNotEmpty) {
      _liveTurns.add({'role': 'user', 'text': _livePendingUser.trim()});
      _livePendingUser = '';
    }
    if (_livePendingBot.trim().isNotEmpty) {
      _liveTurns.add({'role': 'model', 'text': _livePendingBot.trim()});
      _livePendingBot = '';
    }
    if (save && _liveTurns.isNotEmpty) {
      final turns = List<Map<String, String>>.of(_liveTurns);
      _liveTurns.clear();
      try {
        final data = await _call({
          'kind': 'live_transcript',
          'turns': turns,
          if (_conversationId != null) 'conversation_id': _conversationId,
          if (_liveFirstAudioMs != null) 'first_audio_ms': _liveFirstAudioMs,
        });
        final cid = data['conversation_id']?.toString();
        if (cid != null && cid.isNotEmpty) _conversationId = cid;
        if (mounted) {
          setState(() {
            for (final turn in turns) {
              _messages.add(_BotMessage(mine: turn['role'] == 'user', text: turn['text'] ?? ''));
            }
          });
          _toBottom();
        }
      } catch (_) {}
    }
  }

  void _onLiveFrame(dynamic raw) {
    Map<String, dynamic> frame;
    try {
      // Gemini Live sends JSON as BINARY WebSocket frames: dart:io
      // delivers those as List<int>, and jsonDecode(raw.toString())
      // silently dropped every frame including setupComplete, so the
      // session sat on «بيتصل» until the connect timer fired even
      // though the token minted fine (Vercel logs 2026-12-26).
      final text = raw is String
          ? raw
          : raw is List<int>
              ? utf8.decode(raw)
              : raw.toString();
      frame = Map<String, dynamic>.from(jsonDecode(text) as Map);
    } catch (_) {
      return;
    }
    if (frame['setupComplete'] != null) {
      _liveSetupDone = true;
      _liveConnectTimer?.cancel();
      if (mounted && _voiceMode) setState(() => _voiceState = 'listening');
      return;
    }
    if (frame['error'] != null) {
      final err = frame['error'];
      final message = err is Map ? err['message']?.toString() ?? '' : '';
      _failLive(message.isNotEmpty ? message : _s('غير متاح في الوقت الحالي', 'Unavailable right now'));
      return;
    }
    final toolCall = frame['toolCall'];
    if (toolCall is Map) {
      unawaited(_handleLiveToolCall(Map<String, dynamic>.from(toolCall)));
      return;
    }
    final content = frame['serverContent'];
    if (content is! Map) return;
    final c = Map<String, dynamic>.from(content);
    if (c['interrupted'] == true) {
      // Barge-in: speaking over the model drops queued playback at once.
      unawaited(_channel.invokeMethod('liveFlush').catchError((_) => null));
      if (mounted) {
        setState(() {
          _voiceState = 'listening';
          _speaking = false;
        });
      }
    }
    final input = c['inputTranscription'];
    if (input is Map && input['text'] is String) {
      _livePendingUser += input['text'] as String;
      _heardNotifier.value = _livePendingUser;
    }
    final output = c['outputTranscription'];
    if (output is Map && output['text'] is String) {
      _livePendingBot += output['text'] as String;
      if (mounted) setState(() => _voiceReplyText = _livePendingBot);
    }
    final turn = c['modelTurn'];
    if (turn is Map) {
      final parts = turn['parts'];
      if (parts is List) {
        for (final part in parts) {
          if (part is Map && part['inlineData'] is Map) {
            final data = (part['inlineData'] as Map)['data'];
            if (data is String && data.isNotEmpty) {
              if (_liveAwaitingFirstAudio && _liveSpeechEndedAt != null) {
                _liveFirstAudioMs =
                    DateTime.now().difference(_liveSpeechEndedAt!).inMilliseconds;
                _liveAwaitingFirstAudio = false;
              }
              unawaited(_channel.invokeMethod('livePlay', {'data': data}).catchError((_) => null));
              if (mounted && _voiceState != 'speaking') {
                setState(() {
                  _voiceState = 'speaking';
                  _speaking = true;
                });
              }
            }
          }
        }
      }
    }
    if (c['turnComplete'] == true) {
      // Release any jitter-buffered tail so the reply ends complete.
      unawaited(_channel.invokeMethod('liveTurnEnd').catchError((_) => null));
      if (_livePendingUser.trim().isNotEmpty) {
        _liveTurns.add({'role': 'user', 'text': _livePendingUser.trim()});
        _liveSpeechEndedAt = DateTime.now();
        _liveAwaitingFirstAudio = true;
      }
      if (_livePendingBot.trim().isNotEmpty) {
        _liveTurns.add({'role': 'model', 'text': _livePendingBot.trim()});
      }
      _livePendingUser = '';
      _livePendingBot = '';
      _heardNotifier.value = '';
      if (mounted) {
        setState(() {
          _voiceState = 'listening';
          _speaking = false;
        });
      }
    }
  }

  Future<void> _handleLiveToolCall(Map<String, dynamic> toolCall) async {
    final calls = toolCall['functionCalls'];
    if (calls is! List) return;
    if (mounted) setState(() => _voiceState = 'thinking');
    final responses = <Map<String, dynamic>>[];
    for (final call in calls) {
      if (call is! Map) continue;
      final name = call['name']?.toString() ?? '';
      final args = call['args'] is Map
          ? Map<String, dynamic>.from(call['args'] as Map)
          : <String, dynamic>{};
      Map<String, dynamic> result;
      try {
        final data = await _call({
          'kind': 'live_tool',
          'tool_name': name,
          'tool_args': args,
          if (_conversationId != null) 'conversation_id': _conversationId,
        });
        result = data['tool_result'] is Map
            ? Map<String, dynamic>.from(data['tool_result'] as Map)
            : {'unavailable': true};
        if (data['confirmation'] is Map && mounted) {
          setState(() =>
              _liveConfirmation = Map<String, dynamic>.from(data['confirmation'] as Map));
        }
      } catch (_) {
        result = {'unavailable': true};
      }
      responses.add({'id': call['id'], 'name': name, 'response': result});
    }
    _liveWs?.add(jsonEncode({
      'toolResponse': {'functionResponses': responses}
    }));
    if (mounted && _voiceMode && _voiceState == 'thinking') {
      setState(() => _voiceState = 'listening');
    }
  }

  Future<void> _confirmLive(bool approve) async {
    final confirmation = _liveConfirmation;
    if (confirmation == null || _liveConfirming) return;
    setState(() => _liveConfirming = true);
    try {
      await _call({
        'kind': approve ? 'confirm' : 'cancel',
        'confirmation_id': confirmation['id'],
        if (_conversationId != null) 'conversation_id': _conversationId,
      });
      if (mounted) setState(() => _liveConfirmation = null);
    } catch (error) {
      if (mounted) notify(context, issue(context, error));
    } finally {
      if (mounted) setState(() => _liveConfirming = false);
    }
  }

  Future<void> _startRecording() async {
    if (_recording) return;
    try {
      final ok = await _channel.invokeMethod<bool>('startRecording');
      if (!mounted) {
        // Page left while the permission prompt was up: do not leave the
        // microphone running with nobody owning it.
        await _channel.invokeMethod('cancelRecording').catchError((_) => null);
        return;
      }
      if (ok != true) throw const Failure('beyond_bot_microphone');
      if (!_voiceMode) {
        // Back was pressed while the microphone was starting: stay in
        // the chat and do not leave a recording running behind it.
        await _channel.invokeMethod('cancelRecording').catchError((_) => null);
        return;
      }
      _levelNotifier.value = 0;
      _heardNotifier.value = '';
      setState(() {
        _recording = true;
        _voiceState = 'listening';
        _heardSpeech = false;
        _loudFrames = 0;
        _smoothedLevel = 0;
        _speechStartedAt = null;
        _noiseFloor = 0.10;
        _speechThreshold = 0.22;
        _lastStrongAt = null;
        _recordStartedAt = DateTime.now();
        _lastLoudAt = null;
      });
      _silenceTimer?.cancel();
      _silenceTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (!mounted || !_voiceMode || !_recording || _loading || _muted) return;
        final now = DateTime.now();
        final started = _recordStartedAt;
        if (started == null) return;
        final elapsed = now.difference(started);
        if (_heardSpeech && _lastLoudAt != null) {
          // Short status only: no waited-seconds counter on screen.
          _heardNotifier.value = t(context, 'Heard you… keep going');
          final silentFor = now.difference(_lastLoudAt!);
          final strongSilentFor = _lastStrongAt == null
              ? silentFor
              : now.difference(_lastStrongAt!);
          // Send after about 0.9s below the speech bar, and in every
          // case no later than 2.5s after the last clearly strong
          // speech, so light background noise cannot hold the take open.
          if (elapsed >= const Duration(milliseconds: 800) &&
              (silentFor >= const Duration(milliseconds: 900) ||
                  strongSilentFor >= const Duration(milliseconds: 2500))) {
            _stopAndSendVoice();
            return;
          }
        }
        if (elapsed >= const Duration(seconds: 45) && _heardSpeech) {
          _stopAndSendVoice();
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _voiceMode = false;
        _recording = false;
      });
      notify(context, _micError(error, dictation: false));
    }
  }

  Future<void> _stopAndSendVoice() async {
    if (_speaking) {
      await _channel.invokeMethod('stopAudio').catchError((_) => null);
      return;
    }
    if (!_recording || _loading) return;
    _silenceTimer?.cancel();
    setState(() {
      _recording = false;
      _voiceState = 'thinking';
      _loading = true;
    });
    try {
      final result = await _channel.invokeMethod<Map<dynamic, dynamic>>('stopRecording');
      final path = result?['path']?.toString();
      final seconds = (result?['duration'] as num?)?.round() ?? 0;
      if (path == null) throw const Failure('beyond_bot_no_speech');
      final rawBytes = await File(path).readAsBytes();
      if (_audioTooShort(rawBytes, result?['duration'] as num?)) {
        throw const Failure('beyond_bot_no_speech');
      }
      final bytes = _trimWavSilence(rawBytes);
      final data = await _call({
        'kind': 'chat',
        'history': _history(),
        'speak': true,
        'dialect': _dialect,
        'voice': _voice,
        'voice_seconds': seconds,
        if (_conversationId != null) 'conversation_id': _conversationId,
        'audio': {'mime': result?['mime']?.toString() ?? 'audio/wav', 'data': base64Encode(bytes)},
      });
      if (!mounted) return;
      final transcript = data['transcript']?.toString() ?? '';
      final reply = _fromResponse(data);
      setState(() {
        if (transcript.trim().isNotEmpty) {
          _messages.add(_BotMessage(mine: true, text: transcript, voiceSeconds: seconds, id: data['user_message_id']?.toString()));
        }
        _loading = false;
      });
      _markSuccess();
      _addReply(reply);
      _toBottom();
      if (_voiceMode) {
        final short = reply.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        setState(() => _voiceReplyText =
            short.length > 240 ? '${short.substring(0, 240)}…' : short);
      }
      if (_lastReplyAudio != null && _voiceMode) {
        _quotaNotified = false;
        if (data['spoken_truncated'] == true && mounted) {
          notify(context, t(context, 'Long reply: I spoke the first part; the rest is written above'));
        }
        await _playData(_lastReplyAudio!);
        _lastReplyAudio = null;
      } else if (_voiceMode && data['voice_error'] != null) {
        // Voice failed after every key: say so clearly in the voice
        // screen (reply text above stays visible), then resume listening.
        _quotaNotified = true;
        _notifyVoiceError(data['voice_error']);
      }
      if (mounted && _voiceMode) {
        await _startRecording();
        if (_muted) {
          await _channel.invokeMethod('setMuted', {'muted': true}).catchError((_) => null);
        }
      }
    } catch (error) {
      if (mounted) {
        notify(context, issue(context, error));
        if (_voiceMode) {
          await _startRecording();
          if (_muted) {
            await _channel.invokeMethod('setMuted', {'muted': true}).catchError((_) => null);
          }
        }
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }


  Future<void> _startDictation() async {
    if (_loading || _dictating || _recording) return;
    _dictationSecondsNotifier.value = 0;
    _levelHistoryNotifier.value = List<double>.filled(24, 0);
    setState(() => _dictating = true);
    try {
      final ok = await _channel.invokeMethod<bool>('startRecording');
      if (!mounted) {
        await _channel.invokeMethod('cancelRecording').catchError((_) => null);
        return;
      }
      if (ok != true) throw const Failure('beyond_bot_microphone');
      _levelNotifier.value = 0;
      setState(() {
        _recording = true;
        _heardSpeech = false;
        _loudFrames = 0;
        _smoothedLevel = 0;
        _speechStartedAt = null;
        _noiseFloor = 0.10;
        _speechThreshold = 0.22;
        _lastStrongAt = null;
        _recordStartedAt = DateTime.now();
      });
      _dictationTimer?.cancel();
      _dictationTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
        final started = _recordStartedAt;
        if (!mounted || !_dictating || started == null) return;
        _dictationSecondsNotifier.value =
            DateTime.now().difference(started).inSeconds;
      });
    } catch (error) {
      _dictationTimer?.cancel();
      if (!mounted) return;
      setState(() {
        _dictating = false;
        _recording = false;
      });
      notify(context, _micError(error, dictation: true));
    }
  }

  Future<void> _cancelDictation() async {
    _dictationTimer?.cancel();
    _silenceTimer?.cancel();
    await _channel.invokeMethod('cancelRecording').catchError((_) => null);
    _levelNotifier.value = 0;
    if (mounted) {
      setState(() {
        _dictating = false;
        _recording = false;
      });
    }
  }

  Future<void> _finishDictation() async {
    if (!_dictating || _dictationBusy) return;
    _dictationTimer?.cancel();
    setState(() => _dictationBusy = true);
    try {
      final result = await _channel.invokeMethod<Map<dynamic, dynamic>>('stopRecording');
      final path = result?['path']?.toString();
      if (path == null) throw const Failure('beyond_bot_no_speech');
      final rawBytes = await File(path).readAsBytes();
      if (_audioTooShort(rawBytes, result?['duration'] as num?)) {
        throw const Failure('beyond_bot_no_speech');
      }
      final bytes = _trimWavSilence(rawBytes);
      final data = await _call({
        'kind': 'transcribe',
        'dialect': _dialect,
        'voice': _voice,
        'audio': {'mime': result?['mime']?.toString() ?? 'audio/wav', 'data': base64Encode(bytes)},
      });
      if (!mounted) return;
      _applyUsage(data['usage']);
      final transcript = data['transcript']?.toString().trim() ?? '';
      _levelNotifier.value = 0;
      setState(() {
        _dictating = false;
        _recording = false;
      });
      if (transcript.isEmpty) {
        notify(context, t(context, 'I did not hear clear speech, try again'));
        return;
      }
      // Manual send only: the transcript lands in the field and waits
      // for the user to press send himself.
      final existing = _input.text.trim();
      _input.text = existing.isEmpty ? transcript : '$existing $transcript';
      _input.selection = TextSelection.collapsed(offset: _input.text.length);
      setState(() {});
    } catch (error) {
      if (mounted) {
        setState(() {
          _dictating = false;
          _recording = false;
        });
        notify(context, issue(context, error));
      }
    } finally {
      if (mounted) setState(() => _dictationBusy = false);
    }
  }

  Widget _waveBars({required Color color, double scale = 1}) {
    const heights = [8.0, 16.0, 22.0, 16.0, 8.0];
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < heights.length; i++) ...[
        if (i > 0) SizedBox(width: 3 * scale),
        Container(
          width: 3.5 * scale,
          height: heights[i] * scale,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
        ),
      ],
    ]);
  }

  Widget _dictationBar(bool dark) {
    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: dark ? const Color(0xff2c2c2e) : const Color(0xfff1f5f9),
        border: Border.all(
          color: dark ? const Color(0xff48484a) : const Color(0xffc7c7cc),
          width: 1.2,
        ),
        borderRadius: BorderRadius.circular(27),
      ),
      child: Row(children: [
        IconButton(
          style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
          tooltip: t(context, 'Cancel'),
          onPressed: _dictationBusy ? null : _cancelDictation,
          icon: const Icon(Icons.close_rounded),
        ),
        ValueListenableBuilder<int>(
          valueListenable: _dictationSecondsNotifier,
          builder: (context, total, _) => Text(
              '${total ~/ 60}:${(total % 60).toString().padLeft(2, '0')}',
              style:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: ValueListenableBuilder<List<double>>(
            valueListenable: _levelHistoryNotifier,
            builder: (context, history, _) => Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < history.length; i++) ...[
                    if (i > 0) const SizedBox(width: 3),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 60),
                      width: 3,
                      height: 4 + 26 * history[i].clamp(0.0, 1.0).toDouble(),
                      decoration: BoxDecoration(
                        color: dark ? Colors.white70 : _blue,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ],
                ]),
          ),
        ),
        IconButton(
          style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
          tooltip: t(context, 'Stop and convert to text'),
          onPressed: _dictationBusy ? null : _finishDictation,
          icon: _dictationBusy
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.stop_rounded),
        ),
      ]),
    );
  }

  Future<void> _closeVoice({required bool keyboard}) async {
    _liveStopping = true;
    _silenceTimer?.cancel();
    _dictationTimer?.cancel();
    await _teardownLive(save: true);
    if (_recording) {
      await _channel.invokeMethod('cancelRecording').catchError((_) => null);
    }
    await _channel.invokeMethod('stopAudio').catchError((_) => null);
    if (!mounted) return;
    setState(() {
      _voiceMode = false;
      _recording = false;
      _dictating = false;
      _speaking = false;
    });
    _levelNotifier.value = 0;
    _heardNotifier.value = '';
  }

  Widget _logo(double size) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.14),
      decoration: BoxDecoration(
        border: Border.all(
            color: dark ? const Color(0xff48484a) : const Color(0xffd9d9de)),
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: Image.asset('assets/brand/mark.png', fit: BoxFit.contain),
    );
  }

  Widget _header({required bool chat}) {
    Widget roundBtn(IconData icon, String tip, VoidCallback? onTap) =>
        SizedBox(
          width: 44,
          height: 44,
          child: IconButton(
            tooltip: tip,
            onPressed: onTap,
            icon: Icon(icon, size: 20, color: _refText(context)),
            style: IconButton.styleFrom(
              minimumSize: const Size(44, 44),
              padding: EdgeInsets.zero,
              side: BorderSide(color: _refBorder(context)),
              shape: const CircleBorder(),
            ),
          ),
        );
    return Row(children: [
      roundBtn(_ar ? Icons.chevron_right : Icons.chevron_left,
          t(context, 'Back'), () => Navigator.pop(context)),
      const SizedBox(width: 10),
      Image.asset('assets/brand/mark.png',
          width: 34, height: 40, fit: BoxFit.contain),
      const SizedBox(width: 10),
      Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t(context, 'Beyond Bot'),
            style: TextStyle(
                fontSize: 17,
                height: 1.3,
                fontWeight: FontWeight.w700,
                color: _refText(context))),
        Semantics(
          liveRegion: true,
          child: Text(
            chat
                ? (_loading
                    ? t(context, 'Thinking...')
                    : _quotaBlocked
                        ? t(context, 'Unavailable right now')
                        : t(context, 'Ready'))
                : _s('مساعد شركتك', 'Your company assistant'),
            style: TextStyle(
                fontSize: 12,
                color: chat && _quotaBlocked && !_loading
                    ? Theme.of(context).colorScheme.error
                    : _refSub(context)),
          ),
        ),
      ])),
      Container(
        decoration: BoxDecoration(
          border: Border.all(color: _refBorder(context)),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            width: 44,
            height: 44,
            child: IconButton(
              tooltip: t(context, 'Assistant settings'),
              onPressed: _loading ? null : _openBotSettings,
              icon: Icon(Icons.tune_rounded,
                  size: 20, color: _refSub(context)),
              style: IconButton.styleFrom(
                  minimumSize: const Size(44, 44), padding: EdgeInsets.zero),
            ),
          ),
          SizedBox(
            width: 44,
            height: 44,
            child: IconButton(
              tooltip: t(context, 'Conversation history'),
              onPressed: _loading ? null : _openHistory,
              icon: Icon(Icons.history_rounded,
                  size: 20, color: _refSub(context)),
              style: IconButton.styleFrom(
                  minimumSize: const Size(44, 44), padding: EdgeInsets.zero),
            ),
          ),
        ]),
      ),
    ]);
  }


  // Assistant settings inside Beyond Bot itself (dialect and voice only),
  // so they are discoverable without leaving to the admin settings page.
  // Same server settings, sliding sheet. Opens instantly with the current
  // values; the server refresh runs in the background and only updates
  // the sheet if the user has not picked anything yet.
  Future<void> _openBotSettings() async {
    var dialect = _dialect;
    var voice = _voice;
    var dirty = false;
    var sheetOpen = true;
    void Function(void Function())? sheetSet;
    unawaited(_refreshSettings().then((_) {
      if (sheetOpen && !dirty && mounted) {
        sheetSet?.call(() {
          dialect = _dialect;
          voice = _voice;
        });
      }
    }));
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          sheetSet = setSheetState;

          Widget choices(List<(String, String)> options, String value,
              ValueChanged<String> onPick) {
            return Wrap(spacing: 8, runSpacing: 8, children: [
              for (final option in options)
                ChoiceChip(
                  label: Text(option.$2,
                      style: TextStyle(
                          fontSize: 14,
                          color: value == option.$1 ? Colors.white : null)),
                  selected: value == option.$1,
                  selectedColor: _blue,
                  checkmarkColor: Colors.white,
                  side: BorderSide(
                      color: value == option.$1
                          ? _blue
                          : Theme.of(context).colorScheme.outlineVariant),
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  onSelected: (_) {
                    dirty = true;
                    setSheetState(() => onPick(option.$1));
                    _applySettingsLocally(dialect, voice);
                  },
                ),
            ]);
          }

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(t(context, 'Assistant settings'),
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 16),
                    Text(t(context, 'Assistant dialect'),
                        style: const TextStyle(fontSize: 14)),
                    const SizedBox(height: 8),
                    choices(
                      [
                        ('egyptian', t(context, 'Egyptian')),
                        ('saudi', t(context, 'Saudi')),
                        ('fusha', t(context, 'Fusha')),
                      ],
                      dialect,
                      (value) => dialect = value,
                    ),
                    const SizedBox(height: 16),
                    Text(t(context, 'Assistant voice'),
                        style: const TextStyle(fontSize: 14)),
                    const SizedBox(height: 8),
                    choices(
                      [
                        ('male', t(context, 'Male voice')),
                        ('female', t(context, 'Female voice')),
                      ],
                      voice,
                      (value) => voice = value,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      t(context, 'These settings apply to new replies and to listening to any older reply in the current voice.'),
                      style: TextStyle(
                          fontSize: 12.5,
                          height: 1.5,
                          color: _mutedFor(context)),
                    ),
                  ]),
            ),
          );
        },
      ),
    );
    sheetOpen = false;
  }

  Future<void> _editMessage(_BotMessage message, int index) async {
    if (!message.mine || _loading) return;
    final afterCount = _messages.length - index - 1;
    final controller = TextEditingController(text: message.text);
    final edited = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, MediaQuery.viewInsetsOf(sheetContext).bottom + 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(t(context, 'Edit message'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 14),
          TextField(
            controller: controller,
            autofocus: true,
            minLines: 1,
            maxLines: 5,
            decoration: InputDecoration(
              filled: false,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
            ),
          ),
          if (afterCount > 0) ...[
            const SizedBox(height: 12),
            Text(
              _s('تنبيه: التعديل هيمسح $afterCount رسالة بعد الرسالة دي من المحادثة، ومفيش تراجع.',
                  'Note: editing deletes $afterCount message(s) after this one, with no undo.'),
              style: TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  color: Theme.of(sheetContext).colorScheme.error),
            ),
          ],
          const SizedBox(height: 14),
          SizedBox(
            height: 52,
            child: FilledButton(
              onPressed: () => Navigator.pop(sheetContext, controller.text.trim()),
              style: FilledButton.styleFrom(backgroundColor: _blue, foregroundColor: Colors.white, elevation: 0),
              child: Text(afterCount > 0
                  ? t(context, 'Save and delete what follows')
                  : t(context, 'Save and send')),
            ),
          ),
        ]),
      ),
    );
    controller.dispose();
    if (edited == null || edited.isEmpty || edited == message.text || !mounted) return;
    final replacement = _BotMessage(mine: true, text: edited, id: message.id, quote: message.quote);
    setState(() {
      _messages.removeRange(index, _messages.length);
      _messages.add(replacement);
      _loading = true;
    });
    _toBottom();
    try {
      final data = await _call({
        'kind': 'chat',
        'message': edited,
        'history': _history(),
        'speak': false,
        'dialect': _dialect,
        'voice': _voice,
        if (_conversationId != null) 'conversation_id': _conversationId,
        if (message.id != null && _conversationId != null) 'edit_message_id': message.id,
        if (message.quote.isNotEmpty) 'quote': message.quote,
      });
      if (!mounted) return;
      replacement.id = data['user_message_id']?.toString() ?? replacement.id;
      _addReply(_fromResponse(data));
    } catch (error) {
      if (mounted) notify(context, issue(context, error));
    } finally {
      if (mounted) setState(() => _loading = false);
      _toBottom();
    }
  }

  void _stashCurrentConversation() {
    final id = _conversationId;
    if (id == null || _messages.isEmpty) return;
    _cachedMessages.remove(id);
    _cachedMessages[id] = List.of(_messages);
    _cachedHasMore[id] = _hasMoreOlder;
    _cachedTotal[id] = _totalMessages;
    while (_cachedMessages.length > 6) {
      final oldest = _cachedMessages.keys.first;
      _cachedMessages.remove(oldest);
      _cachedHasMore.remove(oldest);
      _cachedTotal.remove(oldest);
    }
  }

  void _newConversation() {
    _stashCurrentConversation();
    _openGeneration++;
    _clearVoiceCache();
    setState(() {
      _openingConversation = false;
      _messages.clear();
      _hasMoreOlder = false;
      _totalMessages = 0;
      _conversationId = null;
      _quote = null;
      _input.clear();
    });
  }

  String _historyTime(String raw, {bool timeOnly = false}) {
    final parsed = DateTime.tryParse(raw)?.toLocal();
    if (parsed == null) return '';
    final hour12 = parsed.hour % 12 == 0 ? 12 : parsed.hour % 12;
    final minute = parsed.minute.toString().padLeft(2, '0');
    final period = _ar
        ? (parsed.hour < 12 ? 'صباحاً' : 'مساءً')
        : (parsed.hour < 12 ? 'AM' : 'PM');
    if (timeOnly) return '$hour12:$minute $period';
    return '${parsed.day}/${parsed.month}/${parsed.year} · $hour12:$minute $period';
  }

  Future<void> _loadConversation(String id) async {
    // Direct entry: the chat (header, composer, buttons) appears in the
    // same frame as the tap; only the message area waits, showing
    // skeleton bubbles — or the cached copy instantly on a reopen.
    _stashCurrentConversation();
    final generation = ++_openGeneration;
    final previousId = _conversationId;
    final previousMessages = List.of(_messages);
    final previousHasMore = _hasMoreOlder;
    final previousTotal = _totalMessages;
    final cached = _cachedMessages[id];
    _clearVoiceCache();
    setState(() {
      _conversationId = id;
      _openingConversation = cached == null;
      _bubbleMenuIndex = null;
      _quote = null;
      _hasMoreOlder = _cachedHasMore[id] ?? false;
      _totalMessages = _cachedTotal[id] ?? 0;
      _messages
        ..clear()
        ..addAll(cached ?? const []);
    });
    if (cached != null) _toBottom();
    try {
      final data = await _call(
          {'kind': 'conversation', 'conversation_id': id, 'limit': 50});
      if (!mounted || generation != _openGeneration) return;
      final rows = data['messages'] is List ? data['messages'] as List : const [];
      setState(() {
        _openingConversation = false;
        _hasMoreOlder = data['has_more_older'] == true;
        _totalMessages = (data['total_messages'] as num?)?.round() ?? rows.length;
        _messages
          ..clear()
          ..addAll(rows.whereType<Map>().map(
              (row) => _fromStored(Map<String, dynamic>.from(row))));
      });
      _stashCurrentConversation();
      _toBottom();
    } catch (error) {
      if (!mounted || generation != _openGeneration) return;
      if (cached == null) {
        // Nothing to show: go back to exactly where he was.
        setState(() {
          _openingConversation = false;
          _conversationId = previousId;
          _hasMoreOlder = previousHasMore;
          _totalMessages = previousTotal;
          _messages
            ..clear()
            ..addAll(previousMessages);
        });
      } else {
        setState(() => _openingConversation = false);
      }
      notify(context, issue(context, error));
    }
  }

  // Skeleton bubbles in the exact message area while an old
  // conversation loads: same sides, radii, padding and spacing as the
  // real bubbles, with a light pulse (static under reduced motion).
  Widget _skeletonChat() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    // (mine, width factor, line count)
    const pattern = <(bool, double, int)>[
      (true, 0.55, 1),
      (false, 0.78, 3),
      (true, 0.42, 1),
      (false, 0.66, 2),
      (true, 0.36, 1),
      (false, 0.72, 2),
    ];
    return Semantics(
      label: _s('جاري تحميل الرسائل', 'Loading messages'),
      child: _SkeletonShimmer(
        builder: (t) => ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
          children: [
            for (final (mine, widthFactor, lines) in pattern)
              Align(
                alignment: mine
                    ? AlignmentDirectional.centerStart
                    : AlignmentDirectional.centerEnd,
                child: Container(
                  width: MediaQuery.sizeOf(context).width * widthFactor,
                  margin: EdgeInsets.only(bottom: mine ? 14 : 16),
                  padding: EdgeInsets.symmetric(
                      horizontal: 16, vertical: mine ? 11 : 12),
                  decoration: BoxDecoration(
                    color: (mine
                            ? _blue
                            : (dark
                                ? scheme.surfaceContainerHighest
                                : const Color(0xfff1f5f9)))
                        .withValues(alpha: mine ? 0.16 : 0.55),
                    borderRadius: mine
                        ? const BorderRadiusDirectional.only(
                            topStart: Radius.circular(6),
                            topEnd: Radius.circular(18),
                            bottomStart: Radius.circular(18),
                            bottomEnd: Radius.circular(18),
                          )
                        : BorderRadius.circular(18),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var line = 0; line < lines; line++) ...[
                        if (line > 0) const SizedBox(height: 8),
                        FractionallySizedBox(
                          widthFactor: line == lines - 1 && lines > 1
                              ? 0.55
                              : 1,
                          child: _shimmerBlock(context, t,
                              height: 10, radius: 5),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _loadOlderMessages() async {
    final id = _conversationId;
    final firstId = _messages.isEmpty ? null : _messages.first.id;
    if (id == null || firstId == null || _loadingOlder || !_hasMoreOlder) return;
    setState(() => _loadingOlder = true);
    final beforeExtent =
        _scroll.hasClients ? _scroll.position.maxScrollExtent : 0.0;
    final beforePixels = _scroll.hasClients ? _scroll.position.pixels : 0.0;
    try {
      final data = await _call({
        'kind': 'conversation',
        'conversation_id': id,
        'limit': 50,
        'before_message_id': firstId,
      });
      if (!mounted) return;
      final rows = data['messages'] is List ? data['messages'] as List : const [];
      setState(() {
        _hasMoreOlder = data['has_more_older'] == true;
        _totalMessages =
            (data['total_messages'] as num?)?.round() ?? _totalMessages;
        _messages.insertAll(
            0,
            rows.whereType<Map>().map(
                (row) => _fromStored(Map<String, dynamic>.from(row))));
      });
      // Keep the reader where they were: shift by the added height.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          final delta = _scroll.position.maxScrollExtent - beforeExtent;
          _scroll.jumpTo(beforePixels + delta);
        }
      });
    } catch (error) {
      if (mounted) notify(context, issue(context, error));
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  // Soft gray shimmer skeleton for the history list, same language as
  // the reports skeleton (1800ms sweep, light gradient).
  Widget _historySkeleton() {
    return Semantics(
      label: _s('جاري تحميل السجل', 'Loading history'),
      child: _SkeletonShimmer(
        builder: (t) => ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          children: [
            for (var i = 0; i < 6; i++)
              Container(
                constraints: const BoxConstraints(minHeight: 66),
                padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 14, 10),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _shimmerBlock(context, t,
                          height: 12, width: 150 - (i % 3) * 28, radius: 6),
                      const SizedBox(height: 8),
                      _shimmerBlock(context, t,
                          height: 10, width: 210 - (i % 2) * 45, radius: 5),
                      const SizedBox(height: 8),
                      _shimmerBlock(context, t,
                          height: 9, width: 64, radius: 5),
                    ]),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _openHistory() async {
    final scheme = Theme.of(context).colorScheme;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final searchController = TextEditingController();
        Timer? debounce;
        var rows = _cachedHistoryRows ?? <Map<String, dynamic>>[];
        var total = _cachedHistoryTotal;
        var hasMore = _cachedHistoryHasMore;
        var loading = _cachedHistoryRows == null;
        var loadingMore = false;
        var failed = false;
        var query = '';
        var started = false;
        return StatefulBuilder(builder: (context, setSheetState) {
          Future<void> load({bool reset = true}) async {
            if (reset) {
              // Cached rows stay on screen; refresh runs behind them.
              setSheetState(() {
                loading = rows.isEmpty;
                failed = false;
              });
            } else {
              setSheetState(() => loadingMore = true);
            }
            try {
              final data = await _call({
                'kind': 'conversations',
                'limit': 30,
                'offset': reset ? 0 : rows.length,
                if (query.isNotEmpty) 'search': query,
              });
              if (!sheetContext.mounted) return;
              final page = data['conversations'] is List
                  ? (data['conversations'] as List)
                      .whereType<Map>()
                      .map((row) => Map<String, dynamic>.from(row))
                      .toList()
                  : <Map<String, dynamic>>[];
              _applyUsage(data['usage']);
              setSheetState(() {
                rows = reset ? page : [...rows, ...page];
                total = (data['total'] as num?)?.round() ?? rows.length;
                hasMore = data['has_more'] == true;
                loading = false;
                loadingMore = false;
              });
              if (query.isEmpty) {
                _cachedHistoryRows = rows;
                _cachedHistoryTotal = total;
                _cachedHistoryHasMore = hasMore;
              }
            } catch (_) {
              if (!sheetContext.mounted) return;
              setSheetState(() {
                loading = false;
                loadingMore = false;
                failed = reset;
              });
            }
          }

          if (!started) {
            started = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (sheetContext.mounted) load();
            });
          }

          Future<void> togglePin(Map<String, dynamic> row) async {
            final id = row['id']?.toString() ?? '';
            final pinned = row['pinned'] != true;
            try {
              await _call({
                'kind': 'pin_conversation',
                'conversation_id': id,
                'pinned': pinned,
              });
              await load();
            } catch (error) {
              if (mounted) notify(this.context, issue(this.context, error));
            }
          }

          Future<void> deleteRow(Map<String, dynamic> row) async {
            final id = row['id']?.toString() ?? '';
            final count = (row['message_count'] as num?)?.round() ?? 0;
            final confirmed = await showModalBottomSheet<bool>(
              context: sheetContext,
              showDragHandle: true,
              builder: (confirmContext) => SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(t(context, 'Delete conversation?'),
                            style: const TextStyle(
                                fontSize: 18, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 10),
                        Text(
                          _s('هيتمسح $count رسالة نهائياً ومفيش تراجع.',
                              '$count message(s) will be deleted permanently, with no undo.'),
                          style: const TextStyle(fontSize: 14, height: 1.55),
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          height: 52,
                          child: FilledButton(
                            onPressed: () =>
                                Navigator.pop(confirmContext, true),
                            style: FilledButton.styleFrom(
                                backgroundColor: scheme.error,
                                foregroundColor: Colors.white,
                                elevation: 0),
                            child:
                                Text(t(context, 'Delete permanently')),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          height: 52,
                          child: OutlinedButton(
                            onPressed: () =>
                                Navigator.pop(confirmContext, false),
                            child: Text(t(context, 'Cancel')),
                          ),
                        ),
                      ]),
                ),
              ),
            );
            if (confirmed != true) return;
            try {
              await _call(
                  {'kind': 'delete_conversation', 'conversation_id': id});
              if (_conversationId == id) _newConversation();
              await load();
            } catch (error) {
              if (mounted) notify(this.context, issue(this.context, error));
            }
          }

          // Reference history sheet: grouped pinned / today / yesterday
          // / earlier, 66px rows, 15 radius, pinned tinted.
          final now = DateTime.now();
          bool sameDay(DateTime a, DateTime b) =>
              a.year == b.year && a.month == b.month && a.day == b.day;
          String groupOf(Map<String, dynamic> row) {
            if (row['pinned'] == true) return 'pinned';
            final at =
                DateTime.tryParse(row['updated_at']?.toString() ?? '')
                    ?.toLocal();
            if (at == null) return 'earlier';
            if (sameDay(at, now)) return 'today';
            if (sameDay(at, now.subtract(const Duration(days: 1)))) {
              return 'yesterday';
            }
            return 'earlier';
          }

          final groups = <(String, String)>[
            ('pinned', _s('المثبتة', 'Pinned')),
            ('today', _s('النهارده', 'Today')),
            ('yesterday', _s('أمس', 'Yesterday')),
            ('earlier', _s('قبل كده', 'Earlier')),
          ];
          final entries = <Object>[];
          for (final (key, label) in groups) {
            final inGroup = rows.where((r) => groupOf(r) == key).toList();
            if (inGroup.isEmpty) continue;
            entries.add(label);
            entries.addAll(inGroup);
          }
          if (hasMore) entries.add('__more__');

          Future<void> rowMenu(Map<String, dynamic> row) async {
            final pinned = row['pinned'] == true;
            final dark = Theme.of(context).brightness == Brightness.dark;
            final choice = await showModalBottomSheet<String>(
              context: sheetContext,
              showDragHandle: true,
              builder: (menuContext) => SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 2, 18, 18),
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Material(
                          color: dark
                              ? const Color(0xff1c2029)
                              : const Color(0xfff4f6fa),
                          borderRadius: BorderRadius.circular(18),
                          child: Column(children: [
                            ListTile(
                              minTileHeight: 56,
                              leading: Icon(
                                  pinned
                                      ? Icons.push_pin_rounded
                                      : Icons.push_pin_outlined,
                                  color: _refBlue),
                              title: Text(pinned
                                  ? t(context, 'Unpin')
                                  : t(context, 'Pin to top')),
                              onTap: () =>
                                  Navigator.pop(menuContext, 'pin'),
                            ),
                            Divider(
                                height: 1,
                                indent: 56,
                                color: _refBorder(context)),
                            ListTile(
                              minTileHeight: 56,
                              leading: const Icon(
                                  Icons.delete_outline_rounded,
                                  color: Color(0xffa8322d)),
                              title: Text(t(context, 'Delete conversation'),
                                  style: const TextStyle(
                                      color: Color(0xffa8322d))),
                              onTap: () =>
                                  Navigator.pop(menuContext, 'delete'),
                            ),
                          ]),
                        ),
                      ]),
                ),
              ),
            );
            if (choice == 'pin') await togglePin(row);
            if (choice == 'delete') await deleteRow(row);
          }

          Widget historyRow(Map<String, dynamic> row) {
            final id = row['id']?.toString() ?? '';
            final title = (row['title']?.toString() ?? '').trim();
            final last = (row['last_message']?.toString() ?? '').trim();
            final pinned = row['pinned'] == true;
            final dark = Theme.of(context).brightness == Brightness.dark;
            return Material(
              color: pinned
                  ? (dark
                      ? const Color(0x14ffffff)
                      : const Color(0x0d4e586c))
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(15),
              child: InkWell(
                borderRadius: BorderRadius.circular(15),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _loadConversation(id);
                },
                onLongPress: () => rowMenu(row),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 66),
                  padding:
                      const EdgeInsetsDirectional.fromSTEB(14, 8, 14, 8),
                  child: Row(children: [
                    Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                                title.isEmpty
                                    ? t(context, 'Conversation')
                                    : title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: _refText(context))),
                            if (last.isNotEmpty)
                              Text(last,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: _refSub(context))),
                            Text(
                                _historyTime(
                                    row['updated_at']?.toString() ?? '',
                                    timeOnly: true),
                                style: TextStyle(
                                    fontSize: 11,
                                    color: dark
                                        ? const Color(0xff8e97ab)
                                        : const Color(0xff5b6477))),
                          ]),
                    ),
                    if (pinned) ...[
                      const SizedBox(width: 8),
                      const Icon(Icons.push_pin_rounded,
                          size: 16, color: _refBlue),
                    ],
                  ]),
                ),
              ),
            );
          }

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 22),
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      Expanded(
                          child: Text(t(context, 'Conversation history'),
                              style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w700,
                                  color: _refText(context)))),
                      SizedBox(
                        height: 44,
                        child: FilledButton(
                          onPressed: () {
                            Navigator.pop(sheetContext);
                            _newConversation();
                          },
                          style: FilledButton.styleFrom(
                            backgroundColor: _refBlue,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding:
                                const EdgeInsets.symmetric(horizontal: 16),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(22)),
                          ),
                          child: Text(
                              '+ ${t(context, 'New conversation')}',
                              style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600)),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 46,
                      child: TextField(
                        controller: searchController,
                        textInputAction: TextInputAction.search,
                        style: TextStyle(
                            fontSize: 13, color: _refText(context)),
                        decoration: InputDecoration(
                          hintText:
                              t(context, 'Search by title or message text...'),
                          hintStyle: TextStyle(
                              fontSize: 13, color: _refSub(context)),
                          prefixIcon: Icon(Icons.search_rounded,
                              size: 18, color: _refSub(context)),
                          suffixIcon: query.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: t(context, 'Clear search'),
                                  icon: const Icon(Icons.close_rounded),
                                  onPressed: () {
                                    searchController.clear();
                                    query = '';
                                    load();
                                  },
                                ),
                          filled: false,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(23),
                            borderSide: BorderSide(
                                color:
                                    Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? const Color(0xff2c313d)
                                        : const Color(0xffd5d9e2)),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(23),
                            borderSide: BorderSide(
                                color:
                                    Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? const Color(0xff2c313d)
                                        : const Color(0xffd5d9e2)),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(23),
                            borderSide: BorderSide(
                                color:
                                    Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? const Color(0xff2c313d)
                                        : const Color(0xffd5d9e2)),
                          ),
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 16),
                        ),
                        onChanged: (value) {
                          debounce?.cancel();
                          debounce =
                              Timer(const Duration(milliseconds: 350), () {
                            query = value.trim();
                            if (query.isNotEmpty) {
                              setSheetState(() {
                                rows = [];
                                loading = true;
                              });
                            } else if (_cachedHistoryRows != null) {
                              setSheetState(() {
                                rows = _cachedHistoryRows!;
                                total = _cachedHistoryTotal;
                                hasMore = _cachedHistoryHasMore;
                                loading = false;
                              });
                            }
                            if (sheetContext.mounted) load();
                          });
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (!loading && !failed)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          _s('عرض ${rows.length} من $total محادثة',
                              'Showing ${rows.length} of $total conversations'),
                          style: TextStyle(
                              fontSize: 11, color: _refSub(context)),
                        ),
                      ),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: MediaQuery.sizeOf(sheetContext).height * 0.55,
                      child: loading
                          ? _historySkeleton()
                          : failed
                              ? Center(
                                  child: Text(
                                      t(context,
                                          'Could not load history, try again'),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                          color: _refSub(context))))
                              : rows.isEmpty
                                  ? Center(
                                      child: Text(
                                          query.isEmpty
                                              ? t(context,
                                                  'No previous conversations yet')
                                              : t(context,
                                                  'No results for your search'),
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                              color: _refSub(context))))
                                  : ListView.builder(
                                      itemCount: entries.length,
                                      itemBuilder: (context, index) {
                                        final entry = entries[index];
                                        if (entry is String &&
                                            entry != '__more__') {
                                          return Padding(
                                            padding:
                                                const EdgeInsets.fromLTRB(
                                                    4, 6, 4, 2),
                                            child: Text(entry,
                                                style: TextStyle(
                                                    fontSize: 11,
                                                    color:
                                                        _refSub(context))),
                                          );
                                        }
                                        if (entry == '__more__') {
                                          return Padding(
                                            padding: const EdgeInsets.symmetric(
                                                vertical: 10),
                                            child: OutlinedButton(
                                              onPressed: loadingMore
                                                  ? null
                                                  : () => load(reset: false),
                                              style: OutlinedButton.styleFrom(
                                                minimumSize:
                                                    const Size(0, 48),
                                                shape: RoundedRectangleBorder(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            22)),
                                              ),
                                              child: loadingMore
                                                  ? const SizedBox(
                                                      width: 20,
                                                      height: 20,
                                                      child:
                                                          CircularProgressIndicator(
                                                              strokeWidth: 2))
                                                  : Text(_s(
                                                      'عرض المزيد (باقي ${total - rows.length})',
                                                      'Show more (${total - rows.length} left)')),
                                            ),
                                          );
                                        }
                                        final row =
                                            entry as Map<String, dynamic>;
                                        final next = index + 1 < entries.length
                                            ? entries[index + 1]
                                            : null;
                                        return Column(children: [
                                          historyRow(row),
                                          if (next is Map &&
                                              row['pinned'] != true)
                                            Container(
                                              height: 1,
                                              margin:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 14),
                                              color: Theme.of(context)
                                                          .brightness ==
                                                      Brightness.dark
                                                  ? const Color(0xff232833)
                                                  : const Color(0xffe3e5ea),
                                            ),
                                        ]);
                                      },
                                    ),
                    ),
                  ]),
            ),
          );
        });
      },
    );
  }

  // Moving suggestion tabs are interactive text: a tap writes the text
  // into the composer for review/editing; sending stays manual.
  void _fillInput(String text) {
    _input.value = TextEditingValue(
        text: text, selection: TextSelection.collapsed(offset: text.length));
    _inputFocus.requestFocus();
  }

  Widget _welcome() {
    final suggestions = _frozenSuggestions ?? _localSuggestions();
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Reference chip cycle: blue filled, gray filled, outline.
    (Color, Color, Color) chipStyle(int i) => switch (i % 3) {
          0 => (_refBlue, Colors.white, _refBlue),
          1 => (
              dark ? const Color(0xff232833) : const Color(0xffeff0f2),
              dark ? Colors.white : const Color(0xff3f4757),
              dark ? const Color(0xff232833) : const Color(0xffeff0f2)
            ),
          _ => (
              Colors.transparent,
              dark ? Colors.white : const Color(0xff3f4757),
              dark ? const Color(0xff3a4152) : const Color(0xffc9d0dd)
            ),
        };
    Widget chip(String label, int i, VoidCallback onTap) {
      final (bg, fg, border) = chipStyle(i);
      // Opaque gesture area taller than the visual chip: every tab
      // responds, including near its edges while the row moves.
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _loading ? null : onTap,
        child: SizedBox(
          height: 44,
          child: Center(
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: bg,
                border: Border.all(color: border),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Text(label,
                  maxLines: 1,
                  style: TextStyle(fontSize: 12, color: fg)),
            ),
          ),
        ),
      );
    }

    // Chip specs, not built widgets: each marquee copy builds its own
    // fresh chip instances. Reusing the same widget instances in both
    // copies left some chips unresponsive to taps.
    final rowA = <Widget Function()>[
      for (var i = 0; i < suggestions.length; i++)
        () => chip(suggestions[i], i, () => _fillInput(suggestions[i])),
      () => chip(t(context, "Today's attendance summary"), 4,
          () => _fillInput(t(context, "Today's attendance summary"))),
      () => chip(_s('سيارات الشركة', 'Company vehicles'), 5,
          () => _fillInput(_s('سيارات الشركة', 'Company vehicles'))),
    ];
    // Quick counts stay in one row (row B), answered from SQL directly.
    final quick = <(String, String)>[
      ('employees', t(context, 'Employee count')),
      ('active', t(context, 'Active employees')),
      ('projects', t(context, 'Project count')),
    ];
    final rowB = <Widget Function()>[
      for (var i = 0; i < quick.length; i++)
        () => chip(quick[i].$2, i + 2, () => _fillInput(quick[i].$2)),
      () => chip(_s('حضور المشاريع', 'Project attendance'), 5,
          () => _fillInput(_s('حضور المشاريع', 'Project attendance'))),
      () => chip(_s('غياب النهارده', "Today's absence"), 3,
          () => _fillInput(_s('غياب النهارده', "Today's absence"))),
      () => chip(t(context, 'Pending correction requests'), 4,
          () => _fillInput(t(context, 'Pending correction requests'))),
    ];
    return Column(children: [
      Expanded(
        child: Align(
          alignment: const Alignment(0, -0.55),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_s('أهلاً بيك،', 'Welcome,'),
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 30,
                    height: 1.4,
                    fontWeight: FontWeight.w700,
                    color: _refText(context))),
            Text(t(context, 'How can I help?'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 30,
                    height: 1.4,
                    fontWeight: FontWeight.w700,
                    color: _refBlue)),
            // Balanced gap under the title (Mohamed: rows were stuck
            // to the title). Rows still touch both screen edges.
            const SizedBox(height: 18),
            SizedBox(
              height: 96,
              child: OverflowBox(
                maxWidth: MediaQuery.sizeOf(context).width,
                maxHeight: 96,
                child: SizedBox(
                  width: MediaQuery.sizeOf(context).width,
                  height: 96,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    _MarqueeRow(chips: rowA, seconds: 24),
                    const SizedBox(height: 8),
                    _MarqueeRow(chips: rowB, seconds: 28, reverse: true),
                  ]),
                ),
              ),
            ),
          ]),
        ),
      ),
    ]);
  }

  Widget _confirmationCard(_BotMessage message) {
    final confirmation = message.confirmation;
    if (confirmation == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final danger = confirmation['danger'] == true;
    final details = confirmation['details'] is List ? confirmation['details'] as List : const [];
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: danger ? scheme.error : _blue),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(t(context, 'Review before executing'),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text(confirmation['title']?.toString() ?? '', style: const TextStyle(fontSize: 14, height: 1.55)),
        if (details.isNotEmpty) ...[
          const SizedBox(height: 12),
          Row(children: [
            const SizedBox(width: 104),
            Expanded(child: Text(t(context, 'Before'),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _mutedFor(context)))),
            const SizedBox(width: 28),
            Expanded(child: Text(t(context, 'After'),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _mutedFor(context)))),
          ]),
          const SizedBox(height: 8),
        ],
        for (final raw in details)
          if (raw is Map)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 104, child: Text(raw['label']?.toString() ?? '',
                    style: TextStyle(fontSize: 12, color: _mutedFor(context)))),
                Expanded(child: Text(raw['before']?.toString() ?? '—',
                    style: const TextStyle(fontSize: 13))),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Icon(_ar ? Icons.arrow_back_rounded : Icons.arrow_forward_rounded, size: 16)),
                Expanded(child: Text(raw['after']?.toString() ?? '—',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
              ]),
            ),
        const SizedBox(height: 8),
        if (message.handled)
          Text(t(context, 'This operation was handled'),
              style: TextStyle(color: _mutedFor(context), fontSize: 13))
        else
          Row(children: [
            Expanded(child: FilledButton(
              onPressed: _loading ? null : () => _confirm(message, true),
              style: FilledButton.styleFrom(
                backgroundColor: danger ? scheme.error : _blue,
                foregroundColor: Colors.white,
                elevation: 0,
                minimumSize: const Size(0, 50),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              child: Text(t(context, 'Confirm execution')),
            )),
            const SizedBox(width: 10),
            Expanded(child: OutlinedButton(
              onPressed: _loading ? null : () => _confirm(message, false),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 50),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              child: Text(t(context, 'Cancel')),
            )),
          ]),
      ]),
    );
  }

  Widget _messageBubble(_BotMessage message, int index) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (message.mine) {
      return Semantics(
        hint: t(context, 'Long press for copy and edit'),
        child: GestureDetector(
        onLongPress: () => setState(() => _bubbleMenuIndex = _bubbleMenuIndex == index ? null : index),
        child: Column(
        crossAxisAlignment: _ar ? CrossAxisAlignment.start : CrossAxisAlignment.end,
        children: [
        Container(
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.82),
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          decoration: const BoxDecoration(
            color: _blue,
            borderRadius: BorderRadiusDirectional.only(
              topStart: Radius.circular(6), topEnd: Radius.circular(18),
              bottomStart: Radius.circular(18), bottomEnd: Radius.circular(18),
            ),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (message.voiceSeconds != null)
              Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.mic_rounded, color: Colors.white, size: 18),
                const SizedBox(width: 6),
                Text('0:${message.voiceSeconds!.toString().padLeft(2, '0')}',
                    style: const TextStyle(color: Colors.white, fontSize: 13)),
              ]),
            if (message.quote.isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(message.quote, maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 12.5, height: 1.4)),
              ),
              const SizedBox(height: 7),
            ],
            Text(message.text, style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.55)),
          ]),
        ),
        if (_bubbleMenuIndex == index)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: dark ? scheme.surfaceContainerHighest : Colors.white,
              border: Border.all(color: _refBorder(context)),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              TextButton.icon(
                style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: () async {
                  setState(() => _bubbleMenuIndex = null);
                  await Clipboard.setData(ClipboardData(text: message.text));
                  if (mounted) notify(context, t(context, 'Message copied'), error: false);
                },
                icon: const Icon(Icons.copy_outlined, size: 18),
                label: Text(t(context, 'Copy')),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: () {
                  setState(() => _bubbleMenuIndex = null);
                  _editMessage(message, index);
                },
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: Text(t(context, 'Edit')),
              ),
            ]),
          ),
        ]),
        ),
      );
    }
    return GestureDetector(
      onTap: _isRevealing(index) ? _finishReveal : null,
      child: Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Align(
          alignment: _ar ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
          child: Container(
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.9),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: dark ? scheme.surfaceContainerHighest : const Color(0xfff1f5f9),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (_isRevealing(index))
                ValueListenableBuilder<int>(
                  valueListenable: _revealedNotifier,
                  builder: (context, _, __) => Text(
                      _visibleText(message, index),
                      style: const TextStyle(fontSize: 15, height: 1.65)),
                )
              else
                Text(message.text,
                    style: const TextStyle(fontSize: 15, height: 1.65)),
              if (message.modelFallback && !_isRevealing(index)) ...[
                const SizedBox(height: 6),
                Text(
                    t(context, 'Answered by a fallback model while the primary was busy'),
                    style: TextStyle(
                        fontSize: 11.5, color: _mutedFor(context))),
              ],
            ]),
          ),
        ),
        if (!_isRevealing(index)) _confirmationCard(message),
        if (message.pdf != null && !_isRevealing(index))
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: OutlinedButton.icon(
              onPressed: _loading ? null : () => _openPdf(message.pdf!),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: Text(t(context, 'Open PDF')),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 50),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
            ),
          ),
        if (message.options.isNotEmpty && !_isRevealing(index))
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final option in message.options)
                ActionChip(
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  label: Text(option.toString()),
                  onPressed: _loading ? null : () => _sendText(option.toString()),
                ),
            ]),
          ),
        if (!_isRevealing(index)) Row(mainAxisAlignment: _ar ? MainAxisAlignment.end : MainAxisAlignment.start, children: [
          IconButton(
            style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
            tooltip: _playingIndex == index && _speaking
                ? t(context, 'Stop')
                : t(context, 'Listen in the current voice and dialect'),
            onPressed: _listenLoadingIndex == index ? null : () => _listen(message, index),
            icon: _listenLoadingIndex == index
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : Icon(_playingIndex == index && _speaking ? Icons.stop_rounded : Icons.volume_up_outlined),
          ),
          IconButton(
            style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
            tooltip: t(context, 'Copy'),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: message.text));
              if (mounted) notify(context, t(context, 'Reply copied'), error: false);
            },
            icon: const Icon(Icons.copy_outlined),
          ),
        ]),
      ]),
      ),
    );
  }

  Widget _chat() {
    final olderHeader = _hasMoreOlder ? 1 : 0;
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
      itemCount: olderHeader + _messages.length + (_loading ? 1 : 0),
      itemBuilder: (context, index) {
        if (olderHeader == 1 && index == 0) {
          final remaining = _totalMessages - _messages.length;
          return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: OutlinedButton.icon(
              onPressed: _loadingOlder ? null : _loadOlderMessages,
              icon: _loadingOlder
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.history_rounded, size: 18),
              label: Text(remaining > 0
                  ? _s('تحميل رسائل أقدم (باقي $remaining)',
                      'Load older messages ($remaining left)')
                  : t(context, 'Load older messages')),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 48),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
            ),
          );
        }
        final messageIndex = index - olderHeader;
        if (messageIndex == _messages.length) {
          return Align(
            alignment: _ar ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
            child: const Padding(
              padding: EdgeInsets.only(bottom: 16),
              child: _TypingBubble(),
            ),
          );
        }
        final message = _messages[messageIndex];
        return _SwipeReply(
          key: ValueKey(
              'bot-msg-$messageIndex-${message.id ?? message.hashCode}'),
          rtl: _ar,
          onReply: () => setState(() => _quote = message),
          child: _messageBubble(message, messageIndex),
        );
      },
    );
  }

  Widget _composer() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 8, 0, 10),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (_quote != null && !_dictating)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsetsDirectional.fromSTEB(14, 9, 6, 9),
              decoration: BoxDecoration(
                color: dark ? scheme.surfaceContainerHighest : const Color(0xfff1f5f9),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(children: [
                const Icon(Icons.reply_rounded, color: _blue, size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text(_quote!.text, maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: _mutedFor(context), height: 1.4))),
                IconButton(
                  style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
                  tooltip: t(context, 'Cancel quote'),
                  onPressed: () => setState(() => _quote = null),
                  icon: const Icon(Icons.close_rounded, size: 19),
                ),
              ]),
            ),
          if (_dictating)
            _dictationBar(dark)
          else
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              // Grows upward only as lines are added (bottom edge and
              // the mic/voice buttons stay fixed); 62 = 5 + 52 + 5.
              constraints: const BoxConstraints(minHeight: 62),
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                border: Border.all(color: _refBorder(context)),
                borderRadius: BorderRadius.circular(34),
              ),
              child: Row(
                  // Buttons pinned to the bottom while the field grows up.
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                Expanded(
                    child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 52),
                  child: TextField(
                  controller: _input,
                  focusNode: _inputFocus,
                  minLines: 1,
                  maxLines: 6,
                  keyboardType: TextInputType.multiline,
                  // Hint and typed text sit exactly on the composer's
                  // vertical center (Arabic leading pushed them up).
                  textAlignVertical: TextAlignVertical.center,
                  // Return writes a new line; it never sends.
                  textInputAction: TextInputAction.newline,
                  style: TextStyle(
                      fontSize: 15, height: 1.35, color: _refText(context)),
                  decoration: InputDecoration(
                    hintText: _messages.isEmpty
                        ? t(context, 'Type your question...')
                        : t(context, 'Type your message...'),
                    hintStyle: TextStyle(
                        fontSize: 15, height: 1.35, color: _refSub(context)),
                    isDense: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 14),
                  ),
                  ),
                )),
                SizedBox(
                  width: 44,
                  height: 52,
                  child: IconButton(
                    style: IconButton.styleFrom(
                        minimumSize: const Size(44, 52),
                        padding: EdgeInsets.zero),
                    tooltip: t(context, 'Dictate'),
                    onPressed: _loading ? null : _startDictation,
                    icon: _MicIcon(size: 28, color: _refSub(context)),
                  ),
                ),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _input,
                  builder: (context, value, _) => Tooltip(
                    message: value.text.trim().isEmpty
                        ? t(context, 'Voice conversation')
                        : t(context, 'Send'),
                    child: Semantics(
                      button: true,
                      label: value.text.trim().isEmpty
                          ? t(context, 'Start voice conversation')
                          : t(context, 'Send message'),
                      child: SizedBox(
                        width: 52,
                        height: 52,
                        child: FilledButton(
                          onPressed: _loading
                              ? null
                              : () => value.text.trim().isEmpty
                                  ? _startVoice()
                                  : _sendText(value.text),
                          style: FilledButton.styleFrom(
                            backgroundColor: _refBlue,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: EdgeInsets.zero,
                            shape: const CircleBorder(),
                          ),
                          child: value.text.trim().isEmpty
                              ? _waveBars(color: Colors.white)
                              : const Icon(Icons.arrow_upward_rounded,
                                  size: 24),
                        ),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
        ]),
      ),
    );
  }

  Widget _voiceScreen() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final status = _voiceState == 'connecting'
        ? _s('بيتصل...', 'Connecting...')
        : _voiceState == 'error'
            ? _s('غير متاح في الوقت الحالي', 'Unavailable right now')
            : _voiceState == 'speaking'
                ? t(context, 'Beyond Bot is speaking...')
                : _voiceState == 'thinking'
                    ? t(context, 'Thinking...')
                    : _muted
                        ? t(context, 'Microphone muted')
                        : t(context, 'Listening...');
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
        child: Column(children: [
          Row(children: [
            IconButton(
              tooltip: t(context, 'Close'),
              onPressed: () => _closeVoice(keyboard: false),
              icon: const Icon(Icons.close_rounded),
              style: IconButton.styleFrom(
                minimumSize: const Size(44, 44),
                side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
            Expanded(child: Text(t(context, 'Voice conversation'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
            const SizedBox(width: 44),
          ]),
          const Spacer(),
          ValueListenableBuilder<double>(
            valueListenable: _levelNotifier,
            builder: (context, level, _) => _VoiceCircles(
              state: _muted ? 'muted' : _voiceState,
              level: level,
            ),
          ),
          const SizedBox(height: 36),
          Text(status, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          const SizedBox(height: 14),
          SizedBox(
            height: 76,
            child: ValueListenableBuilder<String>(
              valueListenable: _heardNotifier,
              builder: (context, heard, _) => Text(
                _voiceReplyText.isNotEmpty &&
                        (_voiceState == 'speaking' || _voiceState == 'listening' || _voiceState == 'error')
                    ? _voiceReplyText
                    : _voiceState == 'listening' && !_muted
                        ? (heard.isNotEmpty
                            ? heard
                            : t(context, 'Speak, and I will start as soon as you pause'))
                        : '',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 17,
                    height: 1.7,
                    color: _mutedFor(context)),
              ),
            ),
          ),
          if (_voiceState == 'error') ...[
            FilledButton.icon(
              onPressed: () => unawaited(_startLive(retry: true, manual: true)),
              style: FilledButton.styleFrom(
                  backgroundColor: _blue, foregroundColor: Colors.white,
                  elevation: 0, minimumSize: const Size(0, 50),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
              icon: const Icon(Icons.refresh_rounded),
              label: Text(_s('إعادة المحاولة', 'Retry')),
            ),
            const SizedBox(height: 16),
          ],
          const Spacer(),
          if (_liveConfirmation != null) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(_liveConfirmation!['title']?.toString() ?? '',
                    style: const TextStyle(fontSize: 14, height: 1.55)),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: FilledButton(
                    onPressed: _liveConfirming ? null : () => _confirmLive(true),
                    style: FilledButton.styleFrom(backgroundColor: _blue, foregroundColor: Colors.white, elevation: 0),
                    child: Text(_s('تأكيد التنفيذ', 'Confirm')),
                  )),
                  const SizedBox(width: 10),
                  Expanded(child: OutlinedButton(
                    onPressed: _liveConfirming ? null : () => _confirmLive(false),
                    child: Text(_s('إلغاء', 'Cancel')),
                  )),
                ]),
              ]),
            ),
            const SizedBox(height: 20),
          ],
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Tooltip(
              message: t(context, 'Type instead of voice'),
              child: SizedBox(width: 58, height: 58, child: FilledButton.tonal(
              onPressed: () => _closeVoice(keyboard: true),
              style: FilledButton.styleFrom(padding: EdgeInsets.zero, shape: const CircleBorder(), elevation: 0),
              child: const Icon(Icons.keyboard_outlined),
            ))),
            const SizedBox(width: 28),
            Tooltip(
              message: _speaking
                  ? t(context, 'Stop speaking')
                  : t(context, 'Stop and send'),
              child: SizedBox(width: 80, height: 80, child: FilledButton(
              onPressed: _voiceState == 'error'
                  ? () => unawaited(_startLive(retry: true, manual: true))
                  : _voiceState == 'speaking'
                      ? () {
                          unawaited(_channel.invokeMethod('liveFlush').catchError((_) => null));
                          setState(() {
                            _voiceState = 'listening';
                            _speaking = false;
                          });
                        }
                      : () => _closeVoice(keyboard: false),
              style: FilledButton.styleFrom(
                backgroundColor: _blue, foregroundColor: Colors.white,
                padding: EdgeInsets.zero, shape: const CircleBorder(), elevation: 0,
              ),
              child: Icon(_speaking ? Icons.stop_rounded : Icons.stop_rounded, size: 30),
            ))),
            const SizedBox(width: 28),
            Tooltip(
              message: _muted
                  ? t(context, 'Unmute microphone')
                  : t(context, 'Mute microphone'),
              child: SizedBox(width: 58, height: 58, child: FilledButton.tonal(
              onPressed: () async {
                final next = !_muted;
                await _channel.invokeMethod('setMuted', {'muted': next}).catchError((_) => null);
                if (mounted) setState(() => _muted = next);
              },
              style: FilledButton.styleFrom(padding: EdgeInsets.zero, shape: const CircleBorder(), elevation: 0),
              child: Icon(_muted ? Icons.mic_off_outlined : Icons.mic_none_rounded),
            ))),
          ]),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Back (edge swipe or system back) while the voice conversation is
    // open returns to the chat only; it must not pop the whole page
    // back to the account screen. The X and keyboard buttons already
    // close voice the same way.
    return PopScope(
      canPop: !_voiceMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _voiceMode) _closeVoice(keyboard: false);
      },
      child: _voiceMode
          ? Scaffold(body: _voiceScreen())
          : Scaffold(
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
          child: Column(children: [
            // The header is always visible, including while typing with
            // the keyboard open (Mohamed). Typing hides only the last
            // conversation, the welcome title and the moving tabs, and
            // they return as soon as the keyboard closes: hiding is
            // keyed to the keyboard actually being open, not to focus
            // alone, so a swipe-dismissed keyboard (focus retained)
            // never leaves a blank screen.
            _header(chat: _messages.isNotEmpty || _openingConversation || _conversationId != null),
            if (!(_inputFocused &&
                MediaQuery.viewInsetsOf(context).bottom > 0)) ...[
              const SizedBox(height: 16),
              _lastConversationSlot(),
              if (_messages.isEmpty) const SizedBox(height: 16),
            ],
            Expanded(
              child: Stack(children: [
                Positioned.fill(
                    child: _openingConversation && _messages.isEmpty
                        ? _skeletonChat()
                        : _messages.isEmpty
                            ? ((_inputFocused &&
                                    MediaQuery.viewInsetsOf(context).bottom >
                                        0)
                                ? const SizedBox.shrink()
                                : _welcome())
                            : _chat()),
                if (_messages.isNotEmpty)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 12,
                    child: Center(
                      child: AnimatedScale(
                        scale: _showScrollDown ? 1 : 0,
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOut,
                        child: AnimatedOpacity(
                          opacity: _showScrollDown ? 1 : 0,
                          duration: const Duration(milliseconds: 180),
                          child: IgnorePointer(
                            ignoring: !_showScrollDown,
                            child: SizedBox(
                              width: 44,
                              height: 44,
                              child: Tooltip(
                                message: t(context, 'Scroll to latest'),
                                child: FilledButton(
                                  onPressed: _toBottom,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: _refBlue,
                                    foregroundColor: Colors.white,
                                    elevation: 0,
                                    padding: EdgeInsets.zero,
                                    shape: const CircleBorder(),
                                  ),
                                  child: const Icon(
                                      Icons.arrow_downward_rounded,
                                      size: 22),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
            // Composer lives in the body (not bottomNavigationBar, which
            // the keyboard covered inside the shell): with
            // resizeToAvoidBottomInset it always sits above the keyboard.
            _composer(),
          ]),
        ),
      ),
          ),
    );
  }
}



/// Mohamed's mic mark, drawn as strokes: a capsule on top, an arc
/// under it, then a stem and base. Color follows light/dark via the
/// caller (reference muted tone).
class _MicIcon extends StatelessWidget {
  const _MicIcon({required this.size, required this.color});
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size.square(size),
        painter: _MicPainter(color),
      );
}

class _MicPainter extends CustomPainter {
  const _MicPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.09
      ..strokeCap = StrokeCap.round;
    // Capsule.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.33, h * 0.06, w * 0.34, h * 0.52),
        Radius.circular(w * 0.17),
      ),
      paint,
    );
    // Arc under the capsule (bottom half of the circle).
    canvas.drawArc(
      Rect.fromCircle(center: Offset(w * 0.5, h * 0.40), radius: w * 0.31),
      0,
      math.pi,
      false,
      paint,
    );
    // Stem and base.
    canvas.drawLine(
        Offset(w * 0.5, h * 0.71), Offset(w * 0.5, h * 0.84), paint);
    canvas.drawLine(
        Offset(w * 0.32, h * 0.90), Offset(w * 0.68, h * 0.90), paint);
  }

  @override
  bool shouldRepaint(_MicPainter old) => old.color != color;
}

/// Soft gray shimmer for skeleton cards, same language as the reports
/// skeleton: 1800ms sweep with a light gradient, static under reduced
/// motion. The builder receives the sweep position 0..1.
class _SkeletonShimmer extends StatefulWidget {
  const _SkeletonShimmer({required this.builder});
  final Widget Function(double t) builder;
  @override
  State<_SkeletonShimmer> createState() => _SkeletonShimmerState();
}

class _SkeletonShimmerState extends State<_SkeletonShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1800))
    ..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return widget.builder(0.5);
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => widget.builder(_controller.value),
    );
  }
}

/// One shimmering gray block (reports skeleton palette): a soft base
/// with a lighter band sweeping across, light gradient, no hard pulse.
Widget _shimmerBlock(BuildContext context, double t,
    {required double height, double? width, double radius = 6}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  final base = dark ? const Color(0xff20242e) : const Color(0xffe9edf3);
  final highlight = dark ? const Color(0xff2b303c) : const Color(0xfff7f9fc);
  return SizedBox(
    width: width,
    height: height,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: LayoutBuilder(builder: (context, constraints) {
        final w = constraints.maxWidth.isFinite ? constraints.maxWidth : 200.0;
        return Stack(fit: StackFit.expand, children: [
          ColoredBox(color: base),
          Positioned(
            left: (w + 90) * t - 90,
            top: 0,
            bottom: 0,
            width: 90,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [base, highlight, base],
                ),
              ),
            ),
          ),
        ]);
      }),
    ),
  );
}

/// Reference suggestion marquee: chips slide continuously (24s / 28s
/// reverse), duplicated once for a seamless loop, frozen under
/// reduced motion. Full-bleed: extends past the 18px page padding.
class _MarqueeRow extends StatefulWidget {
  const _MarqueeRow(
      {required this.chips, required this.seconds, this.reverse = false});
  final List<Widget Function()> chips;
  final int seconds;
  final bool reverse;
  @override
  State<_MarqueeRow> createState() => _MarqueeRowState();
}

class _MarqueeRowState extends State<_MarqueeRow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
      vsync: this, duration: Duration(seconds: widget.seconds))
    ..repeat();
  final _rowKey = GlobalKey();
  double _halfWidth = 0;
  bool _measureScheduled = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _scheduleMeasure() {
    if (_measureScheduled) return;
    _measureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureScheduled = false;
      final box =
          _rowKey.currentContext?.findRenderObject() as RenderBox?;
      if (box != null &&
          box.hasSize &&
          (box.size.width - _halfWidth).abs() > 0.5 &&
          mounted) {
        setState(() => _halfWidth = box.size.width);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    _scheduleMeasure();
    Widget copy({Key? key}) => Row(
          key: key,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final buildChip in widget.chips) ...[
              buildChip(),
              const SizedBox(width: 8)
            ],
          ],
        );
    // Simple guaranteed mechanism (build 66 rows never appeared): the
    // doubled row is laid out at its true intrinsic width inside an
    // OverflowBox with infinite max width, then shifted with a plain
    // Transform and clipped to the row. The previous Stack/Positioned
    // version constrained the row to (viewport - dx), so it was
    // measured squeezed and slid out of the clip area, leaving the
    // welcome blank under the title. Here dx stays within
    // [-halfWidth, 0], the second copy always covers the viewport,
    // and before the first measure dx is 0 so chips show immediately.
    // Pause while a finger is down: a chip sliding under the finger
    // between down and up cancelled some taps.
    return Listener(
      onPointerDown: (_) => _controller.stop(),
      onPointerUp: (_) {
        if (!reduced && mounted) _controller.repeat();
      },
      onPointerCancel: (_) {
        if (!reduced && mounted) _controller.repeat();
      },
      child: SizedBox(
      height: 44,
      child: ClipRect(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = reduced ? 0.0 : _controller.value;
            final dx = _halfWidth <= 0
                ? 0.0
                : (widget.reverse ? -(1 - t) : -t) * _halfWidth;
            return Transform.translate(
              offset: Offset(dx, 0),
              child: OverflowBox(
                alignment: Alignment.centerLeft,
                maxWidth: double.infinity,
                maxHeight: 40,
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    copy(key: _rowKey),
                    copy(),
                  ]),
                ),
              ),
            );
          },
        ),
      ),
      ),
    );
  }
}

/// Short, smooth swipe-to-reply: the bubble follows the finger for at
/// most 56px with resistance, springs back naturally, and quotes the
/// message past a 40px threshold. No icon behind the bubble.
class _SwipeReply extends StatefulWidget {
  const _SwipeReply({super.key, required this.rtl, required this.onReply, required this.child});
  final bool rtl;
  final VoidCallback onReply;
  final Widget child;
  @override
  State<_SwipeReply> createState() => _SwipeReplyState();
}

class _SwipeReplyState extends State<_SwipeReply> {
  double _offset = 0;
  bool _dragging = false;

  void _update(DragUpdateDetails details) {
    // Swipe toward the reply side: right in Arabic, left in English.
    final delta = widget.rtl ? details.delta.dx : -details.delta.dx;
    setState(() {
      _dragging = true;
      // Resistance past the limit keeps the motion short and soft.
      final next = _offset + delta;
      _offset = next <= 56 ? next.clamp(0.0, 56.0).toDouble() : 56 + (next - 56) * 0.25;
      _offset = _offset.clamp(0.0, 64.0).toDouble();
    });
  }

  void _end(DragEndDetails details) {
    if (_offset >= 40) widget.onReply();
    setState(() {
      _dragging = false;
      _offset = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final dx = widget.rtl ? _offset : -_offset;
    return GestureDetector(
      onHorizontalDragUpdate: _update,
      onHorizontalDragEnd: _end,
      onHorizontalDragCancel: () => setState(() {
        _dragging = false;
        _offset = 0;
      }),
      child: AnimatedContainer(
        duration: _dragging ? Duration.zero : const Duration(milliseconds: 260),
        curve: Curves.easeOutBack,
        transform: Matrix4.translationValues(dx, 0, 0),
        child: widget.child,
      ),
    );
  }
}

/// Interactive flat circles for voice mode, drawn in code: concentric
/// rings expand and brighten with the live voice level while listening,
/// orbit while thinking, pulse while speaking, and sit still and gray
/// when muted. No face, no logo.
class _VoiceCircles extends StatefulWidget {
  const _VoiceCircles({required this.state, required this.level});
  final String state;
  final double level;
  @override
  State<_VoiceCircles> createState() => _VoiceCirclesState();
}

class _VoiceCirclesState extends State<_VoiceCircles>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final stateLabel = switch (widget.state) {
      'speaking' => t(context, 'speaking'),
      'thinking' => t(context, 'thinking'),
      'muted' => t(context, 'microphone muted'),
      _ => t(context, 'listening'),
    };
    return Semantics(
      liveRegion: true,
      label: '${t(context, 'Beyond Bot interactive circles')}, $stateLabel',
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => CustomPaint(
          size: const Size(240, 240),
          painter: _VoiceCirclesPainter(
            state: widget.state,
            level: widget.level.clamp(0.0, 1.0).toDouble(),
            t: _controller.value,
            dark: dark,
          ),
        ),
      ),
    );
  }
}

class _VoiceCirclesPainter extends CustomPainter {
  _VoiceCirclesPainter({
    required this.state,
    required this.level,
    required this.t,
    required this.dark,
  });
  final String state;
  final double level;
  final double t;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final muted = state == 'muted';
    final base = muted
        ? (dark ? const Color(0xff636366) : const Color(0xffaeaeb2))
        : _blue;
    // Energy drives expansion: live level while listening, a steady
    // breathing pulse while speaking/thinking, still when muted.
    final energy = switch (state) {
      'listening' => level,
      'speaking' => 0.35 + 0.3 * math.sin(t * 4 * math.pi).abs(),
      'thinking' => 0.18 + 0.12 * math.sin(t * 2 * math.pi),
      _ => 0.0,
    };
    // Concentric rings, outermost faintest, expanding with energy and a
    // slow ripple so the rings feel alive even at low level.
    for (var i = 3; i >= 1; i--) {
      final ripple = muted ? 0.0 : math.sin(t * 2 * math.pi - i * 0.9) * 3;
      final radius = 34.0 + i * 26 + energy * (14 + i * 10) + ripple;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = base.withValues(alpha: 0.10 + (3 - i) * 0.07 + energy * 0.10)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }
    // Orbiting dots while thinking; they settle on the ring otherwise.
    if (state == 'thinking') {
      for (var i = 0; i < 3; i++) {
        final angle = t * 2 * math.pi + i * 2 * math.pi / 3;
        final orbit = 86.0 + energy * 20;
        canvas.drawCircle(
          center + Offset(math.cos(angle) * orbit, math.sin(angle) * orbit),
          5,
          Paint()..color = base.withValues(alpha: 0.85),
        );
      }
    }
    // Solid core grows with the voice; white inner dot keeps it flat and
    // readable on both backgrounds.
    final core = 34.0 + energy * 22;
    canvas.drawCircle(center, core, Paint()..color = base);
    canvas.drawCircle(
      center,
      core * 0.38,
      Paint()..color = Colors.white.withValues(alpha: muted ? 0.55 : 0.95),
    );
  }

  @override
  bool shouldRepaint(_VoiceCirclesPainter old) =>
      old.state != state || old.level != level || old.t != t || old.dark != dark;
}

/// Modern typing indicator: a small gray pill with three light dots that
/// pulse in sequence, shown on the bot side while a reply is on its way.
class _TypingBubble extends StatefulWidget {
  const _TypingBubble();

  @override
  State<_TypingBubble> createState() => _TypingBubbleState();
}

class _TypingBubbleState extends State<_TypingBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      liveRegion: true,
      label: t(context, 'Beyond Bot is typing'),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: dark ? const Color(0xff2c2c2e) : const Color(0xffe9e9eb),
          borderRadius: BorderRadius.circular(999),
        ),
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return Row(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(width: 5),
                _dot(i, dark),
              ],
            ]);
          },
        ),
      ),
    );
  }

  Widget _dot(int index, bool dark) {
    // Each dot follows the previous one by a third of a cycle: it rises,
    // grows and brightens, then settles back, like a typing wave.
    final phase = (_controller.value + index / 3) % 1.0;
    final wave = (math.sin(phase * 2 * math.pi) + 1) / 2;
    final size = 7.0 + wave * 2.5;
    return Transform.translate(
      offset: Offset(0, -wave * 3),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: (dark ? const Color(0xffd1d1d6) : const Color(0xff8e8e93))
              .withValues(alpha: 0.45 + wave * 0.55),
        ),
      ),
    );
  }
}

class _BotPdfPreview extends StatefulWidget {
  const _BotPdfPreview({required this.bytes, required this.name});
  final Uint8List bytes;
  final String name;
  @override
  State<_BotPdfPreview> createState() => _BotPdfPreviewState();
}

class _BotPdfPreviewState extends State<_BotPdfPreview> {
  late final PdfControllerPinch _controller =
      PdfControllerPinch(document: PdfDocument.openData(widget.bytes));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(
        elevation: 0,
        leading: IconButton(tooltip: t(context, 'Close'), icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
        title: Text(t(context, 'Print preview')),
      ),
      body: PdfViewPinch(controller: _controller),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: Row(children: [
            Expanded(child: FilledButton(
              onPressed: () => FilePicker.saveFile(fileName: widget.name, bytes: widget.bytes),
              style: FilledButton.styleFrom(
                backgroundColor: _blue, foregroundColor: Colors.white, elevation: 0,
                minimumSize: const Size(0, 52),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
              ),
              child: Text(t(context, 'Save')),
            )),
            const SizedBox(width: 10),
            Expanded(child: FilledButton.tonal(
              onPressed: () => SharePlus.instance.share(ShareParams(
                files: [XFile.fromData(widget.bytes, mimeType: 'application/pdf')],
                fileNameOverrides: [widget.name],
              )),
              style: FilledButton.styleFrom(
                elevation: 0,
                backgroundColor: dark
                    ? Theme.of(context).colorScheme.surfaceContainerHighest
                    : const Color(0xfff0f2f5),
                minimumSize: const Size(0, 52),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
              ),
              child: Text(t(context, 'Share')),
            )),
          ]),
        ),
      ),
    );
  }
}
