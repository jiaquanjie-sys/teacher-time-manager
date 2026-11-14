import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:salary_rules/salary_rules.dart';

/// `dart compile js` 的入口：把 JSON 入口挂到全局 `salaryRulesHandleJsonRequest`，
/// 由服务端 `server/src/salary-engine.mjs` 加载。只做转接，不含任何计算逻辑。
void main() {
  globalContext.setProperty(
    'salaryRulesHandleJsonRequest'.toJS,
    ((JSString request) => handleJsonRequest(request.toDart).toJS).toJS,
  );
}
