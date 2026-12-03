import 'package:flutter_test/flutter_test.dart';
import 'package:nochat/src/constants/constants.dart';
import 'package:nochat_core/nochat_core.dart';

void main() {
  test('product name is defined once and is not empty', () {
    expect(AppConfig.productName, isNotEmpty);
  });

  test('composer denial copy covers every denial reason', () {
    for (final reason in DenialReason.values) {
      expect(DenialStrings.forReason(reason), isNotEmpty);
    }
  });
}
