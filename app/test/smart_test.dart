import 'package:flutter_test/flutter_test.dart';
import 'package:zahi_karigar/ui/customer/customer_app.dart';
import 'package:zahi_karigar/ui/kit.dart';

void main() {
  const ids = ['cat-electrician', 'cat-plumber', 'cat-ac-technician', 'cat-refrigerator-technician', 'cat-motorcycle-mechanic'];

  test('the problem text finds the right service', () {
    expect(guessService('AC thanda nahi kar raha', ids), 'cat-ac-technician');
    expect(guessService('نل لیک ہو رہا ہے', ids), 'cat-plumber');
    expect(guessService('Ceiling fan makes noise', ids), 'cat-electrician');
    expect(guessService('fridge band ho gaya', ids), 'cat-refrigerator-technician');
    expect(guessService('bike start nahi hoti', ids), 'cat-motorcycle-mechanic');
    expect(guessService('Accha kaam chahiye', ids), isNull, reason: '"ac" inside a word is not AC');
    expect(guessService('mobile screen', ids), isNull, reason: 'service not in the list');
  });

  test('fee plan in plain words', () {
    expect(feePlanText({'commission_mode': 'percent', 'commission_bp': 0, 'commission_fixed_minor': 0, 'free_jobs': 0}),
        'Joining is free and there is no commission right now.');
    expect(feePlanText({'commission_mode': 'percent', 'commission_bp': 500, 'free_jobs': 10}),
        'First 10 jobs are free. After that, 5% of each completed bill.');
    expect(feePlanText({'commission_mode': 'fixed', 'commission_fixed_minor': 10000, 'free_jobs': 0}), contains('per completed job'));
  });
}
