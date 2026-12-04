import 'package:orbit/features/investments/investments.dart'
    show InvestmentLegs, InvestmentLegsReady, InvestmentSnapshot;
import 'package:orbit/features/trading/trading.dart' show TradingSnapshot;
import 'package:orbit/shared/ledger/domain/models.dart';

/// Keeps F8's exact index beside the ledger/generation that its saved links describe.
class PersonalInvestmentsReady extends InvestmentLegsReady {
  PersonalInvestmentsReady(this.snapshot, this.ledger, this.generation) : super(InvestmentLegs.index(snapshot));
  final InvestmentSnapshot snapshot;
  final OrbitData ledger;
  final int generation;
}

sealed class TradingOwnedState {
  const TradingOwnedState();
}

class TradingOwnedLoading extends TradingOwnedState {
  const TradingOwnedLoading();
}

class TradingOwnedUnavailable extends TradingOwnedState {
  const TradingOwnedUnavailable(this.reason);
  final String reason;
}

class TradingOwnedReady extends TradingOwnedState {
  const TradingOwnedReady(this.snapshot, this.ledger, this.generation);
  final TradingSnapshot snapshot;
  final OrbitData ledger;
  final int generation;
}
