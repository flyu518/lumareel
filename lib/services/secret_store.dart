import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Stores small secrets (currently only the optional cloud translation API
/// key) outside SQLite.
///
/// - Windows: encrypted with DPAPI (`CryptProtectData`, current-user scope)
///   and written to `secrets/<name>.dpapi` in the application support folder.
/// - macOS: stored in Keychain through the `/usr/bin/security` CLI.
/// - Other platforms: a best-effort file fallback (not used by the Windows /
///   macOS targets).
class SecretStore {
  const SecretStore();

  static final List<int> _entropy = utf8.encode('lumareel.secret.v1');

  Future<File> _file(String key) async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'secrets'));
    if (!await dir.exists()) await dir.create(recursive: true);
    final safe = key.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
    return File(p.join(dir.path, '$safe.bin'));
  }

  Future<String?> read(String key) async {
    if (Platform.isWindows) {
      final file = await _file(key);
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;
      final plain = _dpapi(false, bytes);
      return utf8.decode(plain);
    }
    if (Platform.isMacOS) {
      final result = await Process.run('/usr/bin/security', [
        'find-generic-password',
        '-a',
        'lumareel',
        '-s',
        _macService(key),
        '-w',
      ]);
      if (result.exitCode == 0) return (result.stdout as String).trim();
      return null;
    }
    final file = await _file(key);
    if (!await file.exists()) return null;
    return utf8.decode(base64Decode(await file.readAsString()));
  }

  Future<void> write(String key, String value) async {
    if (Platform.isWindows) {
      final file = await _file(key);
      final encrypted = _dpapi(true, Uint8List.fromList(utf8.encode(value)));
      await file.writeAsBytes(encrypted, flush: true);
      return;
    }
    if (Platform.isMacOS) {
      final result = await Process.run('/usr/bin/security', [
        'add-generic-password',
        '-a',
        'lumareel',
        '-s',
        _macService(key),
        '-w',
        value,
        '-U',
      ]);
      if (result.exitCode != 0) {
        throw StateError(
          'Keychain write failed: ${(result.stderr as String).trim()}',
        );
      }
      return;
    }
    final file = await _file(key);
    await file.writeAsString(base64Encode(utf8.encode(value)), flush: true);
  }

  Future<void> delete(String key) async {
    if (Platform.isWindows) {
      final file = await _file(key);
      if (await file.exists()) await file.delete();
      return;
    }
    if (Platform.isMacOS) {
      await Process.run('/usr/bin/security', [
        'delete-generic-password',
        '-a',
        'lumareel',
        '-s',
        _macService(key),
      ]);
      return;
    }
    final file = await _file(key);
    if (await file.exists()) await file.delete();
  }

  String _macService(String key) => 'com.lumareel.lumareel.$key';

  /// Raw secret file path, exposed for diagnostics/tests on Windows.
  Future<File> debugSecretFile(String key) => _file(key);

  static Uint8List _dpapi(bool protect, Uint8List input) {
    final crypt32 = DynamicLibrary.open('crypt32.dll');
    final kernel32 = DynamicLibrary.open('kernel32.dll');
    final crypt = crypt32.lookupFunction<_CryptNative, _CryptDart>(
      protect ? 'CryptProtectData' : 'CryptUnprotectData',
    );
    final localFree = kernel32.lookupFunction<_LocalFreeNative, _LocalFreeDart>(
      'LocalFree',
    );

    final inputPtr = calloc<Uint8>(input.isEmpty ? 1 : input.length);
    final entropyPtr = calloc<Uint8>(_entropy.length);
    final inBlob = calloc<_DataBlob>();
    final entropyBlob = calloc<_DataBlob>();
    final outBlob = calloc<_DataBlob>();
    try {
      if (input.isNotEmpty) {
        inputPtr.asTypedList(input.length).setAll(0, input);
      }
      entropyPtr.asTypedList(_entropy.length).setAll(0, _entropy);
      inBlob.ref
        ..cbData = input.length
        ..pbData = inputPtr;
      entropyBlob.ref
        ..cbData = _entropy.length
        ..pbData = entropyPtr;
      final ok = crypt(
        inBlob,
        nullptr,
        entropyBlob,
        nullptr,
        nullptr,
        0x1,
        outBlob,
      );
      if (ok == 0) {
        throw StateError(
          'DPAPI ${protect ? 'encrypt' : 'decrypt'} failed (${kernel32.lastError()})',
        );
      }
      final dataPtr = outBlob.ref.pbData;
      final length = outBlob.ref.cbData;
      try {
        if (dataPtr == nullptr || length == 0) return Uint8List(0);
        return Uint8List.fromList(dataPtr.asTypedList(length));
      } finally {
        if (dataPtr != nullptr) localFree(dataPtr.cast());
      }
    } finally {
      calloc.free(inputPtr);
      calloc.free(entropyPtr);
      calloc.free(inBlob);
      calloc.free(entropyBlob);
      calloc.free(outBlob);
    }
  }
}

final class _DataBlob extends Struct {
  @Uint32()
  external int cbData;
  external Pointer<Uint8> pbData;
}

typedef _CryptNative = Int32 Function(
  Pointer<_DataBlob> pDataIn,
  Pointer<Void> szDataDescr,
  Pointer<_DataBlob> pOptionalEntropy,
  Pointer<Void> pvReserved,
  Pointer<Void> pPromptStruct,
  Uint32 dwFlags,
  Pointer<_DataBlob> pDataOut,
);
typedef _CryptDart = int Function(
  Pointer<_DataBlob> pDataIn,
  Pointer<Void> szDataDescr,
  Pointer<_DataBlob> pOptionalEntropy,
  Pointer<Void> pvReserved,
  Pointer<Void> pPromptStruct,
  int dwFlags,
  Pointer<_DataBlob> pDataOut,
);
typedef _LocalFreeNative = Pointer<Void> Function(Pointer<Void>);
typedef _LocalFreeDart = Pointer<Void> Function(Pointer<Void>);

extension on DynamicLibrary {
  int lastError() =>
      lookupFunction<Uint32 Function(), int Function()>('GetLastError')();
}
