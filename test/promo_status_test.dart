import 'package:flutter_test/flutter_test.dart';
import 'package:komekci/data/models/api/billing_models.dart';

Billing billing(Map<String, dynamic> promo) => Billing.fromJson({
  'balance': '0.00',
  'subscription_status': 'suspended',
  'promo': promo,
});

void main() {
  test('an available free month is not reported as ended', () {
    final b = billing({'code': 'promo_available', 'topup_required': true});
    expect(b.promo!.needsTopup, isFalse);
    expect(b.permitsMasterEntry, isTrue);
  });

  test('a restricted account must top up; an active free month may enter', () {
    expect(billing({'code': 'account_restricted'}).permitsMasterEntry, isFalse);
    expect(
      billing({
        'used': true,
        'active': true,
        'days_left': 30,
      }).permitsMasterEntry,
      isTrue,
    );
  });
}
