import 'package:flutter_test/flutter_test.dart';
import 'package:twostranger_app/screens/home_webview_screen.dart';

void main() {
  test('Target URLs match twostranger.com', () {
    expect(kHomeUrl, 'https://twostranger.com/');
    expect(kNextUrl, 'https://twostranger.com/next-stranger');
    expect(kAllowedHost, 'twostranger.com');
  });
}
