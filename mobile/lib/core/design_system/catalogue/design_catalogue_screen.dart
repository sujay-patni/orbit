import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/display/help.dart';
import 'package:orbit/core/design_system/display/money_text.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/display/review_screen.dart';
import 'package:orbit/core/design_system/display/transaction_row.dart';
import 'package:orbit/core/design_system/format/orbit_format.dart';
import 'package:orbit/core/design_system/inputs/amount/amount_controller.dart';
import 'package:orbit/core/design_system/inputs/amount/amount_keypad.dart';
import 'package:orbit/core/design_system/inputs/amount/money_field.dart';
import 'package:orbit/core/design_system/inputs/orbit_button.dart';
import 'package:orbit/core/design_system/inputs/orbit_segmented_control.dart';
import 'package:orbit/core/design_system/inputs/validation_message.dart';
import 'package:orbit/core/design_system/layout/orbit_panel_host.dart';
import 'package:orbit/core/design_system/layout/orbit_scaffold.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/motion/orbit_dialog.dart';
import 'package:orbit/core/design_system/motion/save_feedback.dart';
import 'package:orbit/core/design_system/pickers/category_picker.dart';
import 'package:orbit/core/design_system/pickers/selectors.dart';
import 'package:orbit/core/design_system/states.dart';
import 'package:orbit/core/routing/routes.dart';
import 'package:orbit/core/theme/theme.dart';

/// Route name of the debug-only design catalogue.
const designCatalogueRoute = 'design-catalogue';

/// The catalogue's route line. Release builds register nothing, so the screen is unreachable there.
Map<String, OrbitPageBuilder> designCatalogueRoutes({bool debug = kDebugMode}) => {
  if (debug) designCatalogueRoute: (context, route) => const DesignCatalogueScreen(),
};

/// Every shared component and state, with synthetic data, for review on a device (debug builds only).
class DesignCatalogueScreen extends StatefulWidget {
  const DesignCatalogueScreen({super.key});

  @override
  State<DesignCatalogueScreen> createState() => _DesignCatalogueScreenState();
}

enum _ThemeChoice { system, light, dark }

class _DesignCatalogueScreenState extends State<DesignCatalogueScreen> {
  _ThemeChoice _theme = _ThemeChoice.system;

  @override
  Widget build(BuildContext context) {
    final system = MediaQuery.platformBrightnessOf(context);
    final brightness = switch (_theme) {
      _ThemeChoice.system => system,
      _ThemeChoice.light => Brightness.light,
      _ThemeChoice.dark => Brightness.dark,
    };
    final scope = OrbitFormat.maybeOf(context);
    final page = Theme(
      data: orbitTheme(brightness: brightness),
      child: Builder(
        builder: (context) => OrbitScaffold(
          title: 'Design catalogue',
          body: OrbitPanelHost(
            child: _CatalogueBody(
              theme: _theme,
              onTheme: (choice) => setState(() => _theme = choice),
            ),
          ),
        ),
      ),
    );
    return scope != null ? page : OrbitFormat.forCurrency(baseCurrency: 'EUR', child: page);
  }
}

class _CatalogueBody extends StatefulWidget {
  const _CatalogueBody({required this.theme, required this.onTheme});

  final _ThemeChoice theme;
  final ValueChanged<_ThemeChoice> onTheme;

  @override
  State<_CatalogueBody> createState() => _CatalogueBodyState();
}

class _CatalogueBodyState extends State<_CatalogueBody> {
  static const _currencies = [CurrencyOption('EUR', '€'), CurrencyOption('USD', r'$'), CurrencyOption('GBP', '£')];
  static const _categories = [
    CategoryOption(id: 'food', name: 'Food'),
    CategoryOption(id: 'groceries', name: 'Groceries', groupId: 'food'),
    CategoryOption(id: 'restaurants', name: 'Restaurants', groupId: 'food'),
    CategoryOption(id: 'coffee', name: 'Coffee', groupId: 'food'),
    CategoryOption(id: 'car', name: 'Car'),
    CategoryOption(id: 'fuel', name: 'Fuel', groupId: 'car'),
    CategoryOption(id: 'gifts', name: 'Gifts'),
    CategoryOption(id: 'old', name: 'Archived example', groupId: 'food', archived: true),
  ];
  static const _accounts = [
    AccountOption(id: 'cash', name: 'Cash', currency: 'EUR', group: 'Cash', balanceMinor: 4250),
    AccountOption(id: 'bank', name: 'Example bank', currency: 'EUR', group: 'Bank', balanceMinor: 123456789),
    AccountOption(id: 'card', name: 'Example card', currency: 'EUR', group: 'Cards', balanceMinor: -56000),
  ];
  static const _parties = [
    PartyOption(id: 'a', name: 'Alex', kind: PartyKind.person),
    PartyOption(id: 'b', name: 'Sam', kind: PartyKind.person),
    PartyOption(id: 'trip', name: 'Weekend trip', kind: PartyKind.group, detail: '3 people'),
  ];

  final _amount = AmountController(initialMinor: 125000);
  final _fieldAmount = AmountController(initialMinor: 1250);
  final _keypadField = AmountController(initialMinor: 999);
  CurrencyOption _currency = _currencies.first;
  String _type = 'expense';
  String? _category = 'groceries';
  String? _account;
  String? _party;
  bool _showErrors = false;

  @override
  void dispose() {
    _amount.dispose();
    _fieldAmount.dispose();
    _keypadField.dispose();
    super.dispose();
  }

  Widget _note(String text) => InlineHelp(text);

  @override
  Widget build(BuildContext context) {
    final format = OrbitFormat.of(context).numbers;
    return ListView(
      children: [
        OrbitSection(
          title: 'Theme',
          children: [
            Padding(
              padding: const EdgeInsets.all(OrbitSpacing.s),
              child: OrbitSegmentedControl<_ThemeChoice>(
                segments: const [
                  OrbitSegment(_ThemeChoice.system, 'System'),
                  OrbitSegment(_ThemeChoice.light, 'Light'),
                  OrbitSegment(_ThemeChoice.dark, 'Dark'),
                ],
                selected: widget.theme,
                onChanged: widget.onTheme,
              ),
            ),
          ],
        ),
        OrbitSection(
          title: 'Segmented control',
          children: [
            Padding(
              padding: const EdgeInsets.all(OrbitSpacing.s),
              child: OrbitSegmentedControl<String>(
                segments: const [
                  OrbitSegment('expense', 'Expense'),
                  OrbitSegment('income', 'Income'),
                  OrbitSegment('transfer', 'Transfer'),
                ],
                selected: _type,
                onChanged: (value) => setState(() => _type = value),
              ),
            ),
          ],
        ),
        _note('Amounts: one line, right-aligned, shrink to 80 % then keep the last digits.'),
        OrbitSection(
          title: 'Money',
          children: [
            for (final (label, minor, tone) in const [
              ('Income', 250000, MoneyTextTone.income),
              ('Expense', -4599, MoneyTextTone.expense),
              ('Transfer', 100000, MoneyTextTone.transfer),
              ('Near the limit', 98000, MoneyTextTone.warning),
              ('Very long', 1234567890123, MoneyTextTone.neutral),
            ])
              OrbitListRow(
                headline: label,
                trailing: MoneyText(minor, currency: 'EUR', currencySymbol: '€', format: format, tone: tone),
              ),
            Padding(
              padding: const EdgeInsets.all(OrbitSpacing.gutter),
              child: MoneyText(
                123456789,
                currency: 'EUR',
                currencySymbol: '€',
                format: format,
                size: MoneyTextSize.display,
              ),
            ),
          ],
        ),
        OrbitSection(
          title: 'Transactions',
          children: [
            TransactionRow(
              title: 'Food › Groceries',
              subtitle: 'Cash · 9:30 AM',
              minor: -2350,
              currency: 'EUR',
              currencySymbol: '€',
              icon: Icons.shopping_basket_outlined,
              onTap: () {},
            ),
            TransactionRow(
              title: 'Salary',
              subtitle: 'Example bank · 9:00 AM',
              minor: 300000,
              currency: 'EUR',
              currencySymbol: '€',
              icon: Icons.payments_outlined,
              onTap: () {},
            ),
          ],
        ),
        OrbitSection(
          title: 'Amount input',
          children: [
            MoneyField(
              controller: _fieldAmount,
              label: 'System keyboard',
              currency: _currency,
              error: _showErrors && (_fieldAmount.valueMinor ?? 0) == 0 ? 'Enter an amount' : null,
            ),
            MoneyField(controller: _keypadField, label: 'Keypad sheet', currency: _currency, keypad: true),
            Builder(
              builder: (field) => OrbitListRow(
                headline: 'Inline keypad',
                supporting: 'Opens over the page without moving it',
                trailing: ListenableBuilder(
                  listenable: _amount,
                  builder: (context, _) => Text(format.formatExpression(_amount.text)),
                ),
                onTap: () => OrbitPanelHost.of(field).show<void>(
                  (context, select, close) => AmountKeypad(
                    controller: _amount,
                    currency: _currency,
                    currencies: _currencies,
                    onCurrency: (option) => setState(() => _currency = option),
                    onClose: close,
                    onDone: close,
                  ),
                  anchor: field,
                ),
              ),
            ),
          ],
        ),
        OrbitSection(
          title: 'Pickers',
          children: [
            SelectorField<String>(
              label: 'Category',
              value: _category,
              display: (id) => categoryPath(_categories, id),
              pick: (context) => showCategoryPicker(
                context,
                categories: _categories,
                recentIds: const ['coffee', 'fuel', 'gifts'],
                selectedId: _category,
              ),
              onChanged: (id) => setState(() => _category = id),
            ),
            Builder(
              builder: (field) => SelectorField<String>(
                label: 'Category (inline)',
                value: _category,
                display: (id) => categoryPath(_categories, id),
                pick: (context) => OrbitPanelHost.of(field).show<String>(
                  (context, select, close) => CategoryPickerBody(
                    categories: _categories,
                    selectedId: _category,
                    onSelect: select,
                    onClose: close,
                  ),
                  anchor: field,
                ),
                onChanged: (id) => setState(() => _category = id),
              ),
            ),
            SelectorField<String>(
              label: 'Account',
              value: _account,
              display: (id) => _accounts.firstWhere((a) => a.id == id).name,
              error: _showErrors && _account == null ? 'Choose an account' : null,
              pick: (context) => showAccountSelector(context, accounts: _accounts, selectedId: _account),
              onChanged: (id) => setState(() => _account = id),
            ),
            SelectorField<String>(
              label: 'With',
              value: _party,
              display: (id) => _parties.firstWhere((p) => p.id == id).name,
              pick: (context) => showPartySelector(context, parties: _parties, selectedId: _party),
              onChanged: (id) => setState(() => _party = id),
            ),
            SelectorField<String>(
              label: 'Broker account',
              value: null,
              display: (id) => id,
              pick: (context) => showAccountSelector(
                context,
                accounts: const [],
                title: 'Broker account',
                empty: PickerEmpty(
                  title: 'You need a broker account first',
                  actionLabel: 'Add account',
                  onAction: () => Navigator.pop(context),
                ),
              ),
            ),
          ],
        ),
        OrbitSection(
          title: 'Rows',
          children: [
            const OrbitListRow(headline: 'One line', leading: Icon(Icons.account_balance_wallet_outlined)),
            OrbitListRow(headline: 'Two lines', supporting: 'Supporting text', chevron: true, onTap: () {}),
            OrbitListRow(
              headline: 'Three lines',
              supporting: 'Supporting text that is long enough to need a second line on a narrow phone',
              supportingLines: 2,
              actions: [
                OrbitRowAction(label: 'Edit', onSelected: () {}),
                OrbitRowAction(label: 'Archive', onSelected: () {}, destructive: true),
              ],
            ),
          ],
        ),
        OrbitSection(
          title: 'Buttons and feedback',
          trailing: HelpLink(topic: 'buttons', iconOnly: true, onOpen: () {}),
          padding: const EdgeInsets.all(OrbitSpacing.gutter),
          dividers: false,
          children: [
            OrbitButton.primary(label: 'Save', onPressed: () => SaveFeedback.show(context)),
            const SizedBox(height: OrbitSpacing.s),
            OrbitButton.secondary(
              label: 'Save with undo',
              onPressed: () => SaveFeedback.show(context, onUndo: () {}),
            ),
            const SizedBox(height: OrbitSpacing.s),
            OrbitButton.destructive(
              label: 'Delete example',
              onPressed: () => showOrbitDialog<void>(
                context,
                builder: (dialog) => AlertDialog(
                  title: const Text('Delete example?'),
                  content: const Text('This only closes the dialog.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Cancel')),
                    TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Delete')),
                  ],
                ),
              ),
            ),
            const SizedBox(height: OrbitSpacing.s),
            OrbitButton.secondary(
              label: 'Show validation',
              onPressed: () => setState(() => _showErrors = !_showErrors),
            ),
            if (_showErrors) const ValidationMessage('Example message in plain words'),
            HelpLink(topic: 'the design catalogue', onOpen: () {}),
          ],
        ),
        OrbitSection(
          title: 'States',
          dividers: false,
          children: [
            EmptyState(
              icon: Icons.account_balance_outlined,
              title: 'No accounts yet',
              message: 'Add an account to start tracking.',
              actionLabel: 'Add account',
              onAction: () {},
              secondaryActionLabel: 'Learn more',
              onSecondaryAction: () {},
            ),
            const LoadingState(label: 'Loading examples…', spinner: false),
            ErrorState(message: 'Example error message.', onRetry: () {}),
          ],
        ),
        OrbitSection(
          title: 'Screens',
          children: [
            OrbitListRow(
              headline: 'Review screen',
              chevron: true,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => Theme(
                    data: Theme.of(context),
                    child: OrbitFormat(
                      baseCurrency: 'EUR',
                      numbers: format,
                      child: Builder(
                        builder: (review) => ReviewScreen(
                          title: 'Review trade',
                          sections: [
                            ReviewSection('Order', [
                              const ReviewRow('Instrument', text: 'Example fund'),
                              const ReviewRow('Units', text: '12'),
                              ReviewRow(
                                'Total',
                                value: MoneyText(150000, currency: 'EUR', currencySymbol: '€', format: format),
                              ),
                            ]),
                          ],
                          note: 'You can edit or delete the trade later.',
                          primaryLabel: 'Save trade',
                          onConfirm: () => Navigator.pop(review),
                          secondaryLabel: 'Back',
                          onSecondary: () => Navigator.pop(review),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const OrbitPanelSpacer(),
      ],
    );
  }
}
