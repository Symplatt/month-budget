import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'chart_range.dart';
import 'model.dart';
import 'palette.dart';

class BalanceChart extends StatefulWidget {
  final MonthStats stats;
  final MonthStats? previous;
  final Palette palette;
  final double extraGap;
  const BalanceChart({
    super.key,
    required this.stats,
    this.previous,
    required this.palette,
    this.extraGap = 0,
  });

  @override
  State<BalanceChart> createState() => _BalanceChartState();
}

class _BalanceChartState extends State<BalanceChart> {
  int? selected;
  int? dismissedPointer;
  int? chartPointer;
  bool pinching = false;
  bool weekly = false;
  late ChartRange range = _range();

  ChartRange _range() => weekly
      ? ChartRange.week(widget.stats, widget.previous)
      : ChartRange.month(widget.stats);

  @override
  void didUpdateWidget(covariant BalanceChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stats.key != widget.stats.key) weekly = false;
    if (oldWidget.stats != widget.stats ||
        oldWidget.previous != widget.previous) {
      final old = range;
      range = _range();
      final i = selected;
      if (i != null &&
          (i >= range.points.length ||
              old.start != range.start ||
              old.points[i].time != range.points[i].time ||
              old.points[i].cents != range.points[i].cents)) {
        selected = null;
      }
    }
  }

  void _zoom(bool zoomIn) {
    if (weekly == zoomIn) return;
    setState(() {
      weekly = zoomIn;
      range = _range();
      selected = null;
    });
  }

  void _clear() {
    if (selected != null) setState(() => selected = null);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.stats, p = widget.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text(
              '余额趋势',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
            const Spacer(),
            Text('单位：元', style: TextStyle(fontSize: 12, color: p.muted)),
          ],
        ),
        SizedBox(height: 8 + widget.extraGap),
        Expanded(child: LayoutBuilder(builder: _plot)),
        SizedBox(height: 8 + widget.extraGap),
        Wrap(
          spacing: 16,
          runSpacing: 8,
          children: [
            legend('实际余额', p.accent, false),
            legend('初始预算', p.plan, true),
            if (s.reserve > 0) legend('预备款', p.dynamicLine, true),
          ],
        ),
      ],
    );
  }

  Widget _plot(BuildContext context, BoxConstraints box) {
    final s = widget.stats;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final plot = _Plot(range, box.biggest);
    final point = selected == null ? null : range.points[selected!];
    void select(Offset position) {
      if (pinching || range.points.isEmpty) return;
      final index = plot.nearest(position.dx);
      if (index != selected) setState(() => selected = index);
    }

    return Semantics(
      label: '余额趋势图，${weekly ? '近七日' : '整月'}，双指缩放切换范围，点按或长按左右滑动查看余额',
      child: RawGestureDetector(
        gestures: {
          _ChartPinch: GestureRecognizerFactoryWithHandlers<_ChartPinch>(
            _ChartPinch.new,
            (gesture) {
              gesture.onActive = (active) {
                pinching = active;
                if (active) _clear();
              };
              gesture.onZoom = _zoom;
            },
          ),
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            Listener(
              onPointerDown: (event) => chartPointer = event.pointer,
              onPointerCancel: (_) => _clear(),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) {
                  if (chartPointer != dismissedPointer) select(d.localPosition);
                },
                onHorizontalDragStart: (d) => select(d.localPosition),
                onHorizontalDragUpdate: (d) => select(d.localPosition),
                onLongPressStart: (d) => select(d.localPosition),
                onLongPressMoveUpdate: (d) => select(d.localPosition),
                onLongPressEnd: (_) => _clear(),
                child: TweenAnimationBuilder<double>(
                  key: ValueKey(
                    Object.hash(
                      s.key,
                      s.month.opening,
                      Object.hashAll(
                        s.month.entries.map((e) => e.toJson().toString()),
                      ),
                    ),
                  ),
                  tween: Tween(begin: 0, end: 1),
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  builder: (context, value, child) =>
                      Opacity(opacity: value, child: child),
                  child: AnimatedSwitcher(
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    // Fade through to avoid superimposing two sets of dates
                    // and balances during the change of scale.
                    switchInCurve: const Interval(.5, 1, curve: Curves.easeOut),
                    switchOutCurve: const Interval(.5, 1, curve: Curves.easeIn),
                    child: SizedBox.expand(
                      key: ValueKey(weekly),
                      child: CustomPaint(
                        painter: ChartPainter._(plot, widget.palette, selected),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (point != null)
              CustomSingleChildLayout(
                delegate: _PopupLayout(plot, point),
                child: TapRegion(
                  onTapOutside: (event) {
                    dismissedPointer = event.pointer;
                    _clear();
                  },
                  child: Material(
                    color: const Color(0xF0111111),
                    borderRadius: BorderRadius.circular(10),
                    child: SingleChildScrollView(
                      primary: false,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: DefaultTextStyle(
                        style: const TextStyle(
                          fontFamily: 'sans-serif',
                          color: Colors.white,
                          fontSize: 12,
                          height: 1.5,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              point.opening && !weekly
                                  ? '月初预算'
                                  : recordTime(point.time),
                            ),
                            const SizedBox(height: 4),
                            Text('实际余额 ¥${money(point.cents)}'),
                            Text('计划余额 ¥${point.planned}'),
                            Text('节余 / 超支 ¥${point.surplus}'),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget legend(String label, Color color, bool dashed) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(
        width: 16,
        child: Text(
          dashed ? '┄' : '━',
          style: TextStyle(color: color, fontWeight: FontWeight.w900),
        ),
      ),
      const SizedBox(width: 4),
      Text(label, style: const TextStyle(fontSize: 11)),
    ],
  );
}

// A single finger remains free to scroll the dashboard. Claim both pointers
// when the second lands so even a vertical pinch cannot turn the page.
class _ChartPinch extends OneSequenceGestureRecognizer {
  late ValueChanged<bool> onZoom;
  late ValueChanged<bool> onActive;
  final _touches = <int, Offset>{};
  double? _span;
  bool _active = false;

  @override
  String get debugDescription => 'chart pinch';

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    _touches[event.pointer] = event.localPosition;
    if (_touches.length < 2) return;
    resolve(GestureDisposition.accepted);
    if (!_active) {
      _active = true;
      onActive(true);
      _span = _distance;
    }
  }

  double get _distance =>
      (_touches.values.first - _touches.values.last).distance;

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent) {
      _touches[event.pointer] = event.localPosition;
      final start = _span;
      if (_touches.length == 2 && start != null) {
        final delta = _distance - start;
        if (delta.abs() >= math.max(12, start * .12)) {
          _span = null; // One switch per pinch, even if the fingers bounce.
          onZoom(delta > 0);
        }
      }
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _touches.remove(event.pointer);
      resolvePointer(event.pointer, GestureDisposition.rejected);
      stopTrackingPointer(event.pointer);
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    if (_active) onActive(false);
    _active = false;
    _span = null;
  }
}

class _Plot {
  final ChartRange range;
  final Rect area;
  late final axis = _axis();

  _Plot(this.range, Size size)
    : area = Rect.fromLTWH(48, 8, size.width - 60, size.height - 36);

  Offset pos(int hour, num cents) => Offset(
    area.left + hour / (range.days * 24) * area.width,
    area.bottom - cents / 100 / axis.top * area.height,
  );
  Offset point(ChartPoint p) => pos(p.hour, p.cents);

  int nearest(double dx) {
    final points = range.points;
    final hours = range.days * 24;
    final h = ((dx - area.left) / area.width * hours).clamp(0, hours);
    var index = 0;
    for (var i = 1; i < points.length; i++) {
      if ((points[i].hour - h).abs() < (points[index].hour - h).abs()) {
        index = i;
      }
    }
    // Share the hit interval between simultaneous entries, without moving
    // their actual plotted time or changing creation order.
    final hour = points[index].hour;
    var end = index + 1;
    while (end < points.length && points[end].hour == hour) {
      end++;
    }
    if (end == index + 1) return index;
    final left = index == 0 ? 0 : (points[index - 1].hour + hour) / 2;
    final right = end == points.length
        ? math.min(hours, hour + 12)
        : (hour + points[end].hour) / 2;
    return index +
        ((h - left) / (right - left) * (end - index)).floor().clamp(
          0,
          end - index - 1,
        );
  }

  ({double step, int divisions, double top}) _axis() {
    final maximum = range.maximumCents / 100;
    final rawStep = math.max(maximum / 5, 1.0);
    final power = math
        .pow(10, (math.log(rawStep) / math.ln10).floor())
        .toDouble();
    final step = [
      1,
      2,
      2.5,
      5,
      10,
    ].map((e) => e * power).firstWhere((e) => e >= rawStep);
    final divisions = math.max(1, (maximum / step).ceil());
    return (step: step, divisions: divisions, top: step * divisions);
  }
}

// Measure the real, text-scaled popup only when visible. Prefer keeping the
// selected point and guide clear, then minimize overlaps with the trend lines.
class _PopupLayout extends SingleChildLayoutDelegate {
  final _Plot plot;
  final ChartPoint point;
  _PopupLayout(this.plot, this.point);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen().deflate(const EdgeInsets.all(8));

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final selected = plot.point(point);
    // Stay inside the grid. For oversized text use the unlabelled top and
    // right margins before encroaching on the amounts or dates.
    final area = plot.area;
    final right = childSize.width <= area.width
        ? area.right - childSize.width
        : size.width - childSize.width;
    final left = math.min(area.left, right);
    final bottom = math.max(0.0, area.bottom - childSize.height);
    final top = math.min(area.top, bottom);
    final corners = [
      Offset(right, top),
      Offset(left, top),
      Offset(right, bottom),
      Offset(left, bottom),
    ];
    final boxes = corners.map((o) => (o & childSize).inflate(4)).toList();
    final scores = List<int>.filled(4, 0);
    void score(Offset a, Offset b, int weight) {
      final bounds = Rect.fromPoints(a, b).inflate(1);
      for (var i = 0; i < boxes.length; i++) {
        if (!bounds.overlaps(boxes[i])) continue;
        for (var j = 0; j <= 10; j++) {
          if (boxes[i].contains(Offset.lerp(a, b, j / 10)!)) {
            scores[i] += weight;
          }
        }
      }
    }

    for (final segment in plot.range.segments) {
      final points = segment.points;
      for (var i = 1; i < points.length; i++) {
        score(plot.point(points[i - 1]), plot.point(points[i]), 3);
      }
      score(
        plot.pos(segment.startHour, segment.startPlanCents),
        plot.pos(segment.endHour, segment.endPlanCents),
        1,
      );
      if (segment.reserve > 0) {
        score(
          plot.pos(segment.startHour, segment.reserve),
          plot.pos(segment.endHour, segment.reserve),
          1,
        );
      }
    }

    final penalty = scores.reduce(math.max) + 1;
    for (var i = 0; i < boxes.length; i++) {
      final box = boxes[i];
      if (selected.dx >= box.left && selected.dx <= box.right) {
        scores[i] += penalty;
      }
      if (box.contains(selected)) scores[i] += penalty * 2;
    }
    return corners[scores.indexOf(scores.reduce(math.min))];
  }

  @override
  bool shouldRelayout(_PopupLayout oldDelegate) =>
      plot != oldDelegate.plot || point != oldDelegate.point;
}

class ChartPainter extends CustomPainter {
  final _Plot _plot;
  final Palette p;
  final int? selected;
  ChartRange get range => _plot.range;
  ChartPainter._(this._plot, this.p, this.selected);

  @override
  void paint(Canvas canvas, Size size) {
    final area = _plot.area;
    final (:step, :divisions, top: _) = _plot.axis;
    final pos = _plot.pos;
    void label(String text, Offset at, {bool center = false}) {
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: 'sans-serif',
            fontSize: 10,
            color: p.muted,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(center ? at.dx - tp.width / 2 : at.dx, at.dy));
      tp.dispose();
    }

    final grid = Paint()
      ..color = p.muted.withValues(alpha: .12)
      ..strokeWidth = 1;
    for (var i = 0; i <= divisions; i++) {
      final y = area.bottom - i / divisions * area.height;
      canvas.drawLine(Offset(area.left, y), Offset(area.right, y), grid);
      final v = step * i;
      label(
        v >= 100000000
            ? '${(v / 100000000).toStringAsFixed(1)}亿'
            : v >= 10000
            ? '${(v / 10000).toStringAsFixed(1)}万'
            : (v % 1 == 0 ? v.toStringAsFixed(0) : v.toStringAsFixed(1)),
        Offset(0, y - 6),
      );
    }
    for (var d = 0; d <= range.days; d++) {
      final x = area.left + d / range.days * area.width;
      canvas.drawLine(Offset(x, area.bottom), Offset(x, area.bottom + 4), grid);
      if (range.days == 7) {
        if (d == range.days) break;
        final start = range.start;
        final date = DateTime(start.year, start.month, start.day + d);
        final text = d == 0 || date.day == 1
            ? '${date.month}/${date.day}'
            : '${date.day}';
        label(text, Offset(x, area.bottom + 12), center: true);
      } else if (d == 0 ||
          d == range.days ||
          (d % 5 == 0 && range.days - d > 2)) {
        label('$d', Offset(x, area.bottom + 12), center: true);
      }
    }
    void line(
      Offset a,
      Offset b,
      Color c, {
      bool dashed = false,
      double width = 1.4,
    }) {
      final paint = Paint()
        ..color = c.withValues(alpha: .82)
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round;
      if (!dashed) {
        canvas.drawLine(a, b, paint);
        return;
      }
      final distance = (b - a).distance;
      if (distance == 0) return;
      for (double i = 0; i < distance; i += 10) {
        canvas.drawLine(
          Offset.lerp(a, b, i / distance)!,
          Offset.lerp(a, b, math.min(i + 5, distance) / distance)!,
          paint,
        );
      }
    }

    for (final segment in range.segments) {
      final start = pos(segment.startHour, segment.startPlanCents);
      final end = pos(segment.endHour, segment.endPlanCents);
      line(start, end, p.plan, dashed: true);
      if (segment.reserve > 0) {
        line(
          pos(segment.startHour, segment.reserve),
          pos(segment.endHour, segment.reserve),
          p.dynamicLine,
          dashed: true,
        );
      }
      if (segment.points.isEmpty) continue;
      final first = _plot.point(segment.points.first);
      final stroke = Paint()..color = p.accent;
      if (segment.points.length == 1) {
        if (segment.points.first.hour >= segment.startHour) {
          canvas.drawCircle(first, 2.8, stroke);
        }
      } else {
        canvas.save();
        canvas.clipRect(
          Rect.fromLTRB(start.dx, area.top - 2, end.dx, area.bottom + 2),
        );
        final path = Path()..moveTo(first.dx, first.dy);
        for (final point in segment.points.skip(1)) {
          final o = _plot.point(point);
          path.lineTo(o.dx, o.dy);
        }
        canvas.drawPath(
          path,
          stroke
            ..strokeWidth = 2.8
            ..style = PaintingStyle.stroke
            ..strokeJoin = StrokeJoin.round,
        );
        canvas.restore();
      }
    }
    if (selected != null) {
      final o = _plot.point(range.points[selected!]);
      line(
        Offset(o.dx, area.top),
        Offset(o.dx, area.bottom),
        p.text,
        dashed: true,
        width: 1,
      );
      canvas.drawCircle(o, 4.5, Paint()..color = p.card);
      canvas.drawCircle(o, 3, Paint()..color = p.accent);
    }
  }

  @override
  bool shouldRepaint(covariant ChartPainter oldDelegate) =>
      range != oldDelegate.range ||
      p != oldDelegate.p ||
      selected != oldDelegate.selected;
}
