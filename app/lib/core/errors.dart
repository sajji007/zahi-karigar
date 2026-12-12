/// Business rule violation shown to the user (message is a translation key
/// or plain text).
class BusinessException implements Exception {
  final String message;
  BusinessException(this.message);
  @override
  String toString() => message;
}

class PermissionDenied extends BusinessException {
  final String permission;
  PermissionDenied(this.permission) : super('Permission denied: $permission');
}

class ReadOnlyModeException extends BusinessException {
  ReadOnlyModeException(String reason) : super('Read-only mode: $reason');
}

class ValidationException extends BusinessException {
  ValidationException(super.message);
}
