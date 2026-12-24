import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

final class _DataBlob extends Struct {
  @Uint32()
  external int cbData;

  external Pointer<Uint8> pbData;
}

typedef _CryptProtectDataNative = Int32 Function(
  Pointer<_DataBlob> pDataIn,
  Pointer<Utf16> szDataDescr,
  Pointer<_DataBlob> pOptionalEntropy,
  Pointer<Void> pvReserved,
  Pointer<Void> pPromptStruct,
  Uint32 dwFlags,
  Pointer<_DataBlob> pDataOut,
);

typedef _CryptProtectDataDart = int Function(
  Pointer<_DataBlob> pDataIn,
  Pointer<Utf16> szDataDescr,
  Pointer<_DataBlob> pOptionalEntropy,
  Pointer<Void> pvReserved,
  Pointer<Void> pPromptStruct,
  int dwFlags,
  Pointer<_DataBlob> pDataOut,
);

typedef _CryptUnprotectDataNative = Int32 Function(
  Pointer<_DataBlob> pDataIn,
  Pointer<Pointer<Utf16>> ppszDataDescr,
  Pointer<_DataBlob> pOptionalEntropy,
  Pointer<Void> pvReserved,
  Pointer<Void> pPromptStruct,
  Uint32 dwFlags,
  Pointer<_DataBlob> pDataOut,
);

typedef _CryptUnprotectDataDart = int Function(
  Pointer<_DataBlob> pDataIn,
  Pointer<Pointer<Utf16>> ppszDataDescr,
  Pointer<_DataBlob> pOptionalEntropy,
  Pointer<Void> pvReserved,
  Pointer<Void> pPromptStruct,
  int dwFlags,
  Pointer<_DataBlob> pDataOut,
);

typedef _LocalFreeNative = Pointer<Void> Function(Pointer<Void> hMem);
typedef _LocalFreeDart = Pointer<Void> Function(Pointer<Void> hMem);

/// Native Windows DPAPI (crypt32.dll) encryption bound to the current Windows user.
class WindowsDpapi {
  static const int _cryptprotectUiForbidden = 0x1;

  static final DynamicLibrary _crypt32 = DynamicLibrary.open('crypt32.dll');
  static final DynamicLibrary _kernel32 = DynamicLibrary.open('kernel32.dll');

  static final _CryptProtectDataDart _cryptProtectData = _crypt32
      .lookupFunction<_CryptProtectDataNative, _CryptProtectDataDart>(
    'CryptProtectData',
  );

  static final _CryptUnprotectDataDart _cryptUnprotectData = _crypt32
      .lookupFunction<_CryptUnprotectDataNative, _CryptUnprotectDataDart>(
    'CryptUnprotectData',
  );

  static final _LocalFreeDart _localFree =
      _kernel32.lookupFunction<_LocalFreeNative, _LocalFreeDart>('LocalFree');

  static Uint8List protect(Uint8List plaintext) {
    final inBuf = calloc<Uint8>(plaintext.length);
    final inBlob = calloc<_DataBlob>();
    final outBlob = calloc<_DataBlob>();
    try {
      inBuf.asTypedList(plaintext.length).setAll(0, plaintext);
      inBlob.ref
        ..cbData = plaintext.length
        ..pbData = inBuf;

      final ok = _cryptProtectData(
        inBlob,
        nullptr,
        nullptr,
        nullptr,
        nullptr,
        _cryptprotectUiForbidden,
        outBlob,
      );
      if (ok == 0) {
        throw StateError('Windows DPAPI CryptProtectData failed.');
      }

      final outLen = outBlob.ref.cbData;
      final outPtr = outBlob.ref.pbData;
      final result = Uint8List.fromList(outPtr.asTypedList(outLen));
      _localFree(outPtr.cast<Void>());
      return result;
    } finally {
      calloc.free(inBuf);
      calloc.free(inBlob);
      calloc.free(outBlob);
    }
  }

  static Uint8List unprotect(Uint8List protectedBytes) {
    final inBuf = calloc<Uint8>(protectedBytes.length);
    final inBlob = calloc<_DataBlob>();
    final outBlob = calloc<_DataBlob>();
    try {
      inBuf.asTypedList(protectedBytes.length).setAll(0, protectedBytes);
      inBlob.ref
        ..cbData = protectedBytes.length
        ..pbData = inBuf;

      final ok = _cryptUnprotectData(
        inBlob,
        nullptr,
        nullptr,
        nullptr,
        nullptr,
        _cryptprotectUiForbidden,
        outBlob,
      );
      if (ok == 0) {
        throw StateError('Windows DPAPI CryptUnprotectData failed.');
      }

      final outLen = outBlob.ref.cbData;
      final outPtr = outBlob.ref.pbData;
      final result = Uint8List.fromList(outPtr.asTypedList(outLen));
      _localFree(outPtr.cast<Void>());
      return result;
    } finally {
      calloc.free(inBuf);
      calloc.free(inBlob);
      calloc.free(outBlob);
    }
  }
}
