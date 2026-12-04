import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';

// Preserve the public Home cash API; Goals owns the one canonical reservation calculation.
export 'package:orbit/features/goals/goals.dart' show HomeCash, homeCash;

/// "Cards to pay": billed card balances due on their payment dates, in the main currency, computed
/// exactly as the "payable" amount on the Accounts screen's card rows (visible, not deleted card accounts).
int homeCardsToPay(LedgerView s) => s.liveAccounts
    .where((a) => a.isCard && !a.hidden)
    .fold(0, (n, a) => addExact(n, s.toMain(s.cardStatus(a).payable, a.id)));
