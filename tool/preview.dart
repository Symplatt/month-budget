import 'package:month_budget/balance_chart.dart';

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:month_budget/main.dart';
import 'package:month_budget/model.dart';
import 'package:month_budget/palette.dart';

void main() {
  testWidgets('本地运行界面预览和录入流程', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      for (final name in ['sans-serif', 'Ahem']) {
        final font = FontLoader(name);
        font.addFont(
          Future.value(
            ByteData.sublistView(
              await File(
                Platform.environment['MONTH_BUDGET_PREVIEW_FONT'] ??
                    r'C:\Windows\Fonts\msyh.ttc',
              ).readAsBytes(),
            ),
          ),
        );
        await font.load();
      }
      final icons = FontLoader('MaterialIcons');
      icons.addFont(
        Future.value(
          ByteData.sublistView(
            await File(
              '${File(Platform.resolvedExecutable).parent.parent.parent.path}/material_fonts/materialicons-regular.otf',
            ).readAsBytes(),
          ),
        ),
      );
      await icons.load();
    });
    String? stored;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      BudgetStore.channel,
      (call) async {
        if (call.method == 'write') {
          stored = call.arguments as String;
          return null;
        }
        return stored;
      },
    );
    final store = BudgetStore();
    final now = DateTime.now();
    final key = monthKey(now);
    await store.setBudget(key, 240000);
    await store.setReserve(60000);
    await store.saveEntry(
      key,
      EntryType.setBalance,
      210000,
      DateTime(now.year, now.month, 1),
    );
    await store.saveEntry(
      key,
      EntryType.deduct,
      25000,
      DateTime(now.year, now.month, now.day > 5 ? 5 : now.day),
    );
    await store.saveEntry(
      key,
      EntryType.setBalance,
      150000,
      DateTime(now.year, now.month, now.day, 0),
    );
    final boundary = GlobalKey();
    Future<void> capture(String name, {bool settle = true}) async {
      if (settle) await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final render =
          boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await render.toImage(pixelRatio: 2);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await Directory('preview').create();
        await File('preview/$name.png')
            .writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
    }

    for (var theme = 0; theme < 4; theme++) {
      store.theme = theme;
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            theme: Palette.all[theme].theme,
            debugShowCheckedModeBanner: false,
            locale: const Locale('zh', 'CN'),
            supportedLocales: const [Locale('zh', 'CN')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: HomePage(key: ValueKey(theme), store: store),
          ),
        ),
      );
      await capture('home-$theme');
    }
    store.theme = 0;
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: ListenableBuilder(
          listenable: store,
          builder: (_, _) => MaterialApp(
            theme: Palette.all[store.theme].theme,
            debugShowCheckedModeBanner: false,
            locale: const Locale('zh', 'CN'),
            supportedLocales: const [Locale('zh', 'CN')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: HomePage(key: const ValueKey(10), store: store),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
    for (final size in [
      const Size(320, 568),
      const Size(360, 640),
      const Size(390, 844),
      const Size(844, 390),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      final chartCard = find
          .ancestor(of: find.text('余额趋势'), matching: find.byType(Material))
          .first;
      final balanceCard = find
          .ancestor(of: find.text('当前剩余金额'), matching: find.byType(Material))
          .first;
      final chart = tester.getRect(chartCard),
          balance = tester.getRect(balanceCard);
      expect(chart.bottom, closeTo(size.height - 24 - 20, 0.1));
      if (size.width < size.height) {
        final previousSpace =
            size.height - 48 - kToolbarHeight - 20 - 8 - 12 - 48;
        final released = size.height - 48 - kToolbarHeight < 620 ? 16 : 32;
        expect(balance.height, closeTo(previousSpace * .36 - released, .1));
        expect(chart.height, closeTo(previousSpace * .64 + 48 + released, .1));
        expect(balance.left, chart.left);
        expect(balance.right, chart.right);
        expect(balance.bottom, lessThan(chart.top));
      }
      expect(find.text('添加数据').hitTestable(), findsOneWidget);
      final calendar = find.byTooltip('切换月份');
      final center = tester.getCenter(calendar);
      expect(center.dx, greaterThan(tester.getCenter(find.text('添加数据')).dx));
      expect(center.dx, lessThan(tester.getCenter(find.byTooltip('设置')).dx));
      if (size.height == 568) await capture('home-small');
      if (size.height == 640) {
        await capture('home-short');
        await tester.tap(calendar);
        await capture('calendar');
        expect(find.text('选择需要查看的月份'), findsOneWidget);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
      }
      if (size.height == 640 || size.height == 844) {
        final scroll = find.byType(SingleChildScrollView).first;
        final position = tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position;
        await tester.drag(scroll, const Offset(0, -56));
        await capture(size.height == 640 ? 'budget-short' : 'budget');
        expect(position.pixels, closeTo(position.viewportDimension, .1));
        final top = find.byTooltip('返回顶部');
        expect(top, findsOneWidget);
        await tester.drag(scroll, const Offset(0, 56));
        await tester.pumpAndSettle();
        expect(position.pixels, 0);
        position.jumpTo(position.maxScrollExtent);
        await capture(size.height == 640 ? 'records-short' : 'records');
        expect(
          tester.getBottomLeft(find.byType(ListTile).last).dy,
          lessThan(tester.getTopLeft(top).dy),
        );
        if (size.height == 640) {
          final start = position.pixels;
          final drag = await tester.startGesture(tester.getCenter(scroll));
          await drag.moveBy(const Offset(0, 24));
          await tester.pump();
          final engaged = position.pixels;
          await drag.moveBy(const Offset(0, 48));
          await tester.pump();
          await drag.up();
          await capture('partial-budget');
          expect(position.pixels, closeTo(engaged - 48, .1));
          expect(position.pixels, greaterThan(start - 73));
          position.jumpTo(position.maxScrollExtent);
          await tester.pump();
          await tester.fling(scroll, const Offset(0, 80), 650);
          final released = position.pixels;
          await tester.pumpAndSettle();
          expect(position.pixels, lessThan(released));
          expect(position.pixels, greaterThan(0));
        }
        await tester.tap(top);
        await tester.pumpAndSettle();
        expect(position.pixels, 0);
      }
      expect(tester.takeException(), isNull);
    }
    tester.view.physicalSize = const Size(390, 844);
    tester.view.resetPadding();
    await tester.pumpAndSettle();
    final chart = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is ChartPainter,
    );
    final center = tester.getCenter(chart);
    final monthDays =
        (tester.widget<CustomPaint>(chart).painter as ChartPainter).range.days;
    Future<void> pinch(bool zoomIn) async {
      final left = await tester.startGesture(center - const Offset(30, 0));
      final right = await tester.startGesture(center + const Offset(30, 0));
      await left.moveBy(Offset(zoomIn ? -20 : 20, 0));
      await right.moveBy(Offset(zoomIn ? 20 : -20, 0));
      await left.up();
      await right.up();
      await tester.pump();
    }

    List<int> visibleRanges() => tester
        .widgetList<CustomPaint>(chart)
        .map((widget) => (widget.painter as ChartPainter).range.days)
        .toList();

    await capture('chart-month-view');
    await pinch(true);
    await tester.pump(const Duration(milliseconds: 45));
    expect(visibleRanges(), containsAll([monthDays, 7]));
    await capture('chart-zoom-outgoing', settle: false);
    await tester.pump(const Duration(milliseconds: 90));
    await capture('chart-zoom-transition', settle: false);
    await capture('chart-week-view');
    expect(visibleRanges(), [7]);
    await pinch(false);
    await tester.pump(const Duration(milliseconds: 60));
    expect(visibleRanges(), containsAll([7, monthDays]));
    await pinch(true);
    await tester.pumpAndSettle();
    expect(visibleRanges(), [7]);
    await pinch(false);
    await tester.pumpAndSettle();
    expect(visibleRanges(), [monthDays]);
    await tester.tap(
      find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter is ChartPainter,
      ),
    );
    await capture('chart-tooltip');
    expect(find.textContaining('实际余额 ¥'), findsOneWidget);
    await tester.tapAt(
      tester.getTopLeft(
            find.byWidgetPredicate(
              (widget) =>
                  widget is CustomPaint && widget.painter is ChartPainter,
            ),
          ) +
          const Offset(12, 200),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('实际余额 ¥'), findsNothing);
    await tester.tap(
      find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter is ChartPainter,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('实际余额 ¥'), findsOneWidget);
    await tester.tap(find.text('添加数据'));
    await capture('entry');
    expect(find.textContaining('实际余额 ¥'), findsNothing);
    await tester.enterText(find.byType(TextField).at(1), '1500.01');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await capture('over-limit');
    expect(find.text('生活费花超喽乀(ˉεˉ乀)'), findsOneWidget);
    expect(MonthStats(key, store.data(key)).balance, 150000);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('−20'));
    await tester.pump();
    expect(find.text('20.00'), findsOneWidget);
    await tester.showKeyboard(find.byType(TextField).at(1));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(MonthStats(key, store.data(key)).balance, 148000);
    final restored = BudgetStore();
    await restored.load();
    expect(MonthStats(key, restored.data(key)).balance, 148000);
    expect(restored.quick, [1000, 2000, 5000, 10000]);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('预备款'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '100');
    await capture('reserve');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(store.reserve, 10000);
    final rollover = find.text('将每月结余归入下个月');
    await tester.tap(rollover);
    await tester.pumpAndSettle();
    expect(store.carryOver, isFalse);
    await tester.tap(rollover);
    await tester.pumpAndSettle();
    expect(store.carryOver, isTrue);
    await capture('budget-settings');
    await tester.ensureVisible(find.text('奶油暖调'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('奶油暖调'));
    await tester.pumpAndSettle();
    expect(store.theme, 1);
    await tester.pump(const Duration(seconds: 4));
    await capture('settings');
    await tester.pumpWidget(const SizedBox());
  });
}
