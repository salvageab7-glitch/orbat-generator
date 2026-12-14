import 'package:flutter_test/flutter_test.dart';
import 'package:orbat_core/ui/model_status.dart';

void main() {
  test('model API is only connected in GUI/CLI modes with model and key', () {
    expect(
      isModelApiConnected(mode: 0, model: 'deepseek-flash', apiKey: 'sk-x'),
      isTrue,
    );
    expect(
      isModelApiConnected(mode: 1, model: 'deepseek-chat', apiKey: 'sk-x'),
      isTrue,
    );
    expect(
      isModelApiConnected(mode: 2, model: 'deepseek-flash', apiKey: 'sk-x'),
      isFalse,
    );
    expect(
      isModelApiConnected(mode: 0, model: '   ', apiKey: 'sk-x'),
      isFalse,
    );
    expect(
      isModelApiConnected(mode: 0, model: 'deepseek-flash', apiKey: '  '),
      isFalse,
    );
  });
}
