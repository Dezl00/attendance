import '../i18n.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart'
    show consolidateHttpClientResponseBytes, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:native_glass_navbar/native_glass_navbar.dart';
import 'package:pdfx/pdfx.dart';
import 'package:share_plus/share_plus.dart';
import '../data/api.dart';
import 'common.dart';

// Attachment previews: the viewer opens instantly and the image
// arrives inside it. Preview bytes come from a signed direct
// Cloudinary URL (one hop, no base64 through the server), are
// prefetched for visible list rows, and are cached in memory and
// on disk scoped to the signed-in account. Save/share always fetch
// the original file, never the preview.
final _memoryCache = <String, Uint8List>{};
final _inflight = <String, Future<Uint8List>>{};
String? _cacheOwner;
const _maxMemoryFiles = 8;
const _maxMemoryBytes = 32 * 1024 * 1024;
const _maxDiskFiles = 40;
const _maxDiskBytes = 24 * 1024 * 1024;
const _maxDiskFileBytes = 4 * 1024 * 1024;
const _diskIndexKey = 'attachment-preview-index';

@visibleForTesting
Future<Uint8List> Function(Uri uri)? attachmentUrlFetcher;

@visibleForTesting
void resetAttachmentCachesForTest() {
  _memoryCache.clear();
  _inflight.clear();
  _cacheOwner = null;
  _prefetchQueue.clear();
  _prefetchActive = 0;
}

bool isTrustedAttachmentUrl(Uri uri) =>
    uri.scheme == 'https' &&
    (uri.host == 'res.cloudinary.com' || uri.host == 'api.cloudinary.com');

void _scopeTo(Api api) {
  if (_cacheOwner != api.cacheOwner) {
    _memoryCache.clear();
    _inflight.clear();
    _cacheOwner = api.cacheOwner;
  }
}

void _cacheMemory(String key, Uint8List bytes) {
  _memoryCache.remove(key);
  _memoryCache[key] = bytes;
  var total = _memoryCache.values.fold<int>(0, (sum, b) => sum + b.length);
  while (_memoryCache.length > _maxMemoryFiles || total > _maxMemoryBytes) {
    final oldest = _memoryCache.keys.first;
    total -= _memoryCache.remove(oldest)!.length;
  }
}

String _diskKey(String path) => 'attachment-preview:$path';

Future<Uint8List?> _readDisk(Api api, String path) async {
  final owner = api.cacheOwner;
  if (owner == null || api.readCache == null) return null;
  try {
    final saved = await api.readCache!(owner, _diskKey(path));
    if (saved is Map && saved['data'] is String) {
      return base64Decode(saved['data'] as String);
    }
  } catch (_) {
    // A corrupt disk entry just means a fresh download.
  }
  return null;
}

Future<void> _writeDisk(Api api, String path, Uint8List bytes) async {
  final owner = api.cacheOwner;
  if (owner == null || api.writeCache == null) return;
  if (bytes.length > _maxDiskFileBytes) return;
  try {
    await api.writeCache!(owner, _diskKey(path), {
      'data': base64Encode(bytes),
    });
    // Bounded disk cache: an index of preview sizes, oldest pruned
    // past 40 files / 24 MB. The whole cache table is cleared on
    // logout and account switch, index included.
    final raw = await api.readCache?.call(owner, _diskIndexKey);
    final index = <Map<String, dynamic>>[
      if (raw is List)
        for (final row in raw)
          if (row is Map) row.cast<String, dynamic>(),
    ]..removeWhere((row) => row['path'] == path);
    index.add({
      'path': path,
      'size': bytes.length,
      'at': DateTime.now().millisecondsSinceEpoch,
    });
    var total = index.fold<int>(0, (sum, row) => sum + (row['size'] as int? ?? 0));
    while (index.length > _maxDiskFiles || total > _maxDiskBytes) {
      final oldest = index.removeAt(0);
      total -= oldest['size'] as int? ?? 0;
      await api.deleteCache?.call(owner, _diskKey('${oldest['path']}'));
    }
    await api.writeCache!(owner, _diskIndexKey, index);
  } catch (_) {
    // Disk caching is best-effort; the preview already arrived.
  }
}

Future<Uint8List> _download(Uri uri) async {
  final fetcher = attachmentUrlFetcher;
  if (fetcher != null) return fetcher(uri);
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final request = await client.getUrl(uri);
    final response = await request.close().timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw const Failure('attachment_unavailable');
    }
    return await consolidateHttpClientResponseBytes(
      response,
    ).timeout(const Duration(seconds: 45));
  } finally {
    client.close(force: true);
  }
}

Future<Uint8List> _fetchFromServer(Api api, String path, {required bool preview}) async {
  final result = await api.uncachedJson(
    path,
    query: {'delivery': '1', if (preview) 'preview': '1'},
  );
  if (result is Map && result['url'] is String) {
    final uri = Uri.parse(result['url'] as String);
    if (!isTrustedAttachmentUrl(uri)) {
      throw const Failure('attachment_unavailable');
    }
    return _download(uri);
  }
  final data = (result as Map)['data'] as String;
  return base64Decode(data.substring(data.indexOf(',') + 1));
}

/// Preview bytes for [path]: memory, then disk, then one direct
/// download. Concurrent callers share a single in-flight request.
Future<Uint8List> loadAttachmentPreview(Api api, String path) {
  _scopeTo(api);
  final key = '${api.cacheOwner}:$path';
  final cached = _memoryCache.remove(key);
  if (cached != null) {
    _memoryCache[key] = cached;
    return Future.value(cached);
  }
  return _inflight.putIfAbsent(key, () async {
    try {
      final disk = await _readDisk(api, path);
      if (disk != null) {
        _cacheMemory(key, disk);
        return disk;
      }
      final bytes = await _fetchFromServer(api, path, preview: true);
      _cacheMemory(key, bytes);
      unawaited(_writeDisk(api, path, bytes));
      return bytes;
    } finally {
      _inflight.remove(key);
    }
  });
}

/// Original bytes for save/share; never the preview transform.
Future<Uint8List> loadAttachmentOriginal(Api api, String path) =>
    _fetchFromServer(api, path, preview: false);

// Prefetch visible rows' previews with bounded concurrency so the
// list never floods the network: at most 2 downloads at a time and
// at most 12 queued paths.
final _prefetchQueue = <(Api, String)>[];
int _prefetchActive = 0;

void prefetchAppAttachment(Api api, String path) {
  _scopeTo(api);
  final key = '${api.cacheOwner}:$path';
  if (_memoryCache.containsKey(key) || _inflight.containsKey(key)) return;
  if (_prefetchQueue.any((job) => job.$2 == path)) return;
  if (_prefetchQueue.length >= 12) return;
  _prefetchQueue.add((api, path));
  _pumpPrefetch();
}

void _pumpPrefetch() {
  while (_prefetchActive < 2 && _prefetchQueue.isNotEmpty) {
    final (api, path) = _prefetchQueue.removeAt(0);
    _prefetchActive++;
    loadAttachmentPreview(api, path)
        .catchError((Object _) => Uint8List(0))
        .whenComplete(() {
          _prefetchActive--;
          _pumpPrefetch();
        });
  }
}

Future<void> openAppAttachment(
  BuildContext context,
  Api api,
  String path,
  String name, {
  bool save = false,
}) async {
  if (save) {
    try {
      final bytes = await loadAttachmentOriginal(api, path);
      await FilePicker.saveFile(fileName: name, bytes: bytes);
    } catch (e) {
      if (context.mounted) notify(context, issue(context, e));
    }
    return;
  }
  // Open instantly; the preview loads inside the viewer.
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: name,
    barrierColor: Colors.black,
    transitionDuration: const Duration(milliseconds: 100),
    pageBuilder: (dialogContext, _, __) => AttachmentViewer(
      name: name,
      loadPreview: () => loadAttachmentPreview(api, path),
      loadOriginal: () => loadAttachmentOriginal(api, path),
    ),
    transitionBuilder: (dialogContext, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
  );
}

class AttachmentViewer extends StatefulWidget {
  const AttachmentViewer({
    super.key,
    this.bytes,
    this.loadPreview,
    this.loadOriginal,
    this.name = 'attachment',
  });
  final Uint8List? bytes;
  final Future<Uint8List> Function()? loadPreview;
  final Future<Uint8List> Function()? loadOriginal;
  final String name;
  @override
  State<AttachmentViewer> createState() => _AttachmentViewerState();
}

class _AttachmentViewerState extends State<AttachmentViewer> {
  Uint8List? _bytes;
  Object? _error;
  PdfControllerPinch? _pdf;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _bytes = widget.bytes;
    if (_bytes != null) {
      _preparePdf(_bytes!);
    } else {
      _load();
    }
  }

  void _preparePdf(Uint8List bytes) {
    if (bytes.length >= 5 &&
        String.fromCharCodes(bytes.take(5)) == '%PDF-') {
      _pdf = PdfControllerPinch(document: PdfDocument.openData(bytes));
    }
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final bytes = await widget.loadPreview!();
      if (!mounted) return;
      // Decode before showing so the first frame is the image
      // itself, not a blank flash.
      if (!(bytes.length >= 5 &&
          String.fromCharCodes(bytes.take(5)) == '%PDF-')) {
        try {
          await precacheImage(MemoryImage(bytes), context, onError: (_, __) {});
        } catch (_) {
          // A decode failure surfaces through Image.memory below.
        }
      }
      if (!mounted) return;
      _preparePdf(bytes);
      setState(() => _bytes = bytes);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  void dispose() {
    _pdf?.dispose();
    super.dispose();
  }

  String get _fileName {
    if (widget.name.contains('.')) return widget.name;
    final b = _bytes;
    final ext = _pdf != null
        ? 'pdf'
        : (b != null && b.length > 3 && b[0] == 0x89 && b[1] == 0x50
              ? 'png'
              : 'jpg');
    return '${widget.name}.$ext';
  }

  String get _mime => _fileName.endsWith('.pdf')
      ? 'application/pdf'
      : _fileName.endsWith('.png')
      ? 'image/png'
      : 'image/jpeg';

  Future<Uint8List?> _original() async {
    if (_busy) return null;
    setState(() => _busy = true);
    try {
      return await (widget.loadOriginal?.call() ??
          Future.value(_bytes!));
    } catch (e) {
      if (mounted) notify(context, issue(context, e));
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final bytes = _bytes;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: GlassButton(
                    symbol: 'xmark',
                    semanticLabel: ar ? 'إغلاق' : 'Close',
                    foregroundColor: Colors.white,
                    forceDark: true,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
              ),
            ),
            Expanded(
              child: bytes == null
                  ? _error == null
                        ? const Center(
                            child: CircularProgressIndicator(
                              color: Colors.white,
                            ),
                          )
                        : Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  issue(context, _error!),
                                  style: const TextStyle(color: Colors.white),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 16),
                                FilledButton(
                                  onPressed: _load,
                                  child: Text(ar ? 'إعادة المحاولة' : 'Retry'),
                                ),
                              ],
                            ),
                          )
                  : _pdf == null
                  ? InteractiveViewer(
                      child: Center(child: Image.memory(bytes)),
                    )
                  : PdfViewPinch(controller: _pdf!),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 50,
                      child: GlassButton(
                        symbol: 'arrow.down.to.line',
                        title: ar ? 'حفظ' : 'Save',
                        semanticLabel: ar ? 'حفظ' : 'Save',
                        style: GlassButtonStyle.prominent,
                        tintColor: const Color(0xff0759ea),
                        foregroundColor: Colors.white,
                        forceDark: true,
                        onPressed: bytes == null || _busy
                            ? null
                            : () async {
                                final original = await _original();
                                if (original != null) {
                                  await FilePicker.saveFile(
                                    fileName: _fileName,
                                    bytes: original,
                                  );
                                }
                              },
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SizedBox(
                      height: 50,
                      child: GlassButton(
                        symbol: 'square.and.arrow.up',
                        title: ar ? 'مشاركة' : 'Share',
                        semanticLabel: ar ? 'مشاركة' : 'Share',
                        foregroundColor: Colors.white,
                        forceDark: true,
                        onPressed: bytes == null || _busy
                            ? null
                            : () async {
                                final original = await _original();
                                if (original != null) {
                                  await SharePlus.instance.share(
                                    ShareParams(
                                      files: [
                                        XFile.fromData(
                                          original,
                                          mimeType: _mime,
                                        ),
                                      ],
                                      fileNameOverrides: [_fileName],
                                    ),
                                  );
                                }
                              },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
