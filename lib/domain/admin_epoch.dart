/// Server-controlled invalidation fence. Legacy metadata/payloads are epoch 0.
/// Never increment this value on an ordinary client or from a local backup.
int parseAdminEpoch(Object? raw) {
  if (raw == null) return 0;
  if (raw is! int || raw < 0 || raw > 9007199254740991) {
    throw const FormatException('Phiên bản quản trị không hợp lệ.');
  }
  return raw;
}

class AdminEpochChanged implements Exception {
  const AdminEpochChanged();
  @override
  String toString() => 'Dữ liệu đã được Super Admin điều chỉnh. '
      'Hãy đối chiếu giao dịch cũ trước khi gửi lại.';
}

void requireAdminEpoch(int expected, int current) {
  if (expected != current) throw const AdminEpochChanged();
}

bool canUseIncrementalAdminEpoch(int checkpoint, int current) =>
    checkpoint == current;
