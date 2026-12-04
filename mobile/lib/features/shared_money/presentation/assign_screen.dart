import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/states.dart' show EmptyState, RefusedNotice;
import 'package:orbit/core/theme/theme.dart' show OrbitText;
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/presentation/party_picker.dart';
import 'package:orbit/features/shared_money/presentation/people_sources_screen.dart';
import 'package:orbit/features/shared_money/presentation/shared_amount.dart';
import 'package:orbit/features/shared_money/presentation/shared_money_ui.dart';
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// `people/assign/{source}` (0.6 F4 PLAN §18.3 I, §18.11 item 4): gives any amount of a shared account's
/// Unaccounted to a person or a group (a group needs no member split). Nothing in your entries changes: the
/// account balance is already right, only who it is with moves. Any amount is allowed (§18.14): more than
/// Unaccounted holds leaves it negative.
class AssignScreen extends StatefulWidget {
  const AssignScreen({super.key, required this.source, this.to});
  final SourceKind source;

  /// A person or group to preselect.
  final String? to;

  @override
  State<AssignScreen> createState() => _AssignScreenState();
}

class _AssignScreenState extends State<AssignScreen> {
  late String? _to = widget.to;
  final _amount = AmountController();
  String? _error, _amountError, _toError;
  bool _busy = false;

  /// Who owes whom when Unaccounted is zero (otherwise it follows Unaccounted's sign).
  bool _theyOweMe = true;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  String get _route => 'people/assign/${widget.source.code}';

  String _money(BuildContext context, String currency, int minor) =>
      '${currencySymbolOf(context, currency) ?? '$currency '}${sharedNumbers(context, currency).formatMinor(minor)}';

  Future<String?> _pick(SourcesUiReady ready) => showPartyPicker(
    context,
    title: 'Assign to',
    selectedId: _to,
    groups: partyPickerGroups(ready.snapshot, account: widget.source, groups: true, selectedId: _to),
    empty: PickerEmpty(
      title: 'No people yet',
      actionLabel: 'Add a person',
      onAction: () => peopleOpen(context, 'people/new/person'),
    ),
  );

  Future<void> _save(SourcesUiReady ready, String currency, int unaccounted) async {
    if (_busy) return;
    final minor = _amount.valueMinor;
    if (minor == null || minor <= 0 || _to == null) {
      setState(() {
        _amountError = minor == null || minor <= 0 ? 'Enter an amount.' : null;
        _toError = _to == null ? 'Choose a person or group.' : null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final refused = await SharedMoneyActions.assign(
      LedgerScope.read(context),
      ready.generation,
      source: widget.source,
      counterpartyId: _to!,
      amount: minor,
      date: LocalDate.today().epochDay,
      theyOweMe: unaccounted == 0 ? _theyOweMe : null,
    );
    if (!mounted) return;
    if (refused != null) {
      setState(() {
        _busy = false;
        _error = refused;
      });
      return;
    }
    final name = ready.snapshot.counterparty(_to!)?.name ?? 'them';
    OrbitShell.showMessage(context, 'Assigned ${_money(context, currency, minor)} to $name');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PeopleSourcesBody(
    fallbackRoute: _route,
    fallbackTitle: 'Assign',
    fallbackBusy: _busy,
    builder: (context, ready) {
      final account = ready.account(widget.source);
      if (account == null) {
        return sharedPage(
          route: _route,
          title: 'Assign',
          body: const EmptyState(
            title: 'This shared account is missing',
            message: 'Add it in People ⋮ Shared accounts first.',
          ),
        );
      }
      final unaccounted = ready.unaccounted(widget.source);
      final symbol = currencySymbolOf(context, account.currency) ?? account.currency;
      final typed = _amount.valueMinor;
      // Unaccounted after this assignment, signed like a balance (null until an amount is typed).
      final after = typed == null || unaccounted == 0 ? null : unaccounted - unaccounted.sign * typed;
      return sharedPage(
        route: _route,
        title: 'Assign from ${account.name}',
        onBack: _busy ? () {} : null,
        bottomBar: Padding(
          padding: const EdgeInsets.all(OrbitSpacing.gutter),
          child: OrbitButton.primary(
            label: _busy ? 'Saving…' : 'Assign',
            onPressed: _busy ? null : () => _save(ready, account.currency, unaccounted),
          ),
        ),
        // The layout of Record shared money (§18.13): refusal on top, the amount hero with F3's pad, then rows.
        body: AbsorbPointer(
          absorbing: _busy,
          child: ListView(
            children: [
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.all(OrbitSpacing.gutter),
                  child: RefusedNotice(message: _error!, onDismiss: () => setState(() => _error = null)),
                ),
              SharedAmountHero(
                controller: _amount,
                currency: account.currency,
                symbol: symbol,
                error: _amountError,
                onTap: () async {
                  await openSharedAmountPad(context, _amount, currency: account.currency, symbol: symbol);
                  if (mounted) setState(() => _amountError = null);
                },
              ),
              // §18.14 "Allow, go negative": more than Unaccounted holds is allowed; say what it leaves.
              if (after != null && after.sign != unaccounted.sign && after != 0)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter),
                    child: Text(
                      'Unaccounted will be −${_money(context, account.currency, after.abs())}',
                      key: const ValueKey('assign-after'),
                      style: OrbitText.dim(context, OrbitText.caption),
                    ),
                  ),
                ),
              if (unaccounted == 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    OrbitSpacing.gutter,
                    OrbitSpacing.m,
                    OrbitSpacing.gutter,
                    0,
                  ),
                  child: OrbitSegmentedControl<bool>(
                    segments: const [OrbitSegment(true, 'They owe me'), OrbitSegment(false, 'I owe them')],
                    selected: _theyOweMe,
                    onChanged: (v) => setState(() => _theyOweMe = v),
                  ),
                ),
              OrbitSection(
                children: [
                  OrbitListRow(
                    key: const ValueKey('assign-unaccounted'),
                    headline: unaccounted == 0
                        ? 'Everything in ${account.name} is assigned'
                        : (unaccounted > 0 ? 'Others owe you' : 'You owe others'),
                    supporting: 'Unaccounted · not yet with a person or group',
                    trailing: sharedMoney(context, unaccounted.abs(), account.currency),
                  ),
                  SelectorField<String>(
                    key: const ValueKey('assign-to'),
                    label: 'Assign to',
                    value: _to,
                    display: (id) => ready.snapshot.counterparty(id)?.name ?? 'Someone',
                    placeholder: 'Person or group',
                    pick: (_) => _pick(ready),
                    onChanged: (id) => setState(() {
                      _to = id;
                      _toError = null;
                    }),
                    error: _toError,
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter),
                child: Text(
                  'Nothing in your entries changes: only who this amount is with.',
                  style: OrbitText.dim(context, OrbitText.caption),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
