part of 'app.dart';

/// Shared display-only widgets. Dense desktop rows fall back to the original
/// responsive detail cards for narrow viewports and accessibility preferences.
bool _uiWideTable(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= 1120 &&
    MediaQuery.textScalerOf(context).scale(14) <= 16 &&
    !VlxdDisplayPreferences.instance.largeButtons &&
    !VlxdDisplayPreferences.instance.comfortableDensity;

Widget _uiCell(String value, {Color? color, bool strong = false, bool numeric = false}) =>
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Tooltip(
        message: value,
        child: Text(value.isEmpty ? '—' : value,
          maxLines: 2, overflow: TextOverflow.ellipsis,
          textAlign: numeric ? TextAlign.end : TextAlign.start,
          style: TextStyle(color: color, fontWeight: strong ? FontWeight.w700 : FontWeight.w400)),
      ),
    );

Widget _uiColumns(List<Widget> cells, List<int> flex, {required Widget actions, double actionWidth = 200}) =>
    Row(children: [
      for (var i = 0; i < cells.length; i++) Expanded(flex: flex[i], child: cells[i]),
      SizedBox(width: actionWidth, child: actions),
    ]);

Widget _uiTableHeader(List<String> labels, List<int> flex, {String actions = 'Thao tác', double actionWidth = 200, Set<int> numeric = const {}, double rightPadding = 12, bool expandable = false}) {
  final row = _uiColumns([
    for (var i = 0; i < labels.length; i++) _uiCell(labels[i], strong: true, numeric: numeric.contains(i)),
  ], flex, actions: _uiCell(actions, strong: true), actionWidth: actionWidth);
  return Container(
    margin: const EdgeInsets.only(bottom: 6),
    decoration: BoxDecoration(color: const Color(0xFFE6EEF9), borderRadius: BorderRadius.circular(9)),
    child: expandable
      ? ListTile(contentPadding: const EdgeInsets.symmetric(horizontal: 12), title: row,
          trailing: const SizedBox(width: 24), minTileHeight: 44)
      : Padding(padding: EdgeInsets.fromLTRB(12, 8, rightPadding, 8), child: row),
  );
}

/// Consistent spacing for mixed text fields, dropdowns and date controls.
List<Widget> _uiFormChildren(List<Widget> items) {
  return [
    for (var i = 0; i < items.length; i++) ...[
      if (i > 0 && items[i - 1] is! SizedBox && items[i] is! SizedBox)
        const SizedBox(height: 12),
      if (items[i] is Padding && (items[i] as Padding).padding == const EdgeInsets.only(bottom: 16))
        (items[i] as Padding).child ?? const SizedBox.shrink()
      else items[i],
    ],
  ];
}

Widget _uiLotSection({required Key key, required bool wide, required String title, required List<Widget> children}) => wide
  ? Padding(padding: const EdgeInsets.only(top: 10), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 8), ...children,
    ]))
  : ExpansionTile(key: key, dense: true, tilePadding: EdgeInsets.zero, childrenPadding: EdgeInsets.zero, title: Text(title), children: children);

/// On large screens keep the report/list visible. Two ordinary calendar
/// pickers retain native date validation; narrow screens retain the range picker.
Future<DateTimeRange?> _uiDateRangePicker({required BuildContext context, required DateTime firstDate, required DateTime lastDate, DateTimeRange? initialDateRange}) async {
  final viewport = MediaQuery.sizeOf(context);
  if (viewport.width < 700 || viewport.height < 480) {
    return showDateRangePicker(context: context, firstDate: firstDate, lastDate: lastDate, initialDateRange: initialDateRange);
  }
  final today = DateUtils.dateOnly(DateTime.now());
  final fallback = today.isBefore(firstDate) ? firstDate : today.isAfter(lastDate) ? lastDate : today;
  var start = initialDateRange?.start ?? fallback;
  var end = initialDateRange?.end ?? fallback;
  return safeDialog<DateTimeRange>(context: context, builder: (dialog) => StatefulBuilder(builder: (ctx, set) {
    Future<void> pick(bool isStart) async {
      final selected = await showDatePicker(context: ctx, initialDate: isStart ? start : end, firstDate: isStart ? firstDate : start, lastDate: lastDate);
      if (selected == null || !ctx.mounted) return;
      set(() {
        if (isStart) {
          start = selected;
          if (end.isBefore(start)) end = start;
        } else { end = selected; }
      });
    }
    final format = DateFormat('dd/MM/yyyy');
    return AlertDialog(
      key: const ValueKey('compact-date-range'), title: const Text('Chọn khoảng thời gian'),
      content: SizedBox(width: 380, child: SingleChildScrollView(child: Column(
        mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Từ ngày'), const SizedBox(height: 6),
          OutlinedButton.icon(onPressed: () => pick(true), icon: const Icon(Icons.calendar_today_outlined), label: Text(format.format(start))),
          const SizedBox(height: 14), const Text('Đến ngày'), const SizedBox(height: 6),
          OutlinedButton.icon(onPressed: () => pick(false), icon: const Icon(Icons.calendar_today_outlined), label: Text(format.format(end))),
        ],
      ))),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')),
        FilledButton(onPressed: () => Navigator.pop(ctx, DateTimeRange(start: start, end: end)), child: const Text('Lưu'))],
    );
  }));
}

Widget _uiMetric(String label, String value, IconData icon, Color color, {VoidCallback? onTap}) =>
    Card(child: InkWell(
      onTap: onTap, borderRadius: BorderRadius.circular(12),
      child: Padding(padding: const EdgeInsets.all(10), child: LayoutBuilder(builder: (context, box) {
        final glyph = Container(width: 34, height: 34, alignment: Alignment.center,
          decoration: BoxDecoration(color: color.withValues(alpha: .10), borderRadius: BorderRadius.circular(9)),
          child: Icon(icon, color: color, size: 19));
        final content = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(label, style: const TextStyle(fontSize: 12, color: VlxdPalette.secondary)),
          const SizedBox(height: 4),
          // An amount broken between two digits reads as another amount.
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
            child: Text(value, maxLines: 1, softWrap: false,
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: color))),
        ]);
        if (box.maxWidth < 140 || MediaQuery.textScalerOf(context).scale(14) > 17) {
          return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [glyph, const SizedBox(height: 5), content]);
        }
        return Row(children: [glyph, const SizedBox(width: 9), Expanded(child: content)]);
      })),
    ));

/// Open the existing route contents in a bounded desktop dialog. Mobile keeps
/// its original full route. The route owns the same page state and actions.
Future<void> _openUiWorkspace(BuildContext context, Widget page, {double width = 1120, double height = 720}) async {
  final media = MediaQuery.sizeOf(context);
  if (media.width < 900 || media.height < 560 || MediaQuery.textScalerOf(context).scale(14) > 17) {
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));
    return;
  }
  await safeDialog<void>(context: context, builder: (dialog) => Dialog(
    clipBehavior: Clip.antiAlias,
    insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
    child: SizedBox(width: math.min(width, media.width - 48),
      height: math.min(height, media.height * .84), child: page),
  ));
}
