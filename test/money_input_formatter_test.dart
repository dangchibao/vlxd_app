import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vlxd_app/utils/money_input_formatter.dart';

void main() {
  const formatter = MoneyInputFormatter();

  TextEditingValue value(String text, int caret) => TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: caret),
  );

  test('backspace across a group separator deletes the preceding digit', () {
    final result = formatter.formatEditUpdate(
      value('12 345', 3),
      value('12345', 2),
    );
    expect(result.text, '1 345');
    expect(result.selection.baseOffset, 1);
  });

  test('forward delete across a separator deletes the following digit', () {
    final result = formatter.formatEditUpdate(
      value('12 345', 2),
      value('12345', 2),
    );
    expect(result.text, '1 245');
    expect(result.selection.baseOffset, 3);
  });

  test('typing in the middle keeps the caret beside the inserted digit', () {
    final result = formatter.formatEditUpdate(
      value('1 234', 3),
      value('1 2934', 4),
    );
    expect(result.text, '12 934');
    expect(result.selection.baseOffset, 4);
  });

  test('IME composing text is left unchanged', () {
    final input = value(
      '1234',
      4,
    ).copyWith(composing: const TextRange(start: 0, end: 4));
    expect(formatter.formatEditUpdate(value('', 0), input), input);
  });

  test('deleting a selected separator does not delete an extra digit', () {
    final old = value(
      '12 345',
      3,
    ).copyWith(selection: const TextSelection(baseOffset: 2, extentOffset: 3));
    final result = formatter.formatEditUpdate(old, value('12345', 2));
    expect(result.text, '12 345');
    expect(result.selection.baseOffset, 2);
  });

  test('whole VND preserves grouping and rejects ambiguous values', () {
    for (final input in ['150000', '150.000', '150 000', '150\u00a0000']) {
      expect(parseWholeVnd(input), 150000);
    }
    for (final input in [
      '-100',
      '1.5',
      'abc',
      '1e3',
      '1,500',
      '15 00',
      '0x10',
      '9007199254740992',
    ]) {
      expect(parseWholeVnd(input), isNull, reason: input);
      final edit = value(input, input.length);
      expect(
        const MoneyInputFormatter(strict: true)
            .formatEditUpdate(value('', 0), edit),
        edit,
      );
    }
  });

  test('strict mode can keep typing through automatic group separators', () {
    final result = const MoneyInputFormatter(strict: true)
        .formatEditUpdate(value('1 234', 5), value('1 2345', 6));
    expect(result.text, '12 345');
    expect(result.selection.baseOffset, 6);
  });
}
