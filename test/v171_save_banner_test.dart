import 'package:flutter_test/flutter_test.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';

void main() {
  test('the "Not saved" banner says what was not saved', () {
    expect(EcosystemProvider.saveWhatLabel('saveOnlineOrder'), 'online order');
    expect(EcosystemProvider.saveWhatLabel('saveCompanyNotification'), 'notice');
    expect(EcosystemProvider.saveWhatLabel('deleteCompanyNotification'), 'notice');
    expect(EcosystemProvider.saveWhatLabel('blockers'), 'blockers');
    expect(EcosystemProvider.saveWhatLabel('blocker ticket'), 'blocker ticket');
    expect(EcosystemProvider.saveWhatLabel(''), 'change');
  });
}
