import 'package:audionotebook/utils/pipeline_control.dart';
import 'package:material_ui/material_ui.dart';

/// Runs [task] while showing its progress, with a Cancel button.
///
/// Returns false if the user cancelled. Errors from [task] are rethrown
/// after the dialog closes.
Future<bool> runWithProgress(
  BuildContext context, {
  required String title,
  required Future<void> Function(PipelineControl control) task,
}) async {
  final control = PipelineControl();
  final navigator = Navigator.of(context, rootNavigator: true);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ProgressDialog(title: title, control: control),
  );
  try {
    await task(control);
    return true;
  } on PipelineCancelled {
    return false;
  } finally {
    navigator.pop();
  }
}

class _ProgressDialog extends StatelessWidget {
  const _ProgressDialog({required this.title, required this.control});

  final String title;
  final PipelineControl control;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 360,
          child: ValueListenableBuilder<PipelineStatus>(
            valueListenable: control.status,
            builder: (context, status, _) {
              final percent = status.fraction == null
                  ? ''
                  : ' ${(status.fraction! * 100).round()}%';
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    control.isCancelled
                        ? 'Cancelling…'
                        : '${status.label}$percent',
                  ),
                  const SizedBox(height: 12),
                  LinearProgressIndicator(value: status.fraction),
                ],
              );
            },
          ),
        ),
        actions: [
          ListenableBuilder(
            listenable: control.status,
            builder: (context, _) => TextButton(
              onPressed: control.isCancelled ? null : control.cancel,
              child: const Text('Cancel'),
            ),
          ),
        ],
      ),
    );
  }
}
