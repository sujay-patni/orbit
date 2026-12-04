import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/states.dart' show RefusedNotice;
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/presentation/people_sources_screen.dart';
import 'package:orbit/features/shared_money/presentation/shared_money_ui.dart';
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';
import 'package:uuid/uuid.dart';

/// New person, new group, or edit one (0.6 F4 PLAN §6.2, §18.3 E): a person is just a name (people are used with
/// every shared account); a group also picks its shared account and its members. Splitwise groups come from Sync.
class PartyFormScreen extends StatefulWidget {
  const PartyFormScreen({super.key, this.group = false, this.editId, this.initialSource, this.initialMember});
  final bool group;

  /// Edit an existing hand-made person or group.
  final String? editId;
  final String? initialSource, initialMember;

  @override
  State<PartyFormScreen> createState() => _PartyFormScreenState();
}

class _PartyFormScreenState extends State<PartyFormScreen> {
  final _name = TextEditingController();
  final _id = const Uuid().v4();
  SourceKind? _source;
  List<String>? _members;
  bool _busy = false, _seeded = false, _allowDuplicate = false;
  String? _error;
  int? _generation;
  List<Counterparty> _sameName = const [];

  String get _route =>
      widget.editId != null ? 'people/edit/${widget.editId}' : 'people/new/${widget.group ? 'group' : 'person'}';

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _seed(SourcesUiReady ready) {
    if (_seeded) return;
    _seeded = true;
    _generation = ready.generation;
    final editing = widget.editId == null ? null : ready.snapshot.counterparty(widget.editId!);
    if (editing != null) {
      _name.text = editing.name;
      _source = editing.source;
      if (editing.group) _members = [for (final m in ready.snapshot.membersOf(editing.id)) m.id];
    } else if (widget.group) {
      final accounts = manualAccounts(ready);
      _source =
          accounts.where((a) => a.kind.code == widget.initialSource).firstOrNull?.kind ?? accounts.firstOrNull?.kind;
      final member = widget.initialMember == null ? null : ready.snapshot.counterparty(widget.initialMember!);
      _members = [if (member != null && !member.group && !member.archived) member.id];
    }
  }

  Future<void> _save(SourcesUiReady ready) async {
    if (_busy) return;
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a name.');
      return;
    }
    final store = LedgerScope.read(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    final editing = widget.editId;
    final group = editing == null ? widget.group : ready.snapshot.counterparty(editing)?.group ?? false;
    if (editing == null && group && _source == null) {
      setState(() {
        _busy = false;
        _error = 'Create a shared account first.';
      });
      return;
    }
    final message = editing != null
        ? await SharedMoneyActions.editParty(store, _generation!, editing, name: name, members: group ? _members : null)
        : await SharedMoneyActions.addParty(
            store,
            _generation!,
            Counterparty(id: _id, source: group ? _source : null, name: name, group: group),
            members: _members ?? const [],
            allowDuplicate: _allowDuplicate,
          );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = message;
      _sameName = message == SharedMoneyActions.duplicateName
          ? SharedMoneyActions.sameName(ready.snapshot, group ? _source : null, name)
          : const [];
    });
    if (message == null) {
      OrbitShell.showMessage(context, editing == null ? 'Added $name' : 'Saved $name');
      await Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) => PeopleSourcesBody(
    fallbackRoute: _route,
    fallbackTitle: widget.group ? 'New group' : 'New person',
    builder: (context, ready) {
      _seed(ready);
      final s = ready.snapshot;
      final editing = widget.editId == null ? null : s.counterparty(widget.editId!);
      final group = editing?.group ?? widget.group;
      final title = editing != null ? (group ? 'Edit group' : 'Edit person') : (group ? 'New group' : 'New person');
      if (widget.editId != null && (editing == null || !SharedMoneyActions.editable(editing))) {
        return sharedPage(
          route: _route,
          title: title,
          body: const ErrorState(message: 'This person can only be changed in the app they come from.'),
        );
      }
      final accounts = manualAccounts(ready);
      final candidates = [
        for (final c in s.people)
          if (!c.archived) c,
      ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return sharedPage(
        route: _route,
        title: title,
        bottomBar: Padding(
          padding: const EdgeInsets.all(OrbitSpacing.gutter),
          child: OrbitButton.primary(
            label: _busy ? 'Saving…' : 'Save',
            onPressed: _busy ? null : () => _save(ready),
          ),
        ),
        body: AbsorbPointer(
          absorbing: _busy,
          child: ListView(
            children: [
              OrbitSection(
                padding: const EdgeInsets.all(OrbitSpacing.gutter),
                dividers: false,
                children: [
                  TextField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Name', border: OutlineInputBorder()),
                    onChanged: (_) => setState(() {
                      _allowDuplicate = false;
                      _sameName = const [];
                    }),
                  ),
                  if (group && editing == null && accounts.isEmpty) ...[
                    const SizedBox(height: OrbitSpacing.s),
                    OrbitListRow(
                      leading: const Icon(Icons.add),
                      headline: 'Create a shared account first',
                      chevron: true,
                      onTap: () => peopleOpen(context, newSharedAccountRoute),
                    ),
                  ] else if (group && (editing != null || accounts.length == 1)) ...[
                    const SizedBox(height: OrbitSpacing.s),
                    Text('In ${sharedName(ready, _source)}', style: Theme.of(context).textTheme.bodyMedium),
                  ],
                ],
              ),
              // A new group picks its shared account the way Record shared money does (§18.13).
              if (group && editing == null && accounts.length > 1)
                OrbitSection(
                  children: [
                    SelectorField<String>(
                      key: const ValueKey('group-account'),
                      label: 'Shared account',
                      value: _source?.code,
                      display: (code) => accounts.where((a) => a.kind.code == code).firstOrNull?.name ?? code,
                      pick: (_) => showAccountSelector(
                        context,
                        title: 'Shared account',
                        selectedId: _source?.code,
                        accounts: [
                          for (final a in accounts)
                            AccountOption(
                              id: a.kind.code,
                              name: a.name,
                              currency: a.currency,
                              group: ready.ledger.groups.where((g) => g.id == a.account.groupId).firstOrNull?.name,
                            ),
                        ],
                      ),
                      onChanged: (code) => setState(() => _source = SourceKind.of(code)),
                    ),
                  ],
                ),
              if (group)
                OrbitSection(
                  title: 'Members',
                  children: [
                    if (candidates.isEmpty) const OrbitListRow(headline: 'Add people first, then pick them here'),
                    for (final c in candidates)
                      CheckboxListTile(
                        value: _members!.contains(c.id),
                        title: Text(c.name),
                        onChanged: (v) => setState(() {
                          _members!.remove(c.id);
                          if (v == true) _members!.add(c.id);
                        }),
                      ),
                  ],
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.all(OrbitSpacing.gutter),
                  child: RefusedNotice(message: _error!, onDismiss: () => setState(() => _error = null)),
                ),
              if (_sameName.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter),
                  child: Wrap(
                    spacing: OrbitSpacing.s,
                    children: [
                      OrbitButton.secondary(
                        label: 'Use existing',
                        onPressed: () {
                          final nav = OrbitShell.of(context).nav;
                          final route = 'people/counterparty/${Uri.encodeComponent(_sameName.first.id)}';
                          Navigator.of(context).pop();
                          nav.push<void>(route);
                        },
                      ),
                      OrbitButton.secondary(
                        label: 'Add anyway',
                        onPressed: () {
                          _allowDuplicate = true;
                          _save(ready);
                        },
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
