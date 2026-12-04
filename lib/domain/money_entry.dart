import 'business_ledger.dart';
import 'shop.dart';

/// A money document of the shared ledger dialog together with the conditions it
/// was made under. It is kept on the device under its own ID before it is sent;
/// every send, including a later manual one, requires the same conditions.
class MoneyEntry {
  static const outflows = {'expense', 'otherExpense', 'capitalOut'};
  static const inflows = {'otherIncome', 'capitalIn'};

  /// They state what a fund holds at the moment of writing.
  static const checkpoints = {'fundOpen', 'fundClose'};
  static const kinds = {
    ...outflows,
    ...inflows,
    ...checkpoints,
    'fundTransfer',
    'supplierPay',
    'salaryPay',
  };

  final String kind, ref, label, method, note, date;
  final int amount;

  /// What a second document for the same money would be about. While one is
  /// unresolved on this device, no other with the same subject is made.
  final String subject;

  /// Openings and checks of each touched fund when the document was made.
  final Map<String, int> fundChecks;

  /// Documents with this subject, amount and fund when it was made.
  final int matching;

  /// supplierPay: the supplier of the bill; salaryPay: the worker and period.
  final String? party;

  /// supplierPay: what was still owed on the bill.
  final int? due;

  /// salaryPay: the salary and what had been paid of it.
  final int? salary, advance;

  final DateTime createdAt;

  const MoneyEntry({
    required this.kind,
    required this.ref,
    required this.label,
    required this.amount,
    required this.method,
    required this.note,
    required this.date,
    required this.subject,
    required this.fundChecks,
    required this.matching,
    required this.createdAt,
    this.party,
    this.due,
    this.salary,
    this.advance,
  });

  bool get isCheckpoint => checkpoints.contains(kind);

  /// A balance counted earlier is not a balance counted at the time of a resend.
  bool get resendable => !isCheckpoint;

  Set<String> get funds => fundsOf(kind, method);

  static Set<String> fundsOf(String kind, String method) =>
      kind == 'fundTransfer' ? const {'cash', 'bank'} : {method};

  static String supplierSubject(String supplierId) => 'supplier:$supplierId';

  static String _name(Object? value) => '$value'.trim().toLowerCase();

  static Json? _bill(ShopData d, String ref) =>
      BusinessLedger.of(d, 'supplierBill').where((r) => r['id'] == ref).firstOrNull;

  static Json? _payroll(ShopData d, String ref) =>
      d.payroll.where((r) => r['id'] == ref).firstOrNull;

  static String subjectOf(ShopData d, String kind, String ref, String method) {
    if (outflows.contains(kind)) return 'out';
    if (inflows.contains(kind)) return 'in';
    if (checkpoints.contains(kind)) return 'checkpoint:$method';
    if (kind == 'supplierPay') {
      final bill = _bill(d, ref);
      if (bill == null) return 'bill:$ref';
      final id = BusinessLedger.supplierForBill(d, bill);
      return id == null ? 'name:${_name(bill['label'])}' : supplierSubject(id);
    }
    if (kind == 'salaryPay') {
      final row = _payroll(d, ref);
      return row == null ? 'payroll:$ref' : 'worker:${_name(row['name'])}';
    }
    return 'transfer';
  }

  static int _matching(
    ShopData d,
    String subject,
    int amount,
    String method,
  ) => d.businessEntries.where((r) {
    final kind = '${r['kind']}';
    return kinds.contains(kind) &&
        r['amount'] == amount &&
        r['method'] == method &&
        subjectOf(d, kind, '${r['ref']}', method) == subject;
  }).length;

  static String? _partyOf(ShopData d, String kind, String ref) {
    if (kind == 'supplierPay') {
      final bill = _bill(d, ref);
      if (bill == null) throw StateError('Không tìm thấy công nợ phiếu nhập.');
      return BusinessLedger.supplierForBill(d, bill) ?? '';
    }
    if (kind == 'salaryPay') {
      final row = _payroll(d, ref);
      if (row == null) throw StateError('Không tìm thấy kỳ lương.');
      return '${row['name']} · ${row['period']}';
    }
    return null;
  }

  /// Reads the conditions from [d], the data the person is looking at.
  factory MoneyEntry.capture(
    ShopData d, {
    required String kind,
    required String ref,
    required String label,
    required int amount,
    required String method,
    required String note,
    required String date,
    DateTime? createdAt,
  }) {
    if (!kinds.contains(kind)) {
      throw ArgumentError('Loại chứng từ này không dùng cách lưu này.');
    }
    if (!['cash', 'bank'].contains(method)) {
      throw ArgumentError('Cần số tiền dương và phương thức thực tế.');
    }
    final subject = subjectOf(d, kind, ref, method);
    final party = _partyOf(d, kind, ref);
    final payroll = kind == 'salaryPay' ? _payroll(d, ref) : null;
    return MoneyEntry(
      kind: kind,
      ref: ref,
      label: label,
      amount: amount,
      method: method,
      note: note,
      date: date,
      subject: subject,
      fundChecks: {
        for (final fund in fundsOf(kind, method))
          fund: BusinessLedger.fundChecks(d, fund),
      },
      matching: _matching(d, subject, amount, method),
      party: party,
      due: kind == 'supplierPay'
          ? BusinessLedger.supplierDue(d, _bill(d, ref)!)
          : null,
      salary: payroll?['salary'] as int?,
      advance: payroll?['advance'] as int?,
      createdAt: createdAt ?? DateTime.now().toUtc(),
    );
  }

  /// Refuses instead of adjusting: the amount, the date and the document it
  /// pays are never changed to fit newer data.
  void requireConditions(ShopData d, {required bool resend}) {
    if (resend && !resendable) {
      throw StateError(
        'Đặt số dư và kiểm quỹ không gửi lại. Đếm tiền và lập chứng từ mới sau '
        'khi khóa mã chứng từ này.',
      );
    }
    for (final fund in funds) {
      if (BusinessLedger.fundChecks(d, fund) != fundChecks[fund]) {
        throw StateError(
          'Quỹ ${fund == 'cash' ? 'tiền mặt' : 'ngân hàng'} đã được đặt số dư '
          'hoặc kiểm tra sau khi lập chứng từ. Không ghi vào kỳ đã kiểm.',
        );
      }
    }
    if (kind == 'supplierPay') {
      final bill = _bill(d, ref);
      if (bill == null ||
          (BusinessLedger.supplierForBill(d, bill) ?? '') != party ||
          BusinessLedger.supplierDue(d, bill) != due) {
        throw StateError(
          'Công nợ phiếu nhập đã thay đổi sau khi lập chứng từ. Không ghi khoản '
          'trả này.',
        );
      }
    }
    if (kind == 'salaryPay') {
      final row = _payroll(d, ref);
      if (row == null ||
          '${row['name']} · ${row['period']}' != party ||
          row['salary'] != salary ||
          row['advance'] != advance) {
        throw StateError(
          'Kỳ lương đã thay đổi sau khi lập chứng từ. Không ghi khoản chi này.',
        );
      }
    }
    // Someone may have entered the same money again under another ID.
    if (resend && _matching(d, subject, amount, method) != matching) {
      throw StateError(
        'Đã có chứng từ cùng nhóm, cùng số tiền và quỹ được ghi sau khi lập '
        'chứng từ này. Không gửi lại; hãy đối chiếu.',
      );
    }
  }

  Json toJson() => {
    'kind': kind,
    'ref': ref,
    'label': label,
    'method': method,
    'note': note,
    'date': date,
    'subject': subject,
    'fundChecks': {
      for (final fund in fundChecks.keys.toList()..sort()) fund: fundChecks[fund],
    },
    'matching': matching,
    'party': ?party,
    'due': ?due,
    'salary': ?salary,
    'advance': ?advance,
    'createdAt': createdAt.toIso8601String(),
  };

  factory MoneyEntry.fromJson(Json json, {required int amount}) {
    final entry = MoneyEntry(
      kind: json['kind'] as String,
      ref: json['ref'] as String,
      label: json['label'] as String,
      amount: amount,
      method: json['method'] as String,
      note: json['note'] as String,
      date: json['date'] as String,
      subject: json['subject'] as String,
      fundChecks: Map<String, int>.from(json['fundChecks'] as Map),
      matching: json['matching'] as int,
      party: json['party'] as String?,
      due: json['due'] as int?,
      salary: json['salary'] as int?,
      advance: json['advance'] as int?,
      createdAt: DateTime.parse(json['createdAt'] as String),
    );
    if (!kinds.contains(entry.kind) ||
        !['cash', 'bank'].contains(entry.method) ||
        !entry.funds.every(entry.fundChecks.containsKey)) {
      throw const FormatException('Chứng từ tiền lưu trên máy không hợp lệ.');
    }
    return entry;
  }
}
