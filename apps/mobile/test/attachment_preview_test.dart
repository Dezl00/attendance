import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:beyond_attendance/data/api.dart';
import 'package:beyond_attendance/ui/attachment_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==',
);

class AttachmentApi extends Api {
  AttachmentApi() : super(apiOrigin) {
    cacheOwner = 'owner-1';
    readCache = (owner, key) async => disk['$owner:$key'];
    writeCache = (owner, key, value) async => disk['$owner:$key'] = value;
    deleteCache = (owner, key) async => disk.remove('$owner:$key');
  }
  final disk = <String, dynamic>{};
  int requests = 0;
  String url =
      'https://res.cloudinary.com/demo/image/authenticated/s--abc--/w_1080,q_auto:eco/owner/a.jpg';

  @override
  Future<Uint8List> request(
    String path, {
    String method = 'GET',
    Json? body,
    Map<String, String>? query,
  }) async {
    requests++;
    expect(query?['delivery'], '1');
    if (query?['preview'] == '1') {
      return Uint8List.fromList(utf8.encode(jsonEncode({'url': url})));
    }
    return Uint8List.fromList(
      utf8.encode(
        jsonEncode({'data': 'data:image/png;base64,${base64Encode(_png)}'}),
      ),
    );
  }
}

void main() {
  setUp(() {
    resetAttachmentCachesForTest();
    attachmentUrlFetcher = null;
  });
  tearDown(() => attachmentUrlFetcher = null);

  testWidgets('viewer opens instantly before the preview arrives', (
    tester,
  ) async {
    final gate = Completer<Uint8List>();
    await tester.pumpWidget(
      MaterialApp(
        home: AttachmentViewer(
          name: 'a.png',
          loadPreview: () => gate.future,
          loadOriginal: () async => _png,
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    gate.complete(_png);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('viewer error state offers retry and recovers', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: AttachmentViewer(
          name: 'a.png',
          loadPreview: () async {
            attempts++;
            if (attempts == 1) throw const Failure('attachment_unavailable');
            return _png;
          },
          loadOriginal: () async => _png,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
    expect(attempts, 2);
  });

  test('preview uses the direct signed URL and rejects other hosts', () async {
    final api = AttachmentApi();
    Uri? fetched;
    attachmentUrlFetcher = (uri) async {
      fetched = uri;
      return _png;
    };
    final bytes = await loadAttachmentPreview(api, 'leaves/1/file');
    expect(bytes, _png);
    expect(fetched?.host, 'res.cloudinary.com');
    expect(isTrustedAttachmentUrl(Uri.parse(api.url)), isTrue);
    expect(
      isTrustedAttachmentUrl(Uri.parse('https://evil.example.com/a.jpg')),
      isFalse,
    );
    expect(
      isTrustedAttachmentUrl(
        Uri.parse('http://res.cloudinary.com/demo/a.jpg'),
      ),
      isFalse,
    );

    resetAttachmentCachesForTest();
    api.url = 'https://evil.example.com/a.jpg';
    await expectLater(
      loadAttachmentPreview(api, 'leaves/2/file'),
      throwsA(isA<Failure>()),
    );
  });

  test('disk cache serves the second open with no network', () async {
    final api = AttachmentApi();
    attachmentUrlFetcher = (uri) async => _png;
    await loadAttachmentPreview(api, 'leaves/1/file');
    // Let the best-effort disk write land.
    await Future<void>.delayed(Duration.zero);
    expect(api.requests, 1);
    expect(
      api.disk.keys.any((key) => key.contains('attachment-preview:')),
      isTrue,
    );

    // Simulate an app restart: memory gone, disk remains.
    resetAttachmentCachesForTest();
    api.requests = 0;
    attachmentUrlFetcher = (uri) async =>
        throw StateError('network must not be touched');
    final bytes = await loadAttachmentPreview(api, 'leaves/1/file');
    expect(bytes, _png);
    expect(api.requests, 0);
  });

  test('original delivery never asks for the preview transform', () async {
    final api = AttachmentApi();
    final bytes = await loadAttachmentOriginal(api, 'leaves/1/file');
    expect(bytes, _png);
    expect(api.requests, 1);
  });
}
