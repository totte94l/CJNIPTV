// A real Android TV Flutter engine runs the same pointer-free focus regressions.
// The OS keyboard supplies text; app navigation uses D-pad, OK and Back only.
import 'package:integration_test/integration_test.dart';
import '../test/tv_remote_test.dart' as remote;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  remote.main();
}
