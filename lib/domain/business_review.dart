import 'shop.dart';
import 'business_ledger.dart';

/// Read-only management report. Never substitutes current product costs for
/// historical allocations, nor treats undated payroll totals as cash payments.
class BusinessReview {
  BusinessReview(this.rows, this.warnings, this.slowLots);
  final List<List<Object?>> rows;
  final List<String> warnings;
  final List<List<Object?>> slowLots;

  /// Calendar dates in store time (Vietnam), independent of device time zone.
  static DateTime? documentDay(Object? value) {
    if (value is! String) return null;
    final date = DateTime.tryParse(value);
    if (date == null) return null;
    final local = date.isUtc ? date.add(const Duration(hours: 7)) : date;
    return DateTime(local.year, local.month, local.day);
  }

  static bool inPeriod(Object? value, DateTime start, DateTime end) {
    final date = documentDay(value);
    final first = DateTime(start.year, start.month, start.day);
    final last = DateTime(end.year, end.month, end.day);
    return date != null && !date.isBefore(first) && !date.isAfter(last);
  }

  /// Read only the allocation saved on the invoice, including lot identifiers.
  static int? lineCost(Object? line) {
    if (line is! Map || line['area'] is! int || line['allocations'] is! List) {
      return null;
    }
    var quantity = 0;
    var total = 0;
    for (final entry in line['allocations'] as List) {
      if (entry is! Map ||
          entry['area'] is! int ||
          entry['cost'] is! int ||
          entry['lot'] is! String) {
        return null;
      }
      final units = entry['area'] as int;
      final cost = entry['cost'] as int;
      if (units <= 0 || cost < 0 || (entry['lot'] as String).startsWith('AM-')) {
        return null;
      }
      quantity += units;
      total += lineMoney(units, cost);
    }
    return quantity > 0 && quantity == line['area'] ? total : null;
  }

  static BusinessReview calculate(ShopData data, DateTime start, DateTime end,
      {DateTime? now}) {
    final warnings = <String>[];
    final first = DateTime(start.year, start.month, start.day);
    final last = DateTime(end.year, end.month, end.day);
    final parse = documentDay;
    bool within(DateTime d) {
      final day = DateTime(d.year, d.month, d.day);
      return !day.isBefore(first) && !day.isAfter(last);
    }
    int revenue = 0, cost = 0, salary = 0, paid = 0, delivery = 0;
    int unknownRevenue = 0, unknownCost = 0, unknownSalary = 0, unknownDelivery = 0;
    int returned = 0;
    for (final o in data.orders) {
      // Current active sold documents only. Returns are not a historical P&L.
      if (o['status'] == 'Đã trả hàng') {
        final d = parse(o['returnedAt']);
        final sold = parse(o['soldAt'] ?? o['at']);
        if (d == null || sold == null || within(d) || within(sold)) returned++;
      }
      if (o['status'] != 'Đã bán') continue;
      final d = parse(o['soldAt'] ?? o['at']);
      if (d == null) { unknownRevenue++; unknownCost++; continue; }
      if (!within(d)) continue;
      final total = o['total'];
      if (total is int && total >= 0) { revenue += total; } else { unknownRevenue++; }
      final lines = o['lines'];
      if (lines is! List || lines.isEmpty) { unknownCost++; continue; }
      for (final line in lines) {
        final savedCost = lineCost(line);
        if (savedCost == null) {
          unknownCost++;
        } else {
          cost += savedCost;
        }
      }
    }
    for (final p in data.payroll) {
      if (p['adminVoided'] == true && p['salary'] == 0 && p['advance'] == 0) continue;
      final m = RegExp(r'^(0?[1-9]|1[0-2])/([0-9]{4})$').firstMatch('${p['period']}');
      if (m == null) { unknownSalary++; continue; }
      final y = int.parse(m[2]!), mo = int.parse(m[1]!);
      final begin = DateTime(y, mo), finish = DateTime(y, mo + 1, 0);
      if (finish.isBefore(first) || begin.isAfter(last)) continue;
      // A monthly payroll cannot be allocated to arbitrary partial days.
      if (begin.isBefore(first) || finish.isAfter(last) || p['archived'] == true) { unknownSalary++; continue; }
      final s = p['salary'], a = p['advance'];
      if (s is! int || a is! int || s < 0 || a < 0 || a > s) { unknownSalary++; continue; }
      salary += s; paid += a;
    }
    for (final d in data.deliveries) {
      if (d['status'] != 'Đã xong') continue;
      final date = parse(d['finishedAt']);
      if (date == null) { unknownDelivery++; continue; }
      if (!within(date)) continue;
      final c = d['cost'];
      if (c is int && c >= 0) { delivery += c; } else { unknownDelivery++; }
    }
    if (unknownRevenue > 0) warnings.add('$unknownRevenue đơn thiếu ngày hoặc tổng tiền.');
    if (unknownCost > 0) warnings.add('$unknownCost dòng/đơn thiếu giá vốn hoặc phân bổ lô.');
    if (unknownSalary > 0) warnings.add('$unknownSalary kỳ lương cần đối chiếu (kỳ lẻ, đã ẩn hoặc dữ liệu thiếu).');
    if (unknownDelivery > 0) warnings.add('$unknownDelivery chuyến giao thiếu ngày hoàn tất hoặc chi phí.');
    final saleDates = {
      for (final order in data.orders)
        if (order['id'] is String) order['id']: order['soldAt'] ?? order['at'],
    };
    final hasRelevantPartial = data.businessEntries.any((row) {
      if (row['kind'] != 'partialReturn') return false;
      final returnDay = parse(row['date']);
      final soldDay = parse(saleDates[row['ref']]);
      return returnDay == null || soldDay == null ||
          within(returnDay) || within(soldDay);
    });
    if (hasRelevantPartial) warnings.add('Có trả hàng một phần: kết quả theo giá trị đơn hiện tại, không phải lịch sử chốt từng kỳ.');
    if (returned > 0) warnings.add('$returned đơn trả hàng cần đối chiếu lịch sử; báo cáo chỉ tính đơn hiện còn trạng thái Đã bán.');
    final entries = data.businessEntries.where((r) { final date = parse(r['date']); return date != null && within(date); });
    final fundOriginals = {
      for (final entry in data.businessEntries)
        if (entry['id'] is String) entry['id'] as String: entry['kind'],
    };
    int fundReversals(String kind) => BusinessLedger.sum(entries.where((r) =>
        r['kind'] == 'financeReverse' && fundOriginals[r['ref']] == kind));
    final unknownReversals = entries.where((r) =>
        r['kind'] == 'financeReverse' && !fundOriginals.containsKey(r['ref'])).length;
    if (unknownReversals > 0) {
      warnings.add('$unknownReversals chứng từ hủy quỹ thiếu bản gốc.');
    }
    final expenses = BusinessLedger.sum(entries.where((r)=>['expense','otherExpense'].contains(r['kind']))) - BusinessLedger.sum(entries.where((r)=>r['kind']=='expenseReverse')) - fundReversals('otherExpense');
    final otherIncome = BusinessLedger.sum(entries.where((r)=>r['kind']=='otherIncome')) - fundReversals('otherIncome');
    final losses = BusinessLedger.sum(entries.where((r)=>['stockLoss','stockCount'].contains(r['kind'])));
    warnings.add('Chi phí chỉ gồm chứng từ đã nhập vào sổ mới. Chưa đối chiếu đầy đủ chi phí lịch sử, thuế hoặc tiền thực tế.');
    final gross = unknownRevenue + unknownCost == 0 ? revenue - cost : null;
    final provisional = gross != null && unknownSalary + unknownDelivery == 0 && returned == 0 && !hasRelevantPartial && unknownReversals == 0 ? gross - salary - delivery - expenses - losses + otherIncome : null;
    final slowLots = <List<Object?>>[['Mã hàng', 'Mã lô', 'Tuổi lô (ngày)', 'Tồn', 'Đơn vị']];
    final clock = now ?? DateTime.now().toUtc().add(const Duration(hours: 7));
    final asOf = DateTime(clock.year, clock.month, clock.day);
    for (final p in data.products) {
      for (final l in p.lots) {
        final d = parse(l['date']), q = l['area'];
        if (d == null || q is! int || q <= 0 || l['adminVoided'] == true) continue;
        final age = asOf.difference(DateTime(d.year, d.month, d.day)).inDays;
        if (age >= 90) slowLots.add([p.code, l['id'], age, q / 10000, p.unit]);
      }
    }
    final sorted = slowLots.skip(1).toList()..sort((a,b) => (b[2] as int).compareTo(a[2] as int));
    return BusinessReview([
      ['Chỉ tiêu', 'Số tiền (đ)'],
      ['Tiền bán (đơn hiện còn Đã bán)', unknownRevenue == 0 ? revenue : null],
      ['Giá vốn đã xác định', unknownCost == 0 ? cost : null],
      ['Chênh lệch bán - vốn', gross],
      ['Lương theo kỳ', unknownSalary == 0 ? salary : null],
      ['Đã ứng/trả của các kỳ lương (không theo ngày chi)', unknownSalary == 0 ? paid : null],
      ['Lương còn phải trả', unknownSalary == 0 ? salary - paid : null],
      ['Chi phí chuyến đã hoàn tất', unknownDelivery == 0 ? delivery : null],
      ['Chi phí vận hành đã ghi', unknownReversals == 0 ? expenses : null],
      ['Hao hụt đã ghi', losses],
      if (otherIncome != 0 || unknownReversals > 0) ['Thu khác đã ghi', unknownReversals == 0 ? otherIncome : null],
      ['Kết quả tạm tính (trước thuế)', provisional],
    ], warnings, [slowLots.first, ...sorted]);
  }
}
