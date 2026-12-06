import 'package:flutter_test/flutter_test.dart';
import 'package:rafeeq/features/parent_pin/data/pin_hasher.dart';

void main() {
  group('PinHasher', () {
    test('hashes PIN with random salt and verifies matching PIN', () {
      final hasher = PinHasher(iterations: 100);
      final hash1 = hasher.hashPin('1234');
      final hash2 = hasher.hashPin('1234');

      expect(hash1, isNot(contains('1234')));
      expect(hash1, isNot(equals(hash2)));
      expect(hasher.verifyPin('1234', hash1), isTrue);
      expect(hasher.verifyPin('1234', hash2), isTrue);
      expect(hasher.verifyPin('0000', hash1), isFalse);
      expect(hasher.verifyPin('123', hash1), isFalse);
    });

    test('rejects malformed stored hashes and invalid PIN formats', () {
      final hasher = PinHasher(iterations: 100);

      expect(() => hasher.hashPin('12a4'), throwsArgumentError);
      expect(hasher.verifyPin('1234', 'not-a-valid-hash'), isFalse);
      expect(hasher.verifyPin('1234', 'v2:100:aa:bb'), isFalse);
    });
  });
}
