import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

sealed class SourcesLoadState {
  const SourcesLoadState();
}

class SourcesLoading extends SourcesLoadState {
  const SourcesLoading();
}

class SourcesUnavailable extends SourcesLoadState {
  const SourcesUnavailable(this.reason, {this.retryable = false});
  final String reason;
  final bool retryable;
}

class SourcesReady extends SourcesLoadState {
  const SourcesReady(this.snapshot, this.ledger, this.generation);
  final SourcesSnapshot snapshot;
  final OrbitData ledger;
  final int generation;
}
