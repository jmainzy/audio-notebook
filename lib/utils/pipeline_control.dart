import 'package:flutter/foundation.dart';

class PipelineCancelled implements Exception {
  const PipelineCancelled();

  @override
  String toString() => 'Cancelled';
}

typedef PipelineStatus = ({String label, double? fraction});

/// Carries cancellation and progress through a long-running pipeline.
class PipelineControl {
  PipelineControl() : _parent = null, _from = 0, _to = 1;

  PipelineControl._scoped(this._parent, this._from, this._to);

  final PipelineControl? _parent;
  final double _from;
  final double _to;
  final ValueNotifier<PipelineStatus> _status = ValueNotifier((
    label: 'Starting…',
    fraction: null,
  ));
  bool _cancelled = false;

  ValueListenable<PipelineStatus> get status =>
      _parent == null ? _status : _parent.status;

  bool get isCancelled => _parent?.isCancelled ?? _cancelled;

  void cancel() {
    if (_parent != null) return _parent.cancel();
    _cancelled = true;
    _status.value = (label: 'Cancelling…', fraction: _status.value.fraction);
  }

  /// Throws [PipelineCancelled] once cancellation was requested.
  void check() {
    if (isCancelled) throw const PipelineCancelled();
  }

  /// A view of this control whose 0–1 progress maps onto [from]–[to].
  PipelineControl scoped(double from, double to) => PipelineControl._scoped(
    this,
    _from + (_to - _from) * from,
    _from + (_to - _from) * to,
  );

  /// Reports [fraction] (0–1 within this scope), optionally changing [label].
  void report(double? fraction, {String? label}) {
    final root = _parent == null ? this : null;
    if (root == null) {
      final mapped = fraction == null
          ? null
          : (_from + (_to - _from) * fraction.clamp(0.0, 1.0));
      _parent!._reportRaw(mapped, label);
    } else {
      _reportRaw(fraction, label);
    }
  }

  void _reportRaw(double? fraction, String? label) {
    if (_parent != null) {
      _parent._reportRaw(fraction, label);
      return;
    }
    _status.value = (label: label ?? _status.value.label, fraction: fraction);
  }
}
