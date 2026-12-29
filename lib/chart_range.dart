import 'dart:math' as math;

import 'model.dart';

/// The x coordinate belongs to the viewport. Monetary calculations always
/// use the original hour and budget of the month that owns the point.
class ChartPoint {
  final MonthStats _stats;
  final BalancePoint _source;
  final int hour;

  ChartPoint(this._stats, this._source, int offset)
    : hour = _source.hour + offset;

  int get cents => _source.cents;
  bool get opening => _source.hour == 0 && _source.entry == null;
  DateTime get time => _stats.pointTime(_source);
  String get planned => _stats.planned(_source.hour);
  String get surplus => _stats.surplus(_source.hour, cents);
}

/// A calendar month clipped to the visible range. A rollover starts a new
/// path so the new budget is never drawn as a change in last month's balance.
class ChartSegment {
  final MonthStats _stats;
  final int _offset;
  final int startHour, endHour, reserve;
  final double startPlanCents, endPlanCents;
  final List<ChartPoint> points;

  ChartSegment._(MonthStats stats, int offset, int hours)
    : _stats = stats,
      _offset = offset,
      startHour = math.max(0, offset),
      endHour = math.min(hours, offset + stats.days * 24),
      reserve = stats.reserve,
      points = [],
      startPlanCents = _plan(stats, math.max(0, -offset)),
      endPlanCents = _plan(stats, math.min(hours - offset, stats.days * 24)) {
    // Keep one earlier point for clipping a line that crosses the left edge.
    final source = stats.points;
    var first = 0;
    while (first + 1 < source.length && source[first + 1].hour + offset < 0) {
      first++;
    }
    for (
      var i = first;
      i < source.length && source[i].hour + offset < endHour;
      i++
    ) {
      points.add(ChartPoint(stats, source[i], offset));
    }
  }

  static double _plan(MonthStats stats, int hour) {
    final hours = stats.days * 24;
    return stats.total * (hours - hour) / hours;
  }
}

class ChartRange {
  final DateTime start;
  final int days;
  final List<ChartSegment> segments;
  late final List<ChartPoint> points = [
    for (final segment in segments)
      for (final point in segment.points)
        if (point.hour >= 0) point,
  ];
  final int maximumCents;
  final double averageCents;
  final String averageLabel;
  late final List<int?> spendingCents = _visibleSpending();
  late final int spendingMaximumCents = spendingCents.whereType<int>().fold(
    averageCents.ceil(),
    math.max,
  );

  List<int?> _visibleSpending() {
    // 跨月时按各自月份的月初余额统计。未到的日期和缺失月份不显示为零消费。
    final result = List<int?>.filled(days, null);
    for (final segment in segments) {
      final stats = segment._stats;
      final now = stats.asOf ?? DateTime.now();
      final elapsed = stats.ended(now)
          ? stats.days
          : monthKey(now) == stats.key
          ? now.day
          : 0;
      for (var h = segment.startHour; h < segment.endHour; h += 24) {
        final index = (h - segment._offset) ~/ 24;
        if (index < elapsed) result[h ~/ 24] = stats.dailySpending[index];
      }
    }
    return result;
  }

  ChartRange._(this.start, this.days, this.segments, MonthStats stats)
    : averageCents = stats.total / stats.days,
      averageLabel = ratio(stats.total, stats.days * 100),
      maximumCents = segments.fold(
        math.max(stats.total, stats.reserve),
        (highest, segment) => segment.points.fold(
          math.max(highest, segment.startPlanCents.ceil()),
          (value, point) => math.max(value, point.cents),
        ),
      );

  ChartRange.month(MonthStats stats)
    : this._(monthDate(stats.key), stats.days, [
        ChartSegment._(stats, 0, stats.days * 24),
      ], stats);

  factory ChartRange.week(MonthStats stats, MonthStats? previous) {
    final now = stats.asOf ?? DateTime.now();
    final month = monthDate(stats.key);
    final lastDay = monthKey(now) == stats.key ? now.day : stats.days;
    // Use calendar days, independent of daylight saving transitions.
    final start = DateTime(month.year, month.month, lastDay - 6);
    final offset = (7 - lastDay) * 24;
    return ChartRange._(start, 7, [
      if (offset > 0 && previous != null && previous.key == monthKey(start))
        ChartSegment._(previous, offset - previous.days * 24, 168),
      ChartSegment._(stats, offset, 168),
    ], stats);
  }
}
