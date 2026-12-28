import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../i18n.dart';

/// Sources an attachment can come from. Camera and gallery only
/// make sense when an image type is allowed; documents always
/// come from the file picker.
enum AttachmentSource { camera, gallery, files }

const _imageExtensions = {'jpg', 'jpeg', 'png', 'webp'};

/// Which sources to offer for [extensions]: camera and gallery
/// when an image is allowed, files always (it is the only way
/// to reach documents, and images saved in Files too).
List<AttachmentSource> attachmentSources(List<String> extensions) {
  final hasImage = extensions.any(
    (e) => _imageExtensions.contains(e.toLowerCase()),
  );
  return [
    if (hasImage) AttachmentSource.camera,
    if (hasImage) AttachmentSource.gallery,
    AttachmentSource.files,
  ];
}

/// Bottom sheet asking where the attachment comes from, in the
/// app's sheet style. Returns null when dismissed.
Future<AttachmentSource?> showAttachmentSourceSheet(
  BuildContext context,
  List<String> extensions,
) {
  final sources = attachmentSources(extensions);
  // A single possible source (documents only) needs no choice.
  if (sources.length == 1) return Future.value(sources.single);
  final ar = Localizations.localeOf(context).languageCode == 'ar';
  final labels = {
    AttachmentSource.camera: (
      Icons.photo_camera_outlined,
      ar ? 'الكاميرا' : 'Camera',
    ),
    AttachmentSource.gallery: (
      Icons.photo_library_outlined,
      ar ? 'الاستوديو' : 'Gallery',
    ),
    AttachmentSource.files: (Icons.folder_outlined, ar ? 'الملفات' : 'Files'),
  };
  return showModalBottomSheet<AttachmentSource>(
    context: context,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (c) {
      final theme = Theme.of(c);
      final dark = theme.brightness == Brightness.dark;
      final soft = dark
          ? theme.colorScheme.surfaceContainerHighest
          : const Color(0xfff2f4f7);
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(
                color: theme.colorScheme.outlineVariant,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    t(c, 'Choose source'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => Navigator.pop(c),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (final source in sources)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: soft,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => Navigator.pop(c, source),
                    child: SizedBox(
                      height: 56,
                      child: Row(
                        children: [
                          const SizedBox(width: 14),
                          Icon(labels[source]!.$1, size: 22),
                          const SizedBox(width: 12),
                          Text(
                            labels[source]!.$2,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}

Future<PlatformFile> _platformFile(XFile file) async {
  final bytes = await file.readAsBytes();
  var name = file.name;
  if (!name.contains('.')) name = '$name.jpg';
  return PlatformFile(
    name: name,
    size: bytes.length,
    bytes: bytes,
    path: file.path,
  );
}

/// The one attachment entry point for the whole app: asks for
/// the source (camera / gallery / files, as the allowed types
/// permit) and returns the picked files with bytes, or null
/// when the user cancels at any step. [extensions] are the
/// caller's allowed types, unchanged.
Future<List<PlatformFile>?> pickAttachmentFiles(
  BuildContext context, {
  required List<String> extensions,
  bool allowMultiple = false,
}) async {
  final source = await showAttachmentSourceSheet(context, extensions);
  if (source == null) return null;
  switch (source) {
    case AttachmentSource.camera:
      final shot = await ImagePicker().pickImage(
        source: ImageSource.camera,
        maxWidth: 1920,
        imageQuality: 85,
      );
      if (shot == null) return null;
      return [await _platformFile(shot)];
    case AttachmentSource.gallery:
      final picker = ImagePicker();
      final picked = allowMultiple
          ? await picker.pickMultiImage(maxWidth: 1920, imageQuality: 85)
          : [
              if (await picker.pickImage(
                    source: ImageSource.gallery,
                    maxWidth: 1920,
                    imageQuality: 85,
                  )
                  case final one?)
                one,
            ];
      if (picked.isEmpty) return null;
      return [for (final file in picked) await _platformFile(file)];
    case AttachmentSource.files:
      final result = await FilePicker.pickFiles(
        allowMultiple: allowMultiple,
        type: FileType.custom,
        allowedExtensions: extensions,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return null;
      return result.files;
  }
}
