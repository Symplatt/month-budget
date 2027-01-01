import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

String monthKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}';
DateTime monthDate(String key) => DateTime.parse('$key-01');
String money(int cents) =>
    '${cents < 0 ? '-' : ''}${cents.abs() ~/ 100}.${(cents.abs() % 100).toString().padLeft(2, '0')}';
int parseMoney(String text, {bool positive = false}) {
  if (!RegExp(r'^\d{1,9}(\.\d{1,2})?$').hasMatch(text.trim())) {
    throw const FormatException('请输入有效金额，最多两位小数');
  }
  final parts = text.trim().split('.');
  final result =
      int.parse(parts[0]) * 100 +
      (parts.length == 1 ? 0 : int.parse(parts[1].padRight(2, '0')));
  if (positive && result <= 0) throw const FormatException('金额必须大于 0');
  return result;
}

// Keep ratios exact until their final two-decimal display; doubles are only used by the painter.
String ratio(int numerator, int denominator) {
  if (denominator == 0) return '—';
  final rounded =
      (numerator.abs() * 100 + denominator.abs() ~/ 2) ~/ denominator.abs();
  return money(numerator.sign * denominator.sign * rounded);
}

String recordTime(DateTime t) =>
    '${t.month}月${t.day}日 ${t.hour.toString().padLeft(2, '0')}:00';

enum EntryType { setBalance, deduct, increase }

extension EntryLabel on EntryType {
  String get label => switch (this) {
    EntryType.setBalance => '设置余额',
    EntryType.deduct => '扣除金额',
    EntryType.increase => '增加生活费',
  };
}

class Entry {
  final String id;
  final DateTime time, createdAt, updatedAt;
  final int sequence, amount;
  final EntryType type;
  const Entry({
    required this.id,
    required this.time,
    required this.createdAt,
    required this.updatedAt,
    required this.sequence,
    required this.amount,
    required this.type,
  });
  Map<String, dynamic> toJson() => {
    'id': id,
    'time': time.toIso8601String(),
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'sequence': sequence,
    'amount': amount,
    'type': type.name,
  };
  factory Entry.fromJson(Map<String, dynamic> j) => Entry(
    id: j['id'],
    time: DateTime.parse(j['time']),
    createdAt: DateTime.parse(j['createdAt']),
    updatedAt: DateTime.parse(j['updatedAt']),
    sequence: j['sequence'],
    amount: j['amount'],
    type: EntryType.values.byName(j['type']),
  );
}

class MonthData {
  final int initial;
  final List<Entry> entries;
  // Freeze the choice at rollover, but derive the amount from the preceding
  // month so historical corrections propagate without creating income entries.
  final bool carryFromPrevious;
  int _carried = 0;
  int get opening => initial + _carried;
  MonthData(
    this.initial, [
    List<Entry>? entries,
    this.carryFromPrevious = false,
  ]) : entries = entries ?? [];
  MonthData withoutEntry(String? id) => MonthData(
    initial,
    entries.where((entry) => entry.id != id).toList(),
    carryFromPrevious,
  );
  List<Entry> get sorted => [...entries]
    ..sort((a, b) {
      final c = a.time.compareTo(b.time);
      return c == 0 ? a.sequence.compareTo(b.sequence) : c;
    });
  Map<String, dynamic> toJson() => {
    'initial': initial,
    'carryFromPrevious': carryFromPrevious,
    'entries': entries.map((e) => e.toJson()).toList(),
  };
  factory MonthData.fromJson(Map<String, dynamic> j) => MonthData(
    j['initial'],
    (j['entries'] as List).map((e) => Entry.fromJson(e)).toList(),
    j['carryFromPrevious'] ?? false,
  );
}

class BalancePoint {
  final Entry? entry;
  final int hour, cents;
  const BalancePoint(this.hour, this.cents, [this.entry]);
}

class MonthStats {
  final String key;
  final MonthData month;
  late final int days = DateTime(
    monthDate(key).year,
    monthDate(key).month + 1,
    0,
  ).day;
  late final List<BalancePoint> manualPoints = _calculate();
  late final List<BalancePoint> points = _trendPoints();
  late final List<int> dailySpending = _dailySpending();
  final DateTime? asOf;
  final int reserve;
  MonthStats(this.key, this.month, {this.asOf, this.reserve = 0});

  DateTime pointTime(BalancePoint point) {
    final start = monthDate(key);
    return point.entry?.time ??
        DateTime(start.year, start.month, 1 + point.hour ~/ 24);
  }

  // 流水仍按到账顺序验算。趋势点只补上当时尚未到账的部分，避免重复计入。
  List<BalancePoint> _trendPoints() {
    final source = _withMidnights();
    var pending = extra;
    if (pending == 0) return source;
    return source.map((point) {
      final entry = point.entry;
      if (entry != null && entry.type == EntryType.increase) {
        pending -= entry.amount;
      }
      return pending == 0
          ? point
          : BalancePoint(point.hour, point.cents + pending, entry);
    }).toList();
  }

  // Only dated views need midnight balances. Rebuild from manual entries
  // so a backdated edit cannot be undone by a stale saved balance.
  List<BalancePoint> _withMidnights() {
    final now = asOf;
    if (now == null) return manualPoints;
    final completedDays = ended(now)
        ? days
        : monthKey(now) == key
        ? now.day - 1
        : 0;
    final result = [manualPoints.first];
    var index = 1;
    for (var day = 1; day <= completedDays; day++) {
      final nextMidnight = day * 24;
      final first = index;
      while (index < manualPoints.length &&
          manualPoints[index].hour < nextMidnight) {
        result.add(manualPoints[index++]);
      }
      // 只补已结束的空白日，月初起点已覆盖 1 日零点。
      if (day > 1 && index == first) {
        result.add(BalancePoint(nextMidnight - 24, result.last.cents));
      }
    }
    result.addAll(manualPoints.skip(index));
    return result;
  }

  List<BalancePoint> _calculate() {
    var balance = month.opening;
    if (month.initial < 0) throw const FormatException('初始预算不能为负数');
    final result = [BalancePoint(0, balance)];
    for (final entry in month.sorted) {
      if (monthKey(entry.time) != key ||
          entry.amount < 0 ||
          (entry.type != EntryType.setBalance && entry.amount == 0)) {
        throw const FormatException('记录内容无效');
      }
      balance = switch (entry.type) {
        EntryType.setBalance => entry.amount,
        EntryType.deduct => balance - entry.amount,
        EntryType.increase => balance + entry.amount,
      };
      if (balance < 0) {
        throw FormatException('${recordTime(entry.time)}的扣除超过当时余额，请先修改该记录');
      }
      result.add(
        BalancePoint(
          (entry.time.day - 1) * 24 + entry.time.hour,
          balance,
          entry,
        ),
      );
    }
    return result;
  }

  late final int extra = month.entries
      .where((e) => e.type == EntryType.increase)
      .fold(0, (s, e) => s + e.amount);
  int get total => month.opening + extra;
  // 结转是月初已有的盈余，只有当月生活费（含追加）按天分配。
  int get planBudget => month.initial + extra;
  int get balance => manualPoints.last.cents;

  // 按实际录入顺序累计每次余额下降，避免退款抵消同一天的消费。
  List<int> _dailySpending() {
    final spent = List<int>.filled(days, 0);
    var previous = manualPoints.first.cents;
    for (final point in manualPoints.skip(1)) {
      final decrease = previous - point.cents;
      if (decrease > 0) spent[point.hour ~/ 24] += decrease;
      previous = point.cents;
    }
    return spent;
  }

  bool ended(DateTime now) =>
      !now.isBefore(DateTime(monthDate(key).year, monthDate(key).month + 1));
  int remainingDays(DateTime now) => ended(now)
      ? 0
      : monthKey(now) == key
      ? days - now.day + 1
      : days;
  String daily(DateTime now) {
    final remaining = remainingDays(now);
    if (remaining == 0) return '—';

    // The opening point precedes even the first manual entry at 00:00.
    final midnight = (days - remaining) * 24;
    var available = manualPoints.first.cents;
    var previous = available;
    final spentToday = dailySpending[days - remaining];
    for (final point in manualPoints.skip(1)) {
      final delta = point.cents - previous;
      if (point.hour < midnight) {
        available = point.cents;
      } else if (point.entry!.type == EntryType.increase) {
        available += delta;
      } else if (delta > 0) {
        // 退款按恢复后的余额重新分摊，保留当天已发生的全部消费。
        available = point.cents;
      }
      previous = point.cents;
    }
    // Subtract today's spending before rounding, including negative half cents.
    return ratio(available - reserve - spentToday * remaining, remaining * 100);
  }

  // 当天从零点起即计入一天额度，无须等待当天第一笔记录。
  int get _executionDay {
    final now = asOf ?? DateTime.now();
    if (ended(now)) return days;
    return monthKey(now) == key ? now.day : 0;
  }

  int _planNumerator(int day) => planBudget * (days - day);
  String plannedForDay(int day) => ratio(_planNumerator(day), days * 100);

  int _openingForDay(int day) =>
      day <= 1 ? total : points.lastWhere((p) => p.hour < (day - 1) * 24).cents;

  int _surplusCents(int day, int cents) {
    // 以整月天数为公分母。超支含今天的额度，盈余最多保留到昨日结余。
    var delta = cents * days - _planNumerator(day);
    if (delta > 0) {
      final prior = _openingForDay(day) * days - _planNumerator(day - 1);
      delta = math.min(delta, math.max(0, prior));
    }
    return delta.sign * ((delta.abs() + days ~/ 2) ~/ days);
  }

  String surplusForDay(int day, int cents) => money(_surplusCents(day, cents));

  // 月份结束后，最后一天未使用的额度也已结算。
  int get _currentSurplusCents => ended(asOf ?? DateTime.now())
      ? balance
      : _surplusCents(_executionDay, balance);
  String get currentSurplus => money(_currentSurplusCents);

  int? get surplusDirection {
    final today = _executionDay;
    if (asOf == null || today <= 1) return null;
    final previous = _surplusCents(today - 1, _openingForDay(today));
    final current = _currentSurplusCents;
    // Compare the positive amount printed next to the current label.
    return current < 0
        ? previous.compareTo(current)
        : current.compareTo(previous);
  }
}

class BudgetStore extends ChangeNotifier {
  static const channel = MethodChannel('cn.symplatt.month_budget/storage');
  Map<String, MonthData> months = {};
  int theme = 0, sequence = 0, defaultBudget = 0;
  int _savedReserve = 0;
  bool _reserveEnabled = false;
  int get savedReserve => _savedReserve;
  bool get reserveEnabled => _reserveEnabled;
  int get reserve => reserveEnabled ? savedReserve : 0;
  bool carryOver = true;
  bool initialized = false, busy = false;
  List<int> quick = [1000, 2000, 5000, 10000];
  Map<String, dynamic> encode() => {
    'schema': 1,
    'initialized': initialized,
    'theme': theme,
    'sequence': sequence,
    'defaultBudget': defaultBudget,
    'reserve': savedReserve,
    'reserveEnabled': reserveEnabled,
    'carryOver': carryOver,
    'quick': quick,
    'months': months.map((k, v) => MapEntry(k, v.toJson())),
  };
  void decode(Map<String, dynamic> j) {
    if (j['schema'] != 1) throw const FormatException('暂不支持此数据版本');
    initialized = j['initialized'];
    theme = j['theme'];
    sequence = j['sequence'];
    defaultBudget = j['defaultBudget'];
    _savedReserve = j['reserve'] ?? 0;
    // Before the switch was added, a positive amount was always in use.
    _reserveEnabled = j['reserveEnabled'] ?? (savedReserve > 0);
    carryOver = j['carryOver'] ?? true;
    quick = (j['quick'] as List).cast<int>();
    months = (j['months'] as Map<String, dynamic>).map(
      (k, v) => MapEntry(k, MonthData.fromJson(v)),
    );
    if (theme < 0 ||
        theme > 3 ||
        quick.any((v) => v <= 0) ||
        savedReserve < 0 ||
        savedReserve > 99999999999) {
      throw const FormatException('配置数据无效');
    }
    _recalculate();
  }

  String _previousKey(String key) {
    final date = monthDate(key);
    return monthKey(DateTime(date.year, date.month - 1));
  }

  void _recalculate() {
    final balances = <String, int>{};
    for (final key in months.keys.toList()..sort()) {
      final month = months[key]!;
      if (month.carryFromPrevious) {
        final prior = balances[_previousKey(key)];
        if (prior == null) throw const FormatException('缺少结转所需的上月数据');
        month._carried = prior;
      }
      balances[key] = MonthStats(key, month).balance;
    }
  }

  Future<bool> exportBackup() async =>
      await channel.invokeMethod<bool>('export', jsonEncode(encode())) ?? false;
  Future<BudgetStore?> selectBackup() async {
    final raw = await channel.invokeMethod<String>('import');
    if (raw == null) return null;
    try {
      final candidate = BudgetStore()..decode(jsonDecode(raw));
      if (candidate.sequence < 0 || candidate.defaultBudget < 0) {
        throw const FormatException();
      }
      final ids = <String>{}, seq = <int>{};
      for (final item in candidate.months.entries) {
        if (!RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(item.key)) {
          throw const FormatException();
        }
        for (final e in item.value.entries) {
          if (!ids.add(e.id) ||
              !seq.add(e.sequence) ||
              e.sequence < 1 ||
              e.sequence > candidate.sequence) {
            throw const FormatException();
          }
        }
      }
      return candidate;
    } catch (_) {
      throw const FormatException('备份文件无效或版本不受支持');
    }
  }

  Future<void> restore(BudgetStore candidate) => change(() {
    decode(candidate.encode());
    _openCurrent(DateTime.now());
  });
  Future<void> load() async {
    final raw = await channel.invokeMethod<String>('read');
    if (raw != null) decode(jsonDecode(raw));
  }

  MonthData data(String key) {
    if (months.containsKey(key)) return months[key]!;
    final prior = months.keys.where((k) => k.compareTo(key) < 0).toList()
      ..sort();
    final previous = _previousKey(key);
    final carry = carryOver && months.containsKey(previous);
    final month = MonthData(
      prior.isEmpty ? defaultBudget : months[prior.last]!.initial,
      null,
      carry,
    );
    if (carry) month._carried = MonthStats(previous, months[previous]!).balance;
    return month;
  }

  Future<void> change(void Function() action) async {
    if (busy) throw const FormatException('正在保存，请稍后');
    busy = true;
    final before = jsonEncode(encode());
    try {
      action();
      _recalculate();
      await channel.invokeMethod<void>('write', jsonEncode(encode()));
      debugPrint('Budget data saved');
    } catch (e) {
      decode(jsonDecode(before));
      debugPrint('Budget save failed (${e.runtimeType})');
      rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  void _openCurrent(DateTime now) {
    final key = monthKey(now);
    if (!initialized || months.containsKey(key)) return;
    // Opening after several months offline must handle each rollover once.
    final prior = months.keys.where((k) => k.compareTo(key) < 0).toList()
      ..sort();
    if (carryOver && prior.isNotEmpty) {
      var cursor = monthDate(prior.last);
      while (monthKey(cursor) != key) {
        cursor = DateTime(cursor.year, cursor.month + 1);
        months[monthKey(cursor)] = MonthData(
          months[prior.last]!.initial,
          null,
          true,
        );
      }
    } else {
      months[key] = data(key);
    }
  }

  Future<void> ensureCurrent(DateTime now) async {
    if (initialized && !months.containsKey(monthKey(now))) {
      await change(() => _openCurrent(now));
    }
  }

  Future<void> setReserve(int cents) => change(() {
    if (cents < 0 || cents > 99999999999) {
      throw const FormatException('预备款金额无效');
    }
    _savedReserve = cents;
    _reserveEnabled = cents > 0;
  });

  Future<void> setReserveEnabled(bool enabled) =>
      change(() => _reserveEnabled = enabled);

  Future<void> setCarryOver(bool enabled) => change(() => carryOver = enabled);

  Future<void> setBudget(String key, int cents) => change(() {
    final old = data(key);
    months[key] = MonthData(cents, old.entries, old.carryFromPrevious);
    defaultBudget = cents;
    initialized = true;
  });
  Future<void> saveEntry(
    String key,
    EntryType type,
    int amount,
    DateTime time, {
    Entry? existing,
  }) => change(() {
    final now = DateTime.now();
    if (monthKey(time) != key || time.isAfter(now)) {
      throw const FormatException('记录时间必须在本月内，且不能晚于现在');
    }
    final next = data(key).withoutEntry(existing?.id);
    final seq = existing?.sequence ?? ++sequence;
    next.entries.add(
      Entry(
        id: existing?.id ?? '${now.microsecondsSinceEpoch}-$seq',
        time: DateTime(time.year, time.month, time.day, time.hour),
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
        sequence: seq,
        amount: amount,
        type: type,
      ),
    );
    months[key] = next;
  });
  Future<void> deleteEntry(String key, Entry entry) => change(() {
    months[key] = data(key).withoutEntry(entry.id);
  });
}
