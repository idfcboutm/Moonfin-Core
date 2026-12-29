// Local mocks only. Run on a disposable Android TV emulator.
import 'package:integration_test/integration_test.dart';

import '../test/ui/screens/home/category_brand_test.dart' as brand;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  brand.main();
}
