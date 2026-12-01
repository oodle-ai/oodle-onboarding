import 'package:fieldwork_one/api.dart';
import 'package:fieldwork_one/model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('money shows cents only when the amount has cents', () {
    expect(money(42500), r'$425');
    expect(money(123456), r'$1,234.56');
    expect(money(-5), r'-$0.05');
  });

  test('label formats API values for display', () {
    expect(label('live_load'), 'Live Load');
    expect(label('in_progress'), 'In Progress');
  });

  test('each order type needs its evidence photos', () {
    expect(requiredPhotos('swap'), ['delivered', 'removed']);
    expect(requiredPhotos('pickup'), ['removed']);
    expect(requiredPhotos('live_load'), ['site']);
  });

  test('only transport and server failures are retryable', () {
    expect(ApiException('offline').retryable, isTrue);
    expect(ApiException('x', code: 'INTERNAL_SERVER_ERROR').retryable, isTrue);
    expect(ApiException('x', code: 'BAD_REQUEST').retryable, isFalse);
    expect(ApiException('x', code: 'UNAUTHORIZED').retryable, isFalse);
  });

  test('a queued action keeps its request ID through a JSON round trip', () {
    final action = QueuedAction('id-1', {
      'type': 'order.start',
      'orderId': 'FW-1042',
    }, '2026-01-01T00:00:00Z').withError('Rejected');
    final copy = QueuedAction.fromJson(action.toJson());
    expect(copy.requestId, 'id-1');
    expect(copy.orderId, 'FW-1042');
    expect(copy.error, 'Rejected');
  });
}
