// F10 slice C: the editor's draft and launch input, without a widget.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/shared/ledger/domain/entry_draft.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

EntryDraft _draft({String type = TxType.expense}) =>
    EntryDraft(generation: 3, type: type, whenMs: 1000, txId: 'tx', recurringId: 'rec');

void main() {
  group('EntryLaunch', () {
    test('every 0.4.2 preset parses to its typed launch and back', () {
      const cases = {
        'pay:card': LaunchPayCard('card'),
        'acct:a1': LaunchAccount('a1'),
        'bm:b1': LaunchBookmark('b1'),
        'copy:t1': LaunchCopy('t1', keepDate: false),
        'copyd:t1': LaunchCopy('t1', keepDate: true),
        'day:20400': LaunchDay(20400),
        'rec:r1': LaunchRecurring('r1'),
        'repeat': LaunchRepeat(),
        'prefill:capture:abc:1': LaunchPrefill('capture', 'abc:1'),
      };
      for (final e in cases.entries) {
        expect(EntryLaunch.parse(e.key), e.value, reason: e.key);
        expect(e.value.preset, e.key);
      }
    });

    test('no preset, unknown kinds and malformed values open a plain new entry', () {
      for (final p in [null, '', 'nope:1', 'day:x', 'prefill:', 'prefill:capture', 'prefill:capture:']) {
        expect(EntryLaunch.parse(p), const LaunchNew(), reason: '$p');
      }
      expect(const LaunchNew().preset, isNull);
    });
  });

  group('EntryDraft', () {
    test('route state round-trips under the 0.4.2 keys', () {
      final d = _draft()
        ..expr = '12+3'
        ..accountId = 'cash'
        ..categoryId = 'food'
        ..note = 'Lunch'
        ..tags = 'trip'
        ..repeat = 'monthly'
        ..feeExpr = '5'
        ..feeCurrency = 'INR'
        ..fixed = {DraftField.account};
      final state = d.toRouteState();
      expect(
        state.keys,
        containsAll(['generation', 'type', 'expr', 'account', 'to', 'category', 'when', 'txId', 'recId']),
      );
      final back = EntryDraft.fromRouteState(<T>(k) => state[k] as T?);
      expect(back.fields, d.fields);
      expect(back.generation, 3);
      expect(back.fixed, {DraftField.account});
    });

    test('a draft saved before slice C (no fixed key) restores with nothing fixed', () {
      final state = _draft().toRouteState()..remove('fixed');
      expect(EntryDraft.fromRouteState(<T>(k) => state[k] as T?).fixed, isEmpty);
    });

    test('fields change only when a restorable value changes', () {
      final d = _draft(), before = d.fields;
      d.editing = false;
      expect(d.fields, before);
      d.note = 'x';
      expect(d.fields, isNot(before));
    });

    test('firstEmptyField follows amount, account, to-account, category', () {
      final d = _draft();
      expect(d.firstEmptyField, DraftField.amount);
      d.expr = '50';
      expect(d.firstEmptyField, DraftField.account);
      d.accountId = 'cash';
      expect(d.firstEmptyField, DraftField.category);
      d.categoryId = 'food';
      expect(d.firstEmptyField, isNull);

      final t = _draft(type: TxType.transfer)
        ..expr = '50'
        ..accountId = 'cash';
      expect(t.firstEmptyField, DraftField.toAccount);
      t.toAccountId = 'bank';
      expect(t.firstEmptyField, isNull, reason: 'a transfer has no category');
    });

    test('launch-fixed fields count as filled', () {
      final d = _draft()
        ..expr = '50'
        ..fixed = {DraftField.account};
      expect(d.firstEmptyField, DraftField.category);
    });
  });

  group('toWriteRequest (0.4.2 editor rules)', () {
    const t = Tx(
      id: 'tx',
      type: TxType.expense,
      date: 86400000 * 3,
      accountId: 'cash',
      amount: 500,
      categoryId: 'food',
      createdAt: 1,
      updatedAt: 1,
    );
    const schedule = Recurring(
      id: 'r1',
      type: TxType.expense,
      accountId: 'cash',
      amount: 400,
      frequency: 'monthly',
      nextDate: 0,
      endDate: 1,
    );

    test('a plain new entry is a single entry', () {
      expect(_draft().toWriteRequest(t, amountMinor: 500), isA<SingleEntry>());
    });

    test('instalments (more than one month) win over repeat for a new entry; ignored when editing', () {
      final d = _draft()
        ..installments = 3
        ..repeat = 'monthly';
      expect((d.toWriteRequest(t, amountMinor: 500) as InstallmentEntry).months, 3);
      expect(d.toWriteRequest(t, existing: t, amountMinor: 500), isA<SingleEntry>());
      d.installments = 1;
      final r = d.toWriteRequest(t, amountMinor: 500) as RepeatingEntry;
      expect(r.recurring.id, 'rec');
      expect(r.recurring.nextDate, t.date);
    });

    test('editing a schedule saves its template with the typed amount and keeps its end date', () {
      final r = _draft().toWriteRequest(t, schedule: schedule, amountMinor: 450) as RecurringTemplate;
      expect(r.recurring.id, 'r1');
      expect(r.recurring.amount, 450);
      expect(r.recurring.endDate, 1);
      expect(r.recurring.active, isFalse, reason: 'next date is after the end date');
    });

    test('a transfer carries its fee; an entry that was a transfer clears it', () {
      final tr = t.copyWith(type: TxType.transfer, toAccountId: 'bank', categoryId: null);
      expect((_draft(type: TxType.transfer).toWriteRequest(tr, amountMinor: 500, fee: 7) as TransferEntry).fee, 7);
      expect((_draft(type: TxType.transfer).toWriteRequest(tr, amountMinor: 500, fee: 0) as TransferEntry).fee, isNull);
      final was = _draft().toWriteRequest(t, existing: tr, amountMinor: 500, fee: 7) as TransferEntry;
      expect(was.fee, isNull);
    });
  });
}
