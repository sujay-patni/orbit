import 'dart:io';

import 'package:orbit/core/platform/orbit_platform.dart';

class QuickEntryRequest {
  const QuickEntryRequest(this.id, this.kind, this.source);
  final String id, kind, source;
  static QuickEntryRequest? parse(Map<Object?, Object?>? value) {
    if (value == null) return null;
    final id = value['id'], kind = value['kind'], source = value['source'];
    if (id is! String ||
        id.isEmpty ||
        !const ['expense', 'income', 'transfer'].contains(kind) ||
        !const ['LAUNCHER', 'TILE'].contains(source) ||
        (source == 'TILE' && kind != 'expense')) {
      return null;
    }
    return QuickEntryRequest(id, kind as String, source as String);
  }
}

abstract interface class QuickEntryLaunches {
  Stream<void> get changes;
  Future<QuickEntryRequest?> peek();
  Future<void> acknowledge(String id);
}

class AndroidQuickEntryLaunches implements QuickEntryLaunches {
  @override
  Stream<void> get changes => OrbitPlatform.events.where((c) => c.method == 'quickEntry').map((_) {});
  @override
  Future<QuickEntryRequest?> peek() async => Platform.isAndroid
      ? QuickEntryRequest.parse(await OrbitPlatform.channel.invokeMapMethod<Object?, Object?>('peekQuickEntry'))
      : null;
  @override
  Future<void> acknowledge(String id) async {
    if (Platform.isAndroid) await OrbitPlatform.channel.invokeMethod<void>('ackQuickEntry', {'id': id});
  }
}
