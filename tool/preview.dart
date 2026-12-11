import 'package:month_budget/balance_chart.dart';

import 'dart:io';
import 'dart:typed_data';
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
    Future<void> capture(String name) async {
      await tester.pumpAndSettle();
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
          builder: (_, __) => MaterialApp(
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
        expect(balance.left, chart.left);
        expect(balance.right, chart.right);
        expect(balance.bottom, lessThan(chart.top));
      }
      expect(find.text('添加数据').hitTestable(), findsOneWidget);
      if (size.height == 640) await capture('home-short');
      expect(tester.takeException(), isNull);
    }
    tester.view.physicalSize = const Size(390, 844);
    tester.view.resetPadding();
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter is ChartPainter,
      ),
    );
    await capture('chart-tooltip');
    expect(find.byTooltip('关闭数据浮窗'), findsOneWidget);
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
    expect(find.byTooltip('关闭数据浮窗'), findsNothing);
    await tester.tap(
      find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter is ChartPainter,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('关闭数据浮窗'), findsOneWidget);
    await tester.tap(find.text('添加数据'));
    await capture('entry');
    expect(find.byTooltip('关闭数据浮窗'), findsNothing);
    await tester.tap(find.text('−20'));
    await tester.pump();
    expect(find.text('20.00'), findsOneWidget);
    await tester.ensureVisible(find.text('确认扣除'));
    await tester.tap(find.text('确认扣除'));
    await tester.pumpAndSettle();
    expect(MonthStats(key, store.data(key)).balance, 148000);
    final restored = BudgetStore();
    await restored.load();
    expect(MonthStats(key, restored.data(key)).balance, 148000);
    expect(restored.quick, [1000, 2000, 5000, 10000]);
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('奶油暖调'));
    await tester.pumpAndSettle();
    expect(store.theme, 1);
    await tester.pump(const Duration(seconds: 4));
    await capture('settings');
    await tester.pumpWidget(const SizedBox());
  });
}
