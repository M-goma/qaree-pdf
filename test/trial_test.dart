import 'package:flutter_test/flutter_test.dart';
import 'package:qaree_pdf/services/prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

int daysAgo(double d) =>
    DateTime.now().subtract(Duration(minutes: (d * 24 * 60).round())).millisecondsSinceEpoch;

Future<AppPrefs> load(Map<String, Object> v) async {
  SharedPreferences.setMockInitialValues(v);
  return AppPrefs.load();
}

void main() {
  test('new install gets 14 days of Pro', () async {
    final p = await load({});
    expect(p.isPro, isFalse);
    await p.startTrialIfNeeded();
    expect(p.trialDaysLeft, 14);
    expect(p.inTrial, isTrue);
    expect(p.isPro, isTrue);
    expect(p.isPurchased, isFalse);
  });

  test('day 13.5 still in trial, day 14 expired', () async {
    var p = await load({'trial_start': daysAgo(13.5)});
    expect(p.trialDaysLeft, 1);
    expect(p.isPro, isTrue);
    p = await load({'trial_start': daysAgo(14.01)});
    expect(p.trialDaysLeft, 0);
    expect(p.isPro, isFalse);
  });

  test('trial does not restart on later launches', () async {
    final p = await load({'trial_start': daysAgo(20)});
    await p.startTrialIfNeeded();
    expect(p.isPro, isFalse);
  });

  test('moving the clock back ends the trial', () async {
    final future = DateTime.now().add(const Duration(days: 5)).millisecondsSinceEpoch;
    final p = await load({'trial_start': daysAgo(1), 'last_seen': future});
    expect(p.isPro, isFalse);
  });

  test('buying keeps Pro after the trial ends', () async {
    final p = await load({'trial_start': daysAgo(30), 'is_pro': true});
    expect(p.isPro, isTrue);
    expect(p.inTrial, isFalse);
  });

  test('end-of-trial notice shows once', () async {
    final p = await load({'trial_start': daysAgo(15)});
    expect(p.takeTrialEndNotice(), isTrue);
    expect(p.takeTrialEndNotice(), isFalse);
  });

  test('Arabic day wording', () {
    expect(daysAr(1), 'يوم واحد');
    expect(daysAr(2), 'يومان');
    expect(daysAr(7), '7 أيام');
    expect(daysAr(14), '14 يومًا');
  });
}
