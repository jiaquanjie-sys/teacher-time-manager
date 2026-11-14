class AppException implements Exception {
  const AppException(this.message, {this.code, this.cause});

  final String message;
  /// 业务规则编号，如 `T-003`、`S-003`。
  final String? code;
  final Object? cause;

  @override
  String toString() => cause == null ? message : '$message ($cause)';
}
