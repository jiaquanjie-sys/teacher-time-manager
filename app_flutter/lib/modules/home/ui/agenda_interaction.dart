import 'dart:ffi';
import 'dart:io';
import 'dart:ui' show ViewFocusEvent, ViewFocusState;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 课程点击当时的 Ctrl / Alt。
///
/// Windows 上不能用 [HardwareKeyboard] 的旧状态：截图、Alt+Tab 或在别的窗口松开
/// 修饰键时，抬起事件到不了本窗口。引擎只在鼠标移动时补 Ctrl/Shift，不补 Alt；
/// [HardwareKeyboard.syncKeyboardState] 也只把引擎里仍然记着的键加回来，清不掉卡住的 Alt。
/// 因此在决定「打开课程还是多选」时直接读系统当前按下状态，避免和恢复焦点后的第一次点击赛跑。
typedef AgendaPointerModifiers = ({bool control, bool alt});

@visibleForTesting
AgendaPointerModifiers Function()? debugAgendaPointerModifiersOverride;

/// GetAsyncKeyState 的高位才是当前是否按下。低位只表示「自从上次查询后曾按下」，
/// 键已经松开时仍可能为 1，不能当成还按着。
bool windowsAsyncKeyIsDown(int state) => (state & 0x8000) != 0;

AgendaPointerModifiers frameworkAgendaPointerModifiers() {
  final keyboard = HardwareKeyboard.instance;
  return (
    control: keyboard.isLogicalKeyPressed(LogicalKeyboardKey.controlLeft) ||
        keyboard.isLogicalKeyPressed(LogicalKeyboardKey.controlRight),
    alt: keyboard.isAltPressed,
  );
}

AgendaPointerModifiers sampleAgendaPointerModifiers() {
  final override = debugAgendaPointerModifiersOverride;
  if (override != null) return override();
  // 组件测试只把按键送进框架，系统键盘状态对不上。
  if (Platform.environment['FLUTTER_TEST'] == 'true') {
    return frameworkAgendaPointerModifiers();
  }
  if (Platform.isWindows) {
    final live = _windowsAgendaPointerModifiers();
    if (live != null) return live;
  }
  return frameworkAgendaPointerModifiers();
}

int Function(int)? _getAsyncKeyState;

AgendaPointerModifiers? _windowsAgendaPointerModifiers() {
  try {
    _getAsyncKeyState ??= DynamicLibrary.open('user32.dll').lookupFunction<
        Int16 Function(Int32), int Function(int)>('GetAsyncKeyState');
    final read = _getAsyncKeyState!;
    bool down(int vk) => windowsAsyncKeyIsDown(read(vk));
    return (
      control: down(0x11) || down(0xA2) || down(0xA3),
      alt: down(0x12) || down(0xA4) || down(0xA5),
    );
  } catch (_) {
    return null;
  }
}

bool agendaWindowInterrupted(AppLifecycleState state) {
  return state == AppLifecycleState.inactive ||
      state == AppLifecycleState.hidden ||
      state == AppLifecycleState.paused ||
      state == AppLifecycleState.detached;
}

/// 窗口失焦、遮挡或视图失去焦点时通知一次，用来取消未完成手势和临时浮层。
class AgendaInterruptObserver extends WidgetsBindingObserver {
  AgendaInterruptObserver(this.onInterrupt);

  final VoidCallback onInterrupt;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (agendaWindowInterrupted(state)) onInterrupt();
  }

  @override
  void didChangeViewFocus(ViewFocusEvent event) {
    if (event.state == ViewFocusState.unfocused) onInterrupt();
  }
}
