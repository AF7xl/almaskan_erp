// Execute the exact credit-workspace regression suite with a real browser
// binding so bundled font assets are available. No provider calls or sends.
import 'package:integration_test/integration_test.dart';
import '../test/einvoice_credit_workspace_test.dart' as credit;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  credit.main();
}
