import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';

/// Read public model information without collecting a device identifier.
final String? deviceModel = _readModel()
    ?.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ')
    .trim();

String? _readModel() {
  if (!Platform.isAndroid && !Platform.isIOS) return null;
  try {
    return using((arena) {
      final buffer = arena<Uint8>(256).cast<Utf8>();
      if (Platform.isAndroid) {
        final read = DynamicLibrary.open('libc.so')
            .lookupFunction<
              Int32 Function(Pointer<Utf8>, Pointer<Utf8>),
              int Function(Pointer<Utf8>, Pointer<Utf8>)
            >('__system_property_get');
        String property(String name) =>
            read(name.toNativeUtf8(allocator: arena), buffer) > 0
            ? buffer.toDartString().trim()
            : '';
        final model = property('ro.product.model');
        if (model.isEmpty) return null;
        final brand = property('ro.product.manufacturer');
        final label =
            brand.isEmpty || model.toLowerCase().startsWith(brand.toLowerCase())
            ? model
            : '$brand $model';
        return label.length <= 120 ? label : model;
      }
      final read = DynamicLibrary.process()
          .lookupFunction<
            Int32 Function(
              Pointer<Utf8>,
              Pointer<Utf8>,
              Pointer<Size>,
              Pointer<Void>,
              Size,
            ),
            int Function(
              Pointer<Utf8>,
              Pointer<Utf8>,
              Pointer<Size>,
              Pointer<Void>,
              int,
            )
          >('sysctlbyname');
      final length = arena<Size>()..value = 256;
      if (read(
            'hw.machine'.toNativeUtf8(allocator: arena),
            buffer,
            length,
            nullptr,
            0,
          ) !=
          0)
        return null;
      return buffer.toDartString();
    });
  } on ArgumentError {
    return null;
  }
}
