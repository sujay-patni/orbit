import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Ledger entries a trade creates.
///  - Buy gross G, charges F: transfer G funding → investment; expense F from funding.
///  - Sell gross S, FIFO cost C: transfer S investment → settlement; income S−C (or expense C−S) on the
///    investment account, so it falls by exactly C; expense sell charges F from settlement.
///  - Zero amounts create no entry. Buy charges are never counted again on sale.
enum PostingRole {
  purchase('PURCHASE'),
  buyCharges('BUY_CHARGES'),
  sale('SALE'),
  realisedGain('REALISED_GAIN'),
  realisedLoss('REALISED_LOSS'),
  sellCharges('SELL_CHARGES'),
  ipoBlock('IPO_BLOCK'),
  ipoRefund('IPO_REFUND'),

  /// An amount-only buy with no outside money (e.g. a PF contribution), an income entry on the holding account.
  contribution('CONTRIBUTION'),

  /// A converted sale with no sale money, an expense on the holding account that carries the cost removed.
  writeOff('WRITE_OFF');

  const PostingRole(this.code);
  final String code;
  static PostingRole fromCode(String c) =>
      values.firstWhere((v) => v.code == c, orElse: () => throw FormatException('Unknown role $c'));
}

class Leg {
  const Leg(this.role, this.type, this.accountId, {this.toAccountId, required this.amountPaise});
  final PostingRole role;
  final String type, accountId;
  final String? toAccountId;
  final int amountPaise;
  @override
  bool operator ==(Object other) =>
      other is Leg &&
      other.role == role &&
      other.type == type &&
      other.accountId == accountId &&
      other.toAccountId == toAccountId &&
      other.amountPaise == amountPaise;
  @override
  int get hashCode => Object.hash(role, type, accountId, toAccountId, amountPaise);
}

/// Either the charges, or this trade's actual debit/credit (not the whole wallet balance).
sealed class Charges {
  const Charges(this.paise);
  final int paise;
}

class ChargesAmount extends Charges {
  const ChargesAmount(super.paise);
}

class ChargesActualCash extends Charges {
  const ChargesActualCash(super.paise);
}

sealed class PostingResult {
  const PostingResult();
}

class PostingOk extends PostingResult {
  const PostingOk(this.legs, this.chargesPaise, this.netCashPaise);
  final List<Leg> legs;
  final int chargesPaise, netCashPaise;
}

class PostingInvalid extends PostingResult {
  const PostingInvalid(this.reason);
  final String reason;
}

abstract final class Posting {
  static PostingResult buy(String fundingAccountId, String investmentAccountId, int grossPaise, Charges charges) {
    if (fundingAccountId == investmentAccountId) return const PostingInvalid('Choose different accounts');
    if (grossPaise <= 0) return const PostingInvalid('Amount must be more than zero');
    final fee = switch (charges) {
      ChargesAmount(:final paise) => paise,
      ChargesActualCash(:final paise) => subtractExact(paise, grossPaise),
    };
    if (fee < 0) return const PostingInvalid('Amount paid is less than the trade value; check the price or quantity');
    return PostingOk(
      [
        Leg(
          PostingRole.purchase,
          TxType.transfer,
          fundingAccountId,
          toAccountId: investmentAccountId,
          amountPaise: grossPaise,
        ),
        if (fee > 0) Leg(PostingRole.buyCharges, TxType.expense, fundingAccountId, amountPaise: fee),
      ],
      fee,
      -addExact(grossPaise, fee),
    );
  }

  static PostingResult sell(
    String investmentAccountId,
    String settlementAccountId,
    int grossPaise,
    int costPaise,
    Charges charges,
  ) {
    if (settlementAccountId == investmentAccountId) return const PostingInvalid('Choose different accounts');
    if (grossPaise <= 0) return const PostingInvalid('Amount must be more than zero');
    if (costPaise < 0) return const PostingInvalid('Sold cost cannot be negative');
    final fee = switch (charges) {
      ChargesAmount(:final paise) => paise,
      ChargesActualCash(:final paise) => subtractExact(grossPaise, paise),
    };
    if (fee < 0) {
      return const PostingInvalid('Amount received is more than the trade value; check the price or quantity');
    }
    final pnl = subtractExact(grossPaise, costPaise);
    return PostingOk(
      [
        Leg(
          PostingRole.sale,
          TxType.transfer,
          investmentAccountId,
          toAccountId: settlementAccountId,
          amountPaise: grossPaise,
        ),
        if (pnl > 0) Leg(PostingRole.realisedGain, TxType.income, investmentAccountId, amountPaise: pnl),
        if (pnl < 0) Leg(PostingRole.realisedLoss, TxType.expense, investmentAccountId, amountPaise: -pnl),
        if (fee > 0) Leg(PostingRole.sellCharges, TxType.expense, settlementAccountId, amountPaise: fee),
      ],
      fee,
      subtractExact(grossPaise, fee),
    );
  }

  /// Change these legs make to one account (same rule as Tx.effectOn).
  static int effectOn(List<Leg> legs, String accountId) => legs.fold(0, (sum, l) {
    final v = switch (l.type) {
      TxType.income => l.accountId == accountId ? l.amountPaise : 0,
      TxType.expense => l.accountId == accountId ? -l.amountPaise : 0,
      _ => (l.accountId == accountId ? -l.amountPaise : 0) + (l.toAccountId == accountId ? l.amountPaise : 0),
    };
    return sum + v;
  });
}
