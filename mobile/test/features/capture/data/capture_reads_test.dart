// Synthetic messages; in-memory database.
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_database.dart' hide Recurring, RestoreReceipt;
import 'package:orbit/features/backup/data/restore_coordinator.dart';
import 'package:orbit/features/capture/data/capture_reads.dart';
import 'package:orbit/features/capture/data/capture_repository.dart';
import 'package:orbit/features/capture/domain/capture_model.dart';

const _t = 1767225600000;
const _day = 24 * 60 * 60 * 1000;

void main() {
  test('period summary: counts and ids only, open items in the period, unreadable messages', () async {
    final db = OrbitDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = CaptureRepository(db, RestoreMutationBoundary(), ValueNotifier(0), clock: () => _t);
    CaptureMessage sms(String body, int at) => CaptureMessage(
      sourceKind: CaptureSourceKind.sms,
      sourceApp: 'sms',
      sender: 'VM-HDFCBK',
      body: body,
      receivedAt: at,
      deliveryKey: body,
    );
    await repo.intake([
      sms('Rs.180.00 spent on HDFC Bank Card x4321 at CAFE ONE', _t),
      sms('Rs.90.00 spent on HDFC Bank Card x4321 at CAFE TWO', _t + 40 * _day),
      sms('Thank you for banking with us', _t + 1000),
    ], expectedGeneration: 0);
    final s = await CaptureReads(db).periodSummary(_t - _day, _t + 30 * _day);
    expect(s.toReview, 1);
    expect(s.itemIds, hasLength(1));
    expect(s.couldNotRead, 1);
    expect(await CaptureReads(db).openCount(), 2);
  });
}
