import 'package:app_contact/data/datasources/android_accounts_ds.dart';
import 'package:app_contact/domain/models/contact_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('maps Android system account types to AppContact sources', () {
    expect(
      AndroidAccountsBridge.sourceFor('com.google', 'habatakerol@gmail.com'),
      ContactSource.googlePersonal,
    );
    expect(
      AndroidAccountsBridge.sourceFor('com.google', 'linh@company.vn'),
      ContactSource.googleWorkspace,
    );
    for (final t in [
      'com.google.android.gm.exchange',
      'com.android.exchange',
      'com.samsung.android.exchange',
      'com.microsoft.office.outlook.USER_ACCOUNT',
    ]) {
      expect(
        AndroidAccountsBridge.sourceFor(t, 'linh.lv4@seabank.com.vn'),
        ContactSource.microsoft365,
        reason: t,
      );
    }
    expect(
      AndroidAccountsBridge.sourceFor('vnd.sec.contact.phone', 'Phone'),
      ContactSource.device,
    );
    expect(AndroidAccountsBridge.kindOf(null), AccountKind.other);
  });
}
