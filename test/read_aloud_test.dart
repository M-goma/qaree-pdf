import 'package:flutter_test/flutter_test.dart';
import 'package:qaree_pdf/screens/read_aloud.dart';

void main() {
  test('text is cleaned before speaking', () {
    expect(ReadAloud.clean('• البند الأول.........  الراتب'), 'البند الأول الراتب');
    expect(ReadAloud.clean('مـــرحبا'), 'مرحبا');
    expect(ReadAloud.clean('  12  '), '');
    expect(ReadAloud.clean('«عقد» (عمل) ____ ✓'), 'عقد عمل');
  });
}
