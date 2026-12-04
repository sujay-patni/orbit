/// Provider parsers and the registry that picks one (PLAN 8.3, 8.4 step 2).
///
/// A provider is an issuer (HDFC, ICICI, ...) or a payment app (GPay, Paytm, ...). One issuer covers all
/// of its products: HDFC Millennia, HDFC Swiggy and HDFC bank UPI messages all come from HDFC and are told
/// apart by the card / account digits, which the person maps to Orbit accounts once.
library;

import 'package:flutter/foundation.dart' show kDebugMode;

import 'package:orbit/features/capture/domain/capture_model.dart';
import 'package:orbit/features/capture/domain/parse/message_grammar.dart' as g;
import 'package:orbit/features/capture/domain/parse/taught_pattern.dart';

/// Reads one message. Pure: text in, [ParseResult] out.
abstract interface class CaptureParser {
  String get id;
  ParseResult parse(CaptureMessage message);
}

/// The agreed providers, table-driven over the shared grammar. Add a provider by adding a line to
/// [CaptureProviders.all]; a provider needing its own phrasing overrides [parse].
class CaptureProvider implements CaptureParser {
  const CaptureProvider({
    required this.id,
    required this.issuer,
    required this.label,
    this.packages = const {},
    this.smsSenders = const {},
    this.fixedKind,
    this.packagesVerified = false,
  });

  @override
  final String id;
  final String issuer;

  /// Shown on "Choose sources" and the health screen.
  final String label;

  /// Android package names whose notifications this provider reads.
  final Set<String> packages;

  /// SMS sender codes (the part after the operator prefix, for example `HDFCBK` in `VM-HDFCBK-S`).
  final Set<String> smsSenders;

  /// For wallets and UPI apps the account kind is known from the source itself.
  final AccountKind? fixedKind;

  /// False until the package name has been checked on a real phone (device check, TESTS.md).
  final bool packagesVerified;

  bool handles(CaptureMessage m) => switch (m.sourceKind) {
    CaptureSourceKind.notification => packages.contains(m.sourceApp),
    CaptureSourceKind.sms => m.sender != null && smsSenders.contains(senderCode(m.sender!)),
  };

  @override
  ParseResult parse(CaptureMessage message) =>
      readPayment(message, providerId: id, issuer: issuer, fixedKind: fixedKind);
}

/// `VM-HDFCBK-S` → `HDFCBK`; `AD-ICICIB` → `ICICIB`; `HDFCBK` → `HDFCBK`.
String senderCode(String sender) {
  final parts = sender.toUpperCase().split(RegExp(r'[-_ ]'));
  if (parts.length == 1) return parts.single;
  if (parts.length >= 2 && parts[0].length == 2) return parts[1];
  return parts.first;
}

/// The shared reading used by every provider and (marked review-only) by the generic parser.
ParseResult readPayment(
  CaptureMessage message, {
  required String providerId,
  required String issuer,
  AccountKind? fixedKind,
}) {
  final text = g.normalise(message.text);
  if (text.isEmpty) return const NoMatch();
  final hasVerb = g.hasPaymentVerb(text);
  final not = g.notAPayment(text, hasVerb: hasVerb);
  if (not != null) return NotAPayment(not);
  final dir = g.direction(text);
  if (dir == null) return const NoMatch();
  final amounts = g.paymentAmounts(text);
  if (amounts.isEmpty) return const NoMatch();
  final distinct = {for (final a in amounts) '${a.currency}:${a.minor}'};
  // A card spend in a foreign currency often shows the INR equivalent too; anything else with two
  // different payment amounts is not safe to read.
  final first = amounts.first;
  if (distinct.length > 1 && !(first.currency != 'INR' && amounts.skip(1).every((a) => a.currency == 'INR'))) {
    return const Ambiguous('several amounts');
  }
  return Parsed(
    ParsedPayment(
      providerId: providerId,
      direction: dir,
      kind: g.kind(text, dir),
      amount: first.minor,
      currency: first.currency,
      account: g.accountHint(text, issuer, fixedKind: fixedKind),
      counterparty: g.counterparty(text, dir),
      reference: g.reference(text),
      occurredAt: message.receivedAt,
    ),
  );
}

/// Reads unfamiliar formats. Callers with the ledger currency context get confidence bands.
class GenericParser implements CaptureParser {
  const GenericParser();
  @override
  String get id => 'generic';

  @override
  ParseResult parse(
    CaptureMessage message, {
    String issuer = 'unknown',
    String? baseCurrency,
    Set<String> configuredCurrencies = const {},
    bool chosenSource = false,
  }) {
    if (baseCurrency == null && configuredCurrencies.isEmpty && !chosenSource) {
      final legacy = readPayment(message, providerId: id, issuer: issuer);
      return legacy is Parsed ? Parsed(legacy.payment.copyWith(reviewOnly: true)) : legacy;
    }
    final text = g.normalise(message.text);
    final hasVerb = g.hasPaymentVerb(text);
    final not = g.notAPayment(text, hasVerb: hasVerb);
    if (not != null) return NotAPayment(not);
    final direction = g.direction(text);
    if (direction == null) return const NoMatch();
    if (g.hasConflictingDirections(text)) return const Ambiguous('conflicting payment directions');
    final result = g.genericAmounts(text, baseCurrency: baseCurrency, configuredCurrencies: configuredCurrencies);
    if (result.unsupported) return const Ambiguous('unsupported currency or amount precision');
    final amounts = {for (final amount in result.amounts) (amount.currency, amount.minor): amount};
    if (amounts.length > 1) return const Ambiguous('several amounts');
    if (amounts.isEmpty) return const NoMatch();
    final amount = amounts.values.single;
    final account = g.accountHint(text, issuer);
    final merchant = g.counterparty(text, direction);
    final reference = g.reference(text);
    final sender = message.sender;
    final transactional =
        message.sourceKind == CaptureSourceKind.sms &&
        sender != null &&
        RegExp(r'^[A-Z]{5,8}$').hasMatch(senderCode(sender));
    final confidence =
        ((result.marked ? 30 : 20) +
                25 +
                (account == null ? 0 : 15) +
                (reference == null ? 0 : 10) +
                (merchant == null ? 0 : 10) +
                (transactional || chosenSource ? 10 : 0) -
                (g.hasPromotionLanguage(text) ? 40 : 0))
            .clamp(0, 100);
    if (confidence < 50) return const Ambiguous('low confidence');
    return Parsed(
      ParsedPayment(
        providerId: id,
        direction: direction,
        kind: g.kind(text, direction),
        amount: amount.minor,
        currency: amount.currency,
        account: account,
        counterparty: merchant,
        reference: reference,
        occurredAt: message.receivedAt,
        confidence: confidence,
        reviewOnly: confidence < 80,
      ),
    );
  }
}

/// True only in a debug build with `--dart-define=ORBIT_SYNTHETIC_CAPTURE=true` (the device-wave audit APK).
const bool syntheticCaptureEnabled = kDebugMode && bool.fromEnvironment('ORBIT_SYNTHETIC_CAPTURE');

class CaptureProviders {
  const CaptureProviders._();

  // Package names confirmed against the installed-package list of the owner's phone (owner phone session,
  // 18 Nov 2026, read-only `pm list packages`): packagesVerified: true. The manifest <queries> list mirrors these.
  static const all = <CaptureProvider>[
    CaptureProvider(
      id: 'hdfc',
      issuer: 'hdfc',
      label: 'HDFC Bank (accounts, Millennia, Swiggy cards)',
      // The current HDFC Bank app and PayZapp (HDFC's wallet / card app).
      packages: {'com.hdfcbank.android.now', 'com.hdfcbank.payzapp'},
      packagesVerified: true,
      smsSenders: {'HDFCBK', 'HDFCBN'},
    ),
    CaptureProvider(
      id: 'icici',
      issuer: 'icici',
      label: 'ICICI Bank (accounts, Sapphiro, Amazon Pay card)',
      packages: {'com.csam.icici.bank.imobile'},
      packagesVerified: true,
      smsSenders: {'ICICIB', 'ICICIT', 'ICICIO'},
    ),
    CaptureProvider(
      id: 'hsbc',
      issuer: 'hsbc',
      label: 'HSBC India (accounts, Live+ card)',
      packages: {'in.hsbc.hsbcindia'},
      packagesVerified: true,
      smsSenders: {'HSBCIN', 'HSBCBK'},
    ),
    CaptureProvider(
      id: 'scapia',
      issuer: 'scapia',
      label: 'Scapia (Federal Bank card)',
      packages: {'cards.scapia.android'},
      packagesVerified: true,
      smsSenders: {'SCAPIA', 'FEDBNK', 'FEDFIB', 'FEDSCP'},
    ),
    CaptureProvider(
      id: 'zaggle',
      issuer: 'zaggle',
      label: 'Zaggle',
      packages: {'com.zaggle'},
      packagesVerified: true,
      smsSenders: {'ZAGGLE', 'ZAGLPY'},
    ),
    CaptureProvider(
      id: 'amazonpay',
      issuer: 'amazonpay',
      label: 'Amazon Pay balance',
      packages: {'in.amazon.mShop.android.shopping'},
      packagesVerified: true,
      smsSenders: {'AMAZON', 'AMZNPY', 'AMAZPY'},
      fixedKind: AccountKind.wallet,
    ),
    CaptureProvider(
      id: 'gpay',
      issuer: 'gpay',
      label: 'Google Pay',
      packages: {'com.google.android.apps.nbu.paisa.user'},
      packagesVerified: true,
      fixedKind: AccountKind.upi,
    ),
    CaptureProvider(
      id: 'paytm',
      issuer: 'paytm',
      label: 'Paytm',
      packages: {'net.one97.paytm'},
      packagesVerified: true,
      smsSenders: {'PAYTMB', 'IPAYTM'},
      fixedKind: AccountKind.upi,
    ),
  ];

  /// Device-wave synthetic source (audit/debug builds only, never release): notifications posted with
  /// `adb shell cmd notification post …` arrive from `com.android.shell`, so the audit app can be tested without
  /// reading any real bank notification. Not in [all], so the manifest `<queries>` list is unchanged.
  static const synthetic = CaptureProvider(
    id: 'synthetic',
    issuer: 'synthetic',
    label: 'Synthetic test notifications (audit build only)',
    packages: {'com.android.shell'},
  );

  /// [all], plus [synthetic] when [withSynthetic].
  static List<CaptureProvider> activeWith({required bool withSynthetic}) => [...all, if (withSynthetic) synthetic];

  /// What the app offers and reads: [all], plus [synthetic] only in a debug build made with
  /// `--dart-define=ORBIT_SYNTHETIC_CAPTURE=true`. Release builds and host tests: exactly [all].
  static List<CaptureProvider> get active => activeWith(withSynthetic: syntheticCaptureEnabled);

  static CaptureProvider? byId(String id) {
    for (final p in active) {
      if (p.id == id) return p;
    }
    return null;
  }
}

/// Picks the provider for a message and falls back to the generic parser (PLAN 8.4 step 2):
/// - a provider's `NotAPayment` is final, never rescued;
/// - a provider's `NoMatch` goes to the generic parser, whose result is review only;
/// - a message from no known provider is read by the generic parser only.
class ProviderRegistry {
  const ProviderRegistry([List<CaptureProvider>? providers, this.generic = const GenericParser()])
    : _providers = providers;
  final List<CaptureProvider>? _providers;

  /// Defaults to [CaptureProviders.active].
  List<CaptureProvider> get providers => _providers ?? CaptureProviders.active;
  final GenericParser generic;

  CaptureProvider? providerFor(CaptureMessage m) {
    for (final p in providers) {
      if (p.handles(m)) return p;
    }
    return null;
  }

  ParseResult parse(
    CaptureMessage m, {
    String? baseCurrency,
    Set<String> configuredCurrencies = const {},
    bool chosenSource = false,
    String? customSourceId,
    Iterable<TaughtPattern> taughtPatterns = const [],
  }) {
    final provider = providerFor(m);
    if (provider != null) {
      final result = provider.parse(m);
      if (result is! NoMatch) return result;
    }
    final issuer = provider?.issuer ?? (customSourceId == null ? 'unknown' : 'custom.$customSourceId');
    for (final pattern in taughtPatterns) {
      final taught = pattern.read(
        m,
        issuer: issuer,
        baseCurrency: baseCurrency,
        configuredCurrencies: configuredCurrencies,
      );
      if (taught != null) return Parsed(taught);
    }
    return generic.parse(
      m,
      issuer: issuer,
      baseCurrency: baseCurrency,
      configuredCurrencies: configuredCurrencies,
      chosenSource: chosenSource,
    );
  }
}
