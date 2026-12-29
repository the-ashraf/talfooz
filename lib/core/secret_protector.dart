import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Encrypts text so only this Windows user can read it back.
abstract interface class SecretProtector {
  Uint8List protect(String text);
  String unprotect(Uint8List data);
}

final class _Blob extends Struct {
  @Uint32()
  external int size;
  external Pointer<Uint8> data;
}

typedef _CryptC = Int32 Function(Pointer<_Blob>, Pointer<Void>, Pointer<Void>,
    Pointer<Void>, Pointer<Void>, Uint32, Pointer<_Blob>);
typedef _CryptDart = int Function(Pointer<_Blob>, Pointer<Void>, Pointer<Void>,
    Pointer<Void>, Pointer<Void>, int, Pointer<_Blob>);

/// Uses the Windows Data Protection API.
class WindowsSecretProtector implements SecretProtector {
  static const _noPrompts = 1; // CRYPTPROTECT_UI_FORBIDDEN
  static final _crypt32 = DynamicLibrary.open('crypt32.dll');
  static final _encrypt =
      _crypt32.lookupFunction<_CryptC, _CryptDart>('CryptProtectData');
  static final _decrypt =
      _crypt32.lookupFunction<_CryptC, _CryptDart>('CryptUnprotectData');
  static final _free = DynamicLibrary.open('kernel32.dll').lookupFunction<
      Pointer<Void> Function(Pointer<Void>),
      Pointer<Void> Function(Pointer<Void>)>('LocalFree');

  @override
  Uint8List protect(String text) =>
      _run(_encrypt, Uint8List.fromList(text.toNativeBytes()));

  @override
  String unprotect(Uint8List data) =>
      String.fromCharCodes(_run(_decrypt, data).buffer.asUint16List());

  Uint8List _run(_CryptDart call, Uint8List bytes) => using((arena) {
    final input = arena<_Blob>();
    final output = arena<_Blob>();
    final buffer = arena<Uint8>(bytes.isEmpty ? 1 : bytes.length);
    buffer.asTypedList(bytes.length).setAll(0, bytes);
    input.ref
      ..size = bytes.length
      ..data = buffer;
    final ok = call(input, nullptr, nullptr, nullptr, nullptr, _noPrompts, output);
    if (ok == 0) throw StateError('Windows could not protect the saved login');
    final result = Uint8List.fromList(output.ref.data.asTypedList(output.ref.size));
    _free(output.ref.data.cast());
    return result;
  });
}

extension on String {
  Uint8List toNativeBytes() => Uint16List.fromList(codeUnits).buffer.asUint8List();
}
