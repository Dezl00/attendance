import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/api.dart';
import '../data/session.dart';

// Gemini Live prototype (experimental branch). Addition, not replacement:
// the current voice path stays as fallback. The server mints a single-use
// ephemeral token locked to the session setup; the long-lived key never
// reaches the app. Audio streams both ways over one WebSocket: mic PCM
// 16kHz up, model PCM 24kHz down, played as chunks arrive. Speaking over
// the model interrupts it (server VAD + local queue flush). Tool calls
// return to our server under the admin session: counts are SQL, writes
// need the on-screen confirmation button below before anything executes.
class BeyondBotLivePage extends StatefulWidget {
  const BeyondBotLivePage({super.key, required this.session});
  final Session session;
  @override
  State<BeyondBotLivePage> createState() => _BeyondBotLivePageState();
}

class _BeyondBotLivePageState extends State<BeyondBotLivePage> {
  static const _channel = MethodChannel('beyond/bot_audio');
  static const _events = EventChannel('beyond/bot_audio_events');
  static const _blue = Color(0xff0759ea);

  WebSocket? _ws;
  StreamSubscription<dynamic>? _eventSub;
  StreamSubscription<dynamic>? _wsSub;
  String _state = 'idle'; // idle|connecting|listening|speaking|error
  String _userText = '';
  String _botText = '';
  Json? _confirmation;
  bool _confirming = false;
  final List<Map<String, String>> _turns = [];
  String _pendingUser = '';
  String _pendingBot = '';
  DateTime? _speechEndedAt;
  int? _firstAudioMs;
  bool _awaitingFirstAudio = false;
  bool _setupDone = false;
  String _errorReason = '';
  Timer? _connectTimer;
  bool _stopping = false;

  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';

  @override
  void dispose() {
    _teardown(save: true);
    super.dispose();
  }

  Future<Json> _api(Map<String, dynamic> body) async {
    final result = await widget.session.api
        .json('beyond-bot', method: 'POST', body: body)
        .timeout(const Duration(seconds: 12));
    return (result as Map).cast<String, dynamic>();
  }

  Future<void> _start() async {
    _stopping = false;
    _setupDone = false;
    setState(() {
      _state = 'connecting';
      _errorReason = '';
    });
    // Hard connect deadline: «بيتصل...» must never hang. If the session
    // is not listening within 15s, say why and offer retry/fallback.
    _connectTimer?.cancel();
    _connectTimer = Timer(const Duration(seconds: 15), () {
      if (!_setupDone && _state == 'connecting') {
        _fail(_ar
            ? 'الاتصال أخد وقت أطول من اللازم'
            : 'Connection timed out');
      }
    });
    try {
      final minted = await _api({'kind': 'live_token', 'locale': _ar ? 'ar' : 'en'});
      final token = minted['token']?.toString() ?? '';
      final url = minted['ws_url']?.toString() ?? '';
      if (token.isEmpty || url.isEmpty) throw Exception('no token');
      final ws = await WebSocket.connect(
              '$url?access_token=${Uri.encodeQueryComponent(token)}')
          .timeout(const Duration(seconds: 8));
      _ws = ws;
      // Send the exact setup the server locked into the token; a
      // model-only frame left the session waiting forever.
      final setup = minted['setup'];
      ws.add(jsonEncode({
        'setup': setup is Map
            ? setup.cast<String, dynamic>()
            : {'model': 'models/${minted['model']}'}
      }));
      _wsSub = ws.listen(_onFrame,
          onError: (_) => _fail(_ar
              ? 'الاتصال اتقطع'
              : 'Connection dropped'),
          onDone: () {
            if (!_stopping && _state != 'idle' && _state != 'error') {
              _fail(_ar
                  ? 'الجلسة اتقفلت قبل ما تبدأ'
                  : 'Session closed before it started');
            }
          });
      final ok = await _channel
          .invokeMethod<bool>('liveStart')
          .timeout(const Duration(seconds: 5));
      if (ok != true) throw Exception('mic');
      _eventSub = _events.receiveBroadcastStream().listen((event) {
        if (event is Map && event['live_pcm'] is String && _setupDone) {
          _ws?.add(jsonEncode({
            'realtimeInput': {
              'audio': {
                'data': event['live_pcm'],
                'mimeType': 'audio/pcm;rate=16000'
              }
            }
          }));
        }
      });
    } on TimeoutException {
      _fail(_ar ? 'الاتصال أخد وقت أطول من اللازم' : 'Connection timed out');
    } catch (error) {
      _fail(_ar
          ? 'ما قدرناش نبدأ الجلسة المباشرة دلوقتي'
          : 'Could not start the live session right now');
    }
  }

  void _fail([String reason = '']) {
    if (!mounted || _state == 'idle' || _state == 'error') return;
    _connectTimer?.cancel();
    _teardown(save: true);
    setState(() {
      _state = 'error';
      _errorReason = reason;
    });
  }

  Future<void> _teardown({required bool save}) async {
    _connectTimer?.cancel();
    await _eventSub?.cancel();
    _eventSub = null;
    await _wsSub?.cancel();
    _wsSub = null;
    await _ws?.close();
    _ws = null;
    try {
      await _channel.invokeMethod('liveStop');
    } catch (_) {}
    if (save && _turns.isNotEmpty) {
      final turns = List.of(_turns);
      _turns.clear();
      try {
        await _api({
          'kind': 'live_transcript',
          'locale': _ar ? 'ar' : 'en',
          'turns': turns,
          if (_firstAudioMs != null) 'first_audio_ms': _firstAudioMs,
        });
      } catch (_) {}
    }
  }

  Future<void> _stop() async {
    _stopping = true;
    await _teardown(save: true);
    if (mounted) setState(() => _state = 'idle');
  }

  void _onFrame(dynamic raw) {
    Map<String, dynamic> frame;
    try {
      frame = (jsonDecode(raw.toString()) as Map).cast<String, dynamic>();
    } catch (_) {
      return;
    }
    if (frame['setupComplete'] != null) {
      _setupDone = true;
      _connectTimer?.cancel();
      if (mounted) setState(() => _state = 'listening');
      return;
    }
    if (frame['error'] != null) {
      final err = frame['error'];
      final message = err is Map ? err['message']?.toString() ?? '' : '';
      _fail(message.isNotEmpty
          ? message
          : (_ar ? 'الجلسة المباشرة اترفضت' : 'Live session was rejected'));
      return;
    }
    final toolCall = frame['toolCall'];
    if (toolCall is Map) {
      _handleToolCall(toolCall.cast<String, dynamic>());
      return;
    }
    final content = frame['serverContent'];
    if (content is! Map) return;
    final c = content.cast<String, dynamic>();
    if (c['interrupted'] == true) {
      // Barge-in: drop queued playback immediately.
      _channel.invokeMethod('liveFlush');
      if (mounted) setState(() => _state = 'listening');
    }
    final input = c['inputTranscription'];
    if (input is Map && input['text'] is String) {
      _pendingUser += input['text'] as String;
      if (mounted) setState(() => _userText = _pendingUser);
    }
    final output = c['outputTranscription'];
    if (output is Map && output['text'] is String) {
      _pendingBot += output['text'] as String;
      if (mounted) setState(() => _botText = _pendingBot);
    }
    final turn = c['modelTurn'];
    if (turn is Map) {
      final parts = turn['parts'];
      if (parts is List) {
        for (final part in parts) {
          if (part is Map && part['inlineData'] is Map) {
            final data = (part['inlineData'] as Map)['data'];
            if (data is String && data.isNotEmpty) {
              if (_awaitingFirstAudio && _speechEndedAt != null) {
                _firstAudioMs =
                    DateTime.now().difference(_speechEndedAt!).inMilliseconds;
                _awaitingFirstAudio = false;
              }
              _channel.invokeMethod('livePlay', {'data': data});
              if (mounted && _state != 'speaking') {
                setState(() => _state = 'speaking');
              }
            }
          }
        }
      }
    }
    if (c['turnComplete'] == true) {
      if (_pendingUser.trim().isNotEmpty) {
        _turns.add({'role': 'user', 'text': _pendingUser.trim()});
        _speechEndedAt = DateTime.now();
        _awaitingFirstAudio = true;
      }
      if (_pendingBot.trim().isNotEmpty) {
        _turns.add({'role': 'model', 'text': _pendingBot.trim()});
      }
      _pendingUser = '';
      _pendingBot = '';
      if (mounted) setState(() => _state = 'listening');
    }
  }

  Future<void> _handleToolCall(Map<String, dynamic> toolCall) async {
    final calls = toolCall['functionCalls'];
    if (calls is! List) return;
    final responses = <Map<String, dynamic>>[];
    for (final call in calls) {
      if (call is! Map) continue;
      final name = call['name']?.toString() ?? '';
      final args = call['args'] is Map
          ? (call['args'] as Map).cast<String, dynamic>()
          : <String, dynamic>{};
      Map<String, dynamic> result;
      try {
        final data = await _api({
          'kind': 'live_tool',
          'locale': _ar ? 'ar' : 'en',
          'tool_name': name,
          'tool_args': args,
        });
        result = (data['tool_result'] as Map?)?.cast<String, dynamic>() ??
            {'unavailable': true};
        if (data['confirmation'] is Map && mounted) {
          setState(() =>
              _confirmation = (data['confirmation'] as Map).cast<String, dynamic>());
        }
      } catch (_) {
        result = {'unavailable': true};
      }
      responses.add({'id': call['id'], 'name': name, 'response': result});
    }
    _ws?.add(jsonEncode({
      'toolResponse': {'functionResponses': responses}
    }));
  }

  Future<void> _confirm(bool approve) async {
    final confirmation = _confirmation;
    if (confirmation == null || _confirming) return;
    setState(() => _confirming = true);
    try {
      await _api({
        'kind': approve ? 'confirm' : 'cancel',
        'locale': _ar ? 'ar' : 'en',
        'confirmation_id': confirmation['id'],
      });
      if (mounted) setState(() => _confirmation = null);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _confirming = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final label = switch (_state) {
      'connecting' => _ar ? 'بيتصل...' : 'Connecting...',
      'listening' => _ar ? 'بسمعك، اتكلم' : 'Listening, speak',
      'speaking' => _ar ? 'بيتكلم، قاطعه بالكلام' : 'Speaking, talk to interrupt',
      'error' => _ar
          ? 'المحادثة المباشرة غير متاحة في الوقت الحالي${_errorReason.isNotEmpty ? ' — $_errorReason' : ''}'
          : 'Live voice unavailable right now${_errorReason.isNotEmpty ? ' — $_errorReason' : ''}',
      _ => _ar ? 'محادثة صوتية مباشرة (تجريبي)' : 'Live voice (experimental)',
    };
    return Scaffold(
      appBar: AppBar(title: Text(_ar ? 'بيوند بوت مباشر' : 'Beyond Bot Live')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            const SizedBox(height: 24),
            Container(
              width: 160,
              height: 160,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                    color: _state == 'speaking' ? _blue : Colors.grey, width: 3),
              ),
              child: Icon(Icons.graphic_eq,
                  size: 64, color: _state == 'idle' ? Colors.grey : _blue),
            ),
            const SizedBox(height: 20),
            Text(label, style: const TextStyle(fontSize: 17)),
            if (_firstAudioMs != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                    _ar
                        ? 'أول صوت بعد ${_firstAudioMs}ms من نهاية كلامك'
                        : 'First audio ${_firstAudioMs}ms after you stopped',
                    style: TextStyle(
                        color: dark ? Colors.white70 : Colors.black54)),
              ),
            const SizedBox(height: 24),
            if (_userText.isNotEmpty)
              Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text(_userText)),
            if (_botText.isNotEmpty)
              Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(_botText)),
            const Spacer(),
            if (_confirmation != null)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade400),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(_confirmation!['title']?.toString() ?? ''),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(
                        child: FilledButton(
                          onPressed: _confirming ? null : () => _confirm(true),
                          style: FilledButton.styleFrom(backgroundColor: _blue),
                          child: Text(_ar ? 'تأكيد التنفيذ' : 'Confirm'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _confirming ? null : () => _confirm(false),
                          child: Text(_ar ? 'إلغاء' : 'Cancel'),
                        ),
                      ),
                    ]),
                  ],
                ),
              ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 54,
              child: FilledButton(
                onPressed: _state == 'idle' || _state == 'error' ? _start : _stop,
                style: FilledButton.styleFrom(backgroundColor: _blue),
                child: Text(_state == 'error'
                    ? (_ar ? 'إعادة المحاولة' : 'Retry')
                    : _state == 'idle'
                        ? (_ar ? 'ابدأ المحادثة المباشرة' : 'Start live voice')
                        : (_ar ? 'إنهاء' : 'End')),
              ),
            ),
            if (_state == 'error') ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 54,
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(_ar
                      ? 'الرجوع للصوت العادي'
                      : 'Back to regular voice'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
