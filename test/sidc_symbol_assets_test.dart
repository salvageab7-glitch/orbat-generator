import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/core/sidc_symbol_assets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('所有军标资源都能加载，且键为 6 位主实体码', () async {
    expect(kBattleOrderSymbolAssets, isNotEmpty);
    for (final MapEntry<String, String> e in kBattleOrderSymbolAssets.entries) {
      expect(RegExp(r'^\d{6}$').hasMatch(e.key), isTrue, reason: '键 ${e.key}');
      final ByteData data = await rootBundle.load(e.value);
      expect(data.lengthInBytes, greaterThan(500), reason: e.value);
    }
  });

  test('sidcSymbolAsset 按 [10-16] 取主实体码', () {
    expect(sidcSymbolAsset('130310001612110500000000000000'),
        'assets/sidc_bo/121105.png');
    expect(sidcSymbolAsset('130310001611000000000000000000'),
        'assets/sidc_bo/110000.png');
    // 空中符号集的 UAS 复用陆军同一枚素材。
    expect(sidcSymbolAsset('130301001411030000000000000000'),
        'assets/sidc_bo/121900.png');
    expect(sidcSymbolAsset('130310009999990000000000000000'), isNull);
    expect(sidcSymbolAsset('too-short'), isNull);
  });
}
