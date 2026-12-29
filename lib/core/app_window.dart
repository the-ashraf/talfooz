import 'dart:ffi';
import 'dart:io' show pid;

import 'package:ffi/ffi.dart';

/// Closes the app as if the user had clicked the X.
/// Flutter's own `exitApplication` crashes this app, which takes Windows 12 seconds to clean up.
void closeAppWindow() => using((arena) {
  final user32 = DynamicLibrary.open('user32.dll');
  final find = user32.lookupFunction<
      IntPtr Function(IntPtr, IntPtr, Pointer<Utf16>, Pointer<Utf16>),
      int Function(int, int, Pointer<Utf16>, Pointer<Utf16>)>('FindWindowExW');
  final owner = user32.lookupFunction<
      Uint32 Function(IntPtr, Pointer<Uint32>),
      int Function(int, Pointer<Uint32>)>('GetWindowThreadProcessId');
  final post = user32.lookupFunction<
      Int32 Function(IntPtr, Uint32, IntPtr, IntPtr),
      int Function(int, int, int, int)>('PostMessageW');
  // The class name is set in windows/runner/win32_window.cpp.
  final name = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16(allocator: arena);
  final process = arena<Uint32>();
  var window = 0;
  // Another Talfooz may be open, so close only this program's window.
  while ((window = find(0, window, name, nullptr)) != 0) {
    owner(window, process);
    if (process.value == pid) post(window, 0x0010, 0, 0); // WM_CLOSE
  }
});
