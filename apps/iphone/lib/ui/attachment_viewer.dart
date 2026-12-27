import '../i18n.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart'
    show consolidateHttpClientResponseBytes;
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:native_glass_navbar/native_glass_navbar.dart';
import 'package:pdfx/pdfx.dart';
import 'package:share_plus/share_plus.dart';
import '../data/api.dart';
import 'common.dart';

// Bounded attachment cache: at most 8 files / 32 MB, scoped to the
// signed-in account and cleared when the account changes, so one
// user's documents never surface in another user's session.
final _attachmentCache = <String, Uint8List>{};
String? _attachmentOwner;
void _cacheAttachment(String key, Uint8List bytes) {
  _attachmentCache.remove(key);
  _attachmentCache[key] = bytes;
  var total = _attachmentCache.values.fold<int>(0, (sum, b) => sum + b.length);
  while (_attachmentCache.length > 8 || total > 32 * 1024 * 1024) {
    final oldest = _attachmentCache.keys.first;
    total -= _attachmentCache.remove(oldest)!.length;
  }
}

Future<void> openAppAttachment(
  BuildContext context,
  Api api,
  String path,
  String name, {
  bool save = false,
}) async {
  try {
    if (_attachmentOwner != api.cacheOwner) { _attachmentCache.clear(); _attachmentOwner = api.cacheOwner; }
    final cacheKey = '${api.cacheOwner}:$path';
    final cached = _attachmentCache.remove(cacheKey);
    if (cached != null) _attachmentCache[cacheKey] = cached;
    if (cached != null) {
      if (save) {
        await FilePicker.saveFile(fileName: name, bytes: cached);
      } else {
        await _showAttachmentOverlay(context, cached, name);
      }
      return;
    }
    final result = await api.uncachedJson(path, query: {'delivery': '1'});
    late Uint8List bytes;
    if (result['url'] is String) {
      final uri = Uri.parse(result['url']);
      if (uri.scheme != 'https' || uri.host != 'api.cloudinary.com')
        throw const Failure('attachment_unavailable');
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 12);
      try {
        final request = await client.getUrl(uri);
        final response = await request.close().timeout(
          const Duration(seconds: 30),
        );
        if (response.statusCode != 200)
          throw const Failure('attachment_unavailable');
        bytes = await consolidateHttpClientResponseBytes(
          response,
        ).timeout(const Duration(seconds: 45));
      } finally {
        client.close(force: true);
      }
    } else {
      final data = result['data'] as String;
      bytes = base64Decode(data.substring(data.indexOf(',') + 1));
    }
    _cacheAttachment(cacheKey, bytes);
    if (!context.mounted) return;
    if (save) {
      await FilePicker.saveFile(fileName: name, bytes: bytes);
    } else {
      await _showAttachmentOverlay(context, bytes, name);
    }
  } catch (e) {
    if (context.mounted) notify(context, issue(context, e));
  }
}

Future<void> _showAttachmentOverlay(
    BuildContext context, Uint8List bytes, String name) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: name,
    barrierColor: Colors.black,
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (dialogContext, _, __) =>
        AttachmentViewer(bytes: bytes, name: name),
    transitionBuilder: (dialogContext, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
  );
}

class AttachmentViewer extends StatefulWidget {
  const AttachmentViewer({super.key, required this.bytes, this.name = 'attachment'});
  final Uint8List bytes;
  final String name;
  @override
  State<AttachmentViewer> createState() => _AttachmentViewerState();
}

class _AttachmentViewerState extends State<AttachmentViewer> {
  PdfControllerPinch? pdf;
  @override
  void initState() {
    super.initState();
    if (widget.bytes.length >= 5 &&
        String.fromCharCodes(widget.bytes.take(5)) == '%PDF-')
      pdf = PdfControllerPinch(document: PdfDocument.openData(widget.bytes));
  }

  @override
  void dispose() {
    pdf?.dispose();
    super.dispose();
  }

  String get _fileName {
    if (widget.name.contains('.')) return widget.name;
    final b = widget.bytes;
    final ext = pdf != null
        ? 'pdf'
        : (b.length > 3 && b[0] == 0x89 && b[1] == 0x50 ? 'png' : 'jpg');
    return '${widget.name}.$ext';
  }

  String get _mime => _fileName.endsWith('.pdf')
      ? 'application/pdf'
      : _fileName.endsWith('.png')
          ? 'image/png'
          : 'image/jpeg';

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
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
              child: pdf == null
                  ? InteractiveViewer(
                      child: Center(child: Image.memory(widget.bytes)))
                  : PdfViewPinch(controller: pdf!),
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
                        onPressed: () => FilePicker.saveFile(
                            fileName: _fileName, bytes: widget.bytes),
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
                        onPressed: () => SharePlus.instance.share(ShareParams(
                          files: [
                            XFile.fromData(widget.bytes, mimeType: _mime)
                          ],
                          fileNameOverrides: [_fileName],
                        )),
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
