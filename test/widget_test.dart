import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:month_budget/model.dart';
import 'package:month_budget/main.dart';

void main() {
  Entry entry(int n, EntryType type, int cents, int day, [int hour = 0]) =>
      Entry(
        id: '$n',
        sequence: n,
        type: type,
        amount: cents,
        time: DateTime(2026, 12, day, hour),
        createdAt: DateTime(2026, 12, day, hour),
        updatedAt: DateTime(2026, 12, day, hour),
      );
  test('零点设置余额、日内扣除和次日增加生活费', () {
    final set = entry(1, EntryType.setBalance, 150000, 11);
    var s = MonthStats('2026-12', MonthData(240000, [set]));
    expect(s.balance, 150000);
    // A manual update at midnight belongs to the new day: 2400 / 21 - 900.
    expect(s.daily(DateTime(2026, 12, 11)), '-785.71');
    expect(s.plannedForDay(11), '1548.39');
    expect(s.surplusForDay(11, s.balance), '-48.39');
    final deduct = entry(2, EntryType.deduct, 5000, 11, 12);
    s = MonthStats('2026-12', MonthData(240000, [set, deduct]));
    expect(s.daily(DateTime(2026, 12, 11, 12)), '-835.71');
    s = MonthStats(
      '2026-12',
      MonthData(240000, [set, deduct, entry(3, EntryType.increase, 30000, 12)]),
    );
    expect(s.total, 270000);
    expect(s.balance, 175000);
    expect(s.daily(DateTime(2026, 12, 12)), '87.50');
    expect(s.manualPoints[1].cents, 150000);
    expect(s.points.map((p) => p.cents), [270000, 180000, 175000, 175000]);

    // 31 天共 3100 元，前 15 天花了 1450 元，16 日先用当天的 100 元。
    final month = MonthData(250000, [
      entry(1, EntryType.deduct, 145000, 15),
      entry(2, EntryType.increase, 60000, 15, 23),
    ]);
    final today = MonthStats('2026-12', month, asOf: DateTime(2026, 12, 16));
    expect(today.currentSurplus, '50.00');
    expect(today.surplusForDay(16, 155000), '50.00');
    expect(today.surplusForDay(16, 154900), '49.00');
    expect(today.surplusForDay(16, 150000), '0.00');
    expect(today.surplusForDay(16, 149900), '-1.00');
    expect(parseMoney('0.29') + parseMoney('0.01'), 30);
    expect(() => parseMoney('1.001'), throwsFormatException);
  });
  test('同小时排序、历史冲突与零预算', () {
    final m = MonthData(10000, [
      entry(3, EntryType.deduct, 2000, 2),
      entry(1, EntryType.setBalance, 8000, 2),
      entry(2, EntryType.increase, 1000, 2),
    ]);
    expect(MonthStats('2026-12', m).points.map((p) => p.cents), [
      11000,
      9000,
      9000,
      7000,
    ]);
    expect(
      () => MonthStats(
        '2026-12',
        MonthData(0, [entry(1, EntryType.deduct, 1, 2)]),
      ).points,
      throwsFormatException,
    );
    expect(ratio(1, 0), '—');
    expect(MonthStats('2024-02', MonthData(0)).days, 29);
    expect(MonthStats('2025-02', MonthData(0)).days, 28);
    expect(MonthStats('2026-12', m).daily(DateTime(2027, 1, 1)), '—');
  });
  test('退款重新分摊余额，但保留今日全部扣款', () {
    final entries = [
      entry(1, EntryType.setBalance, 61000, 21, 23),
      entry(2, EntryType.setBalance, 60000, 22),
      entry(3, EntryType.setBalance, 70000, 22, 10),
      entry(4, EntryType.setBalance, 69000, 22, 10),
    ];
    final now = DateTime(2026, 12, 22, 11);
    final stats = MonthStats('2026-12', MonthData(240000, entries));
    expect(stats.daily(now), '50.00');
    expect(stats.balance, 69000);
    expect(stats.total, 240000);
    expect(stats.extra, 0);
    expect(stats.daily(DateTime(2026, 12, 23)), '76.67');
    expect(
      MonthStats(
        '2026-12',
        MonthData(240000, entries),
        reserve: 5000,
      ).daily(now),
      '45.00',
    );

    final updated = MonthStats(
      '2026-12',
      MonthData(240000, [
        ...entries,
        entry(5, EntryType.setBalance, 71000, 22, 12),
        entry(6, EntryType.increase, 3000, 22, 13),
        entry(7, EntryType.deduct, 500, 22, 14),
      ]),
    );
    expect(updated.daily(DateTime(2026, 12, 22, 15)), '49.00');
    expect(updated.total, 243000);
  });
  testWidgets('首页首屏按钮与窄屏布局', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = BudgetStore();
    await tester.pumpWidget(MaterialApp(home: HomePage(store: store)));
    expect(find.text('添加数据'), findsOneWidget);
    expect(tester.getBottomLeft(find.text('添加数据')).dy, lessThan(800));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
