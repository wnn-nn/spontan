
import 'package:flutter_test/flutter_test.dart';

import 'package:spontan/main.dart';

void main() {
  testWidgets('SpontanApp smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const SpontanApp(isLoggedIn: false));

    expect(find.text('SPONTAN'), findsWidgets);
  });
}
