// Compatibility entry point for the original audit command. The real tests are
// now part of normal regression; do not duplicate or weaken rollback assertions.
import '../test/study_atomicity_test.dart' as regression;

void main() => regression.main();
