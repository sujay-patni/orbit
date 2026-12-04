import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/blocks.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/india_market.dart';
import 'package:orbit/features/investments/investments.dart'
    show InvestmentDecimal, ParsedInvalid, ParsedOk, rupeesToPaise;
import 'package:orbit/features/trading/data/trading_repository.dart';
import 'package:orbit/features/trading/domain/engine/contract.dart';
import 'package:orbit/features/trading/domain/engine/fill.dart';
import 'package:orbit/features/trading/domain/trading_model.dart';
import 'package:orbit/features/trading/presentation/trading_widgets.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:uuid/uuid.dart';

Widget _field(String label, TextEditingController controller, {bool enabled = true, bool number = false}) => Padding(
  padding: const EdgeInsets.symmetric(vertical: OrbitSpacing.s),
  child: TextField(
    key: ValueKey(label),
    controller: controller,
    enabled: enabled,
    keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
    decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
  ),
);

class TradingSetupScreen extends StatefulWidget {
  const TradingSetupScreen({super.key});
  @override
  State<TradingSetupScreen> createState() => _TradingSetupScreenState();
}

class _TradingSetupScreenState extends State<TradingSetupScreen> {
  OrbitRouteUiState? ui;
  String? id, wallet, profit, loss, charges, observed, error;
  int? generation;
  bool busy = false;
  void remember() => ui?.write('trading.setupDraft', <String, Object?>{
    'id': id,
    'wallet': wallet,
    'profit': profit,
    'loss': loss,
    'charges': charges,
    'observed': observed,
    'generation': generation,
  });
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ui != null) return;
    ui = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    final d = ui!.read<Map<String, Object?>>('trading.setupDraft');
    if (d != null) {
      id = d['id'] as String?;
      wallet = d['wallet'] as String?;
      profit = d['profit'] as String?;
      loss = d['loss'] as String?;
      charges = d['charges'] as String?;
      observed = d['observed'] as String?;
      generation = d['generation'] as int?;
    }
  }

  void edit(TradingScreenData data, TradingSetup? setup) {
    setState(() {
      id = setup?.id ?? const Uuid().v4();
      wallet = setup?.walletAccountId;
      profit = setup?.profitCategoryId;
      loss = setup?.lossCategoryId;
      charges = setup?.chargesCategoryId;
      observed = setup == null ? null : TradingCodec.encode(setup);
      generation = data.generation;
      error = null;
      remember();
    });
  }

  Future<void> save() async {
    if (busy) return;
    if (wallet == null || profit == null || loss == null || charges == null) {
      setState(() => error = 'Choose a wallet and all three categories.');
      return;
    }
    setState(() => busy = true);
    final result = await trading(context).saveSetup(
      generation!,
      TradingSetup(
        id: id!,
        walletAccountId: wallet!,
        profitCategoryId: profit!,
        lossCategoryId: loss!,
        chargesCategoryId: charges!,
      ),
      expected: observed == null ? null : TradingCodec.decode(observed!) as TradingSetup,
    );
    if (!mounted) return;
    setState(() {
      busy = false;
      if (result is Saved) {
        id = null;
        observed = null;
        ui!.remove('trading.setupDraft');
        error = null;
      } else {
        error = tradingOutcome(result);
      }
    });
  }

  @override
  Widget build(BuildContext context) => TradingPage(
    route: 'trading/setup',
    title: 'Trading setup',
    child: TradingData(
      builder: (context, data) {
        final accounts = data.ledger.accounts.where(
          (a) => !a.deleted && !a.hidden && a.currency == IndiaMarket.currency,
        );
        final cats = data.ledger.pickableCategories();
        final used = id != null && data.snapshot.fills.values.any((r) => r.setupId == id);
        String catName(String? value) => cats.where((c) => c.id == value).firstOrNull?.name ?? 'Choose category';
        Widget category(String label, String? value, bool income, ValueChanged<String> pick) => Picker<String>(
          label: label,
          shown: catName(value),
          options: [
            for (final c in cats)
              if (c.type == (income ? TxType.income : TxType.expense)) (c.id, c.name),
          ],
          onPick: pick,
        );
        return ListView(
          padding: const EdgeInsets.all(OrbitSpacing.m),
          children: [
            Text(
              'Choose an existing INR broker wallet and distinct categories for actual profit, loss and charges.',
              style: OrbitText.dim(context, OrbitText.rowSecondary),
            ),
            for (final s in data.snapshot.setups.values)
              ListTile(
                title: Text(setupLabel(data, s)),
                subtitle: Text(
                  data.snapshot.fills.values.any((r) => r.setupId == s.id)
                      ? 'In use · wallet and categories are fixed'
                      : 'Unused setup',
                ),
                onTap: busy ? null : () => edit(data, s),
              ),
            OutlinedButton(onPressed: busy ? null : () => edit(data, null), child: const Text('New trading setup')),
            if (id != null) ...[
              if (used)
                Text(
                  'This setup has trading records. Create another setup to change its wallet or categories.',
                  style: OrbitText.dim(context, OrbitText.rowSecondary),
                ),
              AbsorbPointer(
                absorbing: busy || used,
                child: FormSection(
                  title: observed == null ? 'New setup' : 'Setup details',
                  children: [
                    Picker<String>(
                      label: 'INR wallet',
                      shown: data.ledger.accounts.where((a) => a.id == wallet).firstOrNull?.name ?? 'Choose wallet',
                      options: [for (final a in accounts) (a.id, a.name)],
                      onPick: (v) => setState(() {
                        wallet = v;
                        remember();
                      }),
                    ),
                    category(
                      'Profit category',
                      profit,
                      true,
                      (v) => setState(() {
                        profit = v;
                        remember();
                      }),
                    ),
                    category(
                      'Loss category',
                      loss,
                      false,
                      (v) => setState(() {
                        loss = v;
                        remember();
                      }),
                    ),
                    category(
                      'Charges category',
                      charges,
                      false,
                      (v) => setState(() {
                        charges = v;
                        remember();
                      }),
                    ),
                  ],
                ),
              ),
              if (error != null) ErrorState(message: error!, compact: true),
              if (!used)
                FilledButton(onPressed: busy ? null : save, child: Text(busy ? 'Saving…' : 'Save trading setup')),
            ],
            TextButton(
              onPressed: busy ? null : () => tradingNavigate(context, 'accountsSetting'),
              child: const Text('Manage accounts'),
            ),
            TextButton(
              onPressed: busy ? null : () => tradingNavigate(context, 'categories/income'),
              child: const Text('Manage income categories'),
            ),
            TextButton(
              onPressed: busy ? null : () => tradingNavigate(context, 'categories/expense'),
              child: const Text('Manage expense categories'),
            ),
          ],
        );
      },
    ),
  );
}

class TradingFillForm extends StatefulWidget {
  const TradingFillForm({super.key, this.id});
  final String? id;
  @override
  State<TradingFillForm> createState() => _TradingFillFormState();
}

class _TradingFillFormState extends State<TradingFillForm> {
  final fields = {
    for (final key in [
      'Symbol',
      'Expiry (YYYY-MM-DD)',
      'Lot size',
      'Strike',
      'Quantity (units)',
      'Price (rupees)',
      'Actual charges (rupees)',
      'Date (YYYY-MM-DD)',
      'Time (HH:mm:ss)',
      'Sequence',
      'Note',
    ])
      key: TextEditingController(),
  };
  OrbitRouteUiState? ui;
  String? fillId, setupJson, originalJson, error;
  int? generation;
  String segment = 'equity', exchange = 'nse', product = 'intraday', side = 'buy', optionType = 'ce';
  bool busy = false, seeded = false;
  TradingFillRecord? get original =>
      originalJson == null ? null : TradingCodec.decode(originalJson!) as TradingFillRecord;
  TradingSetup? get setup => setupJson == null ? null : TradingCodec.decode(setupJson!) as TradingSetup;
  String text(String key) => fields[key]!.text.trim();
  void remember() {
    if (!seeded) return;
    ui?.write('trading.fillDraft', <String, Object?>{
      'id': fillId,
      'setup': setupJson,
      'original': originalJson,
      'generation': generation,
      'segment': segment,
      'exchange': exchange,
      'product': product,
      'side': side,
      'optionType': optionType,
      for (final entry in fields.entries) entry.key: entry.value.text,
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ui != null) return;
    ui = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    final d = ui!.read<Map<String, Object?>>('trading.fillDraft');
    if (d != null) {
      fillId = d['id'] as String;
      setupJson = d['setup'] as String?;
      originalJson = d['original'] as String?;
      generation = d['generation'] as int;
      segment = d['segment'] as String;
      exchange = d['exchange'] as String;
      product = d['product'] as String;
      side = d['side'] as String;
      optionType = d['optionType'] as String;
      for (final e in fields.entries) {
        e.value.text = d[e.key] as String;
      }
      seeded = true;
    }
    for (final c in fields.values) {
      c.addListener(remember);
    }
  }

  void seed(TradingScreenData data) {
    if (seeded) return;
    final r = widget.id == null ? null : data.snapshot.fills[widget.id];
    if (widget.id != null && (r == null || r.isDeleted)) return;
    generation = data.generation;
    fillId = r?.id ?? const Uuid().v4();
    originalJson = r == null ? null : TradingCodec.encode(r);
    if (r != null) {
      setupJson = TradingCodec.encode(data.snapshot.setups[r.setupId]!);
      final f = r.fill;
      segment = f.contract.segment.name;
      exchange = f.contract.exchange.name;
      product = f.product.name;
      side = f.side.name;
      optionType = f.contract.optionType?.name ?? 'ce';
      fields['Symbol']!.text = f.contract.symbol;
      fields['Expiry (YYYY-MM-DD)']!.text = f.contract.expiry?.toString() ?? '';
      fields['Lot size']!.text = f.contract.lotSize?.toString() ?? '';
      fields['Strike']!.text = f.contract.strike?.toPlainString() ?? '';
      fields['Quantity (units)']!.text = f.quantity.toPlainString();
      fields['Price (rupees)']!.text = f.price.toPlainString();
      fields['Actual charges (rupees)']!.text =
          '${f.charges.total ~/ 100}.${(f.charges.total % 100).toString().padLeft(2, '0')}';
      fields['Note']!.text = r.note;
    }
    final at = DateTime.fromMillisecondsSinceEpoch(r?.fill.at ?? DateTime.now().millisecondsSinceEpoch);
    fields['Date (YYYY-MM-DD)']!.text = LocalDate.fromDateTime(at).toString();
    fields['Time (HH:mm:ss)']!.text = time(at);
    fields['Sequence']!.text = '${r?.fill.seq ?? 0}';
    seeded = true;
    remember();
  }

  static String time(DateTime at) => [at.hour, at.minute, at.second].map((v) => v.toString().padLeft(2, '0')).join(':');
  Future<void> save() async {
    if (busy) return;
    try {
      if (setup == null) throw const FormatException('Choose a trading setup.');
      if (segment == 'equity' && product == 'carry') throw const FormatException('Delivery trades go in Holdings.');
      final qty = InvestmentDecimal.parseQuantity(text('Quantity (units)'), wholeOnly: true),
          price = InvestmentDecimal.parsePrice(text('Price (rupees)'));
      if (qty is ParsedInvalid) throw FormatException('Quantity: ${qty.reason}');
      // Existing expiry fills may retain their canonical zero settlement price.
      final old = original;
      final zeroExpiry = old?.fill.origin == FillOrigin.expiry && text('Price (rupees)') == '0';
      if (price is ParsedInvalid && !zeroExpiry) throw FormatException('Price: ${price.reason}');
      final fee = rupeesToPaise(text('Actual charges (rupees)'));
      if (fee == null) {
        throw const FormatException('Enter actual charges, including 0 when none were charged (at most two decimals).');
      }
      final seq = int.tryParse(text('Sequence'));
      if (seq == null || seq < 0) throw const FormatException('Sequence must be a whole number, zero or more.');
      final day = LocalDate.parse(text('Date (YYYY-MM-DD)'));
      final t = RegExp(r'^(\d{2}):(\d{2}):(\d{2})$').firstMatch(text('Time (HH:mm:ss)'));
      if (t == null) throw const FormatException('Enter time as HH:mm:ss.');
      final h = int.parse(t[1]!), m = int.parse(t[2]!), s = int.parse(t[3]!);
      if (h > 23 || m > 59 || s > 59) throw const FormatException('Enter a valid time.');
      var at = DateTime(day.year, day.month, day.day, h, m, s).millisecondsSinceEpoch;
      if (old != null &&
          day == LocalDate.fromEpochMs(old.fill.at) &&
          text('Time (HH:mm:ss)') == time(DateTime.fromMillisecondsSinceEpoch(old.fill.at))) {
        at = old.fill.at;
      }
      final Contract contract;
      if (old != null) {
        contract = old.fill.contract;
      } else {
        final ex = Exchange.values.byName(exchange);
        if (segment == 'equity') {
          contract = Contract.equity(text('Symbol'), exchange: ex);
        } else {
          final expiry = LocalDate.parse(text('Expiry (YYYY-MM-DD)')), lot = int.tryParse(text('Lot size'));
          if (lot == null || lot <= 0) {
            throw const FormatException('Enter a positive whole lot size. Quantity is total units, not lots.');
          }
          if (segment == 'futures') {
            contract = Contract.future(text('Symbol'), expiry, lotSize: lot, exchange: ex);
          } else {
            final strike = InvestmentDecimal.parsePrice(text('Strike'));
            if (strike is ParsedInvalid) throw FormatException('Strike: ${strike.reason}');
            contract = Contract.option(
              text('Symbol'),
              expiry,
              (strike as ParsedOk).value,
              OptionType.values.byName(optionType),
              lotSize: lot,
              exchange: ex,
            );
          }
        }
      }
      final fill = Fill(
        id: fillId!,
        contract: contract,
        product: old?.fill.product ?? Product.values.byName(product),
        side: Side.values.byName(side),
        at: at,
        seq: seq,
        quantity: (qty as ParsedOk).value,
        price: zeroExpiry ? old!.fill.price : (price as ParsedOk).value,
        charges: old != null && fee == old.fill.charges.total ? old.fill.charges : Charges(fee),
        origin: old?.fill.origin ?? FillOrigin.manual,
        closeKind: old?.fill.closeKind,
      );
      if (fill.problem case final problem?) throw FormatException(problem);
      setState(() => busy = true);
      final repo = trading(context);
      final result = old == null
          ? await repo.recordFill(generation!, setup!, fill, note: text('Note'))
          : await repo.editFill(generation!, expected: old, fill: fill, note: text('Note'));
      if (!mounted) return;
      if (result is Saved) {
        ui!.remove('trading.fillDraft');
        Navigator.of(context).maybePop();
      } else {
        setState(() {
          busy = false;
          error = tradingOutcome(result);
        });
      }
    } on FormatException catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = e.message;
        });
      }
    } on ArgumentError catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = '${e.message}';
        });
      }
    }
  }

  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TradingPage(
    route: widget.id == null ? 'trading/new' : 'trading/fill/${widget.id}',
    title: widget.id == null ? 'Record trading fill' : 'Edit trading fill',
    bar: false,
    child: TradingData(
      builder: (context, data) {
        seed(data);
        if (!seeded) {
          return const EmptyState(
            title: 'Fill unavailable',
            message: 'It may have moved to Deleted. Return to Trading.',
          );
        }
        final old = original, chosen = setup;
        final delivery = segment == 'equity' && product == 'carry';
        Widget pick(String label, String value, List<(String, String)> options, ValueChanged<String> change) => Padding(
          padding: const EdgeInsets.symmetric(vertical: OrbitSpacing.s),
          child: Picker<String>(
            label: label,
            shown: options.where((p) => p.$1 == value).firstOrNull?.$2 ?? value,
            options: options,
            onPick: (v) => setState(() {
              change(v);
              remember();
            }),
          ),
        );
        return ListView(
          padding: const EdgeInsets.all(OrbitSpacing.m),
          children: [
            AbsorbPointer(
              absorbing: busy,
              child: FormSection(
                title: 'Executed fill',
                children: [
                  if (old == null)
                    Picker<String>(
                      label: 'Trading setup',
                      shown: chosen == null ? 'Choose setup' : setupLabel(data, chosen),
                      options: [for (final s in data.snapshot.setups.values) (s.id, setupLabel(data, s))],
                      onPick: (v) => setState(() {
                        setupJson = TradingCodec.encode(data.snapshot.setups[v]!);
                        remember();
                      }),
                    )
                  else
                    ListTile(
                      title: Text(setupLabel(data, chosen!)),
                      subtitle: const Text('Setup, contract and product are fixed for an existing fill.'),
                    ),
                  if (data.snapshot.setups.isEmpty)
                    TextButton(
                      onPressed: busy ? null : () => tradingNavigate(context, 'trading/setup'),
                      child: const Text('Create trading setup'),
                    ),
                  if (old != null)
                    ListTile(
                      title: Text(old.fill.contract.label),
                      subtitle: Text('${old.fill.contract.exchange.name.toUpperCase()} · ${old.fill.product.name}'),
                    ),
                  if (old == null) ...[
                    pick('Segment', segment, const [
                      ('equity', 'Shares'),
                      ('futures', 'Futures'),
                      ('options', 'Options'),
                    ], (v) => segment = v),
                    pick('Exchange', exchange, const [('nse', 'NSE'), ('bse', 'BSE')], (v) => exchange = v),
                    _field('Symbol', fields['Symbol']!),
                    pick('Product', product, const [
                      ('intraday', 'Intraday'),
                      ('carry', 'Carry overnight'),
                    ], (v) => product = v),
                    if (segment != 'equity') ...[
                      _field('Expiry (YYYY-MM-DD)', fields['Expiry (YYYY-MM-DD)']!),
                      _field('Lot size', fields['Lot size']!, number: true),
                      if (segment == 'options') ...[
                        _field('Strike', fields['Strike']!, number: true),
                        pick('Option type', optionType, const [
                          ('ce', 'Call (CE)'),
                          ('pe', 'Put (PE)'),
                        ], (v) => optionType = v),
                      ],
                    ],
                  ],
                  pick('Side', side, const [('buy', 'Buy'), ('sell', 'Sell')], (v) => side = v),
                  _field('Quantity (units)', fields['Quantity (units)']!, number: true),
                  Text(
                    'Enter total whole units. For F&O, multiply lots by the recorded lot size.',
                    style: OrbitText.dim(context, OrbitText.rowSecondary),
                  ),
                  _field('Price (rupees)', fields['Price (rupees)']!, number: true),
                  _field('Actual charges (rupees)', fields['Actual charges (rupees)']!, number: true),
                  Text(
                    'Enter actual charges for this fill from your broker, including 0 when none were charged.',
                    style: OrbitText.dim(context, OrbitText.rowSecondary),
                  ),
                  _field('Date (YYYY-MM-DD)', fields['Date (YYYY-MM-DD)']!),
                  _field('Time (HH:mm:ss)', fields['Time (HH:mm:ss)']!),
                  _field('Sequence', fields['Sequence']!, number: true),
                  Text(
                    'For fills at the same time, use sequence to record execution order.',
                    style: OrbitText.dim(context, OrbitText.rowSecondary),
                  ),
                  _field('Note', fields['Note']!),
                ],
              ),
            ),
            if (delivery) ...[
              const Text('Delivery trades go in Holdings.'),
              TextButton(
                onPressed: busy ? null : () => tradingNavigate(context, 'investments'),
                child: const Text('Open Holdings'),
              ),
            ],
            if (error != null) ErrorState(message: error!, compact: true),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: OrbitSpacing.m),
              child: FilledButton(
                key: const ValueKey('saveTradingFill'),
                onPressed: busy || delivery ? null : save,
                child: Text(busy ? 'Saving…' : 'Save trading fill'),
              ),
            ),
          ],
        );
      },
    ),
  );
}
