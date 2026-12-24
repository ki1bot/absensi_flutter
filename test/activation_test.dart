import 'package:absensi_flutter/activation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const host = 'absensi-staging.web.app';
  final key = 'a012bc' * 8;

  test('accepts only HTTPS activation links for this build', () {
    expect(
      activationKey(
        Uri.parse('https://$host/account/complete#$key'),
        trustedHost: host,
      ),
      key,
    );
    for (final link in [
      'http://$host/account/complete#$key',
      'https://other.web.app/account/complete#$key',
      'https://$host.evil.invalid/account/complete#$key',
      'https://example.invalid@$host/account/complete#$key',
      'https://$host:8443/account/complete#$key',
      'https://$host/account/complete?key=$key',
      'https://$host/account/complete?email=a@example.org#$key',
      'https://$host/school/complete#$key',
      'https://$host/account/complete#1234',
    ]) {
      expect(activationKey(Uri.parse(link), trustedHost: host), isNull);
    }
  });
}
