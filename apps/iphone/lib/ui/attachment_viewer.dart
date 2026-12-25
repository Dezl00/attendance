import '../i18n.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart'
    show consolidateHttpClientResponseBytes;
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:pdfx/pdfx.dart';
import '../data/api.dart';
import 'common.dart';

final _attachmentCache = <String, Uint8List>{};

Future<void> openAppAttachment(
  BuildContext context,
  Api api,
  String path,
  String name, {
  bool save = false,
}) async {
  try {
    final cached = _attachmentCache[path];
    if (cached != null) {
      if (save) {
        await FilePicker.saveFile(fileName: name, bytes: cached);
      } else {
        await showPage(context, name, AttachmentViewer(bytes: cached));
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
    _attachmentCache[path] = bytes;
    if (!context.mounted) return;
    if (save) {
      await FilePicker.saveFile(fileName: name, bytes: bytes);
    } else {
      await showPage(context, name, AttachmentViewer(bytes: bytes));
    }
  } catch (e) {
    if (context.mounted) notify(context, issue(context, e));
  }
}

class AttachmentViewer extends StatefulWidget {
  const AttachmentViewer({super.key, required this.bytes});
  final Uint8List bytes;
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

  @override
  Widget build(BuildContext context) => pdf == null
      ? InteractiveViewer(child: Center(child: Image.memory(widget.bytes)))
      : PdfViewPinch(controller: pdf!);
}
