import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/domain/investment_decimal.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// IPO lifecycle: applying moves the blocked money into the mapped IPO
/// account; allotment is a buy funded from that account; a refund moves money back. The application
/// closes only when nothing is outstanding. Shares may also stay in the IPO account and be sold from it;
/// an adjustment expense settles an unexplained residual so the application can close at zero.
sealed class IpoStep {
  const IpoStep(this.at, this.seq);
  final int at, seq;
}

class IpoApply extends IpoStep {
  const IpoApply(super.at, super.seq, this.blockedPaise);
  final int blockedPaise;
}

class IpoAllot extends IpoStep {
  const IpoAllot(super.at, super.seq, this.quantity, this.costPaise);
  final ExactDecimal quantity;
  final int costPaise;
}

class IpoRefund extends IpoStep {
  const IpoRefund(super.at, super.seq, this.amountPaise);
  final int amountPaise;
}

/// Allotted shares kept in the IPO account (no transfer to the shares account).
class IpoAllotHeld extends IpoStep {
  const IpoAllotHeld(super.at, super.seq, this.quantity, this.costPaise);
  final ExactDecimal quantity;
  final int costPaise;
}

/// Shares kept in the IPO account sold; [costPaise] is their allotment cost.
class IpoSell extends IpoStep {
  const IpoSell(super.at, super.seq, this.quantity, this.costPaise);
  final ExactDecimal quantity;
  final int costPaise;
}

/// An expense on the IPO account that settles part of what is outstanding.
class IpoAdjust extends IpoStep {
  const IpoAdjust(super.at, super.seq, this.amountPaise);
  final int amountPaise;
}

class IpoState {
  IpoState({
    required this.blockedPaise,
    required this.allottedPaise,
    required this.refundedPaise,
    required this.allottedQuantity,
    this.adjustedPaise = 0,
    this.heldPaise = 0,
    ExactDecimal? heldQuantity,
  }) : heldQuantity = heldQuantity ?? ExactDecimal.zero;
  final int blockedPaise, allottedPaise, refundedPaise;
  final ExactDecimal allottedQuantity;
  final int adjustedPaise;

  /// Cost and number of allotted shares still kept in the IPO account.
  final int heldPaise;
  final ExactDecimal heldQuantity;

  int get outstandingPaise => blockedPaise - allottedPaise - refundedPaise - adjustedPaise;
  bool get canClose => blockedPaise > 0 && outstandingPaise == 0 && heldQuantity.signum == 0;

  IpoState copyWith({
    int? blockedPaise,
    int? allottedPaise,
    int? refundedPaise,
    ExactDecimal? allottedQuantity,
    int? adjustedPaise,
    int? heldPaise,
    ExactDecimal? heldQuantity,
  }) => IpoState(
    blockedPaise: blockedPaise ?? this.blockedPaise,
    allottedPaise: allottedPaise ?? this.allottedPaise,
    refundedPaise: refundedPaise ?? this.refundedPaise,
    allottedQuantity: allottedQuantity ?? this.allottedQuantity,
    adjustedPaise: adjustedPaise ?? this.adjustedPaise,
    heldPaise: heldPaise ?? this.heldPaise,
    heldQuantity: heldQuantity ?? this.heldQuantity,
  );
}

sealed class IpoReplay {
  const IpoReplay();
}

class IpoReplayOk extends IpoReplay {
  const IpoReplayOk(this.state);
  final IpoState state;
}

class IpoReplayInvalid extends IpoReplay {
  const IpoReplayInvalid(this.reason);
  final String reason;
}

abstract final class Ipo {
  static IpoReplay replay(List<IpoStep> events) {
    var s = IpoState(blockedPaise: 0, allottedPaise: 0, refundedPaise: 0, allottedQuantity: ExactDecimal.zero);
    final ordered = sortedStable(events, (a, b) {
      final c = a.at.compareTo(b.at);
      return c != 0 ? c : a.seq.compareTo(b.seq);
    });
    for (final e in ordered) {
      switch (e) {
        case IpoApply(:final blockedPaise):
          if (blockedPaise <= 0) return const IpoReplayInvalid('Blocked amount must be more than zero');
          s = s.copyWith(blockedPaise: addExact(s.blockedPaise, blockedPaise));
        case IpoAllot(:final quantity, :final costPaise):
          if (costPaise <= 0 || quantity.signum <= 0) {
            return const IpoReplayInvalid('Allotment needs shares and an amount');
          }
          if (costPaise > s.outstandingPaise) {
            return const IpoReplayInvalid('Allotment is more than the money still blocked');
          }
          s = s.copyWith(
            allottedPaise: s.allottedPaise + costPaise,
            allottedQuantity: InvestmentDecimal.normalise(s.allottedQuantity + quantity),
          );
        case IpoRefund(:final amountPaise):
          if (amountPaise <= 0) return const IpoReplayInvalid('Refund must be more than zero');
          if (amountPaise > s.outstandingPaise) {
            return const IpoReplayInvalid('Refund is more than the money still blocked');
          }
          s = s.copyWith(refundedPaise: s.refundedPaise + amountPaise);
        case IpoAllotHeld(:final quantity, :final costPaise):
          if (costPaise <= 0 || quantity.signum <= 0) {
            return const IpoReplayInvalid('Allotment needs shares and an amount');
          }
          if (costPaise > s.outstandingPaise) {
            return const IpoReplayInvalid('Allotment is more than the money still blocked');
          }
          s = s.copyWith(
            allottedPaise: s.allottedPaise + costPaise,
            allottedQuantity: InvestmentDecimal.normalise(s.allottedQuantity + quantity),
            heldPaise: s.heldPaise + costPaise,
            heldQuantity: InvestmentDecimal.normalise(s.heldQuantity + quantity),
          );
        case IpoSell(:final quantity, :final costPaise):
          if (costPaise <= 0 || quantity.signum <= 0) return const IpoReplayInvalid('Sale needs shares and an amount');
          if (quantity > s.heldQuantity) {
            return const IpoReplayInvalid('Sale is more than the shares kept in the IPO account');
          }
          final left = InvestmentDecimal.normalise(s.heldQuantity - quantity);
          // Selling the last shares must take exactly the remaining cost; a part sale at most that.
          if (costPaise > s.heldPaise || (left.signum == 0 && costPaise != s.heldPaise)) {
            return const IpoReplayInvalid("Sale and its profit or loss don't match the allotment cost");
          }
          s = s.copyWith(heldPaise: s.heldPaise - costPaise, heldQuantity: left);
        case IpoAdjust(:final amountPaise):
          if (amountPaise <= 0) return const IpoReplayInvalid('Adjustment must be more than zero');
          if (amountPaise > s.outstandingPaise) {
            return const IpoReplayInvalid('Adjustment is more than the money still blocked');
          }
          s = s.copyWith(adjustedPaise: s.adjustedPaise + amountPaise);
      }
    }
    return IpoReplayOk(s);
  }

  /// Money entries for applying: funding → IPO account.
  static List<Leg> applyLegs(String fundingAccountId, String ipoAccountId, int blockedPaise) => [
    Leg(PostingRole.ipoBlock, TxType.transfer, fundingAccountId, toAccountId: ipoAccountId, amountPaise: blockedPaise),
  ];

  /// Allotment is an ordinary buy funded from the IPO account (no separate charges).
  static PostingResult allotLegs(String ipoAccountId, String stocksAccountId, int costPaise) =>
      Posting.buy(ipoAccountId, stocksAccountId, costPaise, const ChargesAmount(0));

  /// Refund: IPO account → funding.
  static List<Leg> refundLegs(String ipoAccountId, String fundingAccountId, int amountPaise) => [
    Leg(PostingRole.ipoRefund, TxType.transfer, ipoAccountId, toAccountId: fundingAccountId, amountPaise: amountPaise),
  ];
}
