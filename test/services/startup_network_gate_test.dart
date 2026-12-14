import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/services/startup_network_gate.dart';

void main() {
  final gate = StartupNetworkGate.instance;
  setUp(gate.resetForTest);
  tearDown(gate.resetForTest);

  test('an unarmed gate never waits', () async {
    expect(gate.isHolding, isFalse);
    await gate.whenOpen().timeout(const Duration(milliseconds: 100));
  });

  test('an armed gate holds until opened', () {
    fakeAsync((async) {
      var released = false;
      gate.arm();
      gate.whenOpen().then((_) => released = true);
      async.elapse(const Duration(seconds: 5));
      expect(released, isFalse);
      expect(gate.isHolding, isTrue);

      gate.open('home_first_load');
      async.flushMicrotasks();
      expect(released, isTrue);
      expect(gate.isHolding, isFalse);
    });
  });

  test('max hold releases waiters when Home never loads', () {
    fakeAsync((async) {
      var released = false;
      gate.arm(maxHold: const Duration(seconds: 3));
      gate.whenOpen().then((_) => released = true);
      async.elapse(const Duration(milliseconds: 2900));
      expect(released, isFalse);
      async.elapse(const Duration(milliseconds: 200));
      expect(released, isTrue);
    });
  });

  test('arms only once per process: a later bind is never held', () async {
    gate.arm();
    gate.open('home_first_load');
    gate.arm();
    expect(gate.isHolding, isFalse);
    await gate.whenOpen().timeout(const Duration(milliseconds: 100));
  });

  test('open is idempotent', () {
    gate.arm();
    gate.open('a');
    gate.open('b');
    expect(gate.isHolding, isFalse);
  });
}
