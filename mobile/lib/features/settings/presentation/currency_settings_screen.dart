import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

class CurrencySettingsScreen extends StatefulWidget {
  const CurrencySettingsScreen({super.key});
  @override
  State<CurrencySettingsScreen> createState() => _CurrencySettingsScreenState();
}

class _CurrencySettingsScreenState extends State<CurrencySettingsScreen> {
  Currency? _editing;
  String _rate = '';

  void _open(Currency c) => setState(() {
    _editing = c;
    _rate = c.rate.toString();
  });
  void _back() => setState(() => _editing = null);

  void _message(String text) => showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      content: Text(text),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK')),
      ],
    ),
  );

  Future<void> _editRate() async {
    final value = await showNameDialog(
      context,
      title: 'Exchange rate',
      initial: _rate,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
    );
    if (mounted && value != null) setState(() => _rate = value);
  }

  Future<void> _save() async {
    final value = double.tryParse(_rate);
    if (value == null || !value.isFinite || value <= 0) {
      _message('Enter an exchange rate above zero.');
      return;
    }
    final c = _editing!;
    await LedgerScope.read(context).saveCurrencyRate(
      Currency(
        code: c.code,
        name: c.name,
        symbol: c.symbol,
        rate: value,
        main: c.main,
      ),
    );
    if (mounted) _back();
  }

  @override
  Widget build(BuildContext context) {
    final s = LedgerScope.of(context).state;
    final currency = _editing;
    final list = s.currencies.where((c) => !c.main).toList();
    return PageFrame(
      route: 'currencies',
      onBack: currency == null ? null : _back,
      child: Stack(
        children: [
          Column(
            children: [
              OrbitTopBar(
                title: 'Sub Currency Setting',
                back: true,
                actions: [
                  if (currency == null)
                    IconButton(
                      tooltip: 'Add currency',
                      icon: const Icon(Icons.add, size: 20),
                      onPressed: () => _message('Adding currencies is not available yet.'),
                    ),
                ],
              ),
              if (currency == null)
                Expanded(
                  child: ListView.builder(
                    padding: EdgeInsets.zero,
                    itemCount: list.length,
                    itemBuilder: (context, i) {
                      final c = list[i];
                      return SizedBox(
                        key: ValueKey(c.code),
                        height: 47,
                        child: Row(
                          children: [
                            SizedBox(
                              width: 60,
                              height: double.infinity,
                              child: InkWell(
                                onTap: () => _message(
                                  'Removing currencies is not available yet.',
                                ),
                                child: const Center(
                                  child: SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: Checkbox(
                                      value: false,
                                      onChanged: null,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Expanded(
                              child: InkWell(
                                onTap: () => _open(c),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${c.code} 1.00  =  ${s.mainCurrency} ${c.rate}',
                                      maxLines: 1,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        height: 18 / 13,
                                      ),
                                    ),
                                    Text(
                                      c.name,
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontSize: 12,
                                        height: 16 / 12,
                                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 50,
                              height: double.infinity,
                              child: InkWell(
                                onTap: () => _open(c),
                                child: Icon(
                                  Icons.edit_outlined,
                                  size: 18,
                                  semanticLabel: 'Edit ${c.code}',
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 50,
                              height: double.infinity,
                              child: InkWell(
                                onTap: () => _message(
                                  'Reordering currencies is not available yet.',
                                ),
                                child: const Icon(
                                  Icons.drag_handle,
                                  size: 20,
                                  semanticLabel: 'Reorder currencies',
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                )
              else ...[
                Padding(
                  padding: const EdgeInsets.only(top: 25),
                  child: SizedBox(
                    height: 76,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            children: [
                              const Text(
                                'Name',
                                style: TextStyle(fontSize: 12, height: 17 / 12),
                              ),
                              Text(
                                '${currency.symbol} 1.00',
                                style: const TextStyle(
                                  fontSize: 24,
                                  height: 34 / 24,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(
                          width: 40,
                          child: Text(
                            '=',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 24, height: 50 / 24),
                          ),
                        ),
                        Expanded(
                          child: Column(
                            children: [
                              const Text(
                                'Name',
                                style: TextStyle(fontSize: 12, height: 17 / 12),
                              ),
                              Text(
                                '${symbol(s.mainCurrency)} $_rate',
                                maxLines: 1,
                                style: const TextStyle(
                                  fontSize: 24,
                                  height: 34 / 24,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                _CurrencyOption('Exchange rate', _rate, _editRate),
                _CurrencyOption(
                  'Unit position',
                  'Front',
                  () => _message(
                    'Additional unit-position formats are not available yet.',
                  ),
                ),
                _CurrencyOption(
                  'Decimal point',
                  '1.00',
                  () => _message(
                    'Additional decimal formats are not available yet.',
                  ),
                ),
                const SizedBox(height: 36),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 15),
                  child: SizedBox(
                    height: 45,
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _save,
                      style: FilledButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      child: const Text('Save'),
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (currency == null)
            Positioned(
              right: 16,
              bottom: 12,
              child: SizedBox(
                width: 50,
                height: 50,
                child: FloatingActionButton(
                  shape: const CircleBorder(),
                  onPressed: () => _message(
                    'Automatic rate updates are not available yet. Select a currency to enter its exchange rate.',
                  ),
                  child: const Icon(
                    Icons.refresh_outlined,
                    semanticLabel: 'Update exchange rates',
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CurrencyOption extends StatelessWidget {
  const _CurrencyOption(this.label, this.value, this.onTap);
  final String label, value;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: SizedBox(
      height: 50,
      child: Padding(
        padding: const EdgeInsets.only(left: 17),
        child: Row(
          children: [
            SizedBox(
              width: 110,
              child: Text(
                label,
                style: const TextStyle(fontSize: 14, height: 19 / 14),
              ),
            ),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14, height: 19 / 14),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
