import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/collections.dart';

/// Mutual fund held by amount only (units unknown, e.g. schedule-generated SIP instalments)
///. Tracks cost; quantity and average stay unknown.
sealed class PoolEvent {
  const PoolEvent(this.tradeId, this.at, this.seq);
  final String tradeId;
  final int at, seq;
}

class PoolPurchase extends PoolEvent {
  const PoolPurchase(super.tradeId, super.at, super.seq, this.costPaise);
  final int costPaise;
}

/// Redemption: disposed cost = gross proceeds − broker-reported realised P/L.
class PoolRedemption extends PoolEvent {
  const PoolRedemption(super.tradeId, super.at, super.seq, this.grossPaise, this.brokerPnlPaise);
  final int grossPaise, brokerPnlPaise;
  int get disposedCostPaise => subtractExact(grossPaise, brokerPnlPaise);
}

sealed class PoolReplay {
  const PoolReplay();
}

class PoolOk extends PoolReplay {
  const PoolOk(this.costPaise, this.disposed);
  final int costPaise;
  final Map<String, int> disposed;
}

class PoolInvalid extends PoolReplay {
  const PoolInvalid(this.tradeId, this.reason);
  final String tradeId, reason;
}

abstract final class AmountPool {
  static PoolReplay replay(List<PoolEvent> events) {
    var cost = 0;
    final disposed = <String, int>{};
    final ordered = sortedStable(events, (a, b) {
      final c = a.at.compareTo(b.at);
      return c != 0 ? c : a.seq.compareTo(b.seq);
    });
    for (final e in ordered) {
      switch (e) {
        case PoolPurchase(:final costPaise):
          if (costPaise <= 0) return PoolInvalid(e.tradeId, 'Amount must be more than zero');
          cost = addExact(cost, costPaise);
        case PoolRedemption():
          if (e.grossPaise <= 0) return PoolInvalid(e.tradeId, 'Amount must be more than zero');
          final d = e.disposedCostPaise;
          if (d < 0) return PoolInvalid(e.tradeId, 'Reported profit is more than the amount received');
          if (d > cost) return PoolInvalid(e.tradeId, 'Sold cost is more than the invested amount held');
          cost -= d;
          disposed[e.tradeId] = d;
      }
    }
    return PoolOk(cost, disposed);
  }
}
