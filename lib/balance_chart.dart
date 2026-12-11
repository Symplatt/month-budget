import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'model.dart';
import 'palette.dart';

class BalanceChart extends StatefulWidget {
  final MonthStats stats;
  final Palette palette;
  const BalanceChart({super.key, required this.stats, required this.palette});
  @override
  State<BalanceChart> createState() => _BalanceChartState();
}

class _BalanceChartState extends State<BalanceChart> {
  int? selected;
  int? dismissedPointer;
  int? chartPointer;
  @override
  void didUpdateWidget(covariant BalanceChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stats != widget.stats) selected = null;
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.stats, p = widget.palette;
    final point = selected == null
        ? null
        : s.points[selected!.clamp(0, s.points.length - 1)];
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
        const SizedBox(height: 8),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              void select(Offset position) {
                final h =
                    ((position.dx - 48) / (box.maxWidth - 60) * s.days * 24)
                        .clamp(0, s.days * 24);
                var index = 0;
                for (var i = 1; i < s.points.length; i++) {
                  if ((s.points[i].hour - h).abs() <=
                      (s.points[index].hour - h).abs()) {
                    index = i;
                  }
                }
                setState(() => selected = index);
              }

              final chart = Semantics(
                label: '余额趋势图，可点击或横向滑动选择记录，下方记录列表提供完整明细',
                child: Listener(
                  onPointerDown: (event) => chartPointer = event.pointer,
                  child: GestureDetector(
                    onTapDown: (d) {
                      if (chartPointer != dismissedPointer)
                        select(d.localPosition);
                    },
                    onHorizontalDragUpdate: (d) => select(d.localPosition),
                    child: SizedBox(
                      height: box.maxHeight,
                      width: double.infinity,
                      child: TweenAnimationBuilder<double>(
                        key: ValueKey(
                          Object.hash(
                            s.key,
                            s.month.initial,
                            Object.hashAll(
                              s.month.entries.map((e) => e.toJson().toString()),
                            ),
                          ),
                        ),
                        tween: Tween(begin: 0, end: 1),
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 220),
                        builder: (context, value, child) =>
                            Opacity(opacity: value, child: child),
                        child: CustomPaint(
                          painter: ChartPainter(s, p, selected),
                        ),
                      ),
                    ),
                  ),
                ),
              );

              const popupStyle = TextStyle(
                fontFamily: 'sans-serif',
                color: Colors.white,
                fontSize: 12,
                height: 1.5,
              );
              final heading = point?.entry == null
                  ? '月初预算'
                  : recordTime(point!.entry!.time);
              final details = point == null
                  ? <String>[]
                  : [
                      '实际余额 ¥${money(point.cents)}',
                      '计划余额 ¥${s.planned(point.hour)}',
                      '节余 / 超支 ¥${s.surplus(point.hour, point.cents)}',
                    ];
              TextPainter measure(
                String text, {
                double width = double.infinity,
              }) {
                return TextPainter(
                  text: TextSpan(text: text, style: popupStyle),
                  textDirection: Directionality.of(context),
                  textScaler: MediaQuery.textScalerOf(context),
                )..layout(maxWidth: width);
              }

              // Measure the visible content; the close control keeps its 48 dp target.
              final contentWidth = details.fold<double>(
                0,
                (width, text) => math.max(width, measure(text).width),
              );
              final popupWidth = math.min(
                math.max(contentWidth, measure(heading).width + 48) + 24,
                box.maxWidth - 16,
              );
              final headingHeight = math.max(
                48.0,
                measure(heading, width: math.max(1, popupWidth - 72)).height,
              );
              final contentHeight = details.fold<double>(
                0,
                (height, text) =>
                    height + measure(text, width: popupWidth - 24).height,
              );
              final popupHeight = math.min(
                24 + headingHeight + contentHeight,
                box.maxHeight - 16,
              );
              final ceiling = ChartPainter.maximumY(s);
              final samples = <Offset>[];
              void segment(
                double h1,
                double c1,
                double h2,
                double c2,
                int weight,
              ) {
                for (var j = 0; j <= 40; j++) {
                  final t = j / 40;
                  final xy = Offset(
                    48 +
                        (h1 + (h2 - h1) * t) /
                            (s.days * 24) *
                            (box.maxWidth - 60),
                    8 +
                        (1 - (c1 + (c2 - c1) * t) / 100 / ceiling) *
                            (box.maxHeight - 36),
                  );
                  for (var k = 0; k < weight; k++) {
                    samples.add(xy);
                  }
                }
              }

              for (var i = 1; i < s.points.length; i++) {
                final a = s.points[i - 1], b = s.points[i];
                segment(
                  a.hour.toDouble(),
                  a.cents.toDouble(),
                  b.hour.toDouble(),
                  b.cents.toDouble(),
                  3,
                );
              }
              segment(0, s.total.toDouble(), s.days * 24.0, 0, 1);
              if (!s.ended(DateTime.now())) {
                segment(
                  s.hour.toDouble(),
                  s.balance.toDouble(),
                  s.days * 24.0,
                  0,
                  1,
                );
              }
              final candidates = [
                Offset(box.maxWidth - popupWidth - 8, 8),
                const Offset(8, 8),
                Offset(
                  box.maxWidth - popupWidth - 8,
                  box.maxHeight - popupHeight - 8,
                ),
                Offset(8, box.maxHeight - popupHeight - 8),
              ];
              int collisions(Offset p) => samples
                  .where(
                    (v) => Rect.fromLTWH(
                      p.dx,
                      p.dy,
                      popupWidth,
                      popupHeight,
                    ).inflate(4).contains(v),
                  )
                  .length;
              var corner = candidates.first;
              for (final candidate in candidates.skip(1)) {
                if (collisions(candidate) < collisions(corner)) {
                  corner = candidate;
                }
              }
              return Stack(
                children: [
                  Positioned.fill(child: chart),
                  if (point != null)
                    Positioned(
                      top: corner.dy,
                      left: corner.dx,
                      width: popupWidth,
                      child: TapRegion(
                        onTapOutside: (event) {
                          dismissedPointer = event.pointer;
                          setState(() => selected = null);
                        },
                        child: Material(
                          color: const Color(0xF0111111),
                          borderRadius: BorderRadius.circular(10),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(maxHeight: popupHeight),
                            child: SingleChildScrollView(
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: DefaultTextStyle(
                                  style: popupStyle,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(child: Text(heading)),
                                          IconButton(
                                            tooltip: '关闭数据浮窗',
                                            onPressed: () =>
                                                setState(() => selected = null),
                                            icon: const Icon(
                                              Icons.close,
                                              color: Colors.white,
                                              size: 16,
                                            ),
                                          ),
                                        ],
                                      ),
                                      for (final detail in details)
                                        Text(detail),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 16,
          runSpacing: 8,
          children: [
            legend('实际余额', p.accent, false),
            legend('初始预算', p.plan, true),
            legend('动态预算', p.dynamicLine, true),
          ],
        ),
      ],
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

class ChartPainter extends CustomPainter {
  final MonthStats s;
  final Palette p;
  final int? selected;
  ChartPainter(this.s, this.p, this.selected);
  static double maximumY(MonthStats s) {
    final maximum =
        math.max(s.total, s.points.map((e) => e.cents).reduce(math.max)) / 100;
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
    return step * divisions;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final area = Rect.fromLTWH(48, 8, size.width - 60, size.height - 36);
    final maximum =
        math.max(s.total, s.points.map((e) => e.cents).reduce(math.max)) / 100;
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
    final top = step * divisions;
    Offset pos(int hour, int cents) => Offset(
      area.left + hour / (s.days * 24) * area.width,
      area.bottom - cents / 100 / top * area.height,
    );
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
    }

    final grid = Paint()
      ..color = p.muted.withValues(alpha: .12)
      ..strokeWidth = 1;
    for (var i = 0; i <= divisions; i++) {
      final y = area.bottom - i / divisions * area.height;
      canvas.drawLine(Offset(area.left, y), Offset(area.right, y), grid);
      final v = step * i;
      label(
        v >= 10000
            ? '${(v / 10000).toStringAsFixed(1)}万'
            : (v % 1 == 0 ? v.toStringAsFixed(0) : v.toStringAsFixed(1)),
        Offset(0, y - 6),
      );
    }
    for (var d = 0; d <= s.days; d++) {
      final x = area.left + d / s.days * area.width;
      canvas.drawLine(Offset(x, area.bottom), Offset(x, area.bottom + 4), grid);
      if (d == 0 || d == s.days || (d % 5 == 0 && s.days - d > 2)) {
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

    line(pos(0, s.total), pos(s.days * 24, 0), p.plan, dashed: true);
    if (!s.ended(DateTime.now())) {
      line(
        pos(s.hour, s.balance),
        pos(s.days * 24, 0),
        p.dynamicLine,
        dashed: true,
      );
    }
    final path = Path()
      ..moveTo(pos(0, s.month.initial).dx, pos(0, s.month.initial).dy);
    for (final point in s.points.skip(1)) {
      final o = pos(point.hour, point.cents);
      path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = p.accent
        ..strokeWidth = 2.8
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
    final stride = math.max(1, (s.points.length / 8).ceil());
    for (var i = 0; i < s.points.length; i++) {
      if (i % stride != 0 && i != s.points.length - 1) continue;
      final point = s.points[i];
      canvas.drawCircle(
        pos(point.hour, point.cents),
        2.5,
        Paint()..color = p.accent,
      );
    }
    if (selected != null && selected! < s.points.length) {
      final point = s.points[selected!];
      final o = pos(point.hour, point.cents);
      line(
        Offset(o.dx, area.top),
        Offset(o.dx, area.bottom),
        p.muted.withValues(alpha: .4),
        dashed: true,
        width: 1,
      );
      canvas.drawCircle(o, 7, Paint()..color = p.card);
      canvas.drawCircle(o, 5, Paint()..color = p.accent);
    }
  }

  @override
  bool shouldRepaint(covariant ChartPainter oldDelegate) => true;
}
