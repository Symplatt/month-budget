import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:month_budget/model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('完整备份往返及无效文件、写失败保护', () async {
    String? saved, selected;
    bool fail = false;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(BudgetStore.channel, (call) async {
      if (call.method == 'import') return selected;
      if (call.method == 'export') {
        saved = call.arguments as String;
        return true;
      }
      if (call.method == 'write') {
        if (fail) throw PlatformException(code: 'disk');
        return null;
      }
      return null;
    });
    final store = BudgetStore();
    final now = DateTime.now();
    final key = monthKey(now);
    await store.setBudget(key, 240000);
    await store.saveEntry(
      key,
      EntryType.deduct,
      5000,
      monthDate(key),
    );
    await store.setReserve(20000);
    await store.setCarryOver(false);
    store.theme = 2;
    store.quick = [500, 1000, 2500];
    final original = jsonEncode(store.encode());
    expect(await store.exportBackup(), true);
    selected = saved;
    final restored = await store.selectBackup();
    expect(jsonEncode(restored!.encode()), original);
    store.theme = 0;
    await store.restore(restored);
    expect(jsonEncode(store.encode()), original);
    selected = '{"schema":99}';
    await expectLater(store.selectBackup(), throwsFormatException);
    expect(jsonEncode(store.encode()), original);
    final replacement = BudgetStore();
    fail = true;
    await expectLater(
      store.restore(replacement),
      throwsA(isA<PlatformException>()),
    );
    expect(jsonEncode(store.encode()), original);
    messenger.setMockMethodCallHandler(BudgetStore.channel, null);
  });
}
