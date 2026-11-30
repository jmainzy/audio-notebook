import 'package:audionotebook/utils/pipeline_control.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('scoped progress maps into the parent range', () {
    final control = PipelineControl();
    control.scoped(0.5, 1).scoped(0, 0.5).report(1, label: 'Stage');
    expect(control.status.value.label, 'Stage');
    expect(control.status.value.fraction, closeTo(0.75, 1e-9));
  });

  test('cancelling a scope stops the whole pipeline', () {
    final control = PipelineControl();
    final child = control.scoped(0, 0.5);
    child.cancel();
    expect(control.isCancelled, isTrue);
    expect(control.check, throwsA(isA<PipelineCancelled>()));
  });
}
