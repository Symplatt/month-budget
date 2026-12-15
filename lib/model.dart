import 'dart:convert';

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
  return '${numerator * denominator < 0 ? '-' : ''}${money(rounded)}';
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
  MonthData(this.initial, [List<Entry>? entries]) : entries = entries ?? [];
  List<Entry> get sorted => [...entries]
    ..sort((a, b) {
      final c = a.time.compareTo(b.time);
      return c == 0 ? a.sequence.compareTo(b.sequence) : c;
    });
  Map<String, dynamic> toJson() => {
    'initial': initial,
    'entries': entries.map((e) => e.toJson()).toList(),
  };
  factory MonthData.fromJson(Map<String, dynamic> j) => MonthData(
    j['initial'],
    (j['entries'] as List).map((e) => Entry.fromJson(e)).toList(),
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
  late final List<BalancePoint> points = _withMidnights();
  final DateTime? asOf;
  MonthStats(this.key, this.month, {this.asOf});

  DateTime pointTime(BalancePoint point) {
    final start = monthDate(key);
    return point.entry?.time ??
        DateTime(start.year, start.month, 1 + point.hour ~/ 24);
  }

  // Only dated views need midnight balances. Rebuild from manual entries
  // so a backdated edit cannot be undone by a stale saved balance.
  List<BalancePoint> _withMidnights() {
    final now = asOf;
    if (now == null) return manualPoints;
    final lastDay = ended(now)
        ? days
        : monthKey(now) == key
        ? now.day
        : 0;
    final result = [manualPoints.first];
    var next = 24;
    void carryThrough(int hour) {
      while (next <= hour && next < lastDay * 24) {
        result.add(BalancePoint(next, result.last.cents));
        next += 24;
      }
    }

    for (final point in manualPoints.skip(1)) {
      carryThrough(point.hour);
      result.add(point);
    }
    carryThrough((lastDay - 1) * 24);
    return result;
  }

  List<BalancePoint> _calculate() {
    var balance = month.initial;
    if (balance < 0) throw const FormatException('初始预算不能为负数');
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

  int get extra => month.entries
      .where((e) => e.type == EntryType.increase)
      .fold(0, (s, e) => s + e.amount);
  int get total => month.initial + extra;
  int get balance => points.last.cents;
  int get hour => points.last.hour;
  int get remainingHours => days * 24 - hour;
  bool ended(DateTime now) =>
      !now.isBefore(DateTime(monthDate(key).year, monthDate(key).month + 1));
  String daily(DateTime now) =>
      ended(now) ? '—' : ratio(balance * 24, remainingHours * 100);
  String planned(int h) => ratio(total * (days * 24 - h), days * 24 * 100);
  String surplus(int h, int cents) =>
      ratio(cents * days * 24 - total * (days * 24 - h), days * 24 * 100);
}

class BudgetStore extends ChangeNotifier {
  static const channel = MethodChannel('cn.symplatt.month_budget/storage');
  Map<String, MonthData> months = {};
  int theme = 0, sequence = 0, defaultBudget = 0;
  bool initialized = false, busy = false;
  List<int> quick = [1000, 2000, 5000, 10000];
  Map<String, dynamic> encode() => {
    'schema': 1,
    'initialized': initialized,
    'theme': theme,
    'sequence': sequence,
    'defaultBudget': defaultBudget,
    'quick': quick,
    'months': months.map((k, v) => MapEntry(k, v.toJson())),
  };
  void decode(Map<String, dynamic> j) {
    if (j['schema'] != 1) throw const FormatException('暂不支持此数据版本');
    initialized = j['initialized'];
    theme = j['theme'];
    sequence = j['sequence'];
    defaultBudget = j['defaultBudget'];
    quick = (j['quick'] as List).cast<int>();
    months = (j['months'] as Map<String, dynamic>).map(
      (k, v) => MapEntry(k, MonthData.fromJson(v)),
    );
    if (theme < 0 || theme > 3 || quick.any((v) => v <= 0)) {
      throw const FormatException('配置数据无效');
    }
    for (final e in months.entries) {
      MonthStats(e.key, e.value).points;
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

  Future<void> restore(BudgetStore candidate) =>
      change(() => decode(candidate.encode()));
  Future<void> load() async {
    final raw = await channel.invokeMethod<String>('read');
    if (raw != null) decode(jsonDecode(raw));
  }

  MonthData data(String key) {
    if (months.containsKey(key)) return months[key]!;
    final prior = months.keys.where((k) => k.compareTo(key) < 0).toList()
      ..sort();
    return MonthData(
      prior.isEmpty ? defaultBudget : months[prior.last]!.initial,
    );
  }

  Future<void> change(void Function() action) async {
    if (busy) throw const FormatException('正在保存，请稍后');
    busy = true;
    final before = jsonEncode(encode());
    try {
      action();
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

  Future<void> ensureCurrent(DateTime now) async {
    final key = monthKey(now);
    if (initialized && !months.containsKey(key)) {
      await change(() => months[key] = data(key));
    }
  }

  Future<void> setBudget(String key, int cents) => change(() {
    final next = MonthData(cents, data(key).entries);
    MonthStats(key, next).points;
    months[key] = next;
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
    final next = MonthData(
      data(key).initial,
      [...data(key).entries]..removeWhere((e) => e.id == existing?.id),
    );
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
    MonthStats(key, next).points;
    months[key] = next;
  });
  Future<void> deleteEntry(String key, Entry entry) => change(() {
    final next = MonthData(
      data(key).initial,
      [...data(key).entries]..removeWhere((e) => e.id == entry.id),
    );
    MonthStats(key, next).points;
    months[key] = next;
  });
}
