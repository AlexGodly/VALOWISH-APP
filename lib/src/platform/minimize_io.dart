import 'dart:ffi';

/// Windows' own minimise: the window plugin leaves full screen windows alone.
void minimizeWindow(int handle) {
  final show = DynamicLibrary.open('user32.dll').lookupFunction<Int32 Function(IntPtr, Int32), int Function(int, int)>('ShowWindow');
  show(handle, 6);
}
