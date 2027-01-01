import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'calculation_help.dart';
import 'layout.dart';
import 'model.dart';
import 'palette.dart';
import 'balance_chart.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BudgetApp());
}

class BudgetApp extends StatefulWidget {
  const BudgetApp({super.key});
  @override
  State<BudgetApp> createState() => _BudgetAppState();
}

class _BudgetAppState extends State<BudgetApp> {
  final store = BudgetStore();
  bool loaded = false;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      error = null;
      loaded = false;
    });
    try {
      await store.load();
      await store.ensureCurrent(DateTime.now());
      if (mounted) setState(() => loaded = true);
    } catch (_) {
      if (mounted) setState(() => error = '无法读取本地数据。原文件已保留，请重试。');
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) => MaterialApp(
      title: '月底不吃土',
      debugShowCheckedModeBanner: false,
      theme: Palette.all[store.theme].theme,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: loaded
          ? HomePage(store: store)
          : Scaffold(
              body: Center(
                child: error == null
                    ? const CircularProgressIndicator()
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(error!),
                          const SizedBox(height: 20),
                          FilledButton(
                            onPressed: load,
                            child: const Text('重试'),
                          ),
                        ],
                      ),
              ),
            ),
    ),
  );
}

void feedback(BuildContext context, String message) =>
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
String errorMessage(Object e) =>
    e is FormatException ? e.message : '保存失败，请重试。原数据未改变。';

Future<bool?> _confirmDelete(
  BuildContext context,
  Entry entry,
) => showDialog<bool>(
  context: context,
  builder: (c) => AlertDialog(
    title: const Text('删除这条记录？'),
    scrollable: true,
    content: Text(
      '${recordTime(entry.time)} · ${entry.type.label} ¥${money(entry.amount)}\n'
      '后续余额和预算指标将重新计算。',
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(c, false),
        child: const Text('取消'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(c, true),
        child: const Text('删除'),
      ),
    ],
  ),
);

Widget panel(Palette p, Widget child, {EdgeInsets? padding}) => Material(
  color: p.card,
  shape: RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(22),
    side: BorderSide(color: p.muted.withValues(alpha: .10)),
  ),
  clipBehavior: Clip.antiAlias,
  child: Padding(
    padding: padding ?? const EdgeInsets.all(AppLayout.cardInset),
    child: child,
  ),
);
String displayMoney(String value) =>
    value.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+\.)'), (m) => '${m[1]},');
TextStyle numberStyle(double size, {Color? color}) => TextStyle(
  fontSize: size,
  fontWeight: FontWeight.w600,
  letterSpacing: -.7,
  fontFeatures: const [FontFeature.tabularFigures()],
  color: color,
);

class _DashboardScroll extends StatefulWidget {
  final double height;
  final Widget overview;
  final Widget budget;
  final List<Widget> records;

  const _DashboardScroll({
    required this.height,
    required this.overview,
    required this.budget,
    required this.records,
  });

  @override
  State<_DashboardScroll> createState() => _DashboardScrollState();
}

class _DashboardScrollState extends State<_DashboardScroll> {
  final controller = ScrollController();
  final budgetKey = GlobalKey();
  final recordsKey = GlobalKey();
  bool canPageBack = false;
  bool canPageForward = false;
  bool showTop = false;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void moveTo(double offset) {
    controller.animateTo(
      offset,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  void beginGesture(PointerDownEvent event) {
    // Only the card bounds at touch-down count, even if the drag reveals it.
    final card = budgetKey.currentContext!.findRenderObject()! as RenderBox;
    final top = card
        .localToGlobal(Offset.zero, ancestor: context.findRenderObject())
        .dy;
    canPageBack =
        top >= -0.01 && top + card.size.height <= widget.height + 0.01;
    canPageForward =
        controller.offset == 0 ||
        (canPageBack && controller.offset < widget.height - 0.01);
  }

  bool onScroll(ScrollNotification event) {
    if (event.depth != 0) return false;
    if (event is ScrollUpdateNotification) {
      if (event.dragDetails != null) {
        final delta = event.scrollDelta ?? 0;
        if (canPageForward && delta > 0) {
          moveTo(widget.height);
        } else if (canPageBack && delta < 0) {
          moveTo(0);
        }
        canPageForward = false;
        canPageBack = false;
      }
      checkRecords();
    }
    return false;
  }

  void checkRecords() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final records =
          recordsKey.currentContext!.findRenderObject()! as RenderBox;
      final top = records
          .localToGlobal(Offset.zero, ancestor: context.findRenderObject())
          .dy;
      final visible = top < widget.height && top + records.size.height > 0;
      if (visible != showTop) setState(() => showTop = visible);
    });
  }

  @override
  Widget build(BuildContext context) {
    checkRecords();
    final colors = Theme.of(context).colorScheme;
    return Stack(
      fit: StackFit.expand,
      children: [
        Listener(
          onPointerDown: beginGesture,
          child: NotificationListener<ScrollNotification>(
            onNotification: onScroll,
            child: SingleChildScrollView(
              controller: controller,
              physics: const ClampingScrollPhysics(),
              padding: const EdgeInsets.symmetric(
                horizontal: AppLayout.pageInset,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  widget.overview,
                  ConstrainedBox(
                    constraints: BoxConstraints(minHeight: widget.height),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        KeyedSubtree(key: budgetKey, child: widget.budget),
                        const SizedBox(height: 24),
                        Column(
                          key: recordsKey,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: widget.records,
                        ),
                        const SizedBox(height: AppLayout.recordsBottomGap),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          right: AppLayout.pageInset,
          bottom: AppLayout.pageInset,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 160),
            child: showTop
                ? SizedBox.square(
                    dimension: AppLayout.topButtonSize,
                    child: IconButton(
                      tooltip: '返回顶部',
                      style: IconButton.styleFrom(
                        backgroundColor: Color.alphaBlend(
                          colors.primary.withValues(alpha: .09),
                          colors.surface,
                        ),
                        foregroundColor: Color.lerp(
                          colors.primary,
                          colors.onSurface,
                          .45,
                        ),
                        side: BorderSide(
                          color: colors.primary.withValues(alpha: .32),
                        ),
                        shape: const CircleBorder(),
                      ),
                      onPressed: () => moveTo(0),
                      icon: const Icon(Icons.arrow_upward_rounded, size: 22),
                    ),
                  )
                : null,
          ),
        ),
      ],
    );
  }
}

class HomePage extends StatefulWidget {
  final BudgetStore store;
  const HomePage({super.key, required this.store});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  late String keyMonth = monthKey(DateTime.now());
  late String activeMonth = keyMonth;
  Timer? timer;
  BudgetStore get store => widget.store;
  Palette get p => Palette.all[store.theme];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    scheduleRefresh();
  }

  void scheduleRefresh() {
    timer?.cancel();
    final now = DateTime.now();
    final next = DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute + 1,
    );
    timer = Timer(next.difference(now), refreshMonth);
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refreshMonth();
  }

  Future<void> refreshMonth() async {
    scheduleRefresh();
    final now = monthKey(DateTime.now());
    try {
      await store.ensureCurrent(DateTime.now());
      if (mounted) {
        setState(() {
          if (keyMonth == activeMonth) keyMonth = now;
          activeMonth = now;
        });
      }
    } catch (e) {
      if (mounted) feedback(context, errorMessage(e));
    }
  }

  Future<void> editBudget({bool reserve = false}) async {
    final month = keyMonth;
    final date = monthDate(month);
    await showDialog<void>(
      context: context,
      builder: (_) => _AmountSettingsDialog(
        palette: p,
        icon: reserve
            ? Icons.savings_outlined
            : Icons.account_balance_wallet_outlined,
        title: reserve
            ? '设置预备款'
            : store.initialized
            ? '设置初始生活费'
            : '设置本月生活费',
        subtitle: reserve ? null : '${date.year} 年 ${date.month} 月',
        initialValue: reserve
            ? money(store.savedReserve)
            : store.initialized
            ? money(store.data(month).initial)
            : '',
        helper: reserve ? '计算今日可用时，先扣除预备款，再按剩余天数分摊。' : '新月份默认沿用此初始预算。',
        onSave: (text) {
          final amount = parseMoney(text);
          return reserve
              ? store.setReserve(amount)
              : store.setBudget(month, amount);
        },
      ),
    );
  }

  Future<void> chooseMonth() async {
    final now = DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: monthDate(keyMonth),
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDatePickerMode: DatePickerMode.year,
      helpText: '选择需要查看的月份',
      confirmText: '查看该月',
    );
    if (selected != null && mounted) {
      setState(() => keyMonth = monthKey(selected));
    }
  }

  Future<void> entrySheet({Entry? entry}) async {
    if (!store.initialized) {
      await editBudget();
      if (!store.initialized) return;
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) =>
          EntrySheet(store: store, month: keyMonth, existing: entry),
    );
  }

  Future<bool> swipeDelete(String month, Entry entry) async {
    final yes = await _confirmDelete(context, entry);
    if (yes != true || !mounted) return false;
    try {
      await store.deleteEntry(month, entry);
      if (mounted) feedback(context, '已删除记录');
      return true;
    } catch (e) {
      if (mounted) feedback(context, errorMessage(e));
      return false;
    }
  }

  Widget headerAction(
    IconData icon,
    String label,
    VoidCallback action, {
    bool showLabel = false,
  }) {
    const unit = 48.0;
    final button = SizedBox(
      height: unit,
      width: showLabel ? unit * 2 : unit,
      child: TextButton(
        onPressed: action,
        style: TextButton.styleFrom(
          foregroundColor: p.muted,
          iconSize: 20,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          textStyle: const TextStyle(
            fontFamily: 'sans-serif',
            fontSize: 14,
            fontWeight: FontWeight.w500,
            letterSpacing: 0,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon),
            if (showLabel) ...[
              const SizedBox(width: 4),
              Flexible(
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
              ),
            ],
          ],
        ),
      ),
    );
    return showLabel ? button : Tooltip(message: label, child: button);
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final s = MonthStats(
      keyMonth,
      store.data(keyMonth),
      reserve: store.reserve,
      asOf: store.months.containsKey(keyMonth) ? now : null,
    );
    final date = monthDate(keyMonth), ended = s.ended(now);
    final previousKey = monthKey(DateTime(date.year, date.month - 1));
    final previous = store.months[previousKey];
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: const Padding(
          padding: EdgeInsets.only(left: AppLayout.pageInset, right: 8),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '月底不吃土',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
            ),
          ),
        ),
        actions: [
          headerAction(Icons.add_rounded, '添加数据', entrySheet, showLabel: true),
          headerAction(Icons.calendar_month_outlined, '切换月份', chooseMonth),
          headerAction(
            Icons.tune_rounded,
            '设置',
            () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => SettingsPage(
                  store: store,
                  onBudget: editBudget,
                  onReserve: () => editBudget(reserve: true),
                  onMonths: chooseMonth,
                ),
              ),
            ),
          ),
          const SizedBox(width: AppLayout.pageInset),
        ],
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, viewport) {
            final compact = viewport.maxHeight < 620;
            final wide =
                viewport.maxWidth > viewport.maxHeight &&
                viewport.maxWidth >= 560;
            final inset = EdgeInsets.symmetric(
              horizontal: AppLayout.cardInset,
              vertical: compact ? 8 : 16,
            );
            final balance = balanceCard(s, date, ended, compact, inset);
            // Keep the 48 dp from the month selector in the chart as before.
            final oldCardSpace =
                viewport.maxHeight - AppLayout.firstPageGap - 8 - 12 - 48;
            final extraGap = AppLayout.chartExtraGap(
              compact: compact,
              wide: wide,
            );
            return _DashboardScroll(
              height: viewport.maxHeight,
              overview: SizedBox(
                height: viewport.maxHeight,
                child: Padding(
                  padding: const EdgeInsets.only(
                    bottom: AppLayout.firstPageGap,
                  ),
                  child: Column(
                    children: [
                      const SizedBox(height: 8),
                      Expanded(
                        child: Flex(
                          direction: wide ? Axis.horizontal : Axis.vertical,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (wide)
                              Expanded(flex: 36, child: balance)
                            else
                              SizedBox(
                                height: (oldCardSpace * .36 - 2 * extraGap)
                                    .clamp(0.0, double.infinity),
                                child: balance,
                              ),
                            SizedBox(
                              height: wide ? 0 : 12,
                              width: wide ? 12 : 0,
                            ),
                            Expanded(
                              flex: 64,
                              child: panel(
                                p,
                                BalanceChart(
                                  stats: s,
                                  previous: previous == null
                                      ? null
                                      : MonthStats(
                                          previousKey,
                                          previous,
                                          reserve: s.reserve,
                                          asOf: now,
                                        ),
                                  palette: p,
                                  extraGap: extraGap,
                                ),
                                padding: inset,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              budget: budgetExecution(s),
              records: [
                Row(
                  children: [
                    const Text(
                      '余额记录',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${s.month.entries.length} 条',
                      style: TextStyle(color: p.muted, fontSize: 12),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (s.month.entries.isEmpty)
                  panel(
                    p,
                    Text(
                      '还没有记录，点击“添加数据”录入余额。',
                      style: TextStyle(color: p.muted, fontSize: 13),
                    ),
                  )
                else
                  panel(
                    p,
                    ClipRect(
                      child: Column(
                        children: [
                          for (final point
                              in s.manualPoints.skip(1).toList().reversed)
                            recordRow(s.key, point.entry!, point.cents),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget recordRow(String month, Entry entry, int balance) {
    final prefix = switch (entry.type) {
      EntryType.increase => '+',
      EntryType.deduct => '−',
      EntryType.setBalance => '',
    };
    return Dismissible(
      key: ValueKey(entry.id),
      direction: DismissDirection.endToStart,
      // The store removes the row immediately after a successful write.
      resizeDuration: null,
      confirmDismiss: (_) => swipeDelete(month, entry),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: p.bad.withValues(alpha: .14),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(Icons.delete_outline_rounded, color: p.bad),
      ),
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(
          entry.type.label,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          recordTime(entry.time),
          style: TextStyle(fontSize: 12, color: p.muted),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('$prefix${money(entry.amount)}', style: numberStyle(16)),
                Text(
                  '余额 ${money(balance)}',
                  style: TextStyle(fontSize: 11, color: p.muted),
                ),
              ],
            ),
            const SizedBox(width: 8),
            const Icon(Icons.chevron_right, size: 18),
          ],
        ),
        onTap: () => entrySheet(entry: entry),
      ),
    );
  }

  Widget balanceCard(
    MonthStats s,
    DateTime date,
    bool ended,
    bool compact,
    EdgeInsets inset,
  ) => panel(
    p,
    LayoutBuilder(
      builder: (context, space) {
        // Limit each row separately to keep both edges aligned on short screens.
        final tight = space.maxHeight < (store.initialized ? 124 : 140);
        final amountSize = compact ? 36 : 46;
        // FittedBox reports its unscaled baseline. Scale the two columns as
        // one row so the painted baselines still match on short screens.
        Widget pair(Text left, Text right) => LayoutBuilder(
          builder: (context, box) {
            if (box.biggest.isEmpty) return const SizedBox.shrink();
            Size measure(Text text) {
              final painter = TextPainter(
                text: TextSpan(
                  text: text.data,
                  style: DefaultTextStyle.of(context).style.merge(text.style),
                ),
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
              )..layout();
              final size = painter.size;
              painter.dispose();
              return size;
            }

            final a = measure(left), b = measure(right);
            final height = a.height > b.height ? a.height : b.height;
            final width =
                box.maxWidth *
                (height / box.maxHeight).clamp(1, double.infinity);
            final content = a.width + b.width + 8;
            return FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: content > width ? content : width,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [left, right],
                ),
              ),
            );
          },
        );
        final heading = TextStyle(color: p.muted, fontSize: 14);
        final label = TextStyle(color: p.muted, fontSize: 12);
        return Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Flexible(
              flex: 14,
              child: pair(
                Text(ended ? '月末剩余金额' : '当前剩余金额', style: heading),
                Text('${date.year} 年 ${date.month} 月', style: heading),
              ),
            ),
            Flexible(
              flex: amountSize,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: Text(
                    store.initialized
                        ? '¥ ${displayMoney(money(s.balance))}'
                        : '¥ —',
                    key: ValueKey(s.balance),
                    style: numberStyle(amountSize.toDouble()),
                  ),
                ),
              ),
            ),
            Divider(color: p.muted.withValues(alpha: .10), height: 1),
            Flexible(
              flex: 34,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    flex: 12,
                    child: pair(
                      Text('今日可用', style: label),
                      Text('当月总预算', style: label),
                    ),
                  ),
                  if (!tight) const SizedBox(height: 4),
                  Flexible(
                    flex: 22,
                    child: pair(
                      Text(
                        store.initialized
                            ? (ended
                                  ? '本月已结束'
                                  : '¥ ${displayMoney(s.daily(DateTime.now()))}')
                            : '—',
                        style: numberStyle(
                          22,
                          color: Color.lerp(p.accent, p.text, .20),
                        ),
                      ),
                      Text(
                        store.initialized
                            ? '¥ ${displayMoney(money(s.total))}'
                            : '—',
                        style: numberStyle(18)
                            .copyWith(fontWeight: FontWeight.w400),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (!store.initialized)
              Flexible(
                flex: 11,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '添加数据前请先设置本月生活费',
                    style: TextStyle(fontSize: 11, color: p.muted),
                  ),
                ),
              ),
          ],
        );
      },
    ),
    padding: inset,
  );

  Widget budgetExecution(MonthStats s) {
    final now = DateTime.now();
    final totalMinutes = s.days * 24 * 60;
    final elapsed = ((now.day - 1) * 24 + now.hour) * 60 + now.minute;
    final remaining = s.ended(now) ? 0 : totalMinutes - elapsed;
    final surplus = s.currentSurplus;
    final over = surplus.startsWith('-');
    const balanceRatioLabel = '生活费剩余比例';

    Widget pair(
      String left,
      String value,
      String right,
      String other, {
      Color? rightColor,
      int? direction,
    }) => Column(
      children: [
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(child: statLabel(left)),
            const SizedBox(width: 12),
            Expanded(
              child: statLabel(right, rightAlign: true, direction: direction),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(child: statValue(value)),
            const SizedBox(width: 12),
            Expanded(
              child: statValue(other, rightAlign: true, color: rightColor),
            ),
          ],
        ),
      ],
    );

    return panel(
      p,
      Column(
        children: [
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '预算执行',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          pair(
            '额外生活费',
            '¥ ${money(s.extra)}',
            over ? '当前超支' : (surplus == '0.00' ? '累计节余' : '累计盈余'),
            '¥ ${surplus.replaceFirst('-', '')}',
            rightColor: over ? p.bad : p.good,
            direction: s.surplusDirection,
          ),
          pair(
            '累计消费',
            '¥ ${money(s.total - s.balance)}',
            '剩余时间',
            s.ended(now) ? '已结束' : '${s.remainingDays(now)} 天',
          ),
          pair(
            balanceRatioLabel,
            s.total == 0 ? '—' : '${ratio(s.balance * 100, s.total)}%',
            '本月天数剩余比例',
            '${ratio(remaining * 100, totalMinutes)}%',
          ),
          const SizedBox(height: 8),
          Builder(
            builder: (context) {
              final painter = TextPainter(
                text: TextSpan(
                  text: balanceRatioLabel,
                  style: DefaultTextStyle.of(context).style
                      .merge(statLabelStyle),
                ),
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
                locale: Localizations.localeOf(context),
              )..layout();
              final width = painter.width;
              painter.dispose();

              Widget bar(double value, Color color, Alignment alignment) =>
                  Expanded(
                    child: Align(
                      alignment: alignment,
                      child: SizedBox(
                        width: width,
                        child: statBar(value, color),
                      ),
                    ),
                  );

              return Row(
                children: [
                  bar(
                    s.total == 0 ? 0 : s.balance / s.total,
                    p.accent,
                    Alignment.centerLeft,
                  ),
                  const SizedBox(width: 12),
                  bar(remaining / totalMinutes, p.plan, Alignment.centerRight),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  TextStyle get statLabelStyle => TextStyle(color: p.muted, fontSize: 13);

  Widget statLabel(String label, {bool rightAlign = false, int? direction}) {
    final text = Text(
      label,
      textAlign: rightAlign ? TextAlign.right : TextAlign.left,
      style: statLabelStyle,
    );
    if (direction == null) return text;
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Flexible(child: text),
        const SizedBox(width: 4),
        Icon(
          switch (direction) {
            1 => Icons.arrow_upward_rounded,
            -1 => Icons.arrow_downward_rounded,
            _ => Icons.arrow_forward_rounded,
          },
          size: 16,
          color: statLabelStyle.color,
          semanticLabel: switch (direction) {
            1 => '较昨日增加',
            -1 => '较昨日减少',
            _ => '与昨日持平',
          },
        ),
      ],
    );
  }

  Widget statValue(String value, {bool rightAlign = false, Color? color}) =>
      Align(
        alignment: rightAlign ? Alignment.centerRight : Alignment.centerLeft,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(value, style: numberStyle(20, color: color)),
        ),
      );

  Widget statBar(double fraction, Color color) => LinearProgressIndicator(
    value: fraction.clamp(0, 1),
    minHeight: 6,
    borderRadius: BorderRadius.circular(6),
    backgroundColor: Color.alphaBlend(
      Colors.black.withValues(alpha: .06),
      p.background,
    ),
    color: color,
  );
}

class EntrySheet extends StatefulWidget {
  final BudgetStore store;
  final String month;
  final Entry? existing;
  const EntrySheet({
    super.key,
    required this.store,
    required this.month,
    this.existing,
  });
  @override
  State<EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends State<EntrySheet> {
  final controllers = List.generate(3, (_) => TextEditingController());
  late DateTime time;
  bool saving = false;
  String? issue;
  EntryType? issueType;
  Palette get p => Palette.all[widget.store.theme];
  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final month = monthDate(widget.month);
    time =
        widget.existing?.time ??
        (monthKey(now) == widget.month
            ? DateTime(now.year, now.month, now.day, now.hour)
            : DateTime(month.year, month.month + 1, 0, 23));
    if (widget.existing != null) {
      controllers[widget.existing!.type.index].text = money(
        widget.existing!.amount,
      );
    }
  }

  @override
  void dispose() {
    for (final c in controllers) {
      c.dispose();
    }
    super.dispose();
  }

  int get priorBalance {
    final data = widget.store.data(widget.month);
    var result = data.opening;
    for (final e in data.sorted) {
      if (e.id == widget.existing?.id) continue;
      if (e.time.isAfter(time) ||
          (e.time == time &&
              widget.existing != null &&
              e.sequence > widget.existing!.sequence)) {
        break;
      }
      result = switch (e.type) {
        EntryType.setBalance => e.amount,
        EntryType.deduct => result - e.amount,
        EntryType.increase => result + e.amount,
      };
    }
    return result;
  }

  Future<void> save(EntryType type) async {
    if (saving) return;
    try {
      final amount = parseMoney(
        controllers[type.index].text,
        positive: type != EntryType.setBalance,
      );
      if (type == EntryType.deduct && amount > priorBalance) {
        await showDialog<void>(
          context: context,
          builder: (dialog) => AlertDialog(
            content: const Text('生活费花超喽乀(ˉεˉ乀)'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('知道了'),
              ),
            ],
          ),
        );
        return;
      }
      setState(() {
        saving = true;
        issue = null;
      });
      await widget.store.saveEntry(
        widget.month,
        type,
        amount,
        time,
        existing: widget.existing,
      );
      if (mounted) {
        Navigator.pop(context);
        feedback(context, widget.existing == null ? '已保存余额记录' : '已更新余额记录');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          issueType = type;
          issue = errorMessage(e);
        });
      }
    }
  }

  Future<void> delete() async {
    final yes = await _confirmDelete(context, widget.existing!);
    if (yes != true || !mounted) return;
    try {
      setState(() {
        saving = true;
        issueType = null;
        issue = null;
      });
      await widget.store.deleteEntry(widget.month, widget.existing!);
      if (mounted) {
        Navigator.pop(context);
        feedback(context, '已删除记录');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          issue = errorMessage(e);
        });
      }
    }
  }

  Future<void> pickDate() async {
    final start = monthDate(widget.month), now = DateTime.now();
    final end = DateTime(start.year, start.month + 1, 0);
    final last = end.isAfter(now) ? now : end;
    final value = await showDatePicker(
      context: context,
      initialDate: DateTime(time.year, time.month, time.day),
      firstDate: start,
      lastDate: last,
    );
    if (value != null && mounted) {
      setState(
        () => time = DateTime(value.year, value.month, value.day, time.hour),
      );
    }
  }

  double _pullDistance = 0;

  // 短屏上滚动视图会接管纵向手势，只累计到顶后手指继续下拉的距离。
  bool _handlePullDown(ScrollNotification notification) {
    if (widget.existing != null || notification.depth != 0) return false;
    if (notification is OverscrollNotification &&
        notification.dragDetails != null &&
        notification.overscroll < 0) {
      _pullDistance -= notification.overscroll;
    } else if (notification is ScrollEndNotification) {
      if (_pullDistance >= 80 &&
          !saving &&
          ModalRoute.isCurrentOf(context) == true) {
        Navigator.pop(context);
      }
      _pullDistance = 0;
    } else if (notification is ScrollStartNotification ||
        notification is ScrollUpdateNotification) {
      _pullDistance = 0;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final stats = MonthStats(widget.month, widget.store.data(widget.month));
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .88,
        ),
        child: NotificationListener<ScrollNotification>(
          onNotification: _handlePullDown,
          child: SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              AppLayout.pageInset,
              0,
              AppLayout.pageInset,
              28,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.existing == null ? '添加数据' : '编辑记录',
                        style: const TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (widget.existing != null)
                      IconButton(
                        tooltip: '关闭',
                        onPressed: saving ? null : () => Navigator.pop(context),
                        icon: const Icon(Icons.close_rounded),
                      ),
                  ],
                ),
                if (widget.existing == null) const SizedBox(height: 20),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('当前剩余', style: TextStyle(color: p.muted)),
                    Text(
                      '¥${money(stats.balance)}',
                      style: TextStyle(
                        color: p.text,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.text,
                          backgroundColor: p.background,
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          side: BorderSide(
                            color: p.muted.withValues(alpha: .15),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: saving ? null : pickDate,
                        icon: const Icon(
                          Icons.calendar_today_outlined,
                          size: 18,
                        ),
                        label: Text('${time.month} 月 ${time.day} 日'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: time.hour,
                        isExpanded: true,
                        alignment: Alignment.center,
                        style: TextStyle(
                          fontFamily: 'sans-serif',
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: p.text,
                        ),
                        decoration: const InputDecoration(
                          constraints: BoxConstraints(minHeight: 48),
                          prefixIcon: Icon(Icons.schedule_rounded, size: 18),
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                        ),
                        items: List.generate(
                          24,
                          (h) => DropdownMenuItem(
                            value: h,
                            child: Text('${h.toString().padLeft(2, '0')}:00'),
                          ),
                        ),
                        onChanged: saving
                            ? null
                            : (h) => setState(
                                () => time = DateTime(
                                  time.year,
                                  time.month,
                                  time.day,
                                  h!,
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
                for (final type in EntryType.values)
                  if (widget.existing == null || widget.existing!.type == type)
                    _entrySection(type, stats.total),
                if (issue != null && issueType == null)
                  Text(issue!, style: TextStyle(color: p.bad)),
                if (widget.existing != null) ...[
                  const SizedBox(height: 24),
                  Center(
                    child: TextButton.icon(
                      onPressed: saving ? null : delete,
                      icon: Icon(Icons.delete_outline, color: p.bad),
                      label: Text('删除记录', style: TextStyle(color: p.bad)),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _entrySection(EntryType type, int total) {
    final (title, label, action, icon, tone) = switch (type) {
      EntryType.setBalance => (
        '直接填写剩余金额',
        '剩余金额',
        '确认更新',
        Icons.account_balance_wallet_outlined,
        p.accent,
      ),
      EntryType.deduct => (
        '扣除一笔金额',
        '扣除金额',
        '确认扣除',
        Icons.remove_circle_outline,
        p.plan,
      ),
      EntryType.increase => (
        '增加额外生活费',
        '增加金额',
        '确认增加',
        Icons.add_circle_outline,
        p.muted,
      ),
    };
    final secondary = type == EntryType.increase;
    final controller = controllers[type.index];
    final input = TextField(
      controller: controller,
      enabled: !saving,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => save(type),
      onChanged: (_) => setState(() => issue = null),
      style: TextStyle(
        fontFamily: 'sans-serif',
        color: p.text,
        fontSize: 18,
        fontWeight: FontWeight.w600,
      ),
      decoration: InputDecoration(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
        constraints: const BoxConstraints(minHeight: 52),
        fillColor: p.card,
        hintText: '0.00',
        suffixText: '元',
        labelText: label,
        labelStyle: TextStyle(color: p.muted, fontSize: 14),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: tone, width: 1.5),
        ),
      ),
    );
    final button = TextButton(
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        minimumSize: const Size(48, 52),
        foregroundColor: Color.lerp(tone, p.text, .55),
        textStyle: const TextStyle(
          fontFamily: 'sans-serif',
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
      ),
      onPressed: saving ? null : () => save(type),
      child: Text(action),
    );
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(AppLayout.cardInset),
      decoration: BoxDecoration(
        color: secondary ? p.background : tone.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: tone),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: secondary ? p.muted : p.text,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
              if (constraints.maxWidth < 240 * scale) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [input, const SizedBox(height: 8), button],
                );
              }
              return Row(
                children: [
                  Expanded(child: input),
                  const SizedBox(width: 12),
                  button,
                ],
              );
            },
          ),
          if (issue != null && issueType == type)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(issue!, style: TextStyle(color: p.bad, fontSize: 13)),
            ),
          if (type == EntryType.deduct) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final v in widget.store.quick)
                  ActionChip(
                    backgroundColor: p.card,
                    side: BorderSide.none,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    label: Text('−${money(v).replaceAll('.00', '')}'),
                    onPressed: saving
                        ? null
                        : () => setState(() {
                            issue = null;
                            controller.text = money(v);
                          }),
                  ),
              ],
            ),
          ],
          if (preview(type, total) case final result?) ...[
            const SizedBox(height: 8),
            Text(result, style: TextStyle(color: p.text, fontSize: 13)),
          ],
        ],
      ),
    );
  }

  String? preview(EntryType type, int total) {
    if (type == EntryType.setBalance ||
        controllers[type.index].text.isEmpty ||
        (issue != null && issueType == type)) {
      return null;
    }
    try {
      final amount = parseMoney(controllers[type.index].text);
      final next = priorBalance + (type == EntryType.deduct ? -amount : amount);
      if (next < 0) return '扣除金额超过该时点余额';
      return type == EntryType.deduct
          ? '预计剩余 ¥${money(next)}'
          : '预计剩余 ¥${money(next)} · 总预算 ¥${money(total - (widget.existing?.type == EntryType.increase ? widget.existing!.amount : 0) + amount)}';
    } catch (_) {
      return null;
    }
  }
}

class _AmountSettingsDialog extends StatefulWidget {
  final Palette palette;
  final IconData icon;
  final String title, initialValue, helper;
  final String? subtitle;
  final bool multiple;
  final Future<void> Function(String text) onSave;

  const _AmountSettingsDialog({
    required this.palette,
    required this.icon,
    required this.title,
    required this.initialValue,
    required this.helper,
    required this.onSave,
    this.subtitle,
    this.multiple = false,
  });

  @override
  State<_AmountSettingsDialog> createState() => _AmountSettingsDialogState();
}

class _AmountSettingsDialogState extends State<_AmountSettingsDialog> {
  late final TextEditingController controller;
  String? issue;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    controller = TextEditingController(text: widget.initialValue);
    if (!widget.multiple) {
      controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: controller.text.length,
      );
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (saving) return;
    setState(() => saving = true);
    try {
      await widget.onSave(controller.text);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        saving = false;
        issue = errorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final muted = Color.lerp(p.muted, p.text, .3);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(
        color: issue == null ? p.accent : p.bad,
        width: 1.5,
      ),
    );
    final button = FilledButton.styleFrom(
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    );
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppLayout.pageInset,
        vertical: 12,
      ),
      constraints: const BoxConstraints(maxWidth: 420),
      backgroundColor: p.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, bounds) {
          final compact = bounds.maxHeight < 320;
          final compactList = compact && widget.multiple;
          return SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: AppLayout.pageInset,
              vertical: compact ? 12 : 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: p.accent.withValues(alpha: .14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(widget.icon, color: p.accent, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.title,
                            style: TextStyle(
                              color: p.text,
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (widget.subtitle != null)
                            Text(
                              widget.subtitle!,
                              style: TextStyle(color: muted, fontSize: 13),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                SizedBox(
                  height: compactList
                      ? 8
                      : compact
                      ? 12
                      : 20,
                ),
                TextField(
                  controller: controller,
                  autofocus: !widget.multiple,
                  enabled: !saving,
                  minLines: widget.multiple && !compact ? 2 : 1,
                  maxLines: widget.multiple ? (compact ? 2 : 3) : 1,
                  keyboardType: widget.multiple
                      ? TextInputType.multiline
                      : const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) {
                    if (issue != null) setState(() => issue = null);
                  },
                  style: numberStyle(widget.multiple ? 17 : 24, color: p.text),
                  decoration: InputDecoration(
                    hintText: widget.multiple ? '10，20，50，100' : '0.00',
                    hintStyle: TextStyle(color: p.muted),
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    prefixText: '¥  ',
                    prefixStyle: TextStyle(
                      color: muted,
                      fontSize: 18,
                      fontWeight: FontWeight.w500,
                    ),
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: compactList ? 8 : 12,
                    ),
                    focusedBorder: border,
                    enabledBorder: issue == null ? null : border,
                  ),
                ),
                const SizedBox(height: 8),
                Semantics(
                  liveRegion: issue != null,
                  child: Text(
                    issue ?? widget.helper,
                    style: TextStyle(
                      color: issue == null ? muted : p.bad,
                      fontSize: 13,
                      height: 1.5,
                    ),
                  ),
                ),
                SizedBox(
                  height: compactList
                      ? 8
                      : compact
                      ? 16
                      : 20,
                ),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        style: button.copyWith(
                          backgroundColor: WidgetStatePropertyAll(p.background),
                          foregroundColor: WidgetStatePropertyAll(p.text),
                        ),
                        onPressed: saving ? null : () => Navigator.pop(context),
                        child: const Text('取消'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        style: button,
                        onPressed: saving ? null : save,
                        child: const Text('保存'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class SettingsPage extends StatelessWidget {
  final BudgetStore store;
  final Future<void> Function() onBudget, onReserve, onMonths;
  const SettingsPage({
    super.key,
    required this.store,
    required this.onBudget,
    required this.onReserve,
    required this.onMonths,
  });

  Future<void> showCalculationHelp(BuildContext context, Palette p) =>
      showDialog<void>(
        context: context,
        builder: (dialog) => Dialog(
          backgroundColor: p.card,
          insetPadding: const EdgeInsets.all(AppLayout.pageInset),
          constraints: const BoxConstraints(maxWidth: 480, maxHeight: 640),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppLayout.pageInset),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  '计算说明',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: ListView.separated(
                    padding: EdgeInsets.zero,
                    itemCount: calculationHelp.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 16),
                    itemBuilder: (_, index) {
                      final section = calculationHelp[index];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            section.title,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            section.body,
                            style: TextStyle(
                              color: Color.lerp(p.text, p.muted, .2),
                              fontSize: 14,
                              height: 1.6,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => Navigator.pop(dialog),
                  child: const Text('知道了'),
                ),
              ],
            ),
          ),
        ),
      );

  Future<void> exportData(BuildContext context) async {
    try {
      if (await store.exportBackup() && context.mounted) {
        feedback(context, '完整备份已保存');
      }
    } catch (e) {
      if (context.mounted) feedback(context, errorMessage(e));
    }
  }

  Future<void> importData(BuildContext context) async {
    try {
      final candidate = await store.selectBackup();
      if (candidate == null || !context.mounted) return;
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('导入完整备份？'),
          content: Text(
            '包含 ${candidate.months.length} 个月的数据。将替换全部记录、预算、预备款、结转设置、主题和快捷金额。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('导入'),
            ),
          ],
        ),
      );
      if (yes != true) return;
      await store.restore(candidate);
      if (context.mounted) feedback(context, '数据和设置已恢复');
    } catch (e) {
      if (context.mounted) feedback(context, errorMessage(e));
    }
  }

  Future<void> toggleCarryOver(BuildContext context) async {
    try {
      await store.setCarryOver(!store.carryOver);
    } catch (e) {
      if (context.mounted) feedback(context, errorMessage(e));
    }
  }

  Future<void> toggleReserve(BuildContext context, bool enabled) async {
    if (enabled && store.savedReserve == 0) {
      await onReserve();
      return;
    }
    try {
      await store.setReserveEnabled(enabled);
    } catch (e) {
      if (context.mounted) feedback(context, errorMessage(e));
    }
  }

  Future<void> editQuick(BuildContext context) => showDialog<void>(
    context: context,
    builder: (_) => _AmountSettingsDialog(
      palette: Palette.all[store.theme],
      icon: Icons.bolt_outlined,
      title: '快捷扣除金额',
      initialValue: store.quick.map(money).join('，'),
      helper: '按显示顺序填写金额，用逗号或换行分隔。删除金额可减少按钮数量。',
      multiple: true,
      onSave: (text) {
        final values = text.trim().isEmpty
            ? <int>[]
            : text
                  .trim()
                  .split(RegExp(r'[,，\s]+'))
                  .map((v) => parseMoney(v, positive: true))
                  .toList();
        return store.change(() => store.quick = values);
      },
    ),
  );

  Widget rule(Palette p) => Divider(
    height: 1,
    thickness: 1,
    indent: 16,
    endIndent: 16,
    color: p.muted.withValues(alpha: .14),
  );
  Checkbox settingCheckbox(
    Palette p,
    bool checked,
    ValueChanged<bool> onChanged, {
    String? label,
  }) => Checkbox(
    value: checked,
    semanticLabel: label,
    onChanged: (value) => onChanged(value!),
    activeColor: p.accent,
    checkColor: p.card,
    side: BorderSide(color: p.muted, width: 2),
    materialTapTargetSize: MaterialTapTargetSize.padded,
  );

  Widget settingRow(
    Palette p,
    IconData icon,
    String label,
    VoidCallback action, {
    String? detail,
    Checkbox? checkbox,
  }) => ListTile(
    // A 48 dp checkbox includes its own hit padding around the 18 dp mark.
    contentPadding: EdgeInsets.only(
      left: AppLayout.cardInset,
      right: checkbox == null ? AppLayout.cardInset : 0,
    ),
    minTileHeight: 68,
    minLeadingWidth: 24,
    horizontalTitleGap: 12,
    leading: Icon(icon, size: 20, color: p.muted),
    title: Text(
      label,
      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
    ),
    subtitle: detail == null
        ? null
        : Text(
            detail,
            style: TextStyle(
              fontSize: 12,
              color: Color.lerp(p.muted, p.text, .18),
            ),
          ),
    trailing:
        checkbox ?? Icon(Icons.chevron_right_rounded, size: 18, color: p.muted),
    onTap: action,
  );
  Widget themeRow(BuildContext context, Palette p, int index) {
    final sample = Palette.all[index], selected = store.theme == index;
    return Semantics(
      selected: selected,
      button: true,
      child: Ink(
        color: selected ? p.accent.withValues(alpha: .09) : p.card,
        child: InkWell(
          onTap: () async {
            try {
              await store.change(() => store.theme = index);
            } catch (e) {
              if (context.mounted) feedback(context, errorMessage(e));
            }
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 68),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 36,
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: sample.background,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: sample.muted.withValues(alpha: .28),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(height: 2, width: 12, color: sample.muted),
                        Container(height: 4, width: 21, color: sample.text),
                        Container(height: 3, color: sample.accent),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          sample.name,
                          style: TextStyle(
                            fontSize: 15,
                            color: p.text,
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            for (final color in [
                              sample.accent,
                              sample.plan,
                              sample.dynamicLine,
                            ])
                              Container(
                                width: 8,
                                height: 8,
                                margin: const EdgeInsets.only(right: 5),
                                decoration: BoxDecoration(
                                  color: color,
                                  shape: BoxShape.circle,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 20,
                    child: selected
                        ? Icon(
                            Icons.check_rounded,
                            color: Color.lerp(p.accent, p.text, .3),
                            size: 20,
                          )
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final p = Palette.all[store.theme];
      return Scaffold(
        appBar: AppBar(
          titleSpacing: AppLayout.pageInset,
          title: const Text(
            '设置',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w500),
          ),
          actions: [
            IconButton(
              tooltip: '计算说明',
              icon: const Icon(Icons.help_outline_rounded, size: 22),
              onPressed: () => showCalculationHelp(context, p),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(AppLayout.pageInset),
          children: [
            panel(
              p,
              Column(
                children: [
                  settingRow(
                    p,
                    Icons.file_upload_outlined,
                    '导出数据',
                    () => exportData(context),
                  ),
                  rule(p),
                  settingRow(
                    p,
                    Icons.file_download_outlined,
                    '导入数据',
                    () => importData(context),
                  ),
                  rule(p),
                  settingRow(
                    p,
                    Icons.account_balance_wallet_outlined,
                    '初始生活费',
                    onBudget,
                  ),
                  rule(p),
                  settingRow(
                    p,
                    Icons.savings_outlined,
                    '预备款',
                    onReserve,
                    detail: '¥ ${displayMoney(money(store.savedReserve))}',
                    checkbox: settingCheckbox(
                      p,
                      store.reserveEnabled,
                      (enabled) => toggleReserve(context, enabled),
                      label: '启用预备款',
                    ),
                  ),
                  rule(p),
                  MergeSemantics(
                    child: settingRow(
                      p,
                      Icons.event_repeat_outlined,
                      '将每月结余归入下个月',
                      () => toggleCarryOver(context),
                      checkbox: settingCheckbox(
                        p,
                        store.carryOver,
                        (_) => toggleCarryOver(context),
                      ),
                    ),
                  ),
                  rule(p),
                  settingRow(
                    p,
                    Icons.bolt_outlined,
                    '快捷扣除金额',
                    () => editQuick(context),
                    detail: store.quick.isEmpty
                        ? '未设置'
                        : store.quick
                              .map(
                                (v) =>
                                    money(v).replaceFirst(RegExp(r'\.00$'), ''),
                              )
                              .join(' / '),
                  ),
                  rule(p),
                  settingRow(
                    p,
                    Icons.calendar_month_outlined,
                    '历史月份',
                    () async {
                      await onMonths();
                      if (context.mounted) Navigator.pop(context);
                    },
                  ),
                ],
              ),
              padding: EdgeInsets.zero,
            ),
            const SizedBox(height: 24),
            const Text(
              '界面主题',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            panel(
              p,
              Column(
                children: [
                  for (var i = 0; i < Palette.all.length; i++) ...[
                    if (i > 0) rule(p),
                    themeRow(context, p, i),
                  ],
                ],
              ),
              padding: EdgeInsets.zero,
            ),
            const SizedBox(height: 16),
            Text(
              '月底不吃土 1.5.1\n数据仅保存在本机，无需联网或登录。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: p.muted, height: 1.8),
            ),
          ],
        ),
      );
    },
  );
}
