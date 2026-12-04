// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'orbit_database.dart';

// ignore_for_file: type=lint
class Groups extends Table with TableInfo<Groups, GroupRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  Groups(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sortOrder',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [id, name, kind, sortOrder];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'groups';
  @override
  VerificationContext validateIntegrity(
    Insertable<GroupRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('sortOrder')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sortOrder']!, _sortOrderMeta),
      );
    } else if (isInserting) {
      context.missing(_sortOrderMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  GroupRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return GroupRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sortOrder'],
      )!,
    );
  }

  @override
  Groups createAlias(String alias) {
    return Groups(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(id)'];
  @override
  bool get dontWriteConstraints => true;
}

class GroupRow extends DataClass implements Insertable<GroupRow> {
  final String id;
  final String name;
  final String kind;
  final int sortOrder;
  const GroupRow({
    required this.id,
    required this.name,
    required this.kind,
    required this.sortOrder,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name'] = Variable<String>(name);
    map['kind'] = Variable<String>(kind);
    map['sortOrder'] = Variable<int>(sortOrder);
    return map;
  }

  GroupsCompanion toCompanion(bool nullToAbsent) {
    return GroupsCompanion(
      id: Value(id),
      name: Value(name),
      kind: Value(kind),
      sortOrder: Value(sortOrder),
    );
  }

  factory GroupRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return GroupRow(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      kind: serializer.fromJson<String>(json['kind']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String>(name),
      'kind': serializer.toJson<String>(kind),
      'sortOrder': serializer.toJson<int>(sortOrder),
    };
  }

  GroupRow copyWith({String? id, String? name, String? kind, int? sortOrder}) =>
      GroupRow(
        id: id ?? this.id,
        name: name ?? this.name,
        kind: kind ?? this.kind,
        sortOrder: sortOrder ?? this.sortOrder,
      );
  GroupRow copyWithCompanion(GroupsCompanion data) {
    return GroupRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      kind: data.kind.present ? data.kind.value : this.kind,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
    );
  }

  @override
  String toString() {
    return (StringBuffer('GroupRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('kind: $kind, ')
          ..write('sortOrder: $sortOrder')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, name, kind, sortOrder);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is GroupRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.kind == this.kind &&
          other.sortOrder == this.sortOrder);
}

class GroupsCompanion extends UpdateCompanion<GroupRow> {
  final Value<String> id;
  final Value<String> name;
  final Value<String> kind;
  final Value<int> sortOrder;
  final Value<int> rowid;
  const GroupsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.kind = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  GroupsCompanion.insert({
    required String id,
    required String name,
    required String kind,
    required int sortOrder,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name),
       kind = Value(kind),
       sortOrder = Value(sortOrder);
  static Insertable<GroupRow> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<String>? kind,
    Expression<int>? sortOrder,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (kind != null) 'kind': kind,
      if (sortOrder != null) 'sortOrder': sortOrder,
      if (rowid != null) 'rowid': rowid,
    });
  }

  GroupsCompanion copyWith({
    Value<String>? id,
    Value<String>? name,
    Value<String>? kind,
    Value<int>? sortOrder,
    Value<int>? rowid,
  }) {
    return GroupsCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      kind: kind ?? this.kind,
      sortOrder: sortOrder ?? this.sortOrder,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (sortOrder.present) {
      map['sortOrder'] = Variable<int>(sortOrder.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('GroupsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('kind: $kind, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class Accounts extends Table with TableInfo<Accounts, AccountRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  Accounts(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _groupIdMeta = const VerificationMeta(
    'groupId',
  );
  late final GeneratedColumn<String> groupId = GeneratedColumn<String>(
    'groupId',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _currencyMeta = const VerificationMeta(
    'currency',
  );
  late final GeneratedColumn<String> currency = GeneratedColumn<String>(
    'currency',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _hiddenMeta = const VerificationMeta('hidden');
  late final GeneratedColumn<int> hidden = GeneratedColumn<int>(
    'hidden',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sortOrder',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _noteMeta = const VerificationMeta('note');
  late final GeneratedColumn<String> note = GeneratedColumn<String>(
    'note',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _statementDayMeta = const VerificationMeta(
    'statementDay',
  );
  late final GeneratedColumn<int> statementDay = GeneratedColumn<int>(
    'statementDay',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _paymentDayMeta = const VerificationMeta(
    'paymentDay',
  );
  late final GeneratedColumn<int> paymentDay = GeneratedColumn<int>(
    'paymentDay',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _payFromAccountIdMeta = const VerificationMeta(
    'payFromAccountId',
  );
  late final GeneratedColumn<String> payFromAccountId = GeneratedColumn<String>(
    'payFromAccountId',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _transferAsExpenseMeta = const VerificationMeta(
    'transferAsExpense',
  );
  late final GeneratedColumn<int> transferAsExpense = GeneratedColumn<int>(
    'transferAsExpense',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _deletedMeta = const VerificationMeta(
    'deleted',
  );
  late final GeneratedColumn<int> deleted = GeneratedColumn<int>(
    'deleted',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _includeInTotalsMeta = const VerificationMeta(
    'includeInTotals',
  );
  late final GeneratedColumn<int> includeInTotals = GeneratedColumn<int>(
    'includeInTotals',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: 'NOT NULL DEFAULT 1',
    defaultValue: const CustomExpression('1'),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    groupId,
    currency,
    hidden,
    sortOrder,
    note,
    statementDay,
    paymentDay,
    payFromAccountId,
    transferAsExpense,
    deleted,
    includeInTotals,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'accounts';
  @override
  VerificationContext validateIntegrity(
    Insertable<AccountRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('groupId')) {
      context.handle(
        _groupIdMeta,
        groupId.isAcceptableOrUnknown(data['groupId']!, _groupIdMeta),
      );
    } else if (isInserting) {
      context.missing(_groupIdMeta);
    }
    if (data.containsKey('currency')) {
      context.handle(
        _currencyMeta,
        currency.isAcceptableOrUnknown(data['currency']!, _currencyMeta),
      );
    } else if (isInserting) {
      context.missing(_currencyMeta);
    }
    if (data.containsKey('hidden')) {
      context.handle(
        _hiddenMeta,
        hidden.isAcceptableOrUnknown(data['hidden']!, _hiddenMeta),
      );
    } else if (isInserting) {
      context.missing(_hiddenMeta);
    }
    if (data.containsKey('sortOrder')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sortOrder']!, _sortOrderMeta),
      );
    } else if (isInserting) {
      context.missing(_sortOrderMeta);
    }
    if (data.containsKey('note')) {
      context.handle(
        _noteMeta,
        note.isAcceptableOrUnknown(data['note']!, _noteMeta),
      );
    }
    if (data.containsKey('statementDay')) {
      context.handle(
        _statementDayMeta,
        statementDay.isAcceptableOrUnknown(
          data['statementDay']!,
          _statementDayMeta,
        ),
      );
    }
    if (data.containsKey('paymentDay')) {
      context.handle(
        _paymentDayMeta,
        paymentDay.isAcceptableOrUnknown(data['paymentDay']!, _paymentDayMeta),
      );
    }
    if (data.containsKey('payFromAccountId')) {
      context.handle(
        _payFromAccountIdMeta,
        payFromAccountId.isAcceptableOrUnknown(
          data['payFromAccountId']!,
          _payFromAccountIdMeta,
        ),
      );
    }
    if (data.containsKey('transferAsExpense')) {
      context.handle(
        _transferAsExpenseMeta,
        transferAsExpense.isAcceptableOrUnknown(
          data['transferAsExpense']!,
          _transferAsExpenseMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_transferAsExpenseMeta);
    }
    if (data.containsKey('deleted')) {
      context.handle(
        _deletedMeta,
        deleted.isAcceptableOrUnknown(data['deleted']!, _deletedMeta),
      );
    } else if (isInserting) {
      context.missing(_deletedMeta);
    }
    if (data.containsKey('includeInTotals')) {
      context.handle(
        _includeInTotalsMeta,
        includeInTotals.isAcceptableOrUnknown(
          data['includeInTotals']!,
          _includeInTotalsMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AccountRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AccountRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      groupId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}groupId'],
      )!,
      currency: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}currency'],
      )!,
      hidden: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}hidden'],
      )!,
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sortOrder'],
      )!,
      note: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}note'],
      ),
      statementDay: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}statementDay'],
      ),
      paymentDay: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}paymentDay'],
      ),
      payFromAccountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payFromAccountId'],
      ),
      transferAsExpense: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}transferAsExpense'],
      )!,
      deleted: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deleted'],
      )!,
      includeInTotals: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}includeInTotals'],
      )!,
    );
  }

  @override
  Accounts createAlias(String alias) {
    return Accounts(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(id)'];
  @override
  bool get dontWriteConstraints => true;
}

class AccountRow extends DataClass implements Insertable<AccountRow> {
  final String id;
  final String name;
  final String groupId;
  final String currency;
  final int hidden;
  final int sortOrder;
  final String? note;
  final int? statementDay;
  final int? paymentDay;
  final String? payFromAccountId;
  final int transferAsExpense;
  final int deleted;
  final int includeInTotals;
  const AccountRow({
    required this.id,
    required this.name,
    required this.groupId,
    required this.currency,
    required this.hidden,
    required this.sortOrder,
    this.note,
    this.statementDay,
    this.paymentDay,
    this.payFromAccountId,
    required this.transferAsExpense,
    required this.deleted,
    required this.includeInTotals,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name'] = Variable<String>(name);
    map['groupId'] = Variable<String>(groupId);
    map['currency'] = Variable<String>(currency);
    map['hidden'] = Variable<int>(hidden);
    map['sortOrder'] = Variable<int>(sortOrder);
    if (!nullToAbsent || note != null) {
      map['note'] = Variable<String>(note);
    }
    if (!nullToAbsent || statementDay != null) {
      map['statementDay'] = Variable<int>(statementDay);
    }
    if (!nullToAbsent || paymentDay != null) {
      map['paymentDay'] = Variable<int>(paymentDay);
    }
    if (!nullToAbsent || payFromAccountId != null) {
      map['payFromAccountId'] = Variable<String>(payFromAccountId);
    }
    map['transferAsExpense'] = Variable<int>(transferAsExpense);
    map['deleted'] = Variable<int>(deleted);
    map['includeInTotals'] = Variable<int>(includeInTotals);
    return map;
  }

  AccountsCompanion toCompanion(bool nullToAbsent) {
    return AccountsCompanion(
      id: Value(id),
      name: Value(name),
      groupId: Value(groupId),
      currency: Value(currency),
      hidden: Value(hidden),
      sortOrder: Value(sortOrder),
      note: note == null && nullToAbsent ? const Value.absent() : Value(note),
      statementDay: statementDay == null && nullToAbsent
          ? const Value.absent()
          : Value(statementDay),
      paymentDay: paymentDay == null && nullToAbsent
          ? const Value.absent()
          : Value(paymentDay),
      payFromAccountId: payFromAccountId == null && nullToAbsent
          ? const Value.absent()
          : Value(payFromAccountId),
      transferAsExpense: Value(transferAsExpense),
      deleted: Value(deleted),
      includeInTotals: Value(includeInTotals),
    );
  }

  factory AccountRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AccountRow(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      groupId: serializer.fromJson<String>(json['groupId']),
      currency: serializer.fromJson<String>(json['currency']),
      hidden: serializer.fromJson<int>(json['hidden']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
      note: serializer.fromJson<String?>(json['note']),
      statementDay: serializer.fromJson<int?>(json['statementDay']),
      paymentDay: serializer.fromJson<int?>(json['paymentDay']),
      payFromAccountId: serializer.fromJson<String?>(json['payFromAccountId']),
      transferAsExpense: serializer.fromJson<int>(json['transferAsExpense']),
      deleted: serializer.fromJson<int>(json['deleted']),
      includeInTotals: serializer.fromJson<int>(json['includeInTotals']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String>(name),
      'groupId': serializer.toJson<String>(groupId),
      'currency': serializer.toJson<String>(currency),
      'hidden': serializer.toJson<int>(hidden),
      'sortOrder': serializer.toJson<int>(sortOrder),
      'note': serializer.toJson<String?>(note),
      'statementDay': serializer.toJson<int?>(statementDay),
      'paymentDay': serializer.toJson<int?>(paymentDay),
      'payFromAccountId': serializer.toJson<String?>(payFromAccountId),
      'transferAsExpense': serializer.toJson<int>(transferAsExpense),
      'deleted': serializer.toJson<int>(deleted),
      'includeInTotals': serializer.toJson<int>(includeInTotals),
    };
  }

  AccountRow copyWith({
    String? id,
    String? name,
    String? groupId,
    String? currency,
    int? hidden,
    int? sortOrder,
    Value<String?> note = const Value.absent(),
    Value<int?> statementDay = const Value.absent(),
    Value<int?> paymentDay = const Value.absent(),
    Value<String?> payFromAccountId = const Value.absent(),
    int? transferAsExpense,
    int? deleted,
    int? includeInTotals,
  }) => AccountRow(
    id: id ?? this.id,
    name: name ?? this.name,
    groupId: groupId ?? this.groupId,
    currency: currency ?? this.currency,
    hidden: hidden ?? this.hidden,
    sortOrder: sortOrder ?? this.sortOrder,
    note: note.present ? note.value : this.note,
    statementDay: statementDay.present ? statementDay.value : this.statementDay,
    paymentDay: paymentDay.present ? paymentDay.value : this.paymentDay,
    payFromAccountId: payFromAccountId.present
        ? payFromAccountId.value
        : this.payFromAccountId,
    transferAsExpense: transferAsExpense ?? this.transferAsExpense,
    deleted: deleted ?? this.deleted,
    includeInTotals: includeInTotals ?? this.includeInTotals,
  );
  AccountRow copyWithCompanion(AccountsCompanion data) {
    return AccountRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      groupId: data.groupId.present ? data.groupId.value : this.groupId,
      currency: data.currency.present ? data.currency.value : this.currency,
      hidden: data.hidden.present ? data.hidden.value : this.hidden,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      note: data.note.present ? data.note.value : this.note,
      statementDay: data.statementDay.present
          ? data.statementDay.value
          : this.statementDay,
      paymentDay: data.paymentDay.present
          ? data.paymentDay.value
          : this.paymentDay,
      payFromAccountId: data.payFromAccountId.present
          ? data.payFromAccountId.value
          : this.payFromAccountId,
      transferAsExpense: data.transferAsExpense.present
          ? data.transferAsExpense.value
          : this.transferAsExpense,
      deleted: data.deleted.present ? data.deleted.value : this.deleted,
      includeInTotals: data.includeInTotals.present
          ? data.includeInTotals.value
          : this.includeInTotals,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AccountRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('groupId: $groupId, ')
          ..write('currency: $currency, ')
          ..write('hidden: $hidden, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('note: $note, ')
          ..write('statementDay: $statementDay, ')
          ..write('paymentDay: $paymentDay, ')
          ..write('payFromAccountId: $payFromAccountId, ')
          ..write('transferAsExpense: $transferAsExpense, ')
          ..write('deleted: $deleted, ')
          ..write('includeInTotals: $includeInTotals')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    groupId,
    currency,
    hidden,
    sortOrder,
    note,
    statementDay,
    paymentDay,
    payFromAccountId,
    transferAsExpense,
    deleted,
    includeInTotals,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AccountRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.groupId == this.groupId &&
          other.currency == this.currency &&
          other.hidden == this.hidden &&
          other.sortOrder == this.sortOrder &&
          other.note == this.note &&
          other.statementDay == this.statementDay &&
          other.paymentDay == this.paymentDay &&
          other.payFromAccountId == this.payFromAccountId &&
          other.transferAsExpense == this.transferAsExpense &&
          other.deleted == this.deleted &&
          other.includeInTotals == this.includeInTotals);
}

class AccountsCompanion extends UpdateCompanion<AccountRow> {
  final Value<String> id;
  final Value<String> name;
  final Value<String> groupId;
  final Value<String> currency;
  final Value<int> hidden;
  final Value<int> sortOrder;
  final Value<String?> note;
  final Value<int?> statementDay;
  final Value<int?> paymentDay;
  final Value<String?> payFromAccountId;
  final Value<int> transferAsExpense;
  final Value<int> deleted;
  final Value<int> includeInTotals;
  final Value<int> rowid;
  const AccountsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.groupId = const Value.absent(),
    this.currency = const Value.absent(),
    this.hidden = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.note = const Value.absent(),
    this.statementDay = const Value.absent(),
    this.paymentDay = const Value.absent(),
    this.payFromAccountId = const Value.absent(),
    this.transferAsExpense = const Value.absent(),
    this.deleted = const Value.absent(),
    this.includeInTotals = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AccountsCompanion.insert({
    required String id,
    required String name,
    required String groupId,
    required String currency,
    required int hidden,
    required int sortOrder,
    this.note = const Value.absent(),
    this.statementDay = const Value.absent(),
    this.paymentDay = const Value.absent(),
    this.payFromAccountId = const Value.absent(),
    required int transferAsExpense,
    required int deleted,
    this.includeInTotals = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name),
       groupId = Value(groupId),
       currency = Value(currency),
       hidden = Value(hidden),
       sortOrder = Value(sortOrder),
       transferAsExpense = Value(transferAsExpense),
       deleted = Value(deleted);
  static Insertable<AccountRow> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<String>? groupId,
    Expression<String>? currency,
    Expression<int>? hidden,
    Expression<int>? sortOrder,
    Expression<String>? note,
    Expression<int>? statementDay,
    Expression<int>? paymentDay,
    Expression<String>? payFromAccountId,
    Expression<int>? transferAsExpense,
    Expression<int>? deleted,
    Expression<int>? includeInTotals,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (groupId != null) 'groupId': groupId,
      if (currency != null) 'currency': currency,
      if (hidden != null) 'hidden': hidden,
      if (sortOrder != null) 'sortOrder': sortOrder,
      if (note != null) 'note': note,
      if (statementDay != null) 'statementDay': statementDay,
      if (paymentDay != null) 'paymentDay': paymentDay,
      if (payFromAccountId != null) 'payFromAccountId': payFromAccountId,
      if (transferAsExpense != null) 'transferAsExpense': transferAsExpense,
      if (deleted != null) 'deleted': deleted,
      if (includeInTotals != null) 'includeInTotals': includeInTotals,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AccountsCompanion copyWith({
    Value<String>? id,
    Value<String>? name,
    Value<String>? groupId,
    Value<String>? currency,
    Value<int>? hidden,
    Value<int>? sortOrder,
    Value<String?>? note,
    Value<int?>? statementDay,
    Value<int?>? paymentDay,
    Value<String?>? payFromAccountId,
    Value<int>? transferAsExpense,
    Value<int>? deleted,
    Value<int>? includeInTotals,
    Value<int>? rowid,
  }) {
    return AccountsCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      groupId: groupId ?? this.groupId,
      currency: currency ?? this.currency,
      hidden: hidden ?? this.hidden,
      sortOrder: sortOrder ?? this.sortOrder,
      note: note ?? this.note,
      statementDay: statementDay ?? this.statementDay,
      paymentDay: paymentDay ?? this.paymentDay,
      payFromAccountId: payFromAccountId ?? this.payFromAccountId,
      transferAsExpense: transferAsExpense ?? this.transferAsExpense,
      deleted: deleted ?? this.deleted,
      includeInTotals: includeInTotals ?? this.includeInTotals,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (groupId.present) {
      map['groupId'] = Variable<String>(groupId.value);
    }
    if (currency.present) {
      map['currency'] = Variable<String>(currency.value);
    }
    if (hidden.present) {
      map['hidden'] = Variable<int>(hidden.value);
    }
    if (sortOrder.present) {
      map['sortOrder'] = Variable<int>(sortOrder.value);
    }
    if (note.present) {
      map['note'] = Variable<String>(note.value);
    }
    if (statementDay.present) {
      map['statementDay'] = Variable<int>(statementDay.value);
    }
    if (paymentDay.present) {
      map['paymentDay'] = Variable<int>(paymentDay.value);
    }
    if (payFromAccountId.present) {
      map['payFromAccountId'] = Variable<String>(payFromAccountId.value);
    }
    if (transferAsExpense.present) {
      map['transferAsExpense'] = Variable<int>(transferAsExpense.value);
    }
    if (deleted.present) {
      map['deleted'] = Variable<int>(deleted.value);
    }
    if (includeInTotals.present) {
      map['includeInTotals'] = Variable<int>(includeInTotals.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AccountsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('groupId: $groupId, ')
          ..write('currency: $currency, ')
          ..write('hidden: $hidden, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('note: $note, ')
          ..write('statementDay: $statementDay, ')
          ..write('paymentDay: $paymentDay, ')
          ..write('payFromAccountId: $payFromAccountId, ')
          ..write('transferAsExpense: $transferAsExpense, ')
          ..write('deleted: $deleted, ')
          ..write('includeInTotals: $includeInTotals, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class Categories extends Table with TableInfo<Categories, CategoryRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  Categories(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _typeMeta = const VerificationMeta('type');
  late final GeneratedColumn<String> type = GeneratedColumn<String>(
    'type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _parentIdMeta = const VerificationMeta(
    'parentId',
  );
  late final GeneratedColumn<String> parentId = GeneratedColumn<String>(
    'parentId',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sortOrder',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _archivedMeta = const VerificationMeta(
    'archived',
  );
  late final GeneratedColumn<int> archived = GeneratedColumn<int>(
    'archived',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    type,
    parentId,
    sortOrder,
    archived,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'categories';
  @override
  VerificationContext validateIntegrity(
    Insertable<CategoryRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('type')) {
      context.handle(
        _typeMeta,
        type.isAcceptableOrUnknown(data['type']!, _typeMeta),
      );
    } else if (isInserting) {
      context.missing(_typeMeta);
    }
    if (data.containsKey('parentId')) {
      context.handle(
        _parentIdMeta,
        parentId.isAcceptableOrUnknown(data['parentId']!, _parentIdMeta),
      );
    }
    if (data.containsKey('sortOrder')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sortOrder']!, _sortOrderMeta),
      );
    } else if (isInserting) {
      context.missing(_sortOrderMeta);
    }
    if (data.containsKey('archived')) {
      context.handle(
        _archivedMeta,
        archived.isAcceptableOrUnknown(data['archived']!, _archivedMeta),
      );
    } else if (isInserting) {
      context.missing(_archivedMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  CategoryRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CategoryRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      type: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}type'],
      )!,
      parentId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}parentId'],
      ),
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sortOrder'],
      )!,
      archived: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}archived'],
      )!,
    );
  }

  @override
  Categories createAlias(String alias) {
    return Categories(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(id)'];
  @override
  bool get dontWriteConstraints => true;
}

class CategoryRow extends DataClass implements Insertable<CategoryRow> {
  final String id;
  final String name;
  final String type;
  final String? parentId;
  final int sortOrder;
  final int archived;
  const CategoryRow({
    required this.id,
    required this.name,
    required this.type,
    this.parentId,
    required this.sortOrder,
    required this.archived,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name'] = Variable<String>(name);
    map['type'] = Variable<String>(type);
    if (!nullToAbsent || parentId != null) {
      map['parentId'] = Variable<String>(parentId);
    }
    map['sortOrder'] = Variable<int>(sortOrder);
    map['archived'] = Variable<int>(archived);
    return map;
  }

  CategoriesCompanion toCompanion(bool nullToAbsent) {
    return CategoriesCompanion(
      id: Value(id),
      name: Value(name),
      type: Value(type),
      parentId: parentId == null && nullToAbsent
          ? const Value.absent()
          : Value(parentId),
      sortOrder: Value(sortOrder),
      archived: Value(archived),
    );
  }

  factory CategoryRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CategoryRow(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      type: serializer.fromJson<String>(json['type']),
      parentId: serializer.fromJson<String?>(json['parentId']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
      archived: serializer.fromJson<int>(json['archived']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String>(name),
      'type': serializer.toJson<String>(type),
      'parentId': serializer.toJson<String?>(parentId),
      'sortOrder': serializer.toJson<int>(sortOrder),
      'archived': serializer.toJson<int>(archived),
    };
  }

  CategoryRow copyWith({
    String? id,
    String? name,
    String? type,
    Value<String?> parentId = const Value.absent(),
    int? sortOrder,
    int? archived,
  }) => CategoryRow(
    id: id ?? this.id,
    name: name ?? this.name,
    type: type ?? this.type,
    parentId: parentId.present ? parentId.value : this.parentId,
    sortOrder: sortOrder ?? this.sortOrder,
    archived: archived ?? this.archived,
  );
  CategoryRow copyWithCompanion(CategoriesCompanion data) {
    return CategoryRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      type: data.type.present ? data.type.value : this.type,
      parentId: data.parentId.present ? data.parentId.value : this.parentId,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      archived: data.archived.present ? data.archived.value : this.archived,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CategoryRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('type: $type, ')
          ..write('parentId: $parentId, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('archived: $archived')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, name, type, parentId, sortOrder, archived);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CategoryRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.type == this.type &&
          other.parentId == this.parentId &&
          other.sortOrder == this.sortOrder &&
          other.archived == this.archived);
}

class CategoriesCompanion extends UpdateCompanion<CategoryRow> {
  final Value<String> id;
  final Value<String> name;
  final Value<String> type;
  final Value<String?> parentId;
  final Value<int> sortOrder;
  final Value<int> archived;
  final Value<int> rowid;
  const CategoriesCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.type = const Value.absent(),
    this.parentId = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.archived = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CategoriesCompanion.insert({
    required String id,
    required String name,
    required String type,
    this.parentId = const Value.absent(),
    required int sortOrder,
    required int archived,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name),
       type = Value(type),
       sortOrder = Value(sortOrder),
       archived = Value(archived);
  static Insertable<CategoryRow> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<String>? type,
    Expression<String>? parentId,
    Expression<int>? sortOrder,
    Expression<int>? archived,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (type != null) 'type': type,
      if (parentId != null) 'parentId': parentId,
      if (sortOrder != null) 'sortOrder': sortOrder,
      if (archived != null) 'archived': archived,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CategoriesCompanion copyWith({
    Value<String>? id,
    Value<String>? name,
    Value<String>? type,
    Value<String?>? parentId,
    Value<int>? sortOrder,
    Value<int>? archived,
    Value<int>? rowid,
  }) {
    return CategoriesCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      type: type ?? this.type,
      parentId: parentId ?? this.parentId,
      sortOrder: sortOrder ?? this.sortOrder,
      archived: archived ?? this.archived,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (type.present) {
      map['type'] = Variable<String>(type.value);
    }
    if (parentId.present) {
      map['parentId'] = Variable<String>(parentId.value);
    }
    if (sortOrder.present) {
      map['sortOrder'] = Variable<int>(sortOrder.value);
    }
    if (archived.present) {
      map['archived'] = Variable<int>(archived.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CategoriesCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('type: $type, ')
          ..write('parentId: $parentId, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('archived: $archived, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class Txs extends Table with TableInfo<Txs, TxRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  Txs(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _typeMeta = const VerificationMeta('type');
  late final GeneratedColumn<String> type = GeneratedColumn<String>(
    'type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _dateMeta = const VerificationMeta('date');
  late final GeneratedColumn<int> date = GeneratedColumn<int>(
    'date',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'accountId',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _toAccountIdMeta = const VerificationMeta(
    'toAccountId',
  );
  late final GeneratedColumn<String> toAccountId = GeneratedColumn<String>(
    'toAccountId',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _amountMeta = const VerificationMeta('amount');
  late final GeneratedColumn<int> amount = GeneratedColumn<int>(
    'amount',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _toAmountMeta = const VerificationMeta(
    'toAmount',
  );
  late final GeneratedColumn<int> toAmount = GeneratedColumn<int>(
    'toAmount',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _categoryIdMeta = const VerificationMeta(
    'categoryId',
  );
  late final GeneratedColumn<String> categoryId = GeneratedColumn<String>(
    'categoryId',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _noteMeta = const VerificationMeta('note');
  late final GeneratedColumn<String> note = GeneratedColumn<String>(
    'note',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _descriptionMeta = const VerificationMeta(
    'description',
  );
  late final GeneratedColumn<String> description = GeneratedColumn<String>(
    'description',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _currencyMeta = const VerificationMeta(
    'currency',
  );
  late final GeneratedColumn<String> currency = GeneratedColumn<String>(
    'currency',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _originalAmountMeta = const VerificationMeta(
    'originalAmount',
  );
  late final GeneratedColumn<double> originalAmount = GeneratedColumn<double>(
    'originalAmount',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _recurringIdMeta = const VerificationMeta(
    'recurringId',
  );
  late final GeneratedColumn<String> recurringId = GeneratedColumn<String>(
    'recurringId',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'createdAt',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updatedAt',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _tagsMeta = const VerificationMeta('tags');
  late final GeneratedColumn<String> tags = GeneratedColumn<String>(
    'tags',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _splitIdMeta = const VerificationMeta(
    'splitId',
  );
  late final GeneratedColumn<String> splitId = GeneratedColumn<String>(
    'splitId',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _splitPartMeta = const VerificationMeta(
    'splitPart',
  );
  late final GeneratedColumn<int> splitPart = GeneratedColumn<int>(
    'splitPart',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _splitTotalMeta = const VerificationMeta(
    'splitTotal',
  );
  late final GeneratedColumn<int> splitTotal = GeneratedColumn<int>(
    'splitTotal',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _feeIdMeta = const VerificationMeta('feeId');
  late final GeneratedColumn<String> feeId = GeneratedColumn<String>(
    'feeId',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    type,
    date,
    accountId,
    toAccountId,
    amount,
    toAmount,
    categoryId,
    note,
    description,
    currency,
    originalAmount,
    recurringId,
    createdAt,
    updatedAt,
    tags,
    splitId,
    splitPart,
    splitTotal,
    feeId,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'txs';
  @override
  VerificationContext validateIntegrity(
    Insertable<TxRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('type')) {
      context.handle(
        _typeMeta,
        type.isAcceptableOrUnknown(data['type']!, _typeMeta),
      );
    } else if (isInserting) {
      context.missing(_typeMeta);
    }
    if (data.containsKey('date')) {
      context.handle(
        _dateMeta,
        date.isAcceptableOrUnknown(data['date']!, _dateMeta),
      );
    } else if (isInserting) {
      context.missing(_dateMeta);
    }
    if (data.containsKey('accountId')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['accountId']!, _accountIdMeta),
      );
    } else if (isInserting) {
      context.missing(_accountIdMeta);
    }
    if (data.containsKey('toAccountId')) {
      context.handle(
        _toAccountIdMeta,
        toAccountId.isAcceptableOrUnknown(
          data['toAccountId']!,
          _toAccountIdMeta,
        ),
      );
    }
    if (data.containsKey('amount')) {
      context.handle(
        _amountMeta,
        amount.isAcceptableOrUnknown(data['amount']!, _amountMeta),
      );
    } else if (isInserting) {
      context.missing(_amountMeta);
    }
    if (data.containsKey('toAmount')) {
      context.handle(
        _toAmountMeta,
        toAmount.isAcceptableOrUnknown(data['toAmount']!, _toAmountMeta),
      );
    }
    if (data.containsKey('categoryId')) {
      context.handle(
        _categoryIdMeta,
        categoryId.isAcceptableOrUnknown(data['categoryId']!, _categoryIdMeta),
      );
    }
    if (data.containsKey('note')) {
      context.handle(
        _noteMeta,
        note.isAcceptableOrUnknown(data['note']!, _noteMeta),
      );
    } else if (isInserting) {
      context.missing(_noteMeta);
    }
    if (data.containsKey('description')) {
      context.handle(
        _descriptionMeta,
        description.isAcceptableOrUnknown(
          data['description']!,
          _descriptionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_descriptionMeta);
    }
    if (data.containsKey('currency')) {
      context.handle(
        _currencyMeta,
        currency.isAcceptableOrUnknown(data['currency']!, _currencyMeta),
      );
    }
    if (data.containsKey('originalAmount')) {
      context.handle(
        _originalAmountMeta,
        originalAmount.isAcceptableOrUnknown(
          data['originalAmount']!,
          _originalAmountMeta,
        ),
      );
    }
    if (data.containsKey('recurringId')) {
      context.handle(
        _recurringIdMeta,
        recurringId.isAcceptableOrUnknown(
          data['recurringId']!,
          _recurringIdMeta,
        ),
      );
    }
    if (data.containsKey('createdAt')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['createdAt']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updatedAt')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updatedAt']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('tags')) {
      context.handle(
        _tagsMeta,
        tags.isAcceptableOrUnknown(data['tags']!, _tagsMeta),
      );
    } else if (isInserting) {
      context.missing(_tagsMeta);
    }
    if (data.containsKey('splitId')) {
      context.handle(
        _splitIdMeta,
        splitId.isAcceptableOrUnknown(data['splitId']!, _splitIdMeta),
      );
    }
    if (data.containsKey('splitPart')) {
      context.handle(
        _splitPartMeta,
        splitPart.isAcceptableOrUnknown(data['splitPart']!, _splitPartMeta),
      );
    }
    if (data.containsKey('splitTotal')) {
      context.handle(
        _splitTotalMeta,
        splitTotal.isAcceptableOrUnknown(data['splitTotal']!, _splitTotalMeta),
      );
    }
    if (data.containsKey('feeId')) {
      context.handle(
        _feeIdMeta,
        feeId.isAcceptableOrUnknown(data['feeId']!, _feeIdMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  TxRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TxRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      type: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}type'],
      )!,
      date: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}date'],
      )!,
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}accountId'],
      )!,
      toAccountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}toAccountId'],
      ),
      amount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}amount'],
      )!,
      toAmount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}toAmount'],
      ),
      categoryId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}categoryId'],
      ),
      note: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}note'],
      )!,
      description: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}description'],
      )!,
      currency: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}currency'],
      ),
      originalAmount: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}originalAmount'],
      ),
      recurringId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}recurringId'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}createdAt'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updatedAt'],
      )!,
      tags: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}tags'],
      )!,
      splitId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}splitId'],
      ),
      splitPart: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}splitPart'],
      ),
      splitTotal: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}splitTotal'],
      ),
      feeId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}feeId'],
      ),
    );
  }

  @override
  Txs createAlias(String alias) {
    return Txs(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(id)'];
  @override
  bool get dontWriteConstraints => true;
}

class TxRow extends DataClass implements Insertable<TxRow> {
  final String id;
  final String type;
  final int date;
  final String accountId;
  final String? toAccountId;
  final int amount;
  final int? toAmount;
  final String? categoryId;
  final String note;
  final String description;
  final String? currency;
  final double? originalAmount;
  final String? recurringId;
  final int createdAt;
  final int updatedAt;
  final String tags;
  final String? splitId;
  final int? splitPart;
  final int? splitTotal;
  final String? feeId;
  const TxRow({
    required this.id,
    required this.type,
    required this.date,
    required this.accountId,
    this.toAccountId,
    required this.amount,
    this.toAmount,
    this.categoryId,
    required this.note,
    required this.description,
    this.currency,
    this.originalAmount,
    this.recurringId,
    required this.createdAt,
    required this.updatedAt,
    required this.tags,
    this.splitId,
    this.splitPart,
    this.splitTotal,
    this.feeId,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['type'] = Variable<String>(type);
    map['date'] = Variable<int>(date);
    map['accountId'] = Variable<String>(accountId);
    if (!nullToAbsent || toAccountId != null) {
      map['toAccountId'] = Variable<String>(toAccountId);
    }
    map['amount'] = Variable<int>(amount);
    if (!nullToAbsent || toAmount != null) {
      map['toAmount'] = Variable<int>(toAmount);
    }
    if (!nullToAbsent || categoryId != null) {
      map['categoryId'] = Variable<String>(categoryId);
    }
    map['note'] = Variable<String>(note);
    map['description'] = Variable<String>(description);
    if (!nullToAbsent || currency != null) {
      map['currency'] = Variable<String>(currency);
    }
    if (!nullToAbsent || originalAmount != null) {
      map['originalAmount'] = Variable<double>(originalAmount);
    }
    if (!nullToAbsent || recurringId != null) {
      map['recurringId'] = Variable<String>(recurringId);
    }
    map['createdAt'] = Variable<int>(createdAt);
    map['updatedAt'] = Variable<int>(updatedAt);
    map['tags'] = Variable<String>(tags);
    if (!nullToAbsent || splitId != null) {
      map['splitId'] = Variable<String>(splitId);
    }
    if (!nullToAbsent || splitPart != null) {
      map['splitPart'] = Variable<int>(splitPart);
    }
    if (!nullToAbsent || splitTotal != null) {
      map['splitTotal'] = Variable<int>(splitTotal);
    }
    if (!nullToAbsent || feeId != null) {
      map['feeId'] = Variable<String>(feeId);
    }
    return map;
  }

  TxsCompanion toCompanion(bool nullToAbsent) {
    return TxsCompanion(
      id: Value(id),
      type: Value(type),
      date: Value(date),
      accountId: Value(accountId),
      toAccountId: toAccountId == null && nullToAbsent
          ? const Value.absent()
          : Value(toAccountId),
      amount: Value(amount),
      toAmount: toAmount == null && nullToAbsent
          ? const Value.absent()
          : Value(toAmount),
      categoryId: categoryId == null && nullToAbsent
          ? const Value.absent()
          : Value(categoryId),
      note: Value(note),
      description: Value(description),
      currency: currency == null && nullToAbsent
          ? const Value.absent()
          : Value(currency),
      originalAmount: originalAmount == null && nullToAbsent
          ? const Value.absent()
          : Value(originalAmount),
      recurringId: recurringId == null && nullToAbsent
          ? const Value.absent()
          : Value(recurringId),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      tags: Value(tags),
      splitId: splitId == null && nullToAbsent
          ? const Value.absent()
          : Value(splitId),
      splitPart: splitPart == null && nullToAbsent
          ? const Value.absent()
          : Value(splitPart),
      splitTotal: splitTotal == null && nullToAbsent
          ? const Value.absent()
          : Value(splitTotal),
      feeId: feeId == null && nullToAbsent
          ? const Value.absent()
          : Value(feeId),
    );
  }

  factory TxRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TxRow(
      id: serializer.fromJson<String>(json['id']),
      type: serializer.fromJson<String>(json['type']),
      date: serializer.fromJson<int>(json['date']),
      accountId: serializer.fromJson<String>(json['accountId']),
      toAccountId: serializer.fromJson<String?>(json['toAccountId']),
      amount: serializer.fromJson<int>(json['amount']),
      toAmount: serializer.fromJson<int?>(json['toAmount']),
      categoryId: serializer.fromJson<String?>(json['categoryId']),
      note: serializer.fromJson<String>(json['note']),
      description: serializer.fromJson<String>(json['description']),
      currency: serializer.fromJson<String?>(json['currency']),
      originalAmount: serializer.fromJson<double?>(json['originalAmount']),
      recurringId: serializer.fromJson<String?>(json['recurringId']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      tags: serializer.fromJson<String>(json['tags']),
      splitId: serializer.fromJson<String?>(json['splitId']),
      splitPart: serializer.fromJson<int?>(json['splitPart']),
      splitTotal: serializer.fromJson<int?>(json['splitTotal']),
      feeId: serializer.fromJson<String?>(json['feeId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'type': serializer.toJson<String>(type),
      'date': serializer.toJson<int>(date),
      'accountId': serializer.toJson<String>(accountId),
      'toAccountId': serializer.toJson<String?>(toAccountId),
      'amount': serializer.toJson<int>(amount),
      'toAmount': serializer.toJson<int?>(toAmount),
      'categoryId': serializer.toJson<String?>(categoryId),
      'note': serializer.toJson<String>(note),
      'description': serializer.toJson<String>(description),
      'currency': serializer.toJson<String?>(currency),
      'originalAmount': serializer.toJson<double?>(originalAmount),
      'recurringId': serializer.toJson<String?>(recurringId),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'tags': serializer.toJson<String>(tags),
      'splitId': serializer.toJson<String?>(splitId),
      'splitPart': serializer.toJson<int?>(splitPart),
      'splitTotal': serializer.toJson<int?>(splitTotal),
      'feeId': serializer.toJson<String?>(feeId),
    };
  }

  TxRow copyWith({
    String? id,
    String? type,
    int? date,
    String? accountId,
    Value<String?> toAccountId = const Value.absent(),
    int? amount,
    Value<int?> toAmount = const Value.absent(),
    Value<String?> categoryId = const Value.absent(),
    String? note,
    String? description,
    Value<String?> currency = const Value.absent(),
    Value<double?> originalAmount = const Value.absent(),
    Value<String?> recurringId = const Value.absent(),
    int? createdAt,
    int? updatedAt,
    String? tags,
    Value<String?> splitId = const Value.absent(),
    Value<int?> splitPart = const Value.absent(),
    Value<int?> splitTotal = const Value.absent(),
    Value<String?> feeId = const Value.absent(),
  }) => TxRow(
    id: id ?? this.id,
    type: type ?? this.type,
    date: date ?? this.date,
    accountId: accountId ?? this.accountId,
    toAccountId: toAccountId.present ? toAccountId.value : this.toAccountId,
    amount: amount ?? this.amount,
    toAmount: toAmount.present ? toAmount.value : this.toAmount,
    categoryId: categoryId.present ? categoryId.value : this.categoryId,
    note: note ?? this.note,
    description: description ?? this.description,
    currency: currency.present ? currency.value : this.currency,
    originalAmount: originalAmount.present
        ? originalAmount.value
        : this.originalAmount,
    recurringId: recurringId.present ? recurringId.value : this.recurringId,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    tags: tags ?? this.tags,
    splitId: splitId.present ? splitId.value : this.splitId,
    splitPart: splitPart.present ? splitPart.value : this.splitPart,
    splitTotal: splitTotal.present ? splitTotal.value : this.splitTotal,
    feeId: feeId.present ? feeId.value : this.feeId,
  );
  TxRow copyWithCompanion(TxsCompanion data) {
    return TxRow(
      id: data.id.present ? data.id.value : this.id,
      type: data.type.present ? data.type.value : this.type,
      date: data.date.present ? data.date.value : this.date,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      toAccountId: data.toAccountId.present
          ? data.toAccountId.value
          : this.toAccountId,
      amount: data.amount.present ? data.amount.value : this.amount,
      toAmount: data.toAmount.present ? data.toAmount.value : this.toAmount,
      categoryId: data.categoryId.present
          ? data.categoryId.value
          : this.categoryId,
      note: data.note.present ? data.note.value : this.note,
      description: data.description.present
          ? data.description.value
          : this.description,
      currency: data.currency.present ? data.currency.value : this.currency,
      originalAmount: data.originalAmount.present
          ? data.originalAmount.value
          : this.originalAmount,
      recurringId: data.recurringId.present
          ? data.recurringId.value
          : this.recurringId,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      tags: data.tags.present ? data.tags.value : this.tags,
      splitId: data.splitId.present ? data.splitId.value : this.splitId,
      splitPart: data.splitPart.present ? data.splitPart.value : this.splitPart,
      splitTotal: data.splitTotal.present
          ? data.splitTotal.value
          : this.splitTotal,
      feeId: data.feeId.present ? data.feeId.value : this.feeId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TxRow(')
          ..write('id: $id, ')
          ..write('type: $type, ')
          ..write('date: $date, ')
          ..write('accountId: $accountId, ')
          ..write('toAccountId: $toAccountId, ')
          ..write('amount: $amount, ')
          ..write('toAmount: $toAmount, ')
          ..write('categoryId: $categoryId, ')
          ..write('note: $note, ')
          ..write('description: $description, ')
          ..write('currency: $currency, ')
          ..write('originalAmount: $originalAmount, ')
          ..write('recurringId: $recurringId, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('tags: $tags, ')
          ..write('splitId: $splitId, ')
          ..write('splitPart: $splitPart, ')
          ..write('splitTotal: $splitTotal, ')
          ..write('feeId: $feeId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    type,
    date,
    accountId,
    toAccountId,
    amount,
    toAmount,
    categoryId,
    note,
    description,
    currency,
    originalAmount,
    recurringId,
    createdAt,
    updatedAt,
    tags,
    splitId,
    splitPart,
    splitTotal,
    feeId,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TxRow &&
          other.id == this.id &&
          other.type == this.type &&
          other.date == this.date &&
          other.accountId == this.accountId &&
          other.toAccountId == this.toAccountId &&
          other.amount == this.amount &&
          other.toAmount == this.toAmount &&
          other.categoryId == this.categoryId &&
          other.note == this.note &&
          other.description == this.description &&
          other.currency == this.currency &&
          other.originalAmount == this.originalAmount &&
          other.recurringId == this.recurringId &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.tags == this.tags &&
          other.splitId == this.splitId &&
          other.splitPart == this.splitPart &&
          other.splitTotal == this.splitTotal &&
          other.feeId == this.feeId);
}

class TxsCompanion extends UpdateCompanion<TxRow> {
  final Value<String> id;
  final Value<String> type;
  final Value<int> date;
  final Value<String> accountId;
  final Value<String?> toAccountId;
  final Value<int> amount;
  final Value<int?> toAmount;
  final Value<String?> categoryId;
  final Value<String> note;
  final Value<String> description;
  final Value<String?> currency;
  final Value<double?> originalAmount;
  final Value<String?> recurringId;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<String> tags;
  final Value<String?> splitId;
  final Value<int?> splitPart;
  final Value<int?> splitTotal;
  final Value<String?> feeId;
  final Value<int> rowid;
  const TxsCompanion({
    this.id = const Value.absent(),
    this.type = const Value.absent(),
    this.date = const Value.absent(),
    this.accountId = const Value.absent(),
    this.toAccountId = const Value.absent(),
    this.amount = const Value.absent(),
    this.toAmount = const Value.absent(),
    this.categoryId = const Value.absent(),
    this.note = const Value.absent(),
    this.description = const Value.absent(),
    this.currency = const Value.absent(),
    this.originalAmount = const Value.absent(),
    this.recurringId = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.tags = const Value.absent(),
    this.splitId = const Value.absent(),
    this.splitPart = const Value.absent(),
    this.splitTotal = const Value.absent(),
    this.feeId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  TxsCompanion.insert({
    required String id,
    required String type,
    required int date,
    required String accountId,
    this.toAccountId = const Value.absent(),
    required int amount,
    this.toAmount = const Value.absent(),
    this.categoryId = const Value.absent(),
    required String note,
    required String description,
    this.currency = const Value.absent(),
    this.originalAmount = const Value.absent(),
    this.recurringId = const Value.absent(),
    required int createdAt,
    required int updatedAt,
    required String tags,
    this.splitId = const Value.absent(),
    this.splitPart = const Value.absent(),
    this.splitTotal = const Value.absent(),
    this.feeId = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       type = Value(type),
       date = Value(date),
       accountId = Value(accountId),
       amount = Value(amount),
       note = Value(note),
       description = Value(description),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt),
       tags = Value(tags);
  static Insertable<TxRow> custom({
    Expression<String>? id,
    Expression<String>? type,
    Expression<int>? date,
    Expression<String>? accountId,
    Expression<String>? toAccountId,
    Expression<int>? amount,
    Expression<int>? toAmount,
    Expression<String>? categoryId,
    Expression<String>? note,
    Expression<String>? description,
    Expression<String>? currency,
    Expression<double>? originalAmount,
    Expression<String>? recurringId,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<String>? tags,
    Expression<String>? splitId,
    Expression<int>? splitPart,
    Expression<int>? splitTotal,
    Expression<String>? feeId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (type != null) 'type': type,
      if (date != null) 'date': date,
      if (accountId != null) 'accountId': accountId,
      if (toAccountId != null) 'toAccountId': toAccountId,
      if (amount != null) 'amount': amount,
      if (toAmount != null) 'toAmount': toAmount,
      if (categoryId != null) 'categoryId': categoryId,
      if (note != null) 'note': note,
      if (description != null) 'description': description,
      if (currency != null) 'currency': currency,
      if (originalAmount != null) 'originalAmount': originalAmount,
      if (recurringId != null) 'recurringId': recurringId,
      if (createdAt != null) 'createdAt': createdAt,
      if (updatedAt != null) 'updatedAt': updatedAt,
      if (tags != null) 'tags': tags,
      if (splitId != null) 'splitId': splitId,
      if (splitPart != null) 'splitPart': splitPart,
      if (splitTotal != null) 'splitTotal': splitTotal,
      if (feeId != null) 'feeId': feeId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  TxsCompanion copyWith({
    Value<String>? id,
    Value<String>? type,
    Value<int>? date,
    Value<String>? accountId,
    Value<String?>? toAccountId,
    Value<int>? amount,
    Value<int?>? toAmount,
    Value<String?>? categoryId,
    Value<String>? note,
    Value<String>? description,
    Value<String?>? currency,
    Value<double?>? originalAmount,
    Value<String?>? recurringId,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<String>? tags,
    Value<String?>? splitId,
    Value<int?>? splitPart,
    Value<int?>? splitTotal,
    Value<String?>? feeId,
    Value<int>? rowid,
  }) {
    return TxsCompanion(
      id: id ?? this.id,
      type: type ?? this.type,
      date: date ?? this.date,
      accountId: accountId ?? this.accountId,
      toAccountId: toAccountId ?? this.toAccountId,
      amount: amount ?? this.amount,
      toAmount: toAmount ?? this.toAmount,
      categoryId: categoryId ?? this.categoryId,
      note: note ?? this.note,
      description: description ?? this.description,
      currency: currency ?? this.currency,
      originalAmount: originalAmount ?? this.originalAmount,
      recurringId: recurringId ?? this.recurringId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      tags: tags ?? this.tags,
      splitId: splitId ?? this.splitId,
      splitPart: splitPart ?? this.splitPart,
      splitTotal: splitTotal ?? this.splitTotal,
      feeId: feeId ?? this.feeId,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (type.present) {
      map['type'] = Variable<String>(type.value);
    }
    if (date.present) {
      map['date'] = Variable<int>(date.value);
    }
    if (accountId.present) {
      map['accountId'] = Variable<String>(accountId.value);
    }
    if (toAccountId.present) {
      map['toAccountId'] = Variable<String>(toAccountId.value);
    }
    if (amount.present) {
      map['amount'] = Variable<int>(amount.value);
    }
    if (toAmount.present) {
      map['toAmount'] = Variable<int>(toAmount.value);
    }
    if (categoryId.present) {
      map['categoryId'] = Variable<String>(categoryId.value);
    }
    if (note.present) {
      map['note'] = Variable<String>(note.value);
    }
    if (description.present) {
      map['description'] = Variable<String>(description.value);
    }
    if (currency.present) {
      map['currency'] = Variable<String>(currency.value);
    }
    if (originalAmount.present) {
      map['originalAmount'] = Variable<double>(originalAmount.value);
    }
    if (recurringId.present) {
      map['recurringId'] = Variable<String>(recurringId.value);
    }
    if (createdAt.present) {
      map['createdAt'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updatedAt'] = Variable<int>(updatedAt.value);
    }
    if (tags.present) {
      map['tags'] = Variable<String>(tags.value);
    }
    if (splitId.present) {
      map['splitId'] = Variable<String>(splitId.value);
    }
    if (splitPart.present) {
      map['splitPart'] = Variable<int>(splitPart.value);
    }
    if (splitTotal.present) {
      map['splitTotal'] = Variable<int>(splitTotal.value);
    }
    if (feeId.present) {
      map['feeId'] = Variable<String>(feeId.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TxsCompanion(')
          ..write('id: $id, ')
          ..write('type: $type, ')
          ..write('date: $date, ')
          ..write('accountId: $accountId, ')
          ..write('toAccountId: $toAccountId, ')
          ..write('amount: $amount, ')
          ..write('toAmount: $toAmount, ')
          ..write('categoryId: $categoryId, ')
          ..write('note: $note, ')
          ..write('description: $description, ')
          ..write('currency: $currency, ')
          ..write('originalAmount: $originalAmount, ')
          ..write('recurringId: $recurringId, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('tags: $tags, ')
          ..write('splitId: $splitId, ')
          ..write('splitPart: $splitPart, ')
          ..write('splitTotal: $splitTotal, ')
          ..write('feeId: $feeId, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class Recurring extends Table with TableInfo<Recurring, RecurringRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  Recurring(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _typeMeta = const VerificationMeta('type');
  late final GeneratedColumn<String> type = GeneratedColumn<String>(
    'type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'accountId',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _toAccountIdMeta = const VerificationMeta(
    'toAccountId',
  );
  late final GeneratedColumn<String> toAccountId = GeneratedColumn<String>(
    'toAccountId',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _amountMeta = const VerificationMeta('amount');
  late final GeneratedColumn<int> amount = GeneratedColumn<int>(
    'amount',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _categoryIdMeta = const VerificationMeta(
    'categoryId',
  );
  late final GeneratedColumn<String> categoryId = GeneratedColumn<String>(
    'categoryId',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _noteMeta = const VerificationMeta('note');
  late final GeneratedColumn<String> note = GeneratedColumn<String>(
    'note',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _frequencyMeta = const VerificationMeta(
    'frequency',
  );
  late final GeneratedColumn<String> frequency = GeneratedColumn<String>(
    'frequency',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _nextDateMeta = const VerificationMeta(
    'nextDate',
  );
  late final GeneratedColumn<int> nextDate = GeneratedColumn<int>(
    'nextDate',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _endDateMeta = const VerificationMeta(
    'endDate',
  );
  late final GeneratedColumn<int> endDate = GeneratedColumn<int>(
    'endDate',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _activeMeta = const VerificationMeta('active');
  late final GeneratedColumn<int> active = GeneratedColumn<int>(
    'active',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _currencyMeta = const VerificationMeta(
    'currency',
  );
  late final GeneratedColumn<String> currency = GeneratedColumn<String>(
    'currency',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _descriptionMeta = const VerificationMeta(
    'description',
  );
  late final GeneratedColumn<String> description = GeneratedColumn<String>(
    'description',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _tagsMeta = const VerificationMeta('tags');
  late final GeneratedColumn<String> tags = GeneratedColumn<String>(
    'tags',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: 'NOT NULL DEFAULT \'\'',
    defaultValue: const CustomExpression('\'\''),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    type,
    accountId,
    toAccountId,
    amount,
    categoryId,
    note,
    frequency,
    nextDate,
    endDate,
    active,
    currency,
    description,
    tags,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'recurring';
  @override
  VerificationContext validateIntegrity(
    Insertable<RecurringRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('type')) {
      context.handle(
        _typeMeta,
        type.isAcceptableOrUnknown(data['type']!, _typeMeta),
      );
    } else if (isInserting) {
      context.missing(_typeMeta);
    }
    if (data.containsKey('accountId')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['accountId']!, _accountIdMeta),
      );
    } else if (isInserting) {
      context.missing(_accountIdMeta);
    }
    if (data.containsKey('toAccountId')) {
      context.handle(
        _toAccountIdMeta,
        toAccountId.isAcceptableOrUnknown(
          data['toAccountId']!,
          _toAccountIdMeta,
        ),
      );
    }
    if (data.containsKey('amount')) {
      context.handle(
        _amountMeta,
        amount.isAcceptableOrUnknown(data['amount']!, _amountMeta),
      );
    } else if (isInserting) {
      context.missing(_amountMeta);
    }
    if (data.containsKey('categoryId')) {
      context.handle(
        _categoryIdMeta,
        categoryId.isAcceptableOrUnknown(data['categoryId']!, _categoryIdMeta),
      );
    }
    if (data.containsKey('note')) {
      context.handle(
        _noteMeta,
        note.isAcceptableOrUnknown(data['note']!, _noteMeta),
      );
    } else if (isInserting) {
      context.missing(_noteMeta);
    }
    if (data.containsKey('frequency')) {
      context.handle(
        _frequencyMeta,
        frequency.isAcceptableOrUnknown(data['frequency']!, _frequencyMeta),
      );
    } else if (isInserting) {
      context.missing(_frequencyMeta);
    }
    if (data.containsKey('nextDate')) {
      context.handle(
        _nextDateMeta,
        nextDate.isAcceptableOrUnknown(data['nextDate']!, _nextDateMeta),
      );
    } else if (isInserting) {
      context.missing(_nextDateMeta);
    }
    if (data.containsKey('endDate')) {
      context.handle(
        _endDateMeta,
        endDate.isAcceptableOrUnknown(data['endDate']!, _endDateMeta),
      );
    }
    if (data.containsKey('active')) {
      context.handle(
        _activeMeta,
        active.isAcceptableOrUnknown(data['active']!, _activeMeta),
      );
    } else if (isInserting) {
      context.missing(_activeMeta);
    }
    if (data.containsKey('currency')) {
      context.handle(
        _currencyMeta,
        currency.isAcceptableOrUnknown(data['currency']!, _currencyMeta),
      );
    }
    if (data.containsKey('description')) {
      context.handle(
        _descriptionMeta,
        description.isAcceptableOrUnknown(
          data['description']!,
          _descriptionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_descriptionMeta);
    }
    if (data.containsKey('tags')) {
      context.handle(
        _tagsMeta,
        tags.isAcceptableOrUnknown(data['tags']!, _tagsMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  RecurringRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return RecurringRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      type: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}type'],
      )!,
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}accountId'],
      )!,
      toAccountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}toAccountId'],
      ),
      amount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}amount'],
      )!,
      categoryId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}categoryId'],
      ),
      note: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}note'],
      )!,
      frequency: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}frequency'],
      )!,
      nextDate: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}nextDate'],
      )!,
      endDate: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}endDate'],
      ),
      active: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}active'],
      )!,
      currency: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}currency'],
      ),
      description: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}description'],
      )!,
      tags: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}tags'],
      )!,
    );
  }

  @override
  Recurring createAlias(String alias) {
    return Recurring(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(id)'];
  @override
  bool get dontWriteConstraints => true;
}

class RecurringRow extends DataClass implements Insertable<RecurringRow> {
  final String id;
  final String type;
  final String accountId;
  final String? toAccountId;
  final int amount;
  final String? categoryId;
  final String note;
  final String frequency;
  final int nextDate;
  final int? endDate;
  final int active;
  final String? currency;
  final String description;
  final String tags;
  const RecurringRow({
    required this.id,
    required this.type,
    required this.accountId,
    this.toAccountId,
    required this.amount,
    this.categoryId,
    required this.note,
    required this.frequency,
    required this.nextDate,
    this.endDate,
    required this.active,
    this.currency,
    required this.description,
    required this.tags,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['type'] = Variable<String>(type);
    map['accountId'] = Variable<String>(accountId);
    if (!nullToAbsent || toAccountId != null) {
      map['toAccountId'] = Variable<String>(toAccountId);
    }
    map['amount'] = Variable<int>(amount);
    if (!nullToAbsent || categoryId != null) {
      map['categoryId'] = Variable<String>(categoryId);
    }
    map['note'] = Variable<String>(note);
    map['frequency'] = Variable<String>(frequency);
    map['nextDate'] = Variable<int>(nextDate);
    if (!nullToAbsent || endDate != null) {
      map['endDate'] = Variable<int>(endDate);
    }
    map['active'] = Variable<int>(active);
    if (!nullToAbsent || currency != null) {
      map['currency'] = Variable<String>(currency);
    }
    map['description'] = Variable<String>(description);
    map['tags'] = Variable<String>(tags);
    return map;
  }

  RecurringCompanion toCompanion(bool nullToAbsent) {
    return RecurringCompanion(
      id: Value(id),
      type: Value(type),
      accountId: Value(accountId),
      toAccountId: toAccountId == null && nullToAbsent
          ? const Value.absent()
          : Value(toAccountId),
      amount: Value(amount),
      categoryId: categoryId == null && nullToAbsent
          ? const Value.absent()
          : Value(categoryId),
      note: Value(note),
      frequency: Value(frequency),
      nextDate: Value(nextDate),
      endDate: endDate == null && nullToAbsent
          ? const Value.absent()
          : Value(endDate),
      active: Value(active),
      currency: currency == null && nullToAbsent
          ? const Value.absent()
          : Value(currency),
      description: Value(description),
      tags: Value(tags),
    );
  }

  factory RecurringRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return RecurringRow(
      id: serializer.fromJson<String>(json['id']),
      type: serializer.fromJson<String>(json['type']),
      accountId: serializer.fromJson<String>(json['accountId']),
      toAccountId: serializer.fromJson<String?>(json['toAccountId']),
      amount: serializer.fromJson<int>(json['amount']),
      categoryId: serializer.fromJson<String?>(json['categoryId']),
      note: serializer.fromJson<String>(json['note']),
      frequency: serializer.fromJson<String>(json['frequency']),
      nextDate: serializer.fromJson<int>(json['nextDate']),
      endDate: serializer.fromJson<int?>(json['endDate']),
      active: serializer.fromJson<int>(json['active']),
      currency: serializer.fromJson<String?>(json['currency']),
      description: serializer.fromJson<String>(json['description']),
      tags: serializer.fromJson<String>(json['tags']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'type': serializer.toJson<String>(type),
      'accountId': serializer.toJson<String>(accountId),
      'toAccountId': serializer.toJson<String?>(toAccountId),
      'amount': serializer.toJson<int>(amount),
      'categoryId': serializer.toJson<String?>(categoryId),
      'note': serializer.toJson<String>(note),
      'frequency': serializer.toJson<String>(frequency),
      'nextDate': serializer.toJson<int>(nextDate),
      'endDate': serializer.toJson<int?>(endDate),
      'active': serializer.toJson<int>(active),
      'currency': serializer.toJson<String?>(currency),
      'description': serializer.toJson<String>(description),
      'tags': serializer.toJson<String>(tags),
    };
  }

  RecurringRow copyWith({
    String? id,
    String? type,
    String? accountId,
    Value<String?> toAccountId = const Value.absent(),
    int? amount,
    Value<String?> categoryId = const Value.absent(),
    String? note,
    String? frequency,
    int? nextDate,
    Value<int?> endDate = const Value.absent(),
    int? active,
    Value<String?> currency = const Value.absent(),
    String? description,
    String? tags,
  }) => RecurringRow(
    id: id ?? this.id,
    type: type ?? this.type,
    accountId: accountId ?? this.accountId,
    toAccountId: toAccountId.present ? toAccountId.value : this.toAccountId,
    amount: amount ?? this.amount,
    categoryId: categoryId.present ? categoryId.value : this.categoryId,
    note: note ?? this.note,
    frequency: frequency ?? this.frequency,
    nextDate: nextDate ?? this.nextDate,
    endDate: endDate.present ? endDate.value : this.endDate,
    active: active ?? this.active,
    currency: currency.present ? currency.value : this.currency,
    description: description ?? this.description,
    tags: tags ?? this.tags,
  );
  RecurringRow copyWithCompanion(RecurringCompanion data) {
    return RecurringRow(
      id: data.id.present ? data.id.value : this.id,
      type: data.type.present ? data.type.value : this.type,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      toAccountId: data.toAccountId.present
          ? data.toAccountId.value
          : this.toAccountId,
      amount: data.amount.present ? data.amount.value : this.amount,
      categoryId: data.categoryId.present
          ? data.categoryId.value
          : this.categoryId,
      note: data.note.present ? data.note.value : this.note,
      frequency: data.frequency.present ? data.frequency.value : this.frequency,
      nextDate: data.nextDate.present ? data.nextDate.value : this.nextDate,
      endDate: data.endDate.present ? data.endDate.value : this.endDate,
      active: data.active.present ? data.active.value : this.active,
      currency: data.currency.present ? data.currency.value : this.currency,
      description: data.description.present
          ? data.description.value
          : this.description,
      tags: data.tags.present ? data.tags.value : this.tags,
    );
  }

  @override
  String toString() {
    return (StringBuffer('RecurringRow(')
          ..write('id: $id, ')
          ..write('type: $type, ')
          ..write('accountId: $accountId, ')
          ..write('toAccountId: $toAccountId, ')
          ..write('amount: $amount, ')
          ..write('categoryId: $categoryId, ')
          ..write('note: $note, ')
          ..write('frequency: $frequency, ')
          ..write('nextDate: $nextDate, ')
          ..write('endDate: $endDate, ')
          ..write('active: $active, ')
          ..write('currency: $currency, ')
          ..write('description: $description, ')
          ..write('tags: $tags')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    type,
    accountId,
    toAccountId,
    amount,
    categoryId,
    note,
    frequency,
    nextDate,
    endDate,
    active,
    currency,
    description,
    tags,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is RecurringRow &&
          other.id == this.id &&
          other.type == this.type &&
          other.accountId == this.accountId &&
          other.toAccountId == this.toAccountId &&
          other.amount == this.amount &&
          other.categoryId == this.categoryId &&
          other.note == this.note &&
          other.frequency == this.frequency &&
          other.nextDate == this.nextDate &&
          other.endDate == this.endDate &&
          other.active == this.active &&
          other.currency == this.currency &&
          other.description == this.description &&
          other.tags == this.tags);
}

class RecurringCompanion extends UpdateCompanion<RecurringRow> {
  final Value<String> id;
  final Value<String> type;
  final Value<String> accountId;
  final Value<String?> toAccountId;
  final Value<int> amount;
  final Value<String?> categoryId;
  final Value<String> note;
  final Value<String> frequency;
  final Value<int> nextDate;
  final Value<int?> endDate;
  final Value<int> active;
  final Value<String?> currency;
  final Value<String> description;
  final Value<String> tags;
  final Value<int> rowid;
  const RecurringCompanion({
    this.id = const Value.absent(),
    this.type = const Value.absent(),
    this.accountId = const Value.absent(),
    this.toAccountId = const Value.absent(),
    this.amount = const Value.absent(),
    this.categoryId = const Value.absent(),
    this.note = const Value.absent(),
    this.frequency = const Value.absent(),
    this.nextDate = const Value.absent(),
    this.endDate = const Value.absent(),
    this.active = const Value.absent(),
    this.currency = const Value.absent(),
    this.description = const Value.absent(),
    this.tags = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  RecurringCompanion.insert({
    required String id,
    required String type,
    required String accountId,
    this.toAccountId = const Value.absent(),
    required int amount,
    this.categoryId = const Value.absent(),
    required String note,
    required String frequency,
    required int nextDate,
    this.endDate = const Value.absent(),
    required int active,
    this.currency = const Value.absent(),
    required String description,
    this.tags = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       type = Value(type),
       accountId = Value(accountId),
       amount = Value(amount),
       note = Value(note),
       frequency = Value(frequency),
       nextDate = Value(nextDate),
       active = Value(active),
       description = Value(description);
  static Insertable<RecurringRow> custom({
    Expression<String>? id,
    Expression<String>? type,
    Expression<String>? accountId,
    Expression<String>? toAccountId,
    Expression<int>? amount,
    Expression<String>? categoryId,
    Expression<String>? note,
    Expression<String>? frequency,
    Expression<int>? nextDate,
    Expression<int>? endDate,
    Expression<int>? active,
    Expression<String>? currency,
    Expression<String>? description,
    Expression<String>? tags,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (type != null) 'type': type,
      if (accountId != null) 'accountId': accountId,
      if (toAccountId != null) 'toAccountId': toAccountId,
      if (amount != null) 'amount': amount,
      if (categoryId != null) 'categoryId': categoryId,
      if (note != null) 'note': note,
      if (frequency != null) 'frequency': frequency,
      if (nextDate != null) 'nextDate': nextDate,
      if (endDate != null) 'endDate': endDate,
      if (active != null) 'active': active,
      if (currency != null) 'currency': currency,
      if (description != null) 'description': description,
      if (tags != null) 'tags': tags,
      if (rowid != null) 'rowid': rowid,
    });
  }

  RecurringCompanion copyWith({
    Value<String>? id,
    Value<String>? type,
    Value<String>? accountId,
    Value<String?>? toAccountId,
    Value<int>? amount,
    Value<String?>? categoryId,
    Value<String>? note,
    Value<String>? frequency,
    Value<int>? nextDate,
    Value<int?>? endDate,
    Value<int>? active,
    Value<String?>? currency,
    Value<String>? description,
    Value<String>? tags,
    Value<int>? rowid,
  }) {
    return RecurringCompanion(
      id: id ?? this.id,
      type: type ?? this.type,
      accountId: accountId ?? this.accountId,
      toAccountId: toAccountId ?? this.toAccountId,
      amount: amount ?? this.amount,
      categoryId: categoryId ?? this.categoryId,
      note: note ?? this.note,
      frequency: frequency ?? this.frequency,
      nextDate: nextDate ?? this.nextDate,
      endDate: endDate ?? this.endDate,
      active: active ?? this.active,
      currency: currency ?? this.currency,
      description: description ?? this.description,
      tags: tags ?? this.tags,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (type.present) {
      map['type'] = Variable<String>(type.value);
    }
    if (accountId.present) {
      map['accountId'] = Variable<String>(accountId.value);
    }
    if (toAccountId.present) {
      map['toAccountId'] = Variable<String>(toAccountId.value);
    }
    if (amount.present) {
      map['amount'] = Variable<int>(amount.value);
    }
    if (categoryId.present) {
      map['categoryId'] = Variable<String>(categoryId.value);
    }
    if (note.present) {
      map['note'] = Variable<String>(note.value);
    }
    if (frequency.present) {
      map['frequency'] = Variable<String>(frequency.value);
    }
    if (nextDate.present) {
      map['nextDate'] = Variable<int>(nextDate.value);
    }
    if (endDate.present) {
      map['endDate'] = Variable<int>(endDate.value);
    }
    if (active.present) {
      map['active'] = Variable<int>(active.value);
    }
    if (currency.present) {
      map['currency'] = Variable<String>(currency.value);
    }
    if (description.present) {
      map['description'] = Variable<String>(description.value);
    }
    if (tags.present) {
      map['tags'] = Variable<String>(tags.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RecurringCompanion(')
          ..write('id: $id, ')
          ..write('type: $type, ')
          ..write('accountId: $accountId, ')
          ..write('toAccountId: $toAccountId, ')
          ..write('amount: $amount, ')
          ..write('categoryId: $categoryId, ')
          ..write('note: $note, ')
          ..write('frequency: $frequency, ')
          ..write('nextDate: $nextDate, ')
          ..write('endDate: $endDate, ')
          ..write('active: $active, ')
          ..write('currency: $currency, ')
          ..write('description: $description, ')
          ..write('tags: $tags, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class Currencies extends Table with TableInfo<Currencies, CurrencyRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  Currencies(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _codeMeta = const VerificationMeta('code');
  late final GeneratedColumn<String> code = GeneratedColumn<String>(
    'code',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _symbolMeta = const VerificationMeta('symbol');
  late final GeneratedColumn<String> symbol = GeneratedColumn<String>(
    'symbol',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _rateMeta = const VerificationMeta('rate');
  late final GeneratedColumn<double> rate = GeneratedColumn<double>(
    'rate',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _mainMeta = const VerificationMeta('main');
  late final GeneratedColumn<int> main = GeneratedColumn<int>(
    'main',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [code, name, symbol, rate, main];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'currencies';
  @override
  VerificationContext validateIntegrity(
    Insertable<CurrencyRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('code')) {
      context.handle(
        _codeMeta,
        code.isAcceptableOrUnknown(data['code']!, _codeMeta),
      );
    } else if (isInserting) {
      context.missing(_codeMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('symbol')) {
      context.handle(
        _symbolMeta,
        symbol.isAcceptableOrUnknown(data['symbol']!, _symbolMeta),
      );
    } else if (isInserting) {
      context.missing(_symbolMeta);
    }
    if (data.containsKey('rate')) {
      context.handle(
        _rateMeta,
        rate.isAcceptableOrUnknown(data['rate']!, _rateMeta),
      );
    } else if (isInserting) {
      context.missing(_rateMeta);
    }
    if (data.containsKey('main')) {
      context.handle(
        _mainMeta,
        main.isAcceptableOrUnknown(data['main']!, _mainMeta),
      );
    } else if (isInserting) {
      context.missing(_mainMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {code};
  @override
  CurrencyRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CurrencyRow(
      code: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}code'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      symbol: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}symbol'],
      )!,
      rate: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}rate'],
      )!,
      main: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}main'],
      )!,
    );
  }

  @override
  Currencies createAlias(String alias) {
    return Currencies(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(code)'];
  @override
  bool get dontWriteConstraints => true;
}

class CurrencyRow extends DataClass implements Insertable<CurrencyRow> {
  final String code;
  final String name;
  final String symbol;
  final double rate;
  final int main;
  const CurrencyRow({
    required this.code,
    required this.name,
    required this.symbol,
    required this.rate,
    required this.main,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['code'] = Variable<String>(code);
    map['name'] = Variable<String>(name);
    map['symbol'] = Variable<String>(symbol);
    map['rate'] = Variable<double>(rate);
    map['main'] = Variable<int>(main);
    return map;
  }

  CurrenciesCompanion toCompanion(bool nullToAbsent) {
    return CurrenciesCompanion(
      code: Value(code),
      name: Value(name),
      symbol: Value(symbol),
      rate: Value(rate),
      main: Value(main),
    );
  }

  factory CurrencyRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CurrencyRow(
      code: serializer.fromJson<String>(json['code']),
      name: serializer.fromJson<String>(json['name']),
      symbol: serializer.fromJson<String>(json['symbol']),
      rate: serializer.fromJson<double>(json['rate']),
      main: serializer.fromJson<int>(json['main']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'code': serializer.toJson<String>(code),
      'name': serializer.toJson<String>(name),
      'symbol': serializer.toJson<String>(symbol),
      'rate': serializer.toJson<double>(rate),
      'main': serializer.toJson<int>(main),
    };
  }

  CurrencyRow copyWith({
    String? code,
    String? name,
    String? symbol,
    double? rate,
    int? main,
  }) => CurrencyRow(
    code: code ?? this.code,
    name: name ?? this.name,
    symbol: symbol ?? this.symbol,
    rate: rate ?? this.rate,
    main: main ?? this.main,
  );
  CurrencyRow copyWithCompanion(CurrenciesCompanion data) {
    return CurrencyRow(
      code: data.code.present ? data.code.value : this.code,
      name: data.name.present ? data.name.value : this.name,
      symbol: data.symbol.present ? data.symbol.value : this.symbol,
      rate: data.rate.present ? data.rate.value : this.rate,
      main: data.main.present ? data.main.value : this.main,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CurrencyRow(')
          ..write('code: $code, ')
          ..write('name: $name, ')
          ..write('symbol: $symbol, ')
          ..write('rate: $rate, ')
          ..write('main: $main')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(code, name, symbol, rate, main);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CurrencyRow &&
          other.code == this.code &&
          other.name == this.name &&
          other.symbol == this.symbol &&
          other.rate == this.rate &&
          other.main == this.main);
}

class CurrenciesCompanion extends UpdateCompanion<CurrencyRow> {
  final Value<String> code;
  final Value<String> name;
  final Value<String> symbol;
  final Value<double> rate;
  final Value<int> main;
  final Value<int> rowid;
  const CurrenciesCompanion({
    this.code = const Value.absent(),
    this.name = const Value.absent(),
    this.symbol = const Value.absent(),
    this.rate = const Value.absent(),
    this.main = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CurrenciesCompanion.insert({
    required String code,
    required String name,
    required String symbol,
    required double rate,
    required int main,
    this.rowid = const Value.absent(),
  }) : code = Value(code),
       name = Value(name),
       symbol = Value(symbol),
       rate = Value(rate),
       main = Value(main);
  static Insertable<CurrencyRow> custom({
    Expression<String>? code,
    Expression<String>? name,
    Expression<String>? symbol,
    Expression<double>? rate,
    Expression<int>? main,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (code != null) 'code': code,
      if (name != null) 'name': name,
      if (symbol != null) 'symbol': symbol,
      if (rate != null) 'rate': rate,
      if (main != null) 'main': main,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CurrenciesCompanion copyWith({
    Value<String>? code,
    Value<String>? name,
    Value<String>? symbol,
    Value<double>? rate,
    Value<int>? main,
    Value<int>? rowid,
  }) {
    return CurrenciesCompanion(
      code: code ?? this.code,
      name: name ?? this.name,
      symbol: symbol ?? this.symbol,
      rate: rate ?? this.rate,
      main: main ?? this.main,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (code.present) {
      map['code'] = Variable<String>(code.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (symbol.present) {
      map['symbol'] = Variable<String>(symbol.value);
    }
    if (rate.present) {
      map['rate'] = Variable<double>(rate.value);
    }
    if (main.present) {
      map['main'] = Variable<int>(main.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CurrenciesCompanion(')
          ..write('code: $code, ')
          ..write('name: $name, ')
          ..write('symbol: $symbol, ')
          ..write('rate: $rate, ')
          ..write('main: $main, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class Bookmarks extends Table with TableInfo<Bookmarks, BookmarkRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  Bookmarks(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _typeMeta = const VerificationMeta('type');
  late final GeneratedColumn<String> type = GeneratedColumn<String>(
    'type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'accountId',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _toAccountIdMeta = const VerificationMeta(
    'toAccountId',
  );
  late final GeneratedColumn<String> toAccountId = GeneratedColumn<String>(
    'toAccountId',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _amountMeta = const VerificationMeta('amount');
  late final GeneratedColumn<int> amount = GeneratedColumn<int>(
    'amount',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _categoryIdMeta = const VerificationMeta(
    'categoryId',
  );
  late final GeneratedColumn<String> categoryId = GeneratedColumn<String>(
    'categoryId',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _noteMeta = const VerificationMeta('note');
  late final GeneratedColumn<String> note = GeneratedColumn<String>(
    'note',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _descriptionMeta = const VerificationMeta(
    'description',
  );
  late final GeneratedColumn<String> description = GeneratedColumn<String>(
    'description',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sortOrder',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    type,
    accountId,
    toAccountId,
    amount,
    categoryId,
    note,
    description,
    sortOrder,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'bookmarks';
  @override
  VerificationContext validateIntegrity(
    Insertable<BookmarkRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('type')) {
      context.handle(
        _typeMeta,
        type.isAcceptableOrUnknown(data['type']!, _typeMeta),
      );
    } else if (isInserting) {
      context.missing(_typeMeta);
    }
    if (data.containsKey('accountId')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['accountId']!, _accountIdMeta),
      );
    }
    if (data.containsKey('toAccountId')) {
      context.handle(
        _toAccountIdMeta,
        toAccountId.isAcceptableOrUnknown(
          data['toAccountId']!,
          _toAccountIdMeta,
        ),
      );
    }
    if (data.containsKey('amount')) {
      context.handle(
        _amountMeta,
        amount.isAcceptableOrUnknown(data['amount']!, _amountMeta),
      );
    }
    if (data.containsKey('categoryId')) {
      context.handle(
        _categoryIdMeta,
        categoryId.isAcceptableOrUnknown(data['categoryId']!, _categoryIdMeta),
      );
    }
    if (data.containsKey('note')) {
      context.handle(
        _noteMeta,
        note.isAcceptableOrUnknown(data['note']!, _noteMeta),
      );
    } else if (isInserting) {
      context.missing(_noteMeta);
    }
    if (data.containsKey('description')) {
      context.handle(
        _descriptionMeta,
        description.isAcceptableOrUnknown(
          data['description']!,
          _descriptionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_descriptionMeta);
    }
    if (data.containsKey('sortOrder')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sortOrder']!, _sortOrderMeta),
      );
    } else if (isInserting) {
      context.missing(_sortOrderMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  BookmarkRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return BookmarkRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      type: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}type'],
      )!,
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}accountId'],
      ),
      toAccountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}toAccountId'],
      ),
      amount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}amount'],
      ),
      categoryId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}categoryId'],
      ),
      note: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}note'],
      )!,
      description: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}description'],
      )!,
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sortOrder'],
      )!,
    );
  }

  @override
  Bookmarks createAlias(String alias) {
    return Bookmarks(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(id)'];
  @override
  bool get dontWriteConstraints => true;
}

class BookmarkRow extends DataClass implements Insertable<BookmarkRow> {
  final String id;
  final String type;
  final String? accountId;
  final String? toAccountId;
  final int? amount;
  final String? categoryId;
  final String note;
  final String description;
  final int sortOrder;
  const BookmarkRow({
    required this.id,
    required this.type,
    this.accountId,
    this.toAccountId,
    this.amount,
    this.categoryId,
    required this.note,
    required this.description,
    required this.sortOrder,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['type'] = Variable<String>(type);
    if (!nullToAbsent || accountId != null) {
      map['accountId'] = Variable<String>(accountId);
    }
    if (!nullToAbsent || toAccountId != null) {
      map['toAccountId'] = Variable<String>(toAccountId);
    }
    if (!nullToAbsent || amount != null) {
      map['amount'] = Variable<int>(amount);
    }
    if (!nullToAbsent || categoryId != null) {
      map['categoryId'] = Variable<String>(categoryId);
    }
    map['note'] = Variable<String>(note);
    map['description'] = Variable<String>(description);
    map['sortOrder'] = Variable<int>(sortOrder);
    return map;
  }

  BookmarksCompanion toCompanion(bool nullToAbsent) {
    return BookmarksCompanion(
      id: Value(id),
      type: Value(type),
      accountId: accountId == null && nullToAbsent
          ? const Value.absent()
          : Value(accountId),
      toAccountId: toAccountId == null && nullToAbsent
          ? const Value.absent()
          : Value(toAccountId),
      amount: amount == null && nullToAbsent
          ? const Value.absent()
          : Value(amount),
      categoryId: categoryId == null && nullToAbsent
          ? const Value.absent()
          : Value(categoryId),
      note: Value(note),
      description: Value(description),
      sortOrder: Value(sortOrder),
    );
  }

  factory BookmarkRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return BookmarkRow(
      id: serializer.fromJson<String>(json['id']),
      type: serializer.fromJson<String>(json['type']),
      accountId: serializer.fromJson<String?>(json['accountId']),
      toAccountId: serializer.fromJson<String?>(json['toAccountId']),
      amount: serializer.fromJson<int?>(json['amount']),
      categoryId: serializer.fromJson<String?>(json['categoryId']),
      note: serializer.fromJson<String>(json['note']),
      description: serializer.fromJson<String>(json['description']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'type': serializer.toJson<String>(type),
      'accountId': serializer.toJson<String?>(accountId),
      'toAccountId': serializer.toJson<String?>(toAccountId),
      'amount': serializer.toJson<int?>(amount),
      'categoryId': serializer.toJson<String?>(categoryId),
      'note': serializer.toJson<String>(note),
      'description': serializer.toJson<String>(description),
      'sortOrder': serializer.toJson<int>(sortOrder),
    };
  }

  BookmarkRow copyWith({
    String? id,
    String? type,
    Value<String?> accountId = const Value.absent(),
    Value<String?> toAccountId = const Value.absent(),
    Value<int?> amount = const Value.absent(),
    Value<String?> categoryId = const Value.absent(),
    String? note,
    String? description,
    int? sortOrder,
  }) => BookmarkRow(
    id: id ?? this.id,
    type: type ?? this.type,
    accountId: accountId.present ? accountId.value : this.accountId,
    toAccountId: toAccountId.present ? toAccountId.value : this.toAccountId,
    amount: amount.present ? amount.value : this.amount,
    categoryId: categoryId.present ? categoryId.value : this.categoryId,
    note: note ?? this.note,
    description: description ?? this.description,
    sortOrder: sortOrder ?? this.sortOrder,
  );
  BookmarkRow copyWithCompanion(BookmarksCompanion data) {
    return BookmarkRow(
      id: data.id.present ? data.id.value : this.id,
      type: data.type.present ? data.type.value : this.type,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      toAccountId: data.toAccountId.present
          ? data.toAccountId.value
          : this.toAccountId,
      amount: data.amount.present ? data.amount.value : this.amount,
      categoryId: data.categoryId.present
          ? data.categoryId.value
          : this.categoryId,
      note: data.note.present ? data.note.value : this.note,
      description: data.description.present
          ? data.description.value
          : this.description,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
    );
  }

  @override
  String toString() {
    return (StringBuffer('BookmarkRow(')
          ..write('id: $id, ')
          ..write('type: $type, ')
          ..write('accountId: $accountId, ')
          ..write('toAccountId: $toAccountId, ')
          ..write('amount: $amount, ')
          ..write('categoryId: $categoryId, ')
          ..write('note: $note, ')
          ..write('description: $description, ')
          ..write('sortOrder: $sortOrder')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    type,
    accountId,
    toAccountId,
    amount,
    categoryId,
    note,
    description,
    sortOrder,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is BookmarkRow &&
          other.id == this.id &&
          other.type == this.type &&
          other.accountId == this.accountId &&
          other.toAccountId == this.toAccountId &&
          other.amount == this.amount &&
          other.categoryId == this.categoryId &&
          other.note == this.note &&
          other.description == this.description &&
          other.sortOrder == this.sortOrder);
}

class BookmarksCompanion extends UpdateCompanion<BookmarkRow> {
  final Value<String> id;
  final Value<String> type;
  final Value<String?> accountId;
  final Value<String?> toAccountId;
  final Value<int?> amount;
  final Value<String?> categoryId;
  final Value<String> note;
  final Value<String> description;
  final Value<int> sortOrder;
  final Value<int> rowid;
  const BookmarksCompanion({
    this.id = const Value.absent(),
    this.type = const Value.absent(),
    this.accountId = const Value.absent(),
    this.toAccountId = const Value.absent(),
    this.amount = const Value.absent(),
    this.categoryId = const Value.absent(),
    this.note = const Value.absent(),
    this.description = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  BookmarksCompanion.insert({
    required String id,
    required String type,
    this.accountId = const Value.absent(),
    this.toAccountId = const Value.absent(),
    this.amount = const Value.absent(),
    this.categoryId = const Value.absent(),
    required String note,
    required String description,
    required int sortOrder,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       type = Value(type),
       note = Value(note),
       description = Value(description),
       sortOrder = Value(sortOrder);
  static Insertable<BookmarkRow> custom({
    Expression<String>? id,
    Expression<String>? type,
    Expression<String>? accountId,
    Expression<String>? toAccountId,
    Expression<int>? amount,
    Expression<String>? categoryId,
    Expression<String>? note,
    Expression<String>? description,
    Expression<int>? sortOrder,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (type != null) 'type': type,
      if (accountId != null) 'accountId': accountId,
      if (toAccountId != null) 'toAccountId': toAccountId,
      if (amount != null) 'amount': amount,
      if (categoryId != null) 'categoryId': categoryId,
      if (note != null) 'note': note,
      if (description != null) 'description': description,
      if (sortOrder != null) 'sortOrder': sortOrder,
      if (rowid != null) 'rowid': rowid,
    });
  }

  BookmarksCompanion copyWith({
    Value<String>? id,
    Value<String>? type,
    Value<String?>? accountId,
    Value<String?>? toAccountId,
    Value<int?>? amount,
    Value<String?>? categoryId,
    Value<String>? note,
    Value<String>? description,
    Value<int>? sortOrder,
    Value<int>? rowid,
  }) {
    return BookmarksCompanion(
      id: id ?? this.id,
      type: type ?? this.type,
      accountId: accountId ?? this.accountId,
      toAccountId: toAccountId ?? this.toAccountId,
      amount: amount ?? this.amount,
      categoryId: categoryId ?? this.categoryId,
      note: note ?? this.note,
      description: description ?? this.description,
      sortOrder: sortOrder ?? this.sortOrder,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (type.present) {
      map['type'] = Variable<String>(type.value);
    }
    if (accountId.present) {
      map['accountId'] = Variable<String>(accountId.value);
    }
    if (toAccountId.present) {
      map['toAccountId'] = Variable<String>(toAccountId.value);
    }
    if (amount.present) {
      map['amount'] = Variable<int>(amount.value);
    }
    if (categoryId.present) {
      map['categoryId'] = Variable<String>(categoryId.value);
    }
    if (note.present) {
      map['note'] = Variable<String>(note.value);
    }
    if (description.present) {
      map['description'] = Variable<String>(description.value);
    }
    if (sortOrder.present) {
      map['sortOrder'] = Variable<int>(sortOrder.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('BookmarksCompanion(')
          ..write('id: $id, ')
          ..write('type: $type, ')
          ..write('accountId: $accountId, ')
          ..write('toAccountId: $toAccountId, ')
          ..write('amount: $amount, ')
          ..write('categoryId: $categoryId, ')
          ..write('note: $note, ')
          ..write('description: $description, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class Budgets extends Table with TableInfo<Budgets, BudgetRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  Budgets(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _categoryIdMeta = const VerificationMeta(
    'categoryId',
  );
  late final GeneratedColumn<String> categoryId = GeneratedColumn<String>(
    'categoryId',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _amountMeta = const VerificationMeta('amount');
  late final GeneratedColumn<int> amount = GeneratedColumn<int>(
    'amount',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sortOrder',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _periodsMeta = const VerificationMeta(
    'periods',
  );
  late final GeneratedColumn<String> periods = GeneratedColumn<String>(
    'periods',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: 'NOT NULL DEFAULT \'\'',
    defaultValue: const CustomExpression('\'\''),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    categoryId,
    amount,
    sortOrder,
    periods,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'budgets';
  @override
  VerificationContext validateIntegrity(
    Insertable<BudgetRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('categoryId')) {
      context.handle(
        _categoryIdMeta,
        categoryId.isAcceptableOrUnknown(data['categoryId']!, _categoryIdMeta),
      );
    }
    if (data.containsKey('amount')) {
      context.handle(
        _amountMeta,
        amount.isAcceptableOrUnknown(data['amount']!, _amountMeta),
      );
    } else if (isInserting) {
      context.missing(_amountMeta);
    }
    if (data.containsKey('sortOrder')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sortOrder']!, _sortOrderMeta),
      );
    } else if (isInserting) {
      context.missing(_sortOrderMeta);
    }
    if (data.containsKey('periods')) {
      context.handle(
        _periodsMeta,
        periods.isAcceptableOrUnknown(data['periods']!, _periodsMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  BudgetRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return BudgetRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      categoryId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}categoryId'],
      ),
      amount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}amount'],
      )!,
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sortOrder'],
      )!,
      periods: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}periods'],
      )!,
    );
  }

  @override
  Budgets createAlias(String alias) {
    return Budgets(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(id)'];
  @override
  bool get dontWriteConstraints => true;
}

class BudgetRow extends DataClass implements Insertable<BudgetRow> {
  final String id;
  final String? categoryId;
  final int amount;
  final int sortOrder;
  final String periods;
  const BudgetRow({
    required this.id,
    this.categoryId,
    required this.amount,
    required this.sortOrder,
    required this.periods,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    if (!nullToAbsent || categoryId != null) {
      map['categoryId'] = Variable<String>(categoryId);
    }
    map['amount'] = Variable<int>(amount);
    map['sortOrder'] = Variable<int>(sortOrder);
    map['periods'] = Variable<String>(periods);
    return map;
  }

  BudgetsCompanion toCompanion(bool nullToAbsent) {
    return BudgetsCompanion(
      id: Value(id),
      categoryId: categoryId == null && nullToAbsent
          ? const Value.absent()
          : Value(categoryId),
      amount: Value(amount),
      sortOrder: Value(sortOrder),
      periods: Value(periods),
    );
  }

  factory BudgetRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return BudgetRow(
      id: serializer.fromJson<String>(json['id']),
      categoryId: serializer.fromJson<String?>(json['categoryId']),
      amount: serializer.fromJson<int>(json['amount']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
      periods: serializer.fromJson<String>(json['periods']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'categoryId': serializer.toJson<String?>(categoryId),
      'amount': serializer.toJson<int>(amount),
      'sortOrder': serializer.toJson<int>(sortOrder),
      'periods': serializer.toJson<String>(periods),
    };
  }

  BudgetRow copyWith({
    String? id,
    Value<String?> categoryId = const Value.absent(),
    int? amount,
    int? sortOrder,
    String? periods,
  }) => BudgetRow(
    id: id ?? this.id,
    categoryId: categoryId.present ? categoryId.value : this.categoryId,
    amount: amount ?? this.amount,
    sortOrder: sortOrder ?? this.sortOrder,
    periods: periods ?? this.periods,
  );
  BudgetRow copyWithCompanion(BudgetsCompanion data) {
    return BudgetRow(
      id: data.id.present ? data.id.value : this.id,
      categoryId: data.categoryId.present
          ? data.categoryId.value
          : this.categoryId,
      amount: data.amount.present ? data.amount.value : this.amount,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      periods: data.periods.present ? data.periods.value : this.periods,
    );
  }

  @override
  String toString() {
    return (StringBuffer('BudgetRow(')
          ..write('id: $id, ')
          ..write('categoryId: $categoryId, ')
          ..write('amount: $amount, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('periods: $periods')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, categoryId, amount, sortOrder, periods);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is BudgetRow &&
          other.id == this.id &&
          other.categoryId == this.categoryId &&
          other.amount == this.amount &&
          other.sortOrder == this.sortOrder &&
          other.periods == this.periods);
}

class BudgetsCompanion extends UpdateCompanion<BudgetRow> {
  final Value<String> id;
  final Value<String?> categoryId;
  final Value<int> amount;
  final Value<int> sortOrder;
  final Value<String> periods;
  final Value<int> rowid;
  const BudgetsCompanion({
    this.id = const Value.absent(),
    this.categoryId = const Value.absent(),
    this.amount = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.periods = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  BudgetsCompanion.insert({
    required String id,
    this.categoryId = const Value.absent(),
    required int amount,
    required int sortOrder,
    this.periods = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       amount = Value(amount),
       sortOrder = Value(sortOrder);
  static Insertable<BudgetRow> custom({
    Expression<String>? id,
    Expression<String>? categoryId,
    Expression<int>? amount,
    Expression<int>? sortOrder,
    Expression<String>? periods,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (categoryId != null) 'categoryId': categoryId,
      if (amount != null) 'amount': amount,
      if (sortOrder != null) 'sortOrder': sortOrder,
      if (periods != null) 'periods': periods,
      if (rowid != null) 'rowid': rowid,
    });
  }

  BudgetsCompanion copyWith({
    Value<String>? id,
    Value<String?>? categoryId,
    Value<int>? amount,
    Value<int>? sortOrder,
    Value<String>? periods,
    Value<int>? rowid,
  }) {
    return BudgetsCompanion(
      id: id ?? this.id,
      categoryId: categoryId ?? this.categoryId,
      amount: amount ?? this.amount,
      sortOrder: sortOrder ?? this.sortOrder,
      periods: periods ?? this.periods,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (categoryId.present) {
      map['categoryId'] = Variable<String>(categoryId.value);
    }
    if (amount.present) {
      map['amount'] = Variable<int>(amount.value);
    }
    if (sortOrder.present) {
      map['sortOrder'] = Variable<int>(sortOrder.value);
    }
    if (periods.present) {
      map['periods'] = Variable<String>(periods.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('BudgetsCompanion(')
          ..write('id: $id, ')
          ..write('categoryId: $categoryId, ')
          ..write('amount: $amount, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('periods: $periods, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class Tags extends Table with TableInfo<Tags, TagRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  Tags(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sortOrder',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [id, name, sortOrder];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'tags';
  @override
  VerificationContext validateIntegrity(
    Insertable<TagRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('sortOrder')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sortOrder']!, _sortOrderMeta),
      );
    } else if (isInserting) {
      context.missing(_sortOrderMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  TagRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TagRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sortOrder'],
      )!,
    );
  }

  @override
  Tags createAlias(String alias) {
    return Tags(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(id)'];
  @override
  bool get dontWriteConstraints => true;
}

class TagRow extends DataClass implements Insertable<TagRow> {
  final String id;
  final String name;
  final int sortOrder;
  const TagRow({required this.id, required this.name, required this.sortOrder});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name'] = Variable<String>(name);
    map['sortOrder'] = Variable<int>(sortOrder);
    return map;
  }

  TagsCompanion toCompanion(bool nullToAbsent) {
    return TagsCompanion(
      id: Value(id),
      name: Value(name),
      sortOrder: Value(sortOrder),
    );
  }

  factory TagRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TagRow(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String>(name),
      'sortOrder': serializer.toJson<int>(sortOrder),
    };
  }

  TagRow copyWith({String? id, String? name, int? sortOrder}) => TagRow(
    id: id ?? this.id,
    name: name ?? this.name,
    sortOrder: sortOrder ?? this.sortOrder,
  );
  TagRow copyWithCompanion(TagsCompanion data) {
    return TagRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TagRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('sortOrder: $sortOrder')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, name, sortOrder);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TagRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.sortOrder == this.sortOrder);
}

class TagsCompanion extends UpdateCompanion<TagRow> {
  final Value<String> id;
  final Value<String> name;
  final Value<int> sortOrder;
  final Value<int> rowid;
  const TagsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  TagsCompanion.insert({
    required String id,
    required String name,
    required int sortOrder,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name),
       sortOrder = Value(sortOrder);
  static Insertable<TagRow> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<int>? sortOrder,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (sortOrder != null) 'sortOrder': sortOrder,
      if (rowid != null) 'rowid': rowid,
    });
  }

  TagsCompanion copyWith({
    Value<String>? id,
    Value<String>? name,
    Value<int>? sortOrder,
    Value<int>? rowid,
  }) {
    return TagsCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      sortOrder: sortOrder ?? this.sortOrder,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (sortOrder.present) {
      map['sortOrder'] = Variable<int>(sortOrder.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TagsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class Memos extends Table with TableInfo<Memos, MemoRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  Memos(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _dateMeta = const VerificationMeta('date');
  late final GeneratedColumn<int> date = GeneratedColumn<int>(
    'date',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _text$Meta = const VerificationMeta('text\$');
  late final GeneratedColumn<String> text$ = GeneratedColumn<String>(
    'text',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _colorMeta = const VerificationMeta('color');
  late final GeneratedColumn<int> color = GeneratedColumn<int>(
    'color',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _pinnedMeta = const VerificationMeta('pinned');
  late final GeneratedColumn<int> pinned = GeneratedColumn<int>(
    'pinned',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [id, date, title, text$, color, pinned];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'memos';
  @override
  VerificationContext validateIntegrity(
    Insertable<MemoRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('date')) {
      context.handle(
        _dateMeta,
        date.isAcceptableOrUnknown(data['date']!, _dateMeta),
      );
    } else if (isInserting) {
      context.missing(_dateMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('text')) {
      context.handle(
        _text$Meta,
        text$.isAcceptableOrUnknown(data['text']!, _text$Meta),
      );
    } else if (isInserting) {
      context.missing(_text$Meta);
    }
    if (data.containsKey('color')) {
      context.handle(
        _colorMeta,
        color.isAcceptableOrUnknown(data['color']!, _colorMeta),
      );
    } else if (isInserting) {
      context.missing(_colorMeta);
    }
    if (data.containsKey('pinned')) {
      context.handle(
        _pinnedMeta,
        pinned.isAcceptableOrUnknown(data['pinned']!, _pinnedMeta),
      );
    } else if (isInserting) {
      context.missing(_pinnedMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  MemoRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MemoRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      date: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}date'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      text$: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}text'],
      )!,
      color: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}color'],
      )!,
      pinned: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}pinned'],
      )!,
    );
  }

  @override
  Memos createAlias(String alias) {
    return Memos(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(id)'];
  @override
  bool get dontWriteConstraints => true;
}

class MemoRow extends DataClass implements Insertable<MemoRow> {
  final String id;
  final int date;
  final String title;
  final String text$;
  final int color;
  final int pinned;
  const MemoRow({
    required this.id,
    required this.date,
    required this.title,
    required this.text$,
    required this.color,
    required this.pinned,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['date'] = Variable<int>(date);
    map['title'] = Variable<String>(title);
    map['text'] = Variable<String>(text$);
    map['color'] = Variable<int>(color);
    map['pinned'] = Variable<int>(pinned);
    return map;
  }

  MemosCompanion toCompanion(bool nullToAbsent) {
    return MemosCompanion(
      id: Value(id),
      date: Value(date),
      title: Value(title),
      text$: Value(text$),
      color: Value(color),
      pinned: Value(pinned),
    );
  }

  factory MemoRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MemoRow(
      id: serializer.fromJson<String>(json['id']),
      date: serializer.fromJson<int>(json['date']),
      title: serializer.fromJson<String>(json['title']),
      text$: serializer.fromJson<String>(json['text']),
      color: serializer.fromJson<int>(json['color']),
      pinned: serializer.fromJson<int>(json['pinned']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'date': serializer.toJson<int>(date),
      'title': serializer.toJson<String>(title),
      'text': serializer.toJson<String>(text$),
      'color': serializer.toJson<int>(color),
      'pinned': serializer.toJson<int>(pinned),
    };
  }

  MemoRow copyWith({
    String? id,
    int? date,
    String? title,
    String? text$,
    int? color,
    int? pinned,
  }) => MemoRow(
    id: id ?? this.id,
    date: date ?? this.date,
    title: title ?? this.title,
    text$: text$ ?? this.text$,
    color: color ?? this.color,
    pinned: pinned ?? this.pinned,
  );
  MemoRow copyWithCompanion(MemosCompanion data) {
    return MemoRow(
      id: data.id.present ? data.id.value : this.id,
      date: data.date.present ? data.date.value : this.date,
      title: data.title.present ? data.title.value : this.title,
      text$: data.text$.present ? data.text$.value : this.text$,
      color: data.color.present ? data.color.value : this.color,
      pinned: data.pinned.present ? data.pinned.value : this.pinned,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MemoRow(')
          ..write('id: $id, ')
          ..write('date: $date, ')
          ..write('title: $title, ')
          ..write('text\$: ${text$}, ')
          ..write('color: $color, ')
          ..write('pinned: $pinned')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, date, title, text$, color, pinned);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MemoRow &&
          other.id == this.id &&
          other.date == this.date &&
          other.title == this.title &&
          other.text$ == this.text$ &&
          other.color == this.color &&
          other.pinned == this.pinned);
}

class MemosCompanion extends UpdateCompanion<MemoRow> {
  final Value<String> id;
  final Value<int> date;
  final Value<String> title;
  final Value<String> text$;
  final Value<int> color;
  final Value<int> pinned;
  final Value<int> rowid;
  const MemosCompanion({
    this.id = const Value.absent(),
    this.date = const Value.absent(),
    this.title = const Value.absent(),
    this.text$ = const Value.absent(),
    this.color = const Value.absent(),
    this.pinned = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MemosCompanion.insert({
    required String id,
    required int date,
    required String title,
    required String text$,
    required int color,
    required int pinned,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       date = Value(date),
       title = Value(title),
       text$ = Value(text$),
       color = Value(color),
       pinned = Value(pinned);
  static Insertable<MemoRow> custom({
    Expression<String>? id,
    Expression<int>? date,
    Expression<String>? title,
    Expression<String>? text$,
    Expression<int>? color,
    Expression<int>? pinned,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (date != null) 'date': date,
      if (title != null) 'title': title,
      if (text$ != null) 'text': text$,
      if (color != null) 'color': color,
      if (pinned != null) 'pinned': pinned,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MemosCompanion copyWith({
    Value<String>? id,
    Value<int>? date,
    Value<String>? title,
    Value<String>? text$,
    Value<int>? color,
    Value<int>? pinned,
    Value<int>? rowid,
  }) {
    return MemosCompanion(
      id: id ?? this.id,
      date: date ?? this.date,
      title: title ?? this.title,
      text$: text$ ?? this.text$,
      color: color ?? this.color,
      pinned: pinned ?? this.pinned,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (date.present) {
      map['date'] = Variable<int>(date.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (text$.present) {
      map['text'] = Variable<String>(text$.value);
    }
    if (color.present) {
      map['color'] = Variable<int>(color.value);
    }
    if (pinned.present) {
      map['pinned'] = Variable<int>(pinned.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MemosCompanion(')
          ..write('id: $id, ')
          ..write('date: $date, ')
          ..write('title: $title, ')
          ..write('text\$: ${text$}, ')
          ..write('color: $color, ')
          ..write('pinned: $pinned, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class Trash extends Table with TableInfo<Trash, TrashRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  Trash(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _jsonMeta = const VerificationMeta('json');
  late final GeneratedColumn<String> json = GeneratedColumn<String>(
    'json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  late final GeneratedColumn<int> deletedAt = GeneratedColumn<int>(
    'deletedAt',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [id, json, deletedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'trash';
  @override
  VerificationContext validateIntegrity(
    Insertable<TrashRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('json')) {
      context.handle(
        _jsonMeta,
        json.isAcceptableOrUnknown(data['json']!, _jsonMeta),
      );
    } else if (isInserting) {
      context.missing(_jsonMeta);
    }
    if (data.containsKey('deletedAt')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deletedAt']!, _deletedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_deletedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  TrashRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TrashRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      json: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}json'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deletedAt'],
      )!,
    );
  }

  @override
  Trash createAlias(String alias) {
    return Trash(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(id)'];
  @override
  bool get dontWriteConstraints => true;
}

class TrashRow extends DataClass implements Insertable<TrashRow> {
  final String id;
  final String json;
  final int deletedAt;
  const TrashRow({
    required this.id,
    required this.json,
    required this.deletedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['json'] = Variable<String>(json);
    map['deletedAt'] = Variable<int>(deletedAt);
    return map;
  }

  TrashCompanion toCompanion(bool nullToAbsent) {
    return TrashCompanion(
      id: Value(id),
      json: Value(json),
      deletedAt: Value(deletedAt),
    );
  }

  factory TrashRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TrashRow(
      id: serializer.fromJson<String>(json['id']),
      json: serializer.fromJson<String>(json['json']),
      deletedAt: serializer.fromJson<int>(json['deletedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'json': serializer.toJson<String>(json),
      'deletedAt': serializer.toJson<int>(deletedAt),
    };
  }

  TrashRow copyWith({String? id, String? json, int? deletedAt}) => TrashRow(
    id: id ?? this.id,
    json: json ?? this.json,
    deletedAt: deletedAt ?? this.deletedAt,
  );
  TrashRow copyWithCompanion(TrashCompanion data) {
    return TrashRow(
      id: data.id.present ? data.id.value : this.id,
      json: data.json.present ? data.json.value : this.json,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TrashRow(')
          ..write('id: $id, ')
          ..write('json: $json, ')
          ..write('deletedAt: $deletedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, json, deletedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TrashRow &&
          other.id == this.id &&
          other.json == this.json &&
          other.deletedAt == this.deletedAt);
}

class TrashCompanion extends UpdateCompanion<TrashRow> {
  final Value<String> id;
  final Value<String> json;
  final Value<int> deletedAt;
  final Value<int> rowid;
  const TrashCompanion({
    this.id = const Value.absent(),
    this.json = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  TrashCompanion.insert({
    required String id,
    required String json,
    required int deletedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       json = Value(json),
       deletedAt = Value(deletedAt);
  static Insertable<TrashRow> custom({
    Expression<String>? id,
    Expression<String>? json,
    Expression<int>? deletedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (json != null) 'json': json,
      if (deletedAt != null) 'deletedAt': deletedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  TrashCompanion copyWith({
    Value<String>? id,
    Value<String>? json,
    Value<int>? deletedAt,
    Value<int>? rowid,
  }) {
    return TrashCompanion(
      id: id ?? this.id,
      json: json ?? this.json,
      deletedAt: deletedAt ?? this.deletedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (json.present) {
      map['json'] = Variable<String>(json.value);
    }
    if (deletedAt.present) {
      map['deletedAt'] = Variable<int>(deletedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TrashCompanion(')
          ..write('id: $id, ')
          ..write('json: $json, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class RestoreReceipt extends Table
    with TableInfo<RestoreReceipt, RestoreReceiptRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  RestoreReceipt(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _operationIdMeta = const VerificationMeta(
    'operationId',
  );
  late final GeneratedColumn<String> operationId = GeneratedColumn<String>(
    'operationId',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _candidateFingerprintMeta =
      const VerificationMeta('candidateFingerprint');
  late final GeneratedColumn<String> candidateFingerprint =
      GeneratedColumn<String>(
        'candidateFingerprint',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
        $customConstraints: 'NOT NULL',
      );
  @override
  List<GeneratedColumn> get $columns => [id, operationId, candidateFingerprint];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'restore_receipt';
  @override
  VerificationContext validateIntegrity(
    Insertable<RestoreReceiptRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('operationId')) {
      context.handle(
        _operationIdMeta,
        operationId.isAcceptableOrUnknown(
          data['operationId']!,
          _operationIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_operationIdMeta);
    }
    if (data.containsKey('candidateFingerprint')) {
      context.handle(
        _candidateFingerprintMeta,
        candidateFingerprint.isAcceptableOrUnknown(
          data['candidateFingerprint']!,
          _candidateFingerprintMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_candidateFingerprintMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  RestoreReceiptRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return RestoreReceiptRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      operationId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}operationId'],
      )!,
      candidateFingerprint: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}candidateFingerprint'],
      )!,
    );
  }

  @override
  RestoreReceipt createAlias(String alias) {
    return RestoreReceipt(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(id)'];
  @override
  bool get dontWriteConstraints => true;
}

class RestoreReceiptRow extends DataClass
    implements Insertable<RestoreReceiptRow> {
  final int id;
  final String operationId;
  final String candidateFingerprint;
  const RestoreReceiptRow({
    required this.id,
    required this.operationId,
    required this.candidateFingerprint,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['operationId'] = Variable<String>(operationId);
    map['candidateFingerprint'] = Variable<String>(candidateFingerprint);
    return map;
  }

  RestoreReceiptCompanion toCompanion(bool nullToAbsent) {
    return RestoreReceiptCompanion(
      id: Value(id),
      operationId: Value(operationId),
      candidateFingerprint: Value(candidateFingerprint),
    );
  }

  factory RestoreReceiptRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return RestoreReceiptRow(
      id: serializer.fromJson<int>(json['id']),
      operationId: serializer.fromJson<String>(json['operationId']),
      candidateFingerprint: serializer.fromJson<String>(
        json['candidateFingerprint'],
      ),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'operationId': serializer.toJson<String>(operationId),
      'candidateFingerprint': serializer.toJson<String>(candidateFingerprint),
    };
  }

  RestoreReceiptRow copyWith({
    int? id,
    String? operationId,
    String? candidateFingerprint,
  }) => RestoreReceiptRow(
    id: id ?? this.id,
    operationId: operationId ?? this.operationId,
    candidateFingerprint: candidateFingerprint ?? this.candidateFingerprint,
  );
  RestoreReceiptRow copyWithCompanion(RestoreReceiptCompanion data) {
    return RestoreReceiptRow(
      id: data.id.present ? data.id.value : this.id,
      operationId: data.operationId.present
          ? data.operationId.value
          : this.operationId,
      candidateFingerprint: data.candidateFingerprint.present
          ? data.candidateFingerprint.value
          : this.candidateFingerprint,
    );
  }

  @override
  String toString() {
    return (StringBuffer('RestoreReceiptRow(')
          ..write('id: $id, ')
          ..write('operationId: $operationId, ')
          ..write('candidateFingerprint: $candidateFingerprint')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, operationId, candidateFingerprint);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is RestoreReceiptRow &&
          other.id == this.id &&
          other.operationId == this.operationId &&
          other.candidateFingerprint == this.candidateFingerprint);
}

class RestoreReceiptCompanion extends UpdateCompanion<RestoreReceiptRow> {
  final Value<int> id;
  final Value<String> operationId;
  final Value<String> candidateFingerprint;
  const RestoreReceiptCompanion({
    this.id = const Value.absent(),
    this.operationId = const Value.absent(),
    this.candidateFingerprint = const Value.absent(),
  });
  RestoreReceiptCompanion.insert({
    this.id = const Value.absent(),
    required String operationId,
    required String candidateFingerprint,
  }) : operationId = Value(operationId),
       candidateFingerprint = Value(candidateFingerprint);
  static Insertable<RestoreReceiptRow> custom({
    Expression<int>? id,
    Expression<String>? operationId,
    Expression<String>? candidateFingerprint,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (operationId != null) 'operationId': operationId,
      if (candidateFingerprint != null)
        'candidateFingerprint': candidateFingerprint,
    });
  }

  RestoreReceiptCompanion copyWith({
    Value<int>? id,
    Value<String>? operationId,
    Value<String>? candidateFingerprint,
  }) {
    return RestoreReceiptCompanion(
      id: id ?? this.id,
      operationId: operationId ?? this.operationId,
      candidateFingerprint: candidateFingerprint ?? this.candidateFingerprint,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (operationId.present) {
      map['operationId'] = Variable<String>(operationId.value);
    }
    if (candidateFingerprint.present) {
      map['candidateFingerprint'] = Variable<String>(
        candidateFingerprint.value,
      );
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RestoreReceiptCompanion(')
          ..write('id: $id, ')
          ..write('operationId: $operationId, ')
          ..write('candidateFingerprint: $candidateFingerprint')
          ..write(')'))
        .toString();
  }
}

class SavedSearches extends Table
    with TableInfo<SavedSearches, SavedSearchRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  SavedSearches(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _queryJsonMeta = const VerificationMeta(
    'queryJson',
  );
  late final GeneratedColumn<String> queryJson = GeneratedColumn<String>(
    'queryJson',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'createdAt',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updatedAt',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    queryJson,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'saved_searches';
  @override
  VerificationContext validateIntegrity(
    Insertable<SavedSearchRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('queryJson')) {
      context.handle(
        _queryJsonMeta,
        queryJson.isAcceptableOrUnknown(data['queryJson']!, _queryJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_queryJsonMeta);
    }
    if (data.containsKey('createdAt')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['createdAt']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updatedAt')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updatedAt']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SavedSearchRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SavedSearchRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      queryJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}queryJson'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}createdAt'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updatedAt'],
      )!,
    );
  }

  @override
  SavedSearches createAlias(String alias) {
    return SavedSearches(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(id)'];
  @override
  bool get dontWriteConstraints => true;
}

class SavedSearchRow extends DataClass implements Insertable<SavedSearchRow> {
  final String id;
  final String name;
  final String queryJson;
  final int createdAt;
  final int updatedAt;
  const SavedSearchRow({
    required this.id,
    required this.name,
    required this.queryJson,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name'] = Variable<String>(name);
    map['queryJson'] = Variable<String>(queryJson);
    map['createdAt'] = Variable<int>(createdAt);
    map['updatedAt'] = Variable<int>(updatedAt);
    return map;
  }

  SavedSearchesCompanion toCompanion(bool nullToAbsent) {
    return SavedSearchesCompanion(
      id: Value(id),
      name: Value(name),
      queryJson: Value(queryJson),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory SavedSearchRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SavedSearchRow(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      queryJson: serializer.fromJson<String>(json['queryJson']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String>(name),
      'queryJson': serializer.toJson<String>(queryJson),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  SavedSearchRow copyWith({
    String? id,
    String? name,
    String? queryJson,
    int? createdAt,
    int? updatedAt,
  }) => SavedSearchRow(
    id: id ?? this.id,
    name: name ?? this.name,
    queryJson: queryJson ?? this.queryJson,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  SavedSearchRow copyWithCompanion(SavedSearchesCompanion data) {
    return SavedSearchRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      queryJson: data.queryJson.present ? data.queryJson.value : this.queryJson,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SavedSearchRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('queryJson: $queryJson, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, name, queryJson, createdAt, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SavedSearchRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.queryJson == this.queryJson &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class SavedSearchesCompanion extends UpdateCompanion<SavedSearchRow> {
  final Value<String> id;
  final Value<String> name;
  final Value<String> queryJson;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const SavedSearchesCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.queryJson = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SavedSearchesCompanion.insert({
    required String id,
    required String name,
    required String queryJson,
    required int createdAt,
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name),
       queryJson = Value(queryJson),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<SavedSearchRow> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<String>? queryJson,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (queryJson != null) 'queryJson': queryJson,
      if (createdAt != null) 'createdAt': createdAt,
      if (updatedAt != null) 'updatedAt': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SavedSearchesCompanion copyWith({
    Value<String>? id,
    Value<String>? name,
    Value<String>? queryJson,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return SavedSearchesCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      queryJson: queryJson ?? this.queryJson,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (queryJson.present) {
      map['queryJson'] = Variable<String>(queryJson.value);
    }
    if (createdAt.present) {
      map['createdAt'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updatedAt'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SavedSearchesCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('queryJson: $queryJson, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class Goals extends Table with TableInfo<Goals, GoalRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  Goals(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _currencyMeta = const VerificationMeta(
    'currency',
  );
  late final GeneratedColumn<String> currency = GeneratedColumn<String>(
    'currency',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _targetMinorMeta = const VerificationMeta(
    'targetMinor',
  );
  late final GeneratedColumn<int> targetMinor = GeneratedColumn<int>(
    'targetMinor',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _dueDateMeta = const VerificationMeta(
    'dueDate',
  );
  late final GeneratedColumn<String> dueDate = GeneratedColumn<String>(
    'dueDate',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _nextContributionDateMeta =
      const VerificationMeta('nextContributionDate');
  late final GeneratedColumn<String> nextContributionDate =
      GeneratedColumn<String>(
        'nextContributionDate',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
        $customConstraints: 'NOT NULL',
      );
  static const VerificationMeta _archivedMeta = const VerificationMeta(
    'archived',
  );
  late final GeneratedColumn<int> archived = GeneratedColumn<int>(
    'archived',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _cycleMeta = const VerificationMeta('cycle');
  late final GeneratedColumn<int> cycle = GeneratedColumn<int>(
    'cycle',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _revisionMeta = const VerificationMeta(
    'revision',
  );
  late final GeneratedColumn<int> revision = GeneratedColumn<int>(
    'revision',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'createdAt',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updatedAt',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    kind,
    currency,
    targetMinor,
    dueDate,
    nextContributionDate,
    archived,
    cycle,
    revision,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'goals';
  @override
  VerificationContext validateIntegrity(
    Insertable<GoalRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('currency')) {
      context.handle(
        _currencyMeta,
        currency.isAcceptableOrUnknown(data['currency']!, _currencyMeta),
      );
    } else if (isInserting) {
      context.missing(_currencyMeta);
    }
    if (data.containsKey('targetMinor')) {
      context.handle(
        _targetMinorMeta,
        targetMinor.isAcceptableOrUnknown(
          data['targetMinor']!,
          _targetMinorMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_targetMinorMeta);
    }
    if (data.containsKey('dueDate')) {
      context.handle(
        _dueDateMeta,
        dueDate.isAcceptableOrUnknown(data['dueDate']!, _dueDateMeta),
      );
    }
    if (data.containsKey('nextContributionDate')) {
      context.handle(
        _nextContributionDateMeta,
        nextContributionDate.isAcceptableOrUnknown(
          data['nextContributionDate']!,
          _nextContributionDateMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_nextContributionDateMeta);
    }
    if (data.containsKey('archived')) {
      context.handle(
        _archivedMeta,
        archived.isAcceptableOrUnknown(data['archived']!, _archivedMeta),
      );
    } else if (isInserting) {
      context.missing(_archivedMeta);
    }
    if (data.containsKey('cycle')) {
      context.handle(
        _cycleMeta,
        cycle.isAcceptableOrUnknown(data['cycle']!, _cycleMeta),
      );
    } else if (isInserting) {
      context.missing(_cycleMeta);
    }
    if (data.containsKey('revision')) {
      context.handle(
        _revisionMeta,
        revision.isAcceptableOrUnknown(data['revision']!, _revisionMeta),
      );
    } else if (isInserting) {
      context.missing(_revisionMeta);
    }
    if (data.containsKey('createdAt')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['createdAt']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updatedAt')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updatedAt']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  GoalRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return GoalRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      currency: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}currency'],
      )!,
      targetMinor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}targetMinor'],
      )!,
      dueDate: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}dueDate'],
      ),
      nextContributionDate: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}nextContributionDate'],
      )!,
      archived: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}archived'],
      )!,
      cycle: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}cycle'],
      )!,
      revision: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}revision'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}createdAt'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updatedAt'],
      )!,
    );
  }

  @override
  Goals createAlias(String alias) {
    return Goals(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(id)'];
  @override
  bool get dontWriteConstraints => true;
}

class GoalRow extends DataClass implements Insertable<GoalRow> {
  final String id;
  final String name;
  final String kind;
  final String currency;
  final int targetMinor;
  final String? dueDate;
  final String nextContributionDate;
  final int archived;
  final int cycle;
  final int revision;
  final int createdAt;
  final int updatedAt;
  const GoalRow({
    required this.id,
    required this.name,
    required this.kind,
    required this.currency,
    required this.targetMinor,
    this.dueDate,
    required this.nextContributionDate,
    required this.archived,
    required this.cycle,
    required this.revision,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name'] = Variable<String>(name);
    map['kind'] = Variable<String>(kind);
    map['currency'] = Variable<String>(currency);
    map['targetMinor'] = Variable<int>(targetMinor);
    if (!nullToAbsent || dueDate != null) {
      map['dueDate'] = Variable<String>(dueDate);
    }
    map['nextContributionDate'] = Variable<String>(nextContributionDate);
    map['archived'] = Variable<int>(archived);
    map['cycle'] = Variable<int>(cycle);
    map['revision'] = Variable<int>(revision);
    map['createdAt'] = Variable<int>(createdAt);
    map['updatedAt'] = Variable<int>(updatedAt);
    return map;
  }

  GoalsCompanion toCompanion(bool nullToAbsent) {
    return GoalsCompanion(
      id: Value(id),
      name: Value(name),
      kind: Value(kind),
      currency: Value(currency),
      targetMinor: Value(targetMinor),
      dueDate: dueDate == null && nullToAbsent
          ? const Value.absent()
          : Value(dueDate),
      nextContributionDate: Value(nextContributionDate),
      archived: Value(archived),
      cycle: Value(cycle),
      revision: Value(revision),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory GoalRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return GoalRow(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      kind: serializer.fromJson<String>(json['kind']),
      currency: serializer.fromJson<String>(json['currency']),
      targetMinor: serializer.fromJson<int>(json['targetMinor']),
      dueDate: serializer.fromJson<String?>(json['dueDate']),
      nextContributionDate: serializer.fromJson<String>(
        json['nextContributionDate'],
      ),
      archived: serializer.fromJson<int>(json['archived']),
      cycle: serializer.fromJson<int>(json['cycle']),
      revision: serializer.fromJson<int>(json['revision']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String>(name),
      'kind': serializer.toJson<String>(kind),
      'currency': serializer.toJson<String>(currency),
      'targetMinor': serializer.toJson<int>(targetMinor),
      'dueDate': serializer.toJson<String?>(dueDate),
      'nextContributionDate': serializer.toJson<String>(nextContributionDate),
      'archived': serializer.toJson<int>(archived),
      'cycle': serializer.toJson<int>(cycle),
      'revision': serializer.toJson<int>(revision),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  GoalRow copyWith({
    String? id,
    String? name,
    String? kind,
    String? currency,
    int? targetMinor,
    Value<String?> dueDate = const Value.absent(),
    String? nextContributionDate,
    int? archived,
    int? cycle,
    int? revision,
    int? createdAt,
    int? updatedAt,
  }) => GoalRow(
    id: id ?? this.id,
    name: name ?? this.name,
    kind: kind ?? this.kind,
    currency: currency ?? this.currency,
    targetMinor: targetMinor ?? this.targetMinor,
    dueDate: dueDate.present ? dueDate.value : this.dueDate,
    nextContributionDate: nextContributionDate ?? this.nextContributionDate,
    archived: archived ?? this.archived,
    cycle: cycle ?? this.cycle,
    revision: revision ?? this.revision,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  GoalRow copyWithCompanion(GoalsCompanion data) {
    return GoalRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      kind: data.kind.present ? data.kind.value : this.kind,
      currency: data.currency.present ? data.currency.value : this.currency,
      targetMinor: data.targetMinor.present
          ? data.targetMinor.value
          : this.targetMinor,
      dueDate: data.dueDate.present ? data.dueDate.value : this.dueDate,
      nextContributionDate: data.nextContributionDate.present
          ? data.nextContributionDate.value
          : this.nextContributionDate,
      archived: data.archived.present ? data.archived.value : this.archived,
      cycle: data.cycle.present ? data.cycle.value : this.cycle,
      revision: data.revision.present ? data.revision.value : this.revision,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('GoalRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('kind: $kind, ')
          ..write('currency: $currency, ')
          ..write('targetMinor: $targetMinor, ')
          ..write('dueDate: $dueDate, ')
          ..write('nextContributionDate: $nextContributionDate, ')
          ..write('archived: $archived, ')
          ..write('cycle: $cycle, ')
          ..write('revision: $revision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    kind,
    currency,
    targetMinor,
    dueDate,
    nextContributionDate,
    archived,
    cycle,
    revision,
    createdAt,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is GoalRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.kind == this.kind &&
          other.currency == this.currency &&
          other.targetMinor == this.targetMinor &&
          other.dueDate == this.dueDate &&
          other.nextContributionDate == this.nextContributionDate &&
          other.archived == this.archived &&
          other.cycle == this.cycle &&
          other.revision == this.revision &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class GoalsCompanion extends UpdateCompanion<GoalRow> {
  final Value<String> id;
  final Value<String> name;
  final Value<String> kind;
  final Value<String> currency;
  final Value<int> targetMinor;
  final Value<String?> dueDate;
  final Value<String> nextContributionDate;
  final Value<int> archived;
  final Value<int> cycle;
  final Value<int> revision;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const GoalsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.kind = const Value.absent(),
    this.currency = const Value.absent(),
    this.targetMinor = const Value.absent(),
    this.dueDate = const Value.absent(),
    this.nextContributionDate = const Value.absent(),
    this.archived = const Value.absent(),
    this.cycle = const Value.absent(),
    this.revision = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  GoalsCompanion.insert({
    required String id,
    required String name,
    required String kind,
    required String currency,
    required int targetMinor,
    this.dueDate = const Value.absent(),
    required String nextContributionDate,
    required int archived,
    required int cycle,
    required int revision,
    required int createdAt,
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name),
       kind = Value(kind),
       currency = Value(currency),
       targetMinor = Value(targetMinor),
       nextContributionDate = Value(nextContributionDate),
       archived = Value(archived),
       cycle = Value(cycle),
       revision = Value(revision),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<GoalRow> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<String>? kind,
    Expression<String>? currency,
    Expression<int>? targetMinor,
    Expression<String>? dueDate,
    Expression<String>? nextContributionDate,
    Expression<int>? archived,
    Expression<int>? cycle,
    Expression<int>? revision,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (kind != null) 'kind': kind,
      if (currency != null) 'currency': currency,
      if (targetMinor != null) 'targetMinor': targetMinor,
      if (dueDate != null) 'dueDate': dueDate,
      if (nextContributionDate != null)
        'nextContributionDate': nextContributionDate,
      if (archived != null) 'archived': archived,
      if (cycle != null) 'cycle': cycle,
      if (revision != null) 'revision': revision,
      if (createdAt != null) 'createdAt': createdAt,
      if (updatedAt != null) 'updatedAt': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  GoalsCompanion copyWith({
    Value<String>? id,
    Value<String>? name,
    Value<String>? kind,
    Value<String>? currency,
    Value<int>? targetMinor,
    Value<String?>? dueDate,
    Value<String>? nextContributionDate,
    Value<int>? archived,
    Value<int>? cycle,
    Value<int>? revision,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return GoalsCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      kind: kind ?? this.kind,
      currency: currency ?? this.currency,
      targetMinor: targetMinor ?? this.targetMinor,
      dueDate: dueDate ?? this.dueDate,
      nextContributionDate: nextContributionDate ?? this.nextContributionDate,
      archived: archived ?? this.archived,
      cycle: cycle ?? this.cycle,
      revision: revision ?? this.revision,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (currency.present) {
      map['currency'] = Variable<String>(currency.value);
    }
    if (targetMinor.present) {
      map['targetMinor'] = Variable<int>(targetMinor.value);
    }
    if (dueDate.present) {
      map['dueDate'] = Variable<String>(dueDate.value);
    }
    if (nextContributionDate.present) {
      map['nextContributionDate'] = Variable<String>(
        nextContributionDate.value,
      );
    }
    if (archived.present) {
      map['archived'] = Variable<int>(archived.value);
    }
    if (cycle.present) {
      map['cycle'] = Variable<int>(cycle.value);
    }
    if (revision.present) {
      map['revision'] = Variable<int>(revision.value);
    }
    if (createdAt.present) {
      map['createdAt'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updatedAt'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('GoalsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('kind: $kind, ')
          ..write('currency: $currency, ')
          ..write('targetMinor: $targetMinor, ')
          ..write('dueDate: $dueDate, ')
          ..write('nextContributionDate: $nextContributionDate, ')
          ..write('archived: $archived, ')
          ..write('cycle: $cycle, ')
          ..write('revision: $revision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class GoalAllocations extends Table
    with TableInfo<GoalAllocations, GoalAllocationRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  GoalAllocations(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _goalIdMeta = const VerificationMeta('goalId');
  late final GeneratedColumn<String> goalId = GeneratedColumn<String>(
    'goalId',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'accountId',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _amountMinorMeta = const VerificationMeta(
    'amountMinor',
  );
  late final GeneratedColumn<int> amountMinor = GeneratedColumn<int>(
    'amountMinor',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [goalId, accountId, amountMinor];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'goal_allocations';
  @override
  VerificationContext validateIntegrity(
    Insertable<GoalAllocationRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('goalId')) {
      context.handle(
        _goalIdMeta,
        goalId.isAcceptableOrUnknown(data['goalId']!, _goalIdMeta),
      );
    } else if (isInserting) {
      context.missing(_goalIdMeta);
    }
    if (data.containsKey('accountId')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['accountId']!, _accountIdMeta),
      );
    } else if (isInserting) {
      context.missing(_accountIdMeta);
    }
    if (data.containsKey('amountMinor')) {
      context.handle(
        _amountMinorMeta,
        amountMinor.isAcceptableOrUnknown(
          data['amountMinor']!,
          _amountMinorMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_amountMinorMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {goalId, accountId};
  @override
  GoalAllocationRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return GoalAllocationRow(
      goalId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}goalId'],
      )!,
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}accountId'],
      )!,
      amountMinor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}amountMinor'],
      )!,
    );
  }

  @override
  GoalAllocations createAlias(String alias) {
    return GoalAllocations(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const [
    'PRIMARY KEY(goalId, accountId)',
  ];
  @override
  bool get dontWriteConstraints => true;
}

class GoalAllocationRow extends DataClass
    implements Insertable<GoalAllocationRow> {
  final String goalId;
  final String accountId;
  final int amountMinor;
  const GoalAllocationRow({
    required this.goalId,
    required this.accountId,
    required this.amountMinor,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['goalId'] = Variable<String>(goalId);
    map['accountId'] = Variable<String>(accountId);
    map['amountMinor'] = Variable<int>(amountMinor);
    return map;
  }

  GoalAllocationsCompanion toCompanion(bool nullToAbsent) {
    return GoalAllocationsCompanion(
      goalId: Value(goalId),
      accountId: Value(accountId),
      amountMinor: Value(amountMinor),
    );
  }

  factory GoalAllocationRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return GoalAllocationRow(
      goalId: serializer.fromJson<String>(json['goalId']),
      accountId: serializer.fromJson<String>(json['accountId']),
      amountMinor: serializer.fromJson<int>(json['amountMinor']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'goalId': serializer.toJson<String>(goalId),
      'accountId': serializer.toJson<String>(accountId),
      'amountMinor': serializer.toJson<int>(amountMinor),
    };
  }

  GoalAllocationRow copyWith({
    String? goalId,
    String? accountId,
    int? amountMinor,
  }) => GoalAllocationRow(
    goalId: goalId ?? this.goalId,
    accountId: accountId ?? this.accountId,
    amountMinor: amountMinor ?? this.amountMinor,
  );
  GoalAllocationRow copyWithCompanion(GoalAllocationsCompanion data) {
    return GoalAllocationRow(
      goalId: data.goalId.present ? data.goalId.value : this.goalId,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      amountMinor: data.amountMinor.present
          ? data.amountMinor.value
          : this.amountMinor,
    );
  }

  @override
  String toString() {
    return (StringBuffer('GoalAllocationRow(')
          ..write('goalId: $goalId, ')
          ..write('accountId: $accountId, ')
          ..write('amountMinor: $amountMinor')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(goalId, accountId, amountMinor);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is GoalAllocationRow &&
          other.goalId == this.goalId &&
          other.accountId == this.accountId &&
          other.amountMinor == this.amountMinor);
}

class GoalAllocationsCompanion extends UpdateCompanion<GoalAllocationRow> {
  final Value<String> goalId;
  final Value<String> accountId;
  final Value<int> amountMinor;
  final Value<int> rowid;
  const GoalAllocationsCompanion({
    this.goalId = const Value.absent(),
    this.accountId = const Value.absent(),
    this.amountMinor = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  GoalAllocationsCompanion.insert({
    required String goalId,
    required String accountId,
    required int amountMinor,
    this.rowid = const Value.absent(),
  }) : goalId = Value(goalId),
       accountId = Value(accountId),
       amountMinor = Value(amountMinor);
  static Insertable<GoalAllocationRow> custom({
    Expression<String>? goalId,
    Expression<String>? accountId,
    Expression<int>? amountMinor,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (goalId != null) 'goalId': goalId,
      if (accountId != null) 'accountId': accountId,
      if (amountMinor != null) 'amountMinor': amountMinor,
      if (rowid != null) 'rowid': rowid,
    });
  }

  GoalAllocationsCompanion copyWith({
    Value<String>? goalId,
    Value<String>? accountId,
    Value<int>? amountMinor,
    Value<int>? rowid,
  }) {
    return GoalAllocationsCompanion(
      goalId: goalId ?? this.goalId,
      accountId: accountId ?? this.accountId,
      amountMinor: amountMinor ?? this.amountMinor,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (goalId.present) {
      map['goalId'] = Variable<String>(goalId.value);
    }
    if (accountId.present) {
      map['accountId'] = Variable<String>(accountId.value);
    }
    if (amountMinor.present) {
      map['amountMinor'] = Variable<int>(amountMinor.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('GoalAllocationsCompanion(')
          ..write('goalId: $goalId, ')
          ..write('accountId: $accountId, ')
          ..write('amountMinor: $amountMinor, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class GoalEvents extends Table with TableInfo<GoalEvents, GoalEventRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  GoalEvents(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _goalIdMeta = const VerificationMeta('goalId');
  late final GeneratedColumn<String> goalId = GeneratedColumn<String>(
    'goalId',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'accountId',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _cycleMeta = const VerificationMeta('cycle');
  late final GeneratedColumn<int> cycle = GeneratedColumn<int>(
    'cycle',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _deltaMinorMeta = const VerificationMeta(
    'deltaMinor',
  );
  late final GeneratedColumn<int> deltaMinor = GeneratedColumn<int>(
    'deltaMinor',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _timestampMeta = const VerificationMeta(
    'timestamp',
  );
  late final GeneratedColumn<int> timestamp = GeneratedColumn<int>(
    'timestamp',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _snapshotJsonMeta = const VerificationMeta(
    'snapshotJson',
  );
  late final GeneratedColumn<String> snapshotJson = GeneratedColumn<String>(
    'snapshotJson',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    goalId,
    accountId,
    cycle,
    kind,
    deltaMinor,
    timestamp,
    snapshotJson,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'goal_events';
  @override
  VerificationContext validateIntegrity(
    Insertable<GoalEventRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('goalId')) {
      context.handle(
        _goalIdMeta,
        goalId.isAcceptableOrUnknown(data['goalId']!, _goalIdMeta),
      );
    } else if (isInserting) {
      context.missing(_goalIdMeta);
    }
    if (data.containsKey('accountId')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['accountId']!, _accountIdMeta),
      );
    }
    if (data.containsKey('cycle')) {
      context.handle(
        _cycleMeta,
        cycle.isAcceptableOrUnknown(data['cycle']!, _cycleMeta),
      );
    } else if (isInserting) {
      context.missing(_cycleMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('deltaMinor')) {
      context.handle(
        _deltaMinorMeta,
        deltaMinor.isAcceptableOrUnknown(data['deltaMinor']!, _deltaMinorMeta),
      );
    } else if (isInserting) {
      context.missing(_deltaMinorMeta);
    }
    if (data.containsKey('timestamp')) {
      context.handle(
        _timestampMeta,
        timestamp.isAcceptableOrUnknown(data['timestamp']!, _timestampMeta),
      );
    } else if (isInserting) {
      context.missing(_timestampMeta);
    }
    if (data.containsKey('snapshotJson')) {
      context.handle(
        _snapshotJsonMeta,
        snapshotJson.isAcceptableOrUnknown(
          data['snapshotJson']!,
          _snapshotJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_snapshotJsonMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  GoalEventRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return GoalEventRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      goalId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}goalId'],
      )!,
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}accountId'],
      ),
      cycle: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}cycle'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      deltaMinor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deltaMinor'],
      )!,
      timestamp: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}timestamp'],
      )!,
      snapshotJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}snapshotJson'],
      )!,
    );
  }

  @override
  GoalEvents createAlias(String alias) {
    return GoalEvents(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(id)'];
  @override
  bool get dontWriteConstraints => true;
}

class GoalEventRow extends DataClass implements Insertable<GoalEventRow> {
  final String id;
  final String goalId;
  final String? accountId;
  final int cycle;
  final String kind;
  final int deltaMinor;
  final int timestamp;
  final String snapshotJson;
  const GoalEventRow({
    required this.id,
    required this.goalId,
    this.accountId,
    required this.cycle,
    required this.kind,
    required this.deltaMinor,
    required this.timestamp,
    required this.snapshotJson,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['goalId'] = Variable<String>(goalId);
    if (!nullToAbsent || accountId != null) {
      map['accountId'] = Variable<String>(accountId);
    }
    map['cycle'] = Variable<int>(cycle);
    map['kind'] = Variable<String>(kind);
    map['deltaMinor'] = Variable<int>(deltaMinor);
    map['timestamp'] = Variable<int>(timestamp);
    map['snapshotJson'] = Variable<String>(snapshotJson);
    return map;
  }

  GoalEventsCompanion toCompanion(bool nullToAbsent) {
    return GoalEventsCompanion(
      id: Value(id),
      goalId: Value(goalId),
      accountId: accountId == null && nullToAbsent
          ? const Value.absent()
          : Value(accountId),
      cycle: Value(cycle),
      kind: Value(kind),
      deltaMinor: Value(deltaMinor),
      timestamp: Value(timestamp),
      snapshotJson: Value(snapshotJson),
    );
  }

  factory GoalEventRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return GoalEventRow(
      id: serializer.fromJson<String>(json['id']),
      goalId: serializer.fromJson<String>(json['goalId']),
      accountId: serializer.fromJson<String?>(json['accountId']),
      cycle: serializer.fromJson<int>(json['cycle']),
      kind: serializer.fromJson<String>(json['kind']),
      deltaMinor: serializer.fromJson<int>(json['deltaMinor']),
      timestamp: serializer.fromJson<int>(json['timestamp']),
      snapshotJson: serializer.fromJson<String>(json['snapshotJson']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'goalId': serializer.toJson<String>(goalId),
      'accountId': serializer.toJson<String?>(accountId),
      'cycle': serializer.toJson<int>(cycle),
      'kind': serializer.toJson<String>(kind),
      'deltaMinor': serializer.toJson<int>(deltaMinor),
      'timestamp': serializer.toJson<int>(timestamp),
      'snapshotJson': serializer.toJson<String>(snapshotJson),
    };
  }

  GoalEventRow copyWith({
    String? id,
    String? goalId,
    Value<String?> accountId = const Value.absent(),
    int? cycle,
    String? kind,
    int? deltaMinor,
    int? timestamp,
    String? snapshotJson,
  }) => GoalEventRow(
    id: id ?? this.id,
    goalId: goalId ?? this.goalId,
    accountId: accountId.present ? accountId.value : this.accountId,
    cycle: cycle ?? this.cycle,
    kind: kind ?? this.kind,
    deltaMinor: deltaMinor ?? this.deltaMinor,
    timestamp: timestamp ?? this.timestamp,
    snapshotJson: snapshotJson ?? this.snapshotJson,
  );
  GoalEventRow copyWithCompanion(GoalEventsCompanion data) {
    return GoalEventRow(
      id: data.id.present ? data.id.value : this.id,
      goalId: data.goalId.present ? data.goalId.value : this.goalId,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      cycle: data.cycle.present ? data.cycle.value : this.cycle,
      kind: data.kind.present ? data.kind.value : this.kind,
      deltaMinor: data.deltaMinor.present
          ? data.deltaMinor.value
          : this.deltaMinor,
      timestamp: data.timestamp.present ? data.timestamp.value : this.timestamp,
      snapshotJson: data.snapshotJson.present
          ? data.snapshotJson.value
          : this.snapshotJson,
    );
  }

  @override
  String toString() {
    return (StringBuffer('GoalEventRow(')
          ..write('id: $id, ')
          ..write('goalId: $goalId, ')
          ..write('accountId: $accountId, ')
          ..write('cycle: $cycle, ')
          ..write('kind: $kind, ')
          ..write('deltaMinor: $deltaMinor, ')
          ..write('timestamp: $timestamp, ')
          ..write('snapshotJson: $snapshotJson')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    goalId,
    accountId,
    cycle,
    kind,
    deltaMinor,
    timestamp,
    snapshotJson,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is GoalEventRow &&
          other.id == this.id &&
          other.goalId == this.goalId &&
          other.accountId == this.accountId &&
          other.cycle == this.cycle &&
          other.kind == this.kind &&
          other.deltaMinor == this.deltaMinor &&
          other.timestamp == this.timestamp &&
          other.snapshotJson == this.snapshotJson);
}

class GoalEventsCompanion extends UpdateCompanion<GoalEventRow> {
  final Value<String> id;
  final Value<String> goalId;
  final Value<String?> accountId;
  final Value<int> cycle;
  final Value<String> kind;
  final Value<int> deltaMinor;
  final Value<int> timestamp;
  final Value<String> snapshotJson;
  final Value<int> rowid;
  const GoalEventsCompanion({
    this.id = const Value.absent(),
    this.goalId = const Value.absent(),
    this.accountId = const Value.absent(),
    this.cycle = const Value.absent(),
    this.kind = const Value.absent(),
    this.deltaMinor = const Value.absent(),
    this.timestamp = const Value.absent(),
    this.snapshotJson = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  GoalEventsCompanion.insert({
    required String id,
    required String goalId,
    this.accountId = const Value.absent(),
    required int cycle,
    required String kind,
    required int deltaMinor,
    required int timestamp,
    required String snapshotJson,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       goalId = Value(goalId),
       cycle = Value(cycle),
       kind = Value(kind),
       deltaMinor = Value(deltaMinor),
       timestamp = Value(timestamp),
       snapshotJson = Value(snapshotJson);
  static Insertable<GoalEventRow> custom({
    Expression<String>? id,
    Expression<String>? goalId,
    Expression<String>? accountId,
    Expression<int>? cycle,
    Expression<String>? kind,
    Expression<int>? deltaMinor,
    Expression<int>? timestamp,
    Expression<String>? snapshotJson,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (goalId != null) 'goalId': goalId,
      if (accountId != null) 'accountId': accountId,
      if (cycle != null) 'cycle': cycle,
      if (kind != null) 'kind': kind,
      if (deltaMinor != null) 'deltaMinor': deltaMinor,
      if (timestamp != null) 'timestamp': timestamp,
      if (snapshotJson != null) 'snapshotJson': snapshotJson,
      if (rowid != null) 'rowid': rowid,
    });
  }

  GoalEventsCompanion copyWith({
    Value<String>? id,
    Value<String>? goalId,
    Value<String?>? accountId,
    Value<int>? cycle,
    Value<String>? kind,
    Value<int>? deltaMinor,
    Value<int>? timestamp,
    Value<String>? snapshotJson,
    Value<int>? rowid,
  }) {
    return GoalEventsCompanion(
      id: id ?? this.id,
      goalId: goalId ?? this.goalId,
      accountId: accountId ?? this.accountId,
      cycle: cycle ?? this.cycle,
      kind: kind ?? this.kind,
      deltaMinor: deltaMinor ?? this.deltaMinor,
      timestamp: timestamp ?? this.timestamp,
      snapshotJson: snapshotJson ?? this.snapshotJson,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (goalId.present) {
      map['goalId'] = Variable<String>(goalId.value);
    }
    if (accountId.present) {
      map['accountId'] = Variable<String>(accountId.value);
    }
    if (cycle.present) {
      map['cycle'] = Variable<int>(cycle.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (deltaMinor.present) {
      map['deltaMinor'] = Variable<int>(deltaMinor.value);
    }
    if (timestamp.present) {
      map['timestamp'] = Variable<int>(timestamp.value);
    }
    if (snapshotJson.present) {
      map['snapshotJson'] = Variable<String>(snapshotJson.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('GoalEventsCompanion(')
          ..write('id: $id, ')
          ..write('goalId: $goalId, ')
          ..write('accountId: $accountId, ')
          ..write('cycle: $cycle, ')
          ..write('kind: $kind, ')
          ..write('deltaMinor: $deltaMinor, ')
          ..write('timestamp: $timestamp, ')
          ..write('snapshotJson: $snapshotJson, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class CategorisationRules extends Table
    with TableInfo<CategorisationRules, CategorisationRuleRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  CategorisationRules(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _ruleJsonMeta = const VerificationMeta(
    'ruleJson',
  );
  late final GeneratedColumn<String> ruleJson = GeneratedColumn<String>(
    'ruleJson',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [id, ruleJson];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'categorisation_rules';
  @override
  VerificationContext validateIntegrity(
    Insertable<CategorisationRuleRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('ruleJson')) {
      context.handle(
        _ruleJsonMeta,
        ruleJson.isAcceptableOrUnknown(data['ruleJson']!, _ruleJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_ruleJsonMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  CategorisationRuleRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CategorisationRuleRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      ruleJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}ruleJson'],
      )!,
    );
  }

  @override
  CategorisationRules createAlias(String alias) {
    return CategorisationRules(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(id)'];
  @override
  bool get dontWriteConstraints => true;
}

class CategorisationRuleRow extends DataClass
    implements Insertable<CategorisationRuleRow> {
  final String id;
  final String ruleJson;
  const CategorisationRuleRow({required this.id, required this.ruleJson});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['ruleJson'] = Variable<String>(ruleJson);
    return map;
  }

  CategorisationRulesCompanion toCompanion(bool nullToAbsent) {
    return CategorisationRulesCompanion(
      id: Value(id),
      ruleJson: Value(ruleJson),
    );
  }

  factory CategorisationRuleRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CategorisationRuleRow(
      id: serializer.fromJson<String>(json['id']),
      ruleJson: serializer.fromJson<String>(json['ruleJson']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'ruleJson': serializer.toJson<String>(ruleJson),
    };
  }

  CategorisationRuleRow copyWith({String? id, String? ruleJson}) =>
      CategorisationRuleRow(
        id: id ?? this.id,
        ruleJson: ruleJson ?? this.ruleJson,
      );
  CategorisationRuleRow copyWithCompanion(CategorisationRulesCompanion data) {
    return CategorisationRuleRow(
      id: data.id.present ? data.id.value : this.id,
      ruleJson: data.ruleJson.present ? data.ruleJson.value : this.ruleJson,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CategorisationRuleRow(')
          ..write('id: $id, ')
          ..write('ruleJson: $ruleJson')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, ruleJson);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CategorisationRuleRow &&
          other.id == this.id &&
          other.ruleJson == this.ruleJson);
}

class CategorisationRulesCompanion
    extends UpdateCompanion<CategorisationRuleRow> {
  final Value<String> id;
  final Value<String> ruleJson;
  final Value<int> rowid;
  const CategorisationRulesCompanion({
    this.id = const Value.absent(),
    this.ruleJson = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CategorisationRulesCompanion.insert({
    required String id,
    required String ruleJson,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       ruleJson = Value(ruleJson);
  static Insertable<CategorisationRuleRow> custom({
    Expression<String>? id,
    Expression<String>? ruleJson,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (ruleJson != null) 'ruleJson': ruleJson,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CategorisationRulesCompanion copyWith({
    Value<String>? id,
    Value<String>? ruleJson,
    Value<int>? rowid,
  }) {
    return CategorisationRulesCompanion(
      id: id ?? this.id,
      ruleJson: ruleJson ?? this.ruleJson,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (ruleJson.present) {
      map['ruleJson'] = Variable<String>(ruleJson.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CategorisationRulesCompanion(')
          ..write('id: $id, ')
          ..write('ruleJson: $ruleJson, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class SharedRecords extends Table
    with TableInfo<SharedRecords, SharedRecordRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  SharedRecords(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _recordKeyMeta = const VerificationMeta(
    'recordKey',
  );
  late final GeneratedColumn<String> recordKey = GeneratedColumn<String>(
    'recordKey',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _jsonMeta = const VerificationMeta('json');
  late final GeneratedColumn<String> json = GeneratedColumn<String>(
    'json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [recordKey, json];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'shared_records';
  @override
  VerificationContext validateIntegrity(
    Insertable<SharedRecordRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('recordKey')) {
      context.handle(
        _recordKeyMeta,
        recordKey.isAcceptableOrUnknown(data['recordKey']!, _recordKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_recordKeyMeta);
    }
    if (data.containsKey('json')) {
      context.handle(
        _jsonMeta,
        json.isAcceptableOrUnknown(data['json']!, _jsonMeta),
      );
    } else if (isInserting) {
      context.missing(_jsonMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {recordKey};
  @override
  SharedRecordRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SharedRecordRow(
      recordKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}recordKey'],
      )!,
      json: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}json'],
      )!,
    );
  }

  @override
  SharedRecords createAlias(String alias) {
    return SharedRecords(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(recordKey)'];
  @override
  bool get dontWriteConstraints => true;
}

class SharedRecordRow extends DataClass implements Insertable<SharedRecordRow> {
  final String recordKey;
  final String json;
  const SharedRecordRow({required this.recordKey, required this.json});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['recordKey'] = Variable<String>(recordKey);
    map['json'] = Variable<String>(json);
    return map;
  }

  SharedRecordsCompanion toCompanion(bool nullToAbsent) {
    return SharedRecordsCompanion(
      recordKey: Value(recordKey),
      json: Value(json),
    );
  }

  factory SharedRecordRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SharedRecordRow(
      recordKey: serializer.fromJson<String>(json['recordKey']),
      json: serializer.fromJson<String>(json['json']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'recordKey': serializer.toJson<String>(recordKey),
      'json': serializer.toJson<String>(json),
    };
  }

  SharedRecordRow copyWith({String? recordKey, String? json}) =>
      SharedRecordRow(
        recordKey: recordKey ?? this.recordKey,
        json: json ?? this.json,
      );
  SharedRecordRow copyWithCompanion(SharedRecordsCompanion data) {
    return SharedRecordRow(
      recordKey: data.recordKey.present ? data.recordKey.value : this.recordKey,
      json: data.json.present ? data.json.value : this.json,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SharedRecordRow(')
          ..write('recordKey: $recordKey, ')
          ..write('json: $json')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(recordKey, json);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SharedRecordRow &&
          other.recordKey == this.recordKey &&
          other.json == this.json);
}

class SharedRecordsCompanion extends UpdateCompanion<SharedRecordRow> {
  final Value<String> recordKey;
  final Value<String> json;
  final Value<int> rowid;
  const SharedRecordsCompanion({
    this.recordKey = const Value.absent(),
    this.json = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SharedRecordsCompanion.insert({
    required String recordKey,
    required String json,
    this.rowid = const Value.absent(),
  }) : recordKey = Value(recordKey),
       json = Value(json);
  static Insertable<SharedRecordRow> custom({
    Expression<String>? recordKey,
    Expression<String>? json,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (recordKey != null) 'recordKey': recordKey,
      if (json != null) 'json': json,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SharedRecordsCompanion copyWith({
    Value<String>? recordKey,
    Value<String>? json,
    Value<int>? rowid,
  }) {
    return SharedRecordsCompanion(
      recordKey: recordKey ?? this.recordKey,
      json: json ?? this.json,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (recordKey.present) {
      map['recordKey'] = Variable<String>(recordKey.value);
    }
    if (json.present) {
      map['json'] = Variable<String>(json.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SharedRecordsCompanion(')
          ..write('recordKey: $recordKey, ')
          ..write('json: $json, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class InvestmentRecords extends Table
    with TableInfo<InvestmentRecords, InvestmentRecordRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  InvestmentRecords(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _recordKeyMeta = const VerificationMeta(
    'recordKey',
  );
  late final GeneratedColumn<String> recordKey = GeneratedColumn<String>(
    'recordKey',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _jsonMeta = const VerificationMeta('json');
  late final GeneratedColumn<String> json = GeneratedColumn<String>(
    'json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [recordKey, json];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'investment_records';
  @override
  VerificationContext validateIntegrity(
    Insertable<InvestmentRecordRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('recordKey')) {
      context.handle(
        _recordKeyMeta,
        recordKey.isAcceptableOrUnknown(data['recordKey']!, _recordKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_recordKeyMeta);
    }
    if (data.containsKey('json')) {
      context.handle(
        _jsonMeta,
        json.isAcceptableOrUnknown(data['json']!, _jsonMeta),
      );
    } else if (isInserting) {
      context.missing(_jsonMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {recordKey};
  @override
  InvestmentRecordRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return InvestmentRecordRow(
      recordKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}recordKey'],
      )!,
      json: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}json'],
      )!,
    );
  }

  @override
  InvestmentRecords createAlias(String alias) {
    return InvestmentRecords(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(recordKey)'];
  @override
  bool get dontWriteConstraints => true;
}

class InvestmentRecordRow extends DataClass
    implements Insertable<InvestmentRecordRow> {
  final String recordKey;
  final String json;
  const InvestmentRecordRow({required this.recordKey, required this.json});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['recordKey'] = Variable<String>(recordKey);
    map['json'] = Variable<String>(json);
    return map;
  }

  InvestmentRecordsCompanion toCompanion(bool nullToAbsent) {
    return InvestmentRecordsCompanion(
      recordKey: Value(recordKey),
      json: Value(json),
    );
  }

  factory InvestmentRecordRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return InvestmentRecordRow(
      recordKey: serializer.fromJson<String>(json['recordKey']),
      json: serializer.fromJson<String>(json['json']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'recordKey': serializer.toJson<String>(recordKey),
      'json': serializer.toJson<String>(json),
    };
  }

  InvestmentRecordRow copyWith({String? recordKey, String? json}) =>
      InvestmentRecordRow(
        recordKey: recordKey ?? this.recordKey,
        json: json ?? this.json,
      );
  InvestmentRecordRow copyWithCompanion(InvestmentRecordsCompanion data) {
    return InvestmentRecordRow(
      recordKey: data.recordKey.present ? data.recordKey.value : this.recordKey,
      json: data.json.present ? data.json.value : this.json,
    );
  }

  @override
  String toString() {
    return (StringBuffer('InvestmentRecordRow(')
          ..write('recordKey: $recordKey, ')
          ..write('json: $json')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(recordKey, json);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is InvestmentRecordRow &&
          other.recordKey == this.recordKey &&
          other.json == this.json);
}

class InvestmentRecordsCompanion extends UpdateCompanion<InvestmentRecordRow> {
  final Value<String> recordKey;
  final Value<String> json;
  final Value<int> rowid;
  const InvestmentRecordsCompanion({
    this.recordKey = const Value.absent(),
    this.json = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  InvestmentRecordsCompanion.insert({
    required String recordKey,
    required String json,
    this.rowid = const Value.absent(),
  }) : recordKey = Value(recordKey),
       json = Value(json);
  static Insertable<InvestmentRecordRow> custom({
    Expression<String>? recordKey,
    Expression<String>? json,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (recordKey != null) 'recordKey': recordKey,
      if (json != null) 'json': json,
      if (rowid != null) 'rowid': rowid,
    });
  }

  InvestmentRecordsCompanion copyWith({
    Value<String>? recordKey,
    Value<String>? json,
    Value<int>? rowid,
  }) {
    return InvestmentRecordsCompanion(
      recordKey: recordKey ?? this.recordKey,
      json: json ?? this.json,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (recordKey.present) {
      map['recordKey'] = Variable<String>(recordKey.value);
    }
    if (json.present) {
      map['json'] = Variable<String>(json.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('InvestmentRecordsCompanion(')
          ..write('recordKey: $recordKey, ')
          ..write('json: $json, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class EntrySources extends Table with TableInfo<EntrySources, EntrySourceRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  EntrySources(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _externalIdMeta = const VerificationMeta(
    'externalId',
  );
  late final GeneratedColumn<String> externalId = GeneratedColumn<String>(
    'externalId',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _revisionMeta = const VerificationMeta(
    'revision',
  );
  late final GeneratedColumn<int> revision = GeneratedColumn<int>(
    'revision',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _txIdsMeta = const VerificationMeta('txIds');
  late final GeneratedColumn<String> txIds = GeneratedColumn<String>(
    'txIds',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updatedAt',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [
    kind,
    externalId,
    revision,
    txIds,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'entry_sources';
  @override
  VerificationContext validateIntegrity(
    Insertable<EntrySourceRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('externalId')) {
      context.handle(
        _externalIdMeta,
        externalId.isAcceptableOrUnknown(data['externalId']!, _externalIdMeta),
      );
    } else if (isInserting) {
      context.missing(_externalIdMeta);
    }
    if (data.containsKey('revision')) {
      context.handle(
        _revisionMeta,
        revision.isAcceptableOrUnknown(data['revision']!, _revisionMeta),
      );
    } else if (isInserting) {
      context.missing(_revisionMeta);
    }
    if (data.containsKey('txIds')) {
      context.handle(
        _txIdsMeta,
        txIds.isAcceptableOrUnknown(data['txIds']!, _txIdsMeta),
      );
    } else if (isInserting) {
      context.missing(_txIdsMeta);
    }
    if (data.containsKey('updatedAt')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updatedAt']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {kind, externalId};
  @override
  EntrySourceRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return EntrySourceRow(
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      externalId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}externalId'],
      )!,
      revision: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}revision'],
      )!,
      txIds: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}txIds'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updatedAt'],
      )!,
    );
  }

  @override
  EntrySources createAlias(String alias) {
    return EntrySources(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(kind, externalId)'];
  @override
  bool get dontWriteConstraints => true;
}

class EntrySourceRow extends DataClass implements Insertable<EntrySourceRow> {
  final String kind;
  final String externalId;
  final int revision;
  final String txIds;
  final int updatedAt;
  const EntrySourceRow({
    required this.kind,
    required this.externalId,
    required this.revision,
    required this.txIds,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['kind'] = Variable<String>(kind);
    map['externalId'] = Variable<String>(externalId);
    map['revision'] = Variable<int>(revision);
    map['txIds'] = Variable<String>(txIds);
    map['updatedAt'] = Variable<int>(updatedAt);
    return map;
  }

  EntrySourcesCompanion toCompanion(bool nullToAbsent) {
    return EntrySourcesCompanion(
      kind: Value(kind),
      externalId: Value(externalId),
      revision: Value(revision),
      txIds: Value(txIds),
      updatedAt: Value(updatedAt),
    );
  }

  factory EntrySourceRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return EntrySourceRow(
      kind: serializer.fromJson<String>(json['kind']),
      externalId: serializer.fromJson<String>(json['externalId']),
      revision: serializer.fromJson<int>(json['revision']),
      txIds: serializer.fromJson<String>(json['txIds']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'kind': serializer.toJson<String>(kind),
      'externalId': serializer.toJson<String>(externalId),
      'revision': serializer.toJson<int>(revision),
      'txIds': serializer.toJson<String>(txIds),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  EntrySourceRow copyWith({
    String? kind,
    String? externalId,
    int? revision,
    String? txIds,
    int? updatedAt,
  }) => EntrySourceRow(
    kind: kind ?? this.kind,
    externalId: externalId ?? this.externalId,
    revision: revision ?? this.revision,
    txIds: txIds ?? this.txIds,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  EntrySourceRow copyWithCompanion(EntrySourcesCompanion data) {
    return EntrySourceRow(
      kind: data.kind.present ? data.kind.value : this.kind,
      externalId: data.externalId.present
          ? data.externalId.value
          : this.externalId,
      revision: data.revision.present ? data.revision.value : this.revision,
      txIds: data.txIds.present ? data.txIds.value : this.txIds,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('EntrySourceRow(')
          ..write('kind: $kind, ')
          ..write('externalId: $externalId, ')
          ..write('revision: $revision, ')
          ..write('txIds: $txIds, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(kind, externalId, revision, txIds, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is EntrySourceRow &&
          other.kind == this.kind &&
          other.externalId == this.externalId &&
          other.revision == this.revision &&
          other.txIds == this.txIds &&
          other.updatedAt == this.updatedAt);
}

class EntrySourcesCompanion extends UpdateCompanion<EntrySourceRow> {
  final Value<String> kind;
  final Value<String> externalId;
  final Value<int> revision;
  final Value<String> txIds;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const EntrySourcesCompanion({
    this.kind = const Value.absent(),
    this.externalId = const Value.absent(),
    this.revision = const Value.absent(),
    this.txIds = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  EntrySourcesCompanion.insert({
    required String kind,
    required String externalId,
    required int revision,
    required String txIds,
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : kind = Value(kind),
       externalId = Value(externalId),
       revision = Value(revision),
       txIds = Value(txIds),
       updatedAt = Value(updatedAt);
  static Insertable<EntrySourceRow> custom({
    Expression<String>? kind,
    Expression<String>? externalId,
    Expression<int>? revision,
    Expression<String>? txIds,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (kind != null) 'kind': kind,
      if (externalId != null) 'externalId': externalId,
      if (revision != null) 'revision': revision,
      if (txIds != null) 'txIds': txIds,
      if (updatedAt != null) 'updatedAt': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  EntrySourcesCompanion copyWith({
    Value<String>? kind,
    Value<String>? externalId,
    Value<int>? revision,
    Value<String>? txIds,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return EntrySourcesCompanion(
      kind: kind ?? this.kind,
      externalId: externalId ?? this.externalId,
      revision: revision ?? this.revision,
      txIds: txIds ?? this.txIds,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (externalId.present) {
      map['externalId'] = Variable<String>(externalId.value);
    }
    if (revision.present) {
      map['revision'] = Variable<int>(revision.value);
    }
    if (txIds.present) {
      map['txIds'] = Variable<String>(txIds.value);
    }
    if (updatedAt.present) {
      map['updatedAt'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('EntrySourcesCompanion(')
          ..write('kind: $kind, ')
          ..write('externalId: $externalId, ')
          ..write('revision: $revision, ')
          ..write('txIds: $txIds, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class MonthlyReview extends Table
    with TableInfo<MonthlyReview, MonthlyReviewData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  MonthlyReview(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _monthMeta = const VerificationMeta('month');
  late final GeneratedColumn<String> month = GeneratedColumn<String>(
    'month',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL PRIMARY KEY',
  );
  static const VerificationMeta _noteMeta = const VerificationMeta('note');
  late final GeneratedColumn<String> note = GeneratedColumn<String>(
    'note',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _reviewedAtMeta = const VerificationMeta(
    'reviewedAt',
  );
  late final GeneratedColumn<int> reviewedAt = GeneratedColumn<int>(
    'reviewedAt',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _fingerprintMeta = const VerificationMeta(
    'fingerprint',
  );
  late final GeneratedColumn<String> fingerprint = GeneratedColumn<String>(
    'fingerprint',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updatedAt',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [
    month,
    note,
    reviewedAt,
    fingerprint,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'monthly_review';
  @override
  VerificationContext validateIntegrity(
    Insertable<MonthlyReviewData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('month')) {
      context.handle(
        _monthMeta,
        month.isAcceptableOrUnknown(data['month']!, _monthMeta),
      );
    } else if (isInserting) {
      context.missing(_monthMeta);
    }
    if (data.containsKey('note')) {
      context.handle(
        _noteMeta,
        note.isAcceptableOrUnknown(data['note']!, _noteMeta),
      );
    } else if (isInserting) {
      context.missing(_noteMeta);
    }
    if (data.containsKey('reviewedAt')) {
      context.handle(
        _reviewedAtMeta,
        reviewedAt.isAcceptableOrUnknown(data['reviewedAt']!, _reviewedAtMeta),
      );
    }
    if (data.containsKey('fingerprint')) {
      context.handle(
        _fingerprintMeta,
        fingerprint.isAcceptableOrUnknown(
          data['fingerprint']!,
          _fingerprintMeta,
        ),
      );
    }
    if (data.containsKey('updatedAt')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updatedAt']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {month};
  @override
  MonthlyReviewData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MonthlyReviewData(
      month: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}month'],
      )!,
      note: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}note'],
      )!,
      reviewedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}reviewedAt'],
      ),
      fingerprint: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}fingerprint'],
      ),
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updatedAt'],
      )!,
    );
  }

  @override
  MonthlyReview createAlias(String alias) {
    return MonthlyReview(attachedDatabase, alias);
  }

  @override
  bool get dontWriteConstraints => true;
}

class MonthlyReviewData extends DataClass
    implements Insertable<MonthlyReviewData> {
  final String month;
  final String note;
  final int? reviewedAt;
  final String? fingerprint;
  final int updatedAt;
  const MonthlyReviewData({
    required this.month,
    required this.note,
    this.reviewedAt,
    this.fingerprint,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['month'] = Variable<String>(month);
    map['note'] = Variable<String>(note);
    if (!nullToAbsent || reviewedAt != null) {
      map['reviewedAt'] = Variable<int>(reviewedAt);
    }
    if (!nullToAbsent || fingerprint != null) {
      map['fingerprint'] = Variable<String>(fingerprint);
    }
    map['updatedAt'] = Variable<int>(updatedAt);
    return map;
  }

  MonthlyReviewCompanion toCompanion(bool nullToAbsent) {
    return MonthlyReviewCompanion(
      month: Value(month),
      note: Value(note),
      reviewedAt: reviewedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(reviewedAt),
      fingerprint: fingerprint == null && nullToAbsent
          ? const Value.absent()
          : Value(fingerprint),
      updatedAt: Value(updatedAt),
    );
  }

  factory MonthlyReviewData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MonthlyReviewData(
      month: serializer.fromJson<String>(json['month']),
      note: serializer.fromJson<String>(json['note']),
      reviewedAt: serializer.fromJson<int?>(json['reviewedAt']),
      fingerprint: serializer.fromJson<String?>(json['fingerprint']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'month': serializer.toJson<String>(month),
      'note': serializer.toJson<String>(note),
      'reviewedAt': serializer.toJson<int?>(reviewedAt),
      'fingerprint': serializer.toJson<String?>(fingerprint),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  MonthlyReviewData copyWith({
    String? month,
    String? note,
    Value<int?> reviewedAt = const Value.absent(),
    Value<String?> fingerprint = const Value.absent(),
    int? updatedAt,
  }) => MonthlyReviewData(
    month: month ?? this.month,
    note: note ?? this.note,
    reviewedAt: reviewedAt.present ? reviewedAt.value : this.reviewedAt,
    fingerprint: fingerprint.present ? fingerprint.value : this.fingerprint,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  MonthlyReviewData copyWithCompanion(MonthlyReviewCompanion data) {
    return MonthlyReviewData(
      month: data.month.present ? data.month.value : this.month,
      note: data.note.present ? data.note.value : this.note,
      reviewedAt: data.reviewedAt.present
          ? data.reviewedAt.value
          : this.reviewedAt,
      fingerprint: data.fingerprint.present
          ? data.fingerprint.value
          : this.fingerprint,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MonthlyReviewData(')
          ..write('month: $month, ')
          ..write('note: $note, ')
          ..write('reviewedAt: $reviewedAt, ')
          ..write('fingerprint: $fingerprint, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(month, note, reviewedAt, fingerprint, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MonthlyReviewData &&
          other.month == this.month &&
          other.note == this.note &&
          other.reviewedAt == this.reviewedAt &&
          other.fingerprint == this.fingerprint &&
          other.updatedAt == this.updatedAt);
}

class MonthlyReviewCompanion extends UpdateCompanion<MonthlyReviewData> {
  final Value<String> month;
  final Value<String> note;
  final Value<int?> reviewedAt;
  final Value<String?> fingerprint;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const MonthlyReviewCompanion({
    this.month = const Value.absent(),
    this.note = const Value.absent(),
    this.reviewedAt = const Value.absent(),
    this.fingerprint = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MonthlyReviewCompanion.insert({
    required String month,
    required String note,
    this.reviewedAt = const Value.absent(),
    this.fingerprint = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : month = Value(month),
       note = Value(note),
       updatedAt = Value(updatedAt);
  static Insertable<MonthlyReviewData> custom({
    Expression<String>? month,
    Expression<String>? note,
    Expression<int>? reviewedAt,
    Expression<String>? fingerprint,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (month != null) 'month': month,
      if (note != null) 'note': note,
      if (reviewedAt != null) 'reviewedAt': reviewedAt,
      if (fingerprint != null) 'fingerprint': fingerprint,
      if (updatedAt != null) 'updatedAt': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MonthlyReviewCompanion copyWith({
    Value<String>? month,
    Value<String>? note,
    Value<int?>? reviewedAt,
    Value<String?>? fingerprint,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return MonthlyReviewCompanion(
      month: month ?? this.month,
      note: note ?? this.note,
      reviewedAt: reviewedAt ?? this.reviewedAt,
      fingerprint: fingerprint ?? this.fingerprint,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (month.present) {
      map['month'] = Variable<String>(month.value);
    }
    if (note.present) {
      map['note'] = Variable<String>(note.value);
    }
    if (reviewedAt.present) {
      map['reviewedAt'] = Variable<int>(reviewedAt.value);
    }
    if (fingerprint.present) {
      map['fingerprint'] = Variable<String>(fingerprint.value);
    }
    if (updatedAt.present) {
      map['updatedAt'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MonthlyReviewCompanion(')
          ..write('month: $month, ')
          ..write('note: $note, ')
          ..write('reviewedAt: $reviewedAt, ')
          ..write('fingerprint: $fingerprint, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class SharedSourceRecords extends Table
    with TableInfo<SharedSourceRecords, SharedSourceRecordRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  SharedSourceRecords(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _recordKeyMeta = const VerificationMeta(
    'recordKey',
  );
  late final GeneratedColumn<String> recordKey = GeneratedColumn<String>(
    'recordKey',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _jsonMeta = const VerificationMeta('json');
  late final GeneratedColumn<String> json = GeneratedColumn<String>(
    'json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [recordKey, json];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'shared_source_records';
  @override
  VerificationContext validateIntegrity(
    Insertable<SharedSourceRecordRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('recordKey')) {
      context.handle(
        _recordKeyMeta,
        recordKey.isAcceptableOrUnknown(data['recordKey']!, _recordKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_recordKeyMeta);
    }
    if (data.containsKey('json')) {
      context.handle(
        _jsonMeta,
        json.isAcceptableOrUnknown(data['json']!, _jsonMeta),
      );
    } else if (isInserting) {
      context.missing(_jsonMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {recordKey};
  @override
  SharedSourceRecordRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SharedSourceRecordRow(
      recordKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}recordKey'],
      )!,
      json: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}json'],
      )!,
    );
  }

  @override
  SharedSourceRecords createAlias(String alias) {
    return SharedSourceRecords(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(recordKey)'];
  @override
  bool get dontWriteConstraints => true;
}

class SharedSourceRecordRow extends DataClass
    implements Insertable<SharedSourceRecordRow> {
  final String recordKey;
  final String json;
  const SharedSourceRecordRow({required this.recordKey, required this.json});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['recordKey'] = Variable<String>(recordKey);
    map['json'] = Variable<String>(json);
    return map;
  }

  SharedSourceRecordsCompanion toCompanion(bool nullToAbsent) {
    return SharedSourceRecordsCompanion(
      recordKey: Value(recordKey),
      json: Value(json),
    );
  }

  factory SharedSourceRecordRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SharedSourceRecordRow(
      recordKey: serializer.fromJson<String>(json['recordKey']),
      json: serializer.fromJson<String>(json['json']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'recordKey': serializer.toJson<String>(recordKey),
      'json': serializer.toJson<String>(json),
    };
  }

  SharedSourceRecordRow copyWith({String? recordKey, String? json}) =>
      SharedSourceRecordRow(
        recordKey: recordKey ?? this.recordKey,
        json: json ?? this.json,
      );
  SharedSourceRecordRow copyWithCompanion(SharedSourceRecordsCompanion data) {
    return SharedSourceRecordRow(
      recordKey: data.recordKey.present ? data.recordKey.value : this.recordKey,
      json: data.json.present ? data.json.value : this.json,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SharedSourceRecordRow(')
          ..write('recordKey: $recordKey, ')
          ..write('json: $json')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(recordKey, json);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SharedSourceRecordRow &&
          other.recordKey == this.recordKey &&
          other.json == this.json);
}

class SharedSourceRecordsCompanion
    extends UpdateCompanion<SharedSourceRecordRow> {
  final Value<String> recordKey;
  final Value<String> json;
  final Value<int> rowid;
  const SharedSourceRecordsCompanion({
    this.recordKey = const Value.absent(),
    this.json = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SharedSourceRecordsCompanion.insert({
    required String recordKey,
    required String json,
    this.rowid = const Value.absent(),
  }) : recordKey = Value(recordKey),
       json = Value(json);
  static Insertable<SharedSourceRecordRow> custom({
    Expression<String>? recordKey,
    Expression<String>? json,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (recordKey != null) 'recordKey': recordKey,
      if (json != null) 'json': json,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SharedSourceRecordsCompanion copyWith({
    Value<String>? recordKey,
    Value<String>? json,
    Value<int>? rowid,
  }) {
    return SharedSourceRecordsCompanion(
      recordKey: recordKey ?? this.recordKey,
      json: json ?? this.json,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (recordKey.present) {
      map['recordKey'] = Variable<String>(recordKey.value);
    }
    if (json.present) {
      map['json'] = Variable<String>(json.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SharedSourceRecordsCompanion(')
          ..write('recordKey: $recordKey, ')
          ..write('json: $json, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class GoalLinks extends Table with TableInfo<GoalLinks, GoalLinkRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  GoalLinks(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _goalIdMeta = const VerificationMeta('goalId');
  late final GeneratedColumn<String> goalId = GeneratedColumn<String>(
    'goalId',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _cycleMeta = const VerificationMeta('cycle');
  late final GeneratedColumn<int> cycle = GeneratedColumn<int>(
    'cycle',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _txIdMeta = const VerificationMeta('txId');
  late final GeneratedColumn<String> txId = GeneratedColumn<String>(
    'txId',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _amountMinorMeta = const VerificationMeta(
    'amountMinor',
  );
  late final GeneratedColumn<int> amountMinor = GeneratedColumn<int>(
    'amountMinor',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _roleMeta = const VerificationMeta('role');
  late final GeneratedColumn<String> role = GeneratedColumn<String>(
    'role',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _sourcesJsonMeta = const VerificationMeta(
    'sourcesJson',
  );
  late final GeneratedColumn<String> sourcesJson = GeneratedColumn<String>(
    'sourcesJson',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _holdAccountIdMeta = const VerificationMeta(
    'holdAccountId',
  );
  late final GeneratedColumn<String> holdAccountId = GeneratedColumn<String>(
    'holdAccountId',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _holdMinorMeta = const VerificationMeta(
    'holdMinor',
  );
  late final GeneratedColumn<int> holdMinor = GeneratedColumn<int>(
    'holdMinor',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _rereservedMinorMeta = const VerificationMeta(
    'rereservedMinor',
  );
  late final GeneratedColumn<int> rereservedMinor = GeneratedColumn<int>(
    'rereservedMinor',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'createdAt',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updatedAt',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _revisionMeta = const VerificationMeta(
    'revision',
  );
  late final GeneratedColumn<int> revision = GeneratedColumn<int>(
    'revision',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    goalId,
    cycle,
    txId,
    amountMinor,
    role,
    sourcesJson,
    holdAccountId,
    holdMinor,
    rereservedMinor,
    createdAt,
    updatedAt,
    revision,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'goal_links';
  @override
  VerificationContext validateIntegrity(
    Insertable<GoalLinkRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('goalId')) {
      context.handle(
        _goalIdMeta,
        goalId.isAcceptableOrUnknown(data['goalId']!, _goalIdMeta),
      );
    } else if (isInserting) {
      context.missing(_goalIdMeta);
    }
    if (data.containsKey('cycle')) {
      context.handle(
        _cycleMeta,
        cycle.isAcceptableOrUnknown(data['cycle']!, _cycleMeta),
      );
    } else if (isInserting) {
      context.missing(_cycleMeta);
    }
    if (data.containsKey('txId')) {
      context.handle(
        _txIdMeta,
        txId.isAcceptableOrUnknown(data['txId']!, _txIdMeta),
      );
    } else if (isInserting) {
      context.missing(_txIdMeta);
    }
    if (data.containsKey('amountMinor')) {
      context.handle(
        _amountMinorMeta,
        amountMinor.isAcceptableOrUnknown(
          data['amountMinor']!,
          _amountMinorMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_amountMinorMeta);
    }
    if (data.containsKey('role')) {
      context.handle(
        _roleMeta,
        role.isAcceptableOrUnknown(data['role']!, _roleMeta),
      );
    } else if (isInserting) {
      context.missing(_roleMeta);
    }
    if (data.containsKey('sourcesJson')) {
      context.handle(
        _sourcesJsonMeta,
        sourcesJson.isAcceptableOrUnknown(
          data['sourcesJson']!,
          _sourcesJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_sourcesJsonMeta);
    }
    if (data.containsKey('holdAccountId')) {
      context.handle(
        _holdAccountIdMeta,
        holdAccountId.isAcceptableOrUnknown(
          data['holdAccountId']!,
          _holdAccountIdMeta,
        ),
      );
    }
    if (data.containsKey('holdMinor')) {
      context.handle(
        _holdMinorMeta,
        holdMinor.isAcceptableOrUnknown(data['holdMinor']!, _holdMinorMeta),
      );
    } else if (isInserting) {
      context.missing(_holdMinorMeta);
    }
    if (data.containsKey('rereservedMinor')) {
      context.handle(
        _rereservedMinorMeta,
        rereservedMinor.isAcceptableOrUnknown(
          data['rereservedMinor']!,
          _rereservedMinorMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_rereservedMinorMeta);
    }
    if (data.containsKey('createdAt')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['createdAt']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updatedAt')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updatedAt']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('revision')) {
      context.handle(
        _revisionMeta,
        revision.isAcceptableOrUnknown(data['revision']!, _revisionMeta),
      );
    } else if (isInserting) {
      context.missing(_revisionMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  GoalLinkRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return GoalLinkRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      goalId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}goalId'],
      )!,
      cycle: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}cycle'],
      )!,
      txId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}txId'],
      )!,
      amountMinor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}amountMinor'],
      )!,
      role: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}role'],
      )!,
      sourcesJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sourcesJson'],
      )!,
      holdAccountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}holdAccountId'],
      ),
      holdMinor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}holdMinor'],
      )!,
      rereservedMinor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}rereservedMinor'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}createdAt'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updatedAt'],
      )!,
      revision: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}revision'],
      )!,
    );
  }

  @override
  GoalLinks createAlias(String alias) {
    return GoalLinks(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(id)'];
  @override
  bool get dontWriteConstraints => true;
}

class GoalLinkRow extends DataClass implements Insertable<GoalLinkRow> {
  final String id;
  final String goalId;
  final int cycle;
  final String txId;
  final int amountMinor;
  final String role;
  final String sourcesJson;
  final String? holdAccountId;
  final int holdMinor;
  final int rereservedMinor;
  final int createdAt;
  final int updatedAt;
  final int revision;
  const GoalLinkRow({
    required this.id,
    required this.goalId,
    required this.cycle,
    required this.txId,
    required this.amountMinor,
    required this.role,
    required this.sourcesJson,
    this.holdAccountId,
    required this.holdMinor,
    required this.rereservedMinor,
    required this.createdAt,
    required this.updatedAt,
    required this.revision,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['goalId'] = Variable<String>(goalId);
    map['cycle'] = Variable<int>(cycle);
    map['txId'] = Variable<String>(txId);
    map['amountMinor'] = Variable<int>(amountMinor);
    map['role'] = Variable<String>(role);
    map['sourcesJson'] = Variable<String>(sourcesJson);
    if (!nullToAbsent || holdAccountId != null) {
      map['holdAccountId'] = Variable<String>(holdAccountId);
    }
    map['holdMinor'] = Variable<int>(holdMinor);
    map['rereservedMinor'] = Variable<int>(rereservedMinor);
    map['createdAt'] = Variable<int>(createdAt);
    map['updatedAt'] = Variable<int>(updatedAt);
    map['revision'] = Variable<int>(revision);
    return map;
  }

  GoalLinksCompanion toCompanion(bool nullToAbsent) {
    return GoalLinksCompanion(
      id: Value(id),
      goalId: Value(goalId),
      cycle: Value(cycle),
      txId: Value(txId),
      amountMinor: Value(amountMinor),
      role: Value(role),
      sourcesJson: Value(sourcesJson),
      holdAccountId: holdAccountId == null && nullToAbsent
          ? const Value.absent()
          : Value(holdAccountId),
      holdMinor: Value(holdMinor),
      rereservedMinor: Value(rereservedMinor),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      revision: Value(revision),
    );
  }

  factory GoalLinkRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return GoalLinkRow(
      id: serializer.fromJson<String>(json['id']),
      goalId: serializer.fromJson<String>(json['goalId']),
      cycle: serializer.fromJson<int>(json['cycle']),
      txId: serializer.fromJson<String>(json['txId']),
      amountMinor: serializer.fromJson<int>(json['amountMinor']),
      role: serializer.fromJson<String>(json['role']),
      sourcesJson: serializer.fromJson<String>(json['sourcesJson']),
      holdAccountId: serializer.fromJson<String?>(json['holdAccountId']),
      holdMinor: serializer.fromJson<int>(json['holdMinor']),
      rereservedMinor: serializer.fromJson<int>(json['rereservedMinor']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      revision: serializer.fromJson<int>(json['revision']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'goalId': serializer.toJson<String>(goalId),
      'cycle': serializer.toJson<int>(cycle),
      'txId': serializer.toJson<String>(txId),
      'amountMinor': serializer.toJson<int>(amountMinor),
      'role': serializer.toJson<String>(role),
      'sourcesJson': serializer.toJson<String>(sourcesJson),
      'holdAccountId': serializer.toJson<String?>(holdAccountId),
      'holdMinor': serializer.toJson<int>(holdMinor),
      'rereservedMinor': serializer.toJson<int>(rereservedMinor),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'revision': serializer.toJson<int>(revision),
    };
  }

  GoalLinkRow copyWith({
    String? id,
    String? goalId,
    int? cycle,
    String? txId,
    int? amountMinor,
    String? role,
    String? sourcesJson,
    Value<String?> holdAccountId = const Value.absent(),
    int? holdMinor,
    int? rereservedMinor,
    int? createdAt,
    int? updatedAt,
    int? revision,
  }) => GoalLinkRow(
    id: id ?? this.id,
    goalId: goalId ?? this.goalId,
    cycle: cycle ?? this.cycle,
    txId: txId ?? this.txId,
    amountMinor: amountMinor ?? this.amountMinor,
    role: role ?? this.role,
    sourcesJson: sourcesJson ?? this.sourcesJson,
    holdAccountId: holdAccountId.present
        ? holdAccountId.value
        : this.holdAccountId,
    holdMinor: holdMinor ?? this.holdMinor,
    rereservedMinor: rereservedMinor ?? this.rereservedMinor,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    revision: revision ?? this.revision,
  );
  GoalLinkRow copyWithCompanion(GoalLinksCompanion data) {
    return GoalLinkRow(
      id: data.id.present ? data.id.value : this.id,
      goalId: data.goalId.present ? data.goalId.value : this.goalId,
      cycle: data.cycle.present ? data.cycle.value : this.cycle,
      txId: data.txId.present ? data.txId.value : this.txId,
      amountMinor: data.amountMinor.present
          ? data.amountMinor.value
          : this.amountMinor,
      role: data.role.present ? data.role.value : this.role,
      sourcesJson: data.sourcesJson.present
          ? data.sourcesJson.value
          : this.sourcesJson,
      holdAccountId: data.holdAccountId.present
          ? data.holdAccountId.value
          : this.holdAccountId,
      holdMinor: data.holdMinor.present ? data.holdMinor.value : this.holdMinor,
      rereservedMinor: data.rereservedMinor.present
          ? data.rereservedMinor.value
          : this.rereservedMinor,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      revision: data.revision.present ? data.revision.value : this.revision,
    );
  }

  @override
  String toString() {
    return (StringBuffer('GoalLinkRow(')
          ..write('id: $id, ')
          ..write('goalId: $goalId, ')
          ..write('cycle: $cycle, ')
          ..write('txId: $txId, ')
          ..write('amountMinor: $amountMinor, ')
          ..write('role: $role, ')
          ..write('sourcesJson: $sourcesJson, ')
          ..write('holdAccountId: $holdAccountId, ')
          ..write('holdMinor: $holdMinor, ')
          ..write('rereservedMinor: $rereservedMinor, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('revision: $revision')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    goalId,
    cycle,
    txId,
    amountMinor,
    role,
    sourcesJson,
    holdAccountId,
    holdMinor,
    rereservedMinor,
    createdAt,
    updatedAt,
    revision,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is GoalLinkRow &&
          other.id == this.id &&
          other.goalId == this.goalId &&
          other.cycle == this.cycle &&
          other.txId == this.txId &&
          other.amountMinor == this.amountMinor &&
          other.role == this.role &&
          other.sourcesJson == this.sourcesJson &&
          other.holdAccountId == this.holdAccountId &&
          other.holdMinor == this.holdMinor &&
          other.rereservedMinor == this.rereservedMinor &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.revision == this.revision);
}

class GoalLinksCompanion extends UpdateCompanion<GoalLinkRow> {
  final Value<String> id;
  final Value<String> goalId;
  final Value<int> cycle;
  final Value<String> txId;
  final Value<int> amountMinor;
  final Value<String> role;
  final Value<String> sourcesJson;
  final Value<String?> holdAccountId;
  final Value<int> holdMinor;
  final Value<int> rereservedMinor;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int> revision;
  final Value<int> rowid;
  const GoalLinksCompanion({
    this.id = const Value.absent(),
    this.goalId = const Value.absent(),
    this.cycle = const Value.absent(),
    this.txId = const Value.absent(),
    this.amountMinor = const Value.absent(),
    this.role = const Value.absent(),
    this.sourcesJson = const Value.absent(),
    this.holdAccountId = const Value.absent(),
    this.holdMinor = const Value.absent(),
    this.rereservedMinor = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.revision = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  GoalLinksCompanion.insert({
    required String id,
    required String goalId,
    required int cycle,
    required String txId,
    required int amountMinor,
    required String role,
    required String sourcesJson,
    this.holdAccountId = const Value.absent(),
    required int holdMinor,
    required int rereservedMinor,
    required int createdAt,
    required int updatedAt,
    required int revision,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       goalId = Value(goalId),
       cycle = Value(cycle),
       txId = Value(txId),
       amountMinor = Value(amountMinor),
       role = Value(role),
       sourcesJson = Value(sourcesJson),
       holdMinor = Value(holdMinor),
       rereservedMinor = Value(rereservedMinor),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt),
       revision = Value(revision);
  static Insertable<GoalLinkRow> custom({
    Expression<String>? id,
    Expression<String>? goalId,
    Expression<int>? cycle,
    Expression<String>? txId,
    Expression<int>? amountMinor,
    Expression<String>? role,
    Expression<String>? sourcesJson,
    Expression<String>? holdAccountId,
    Expression<int>? holdMinor,
    Expression<int>? rereservedMinor,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? revision,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (goalId != null) 'goalId': goalId,
      if (cycle != null) 'cycle': cycle,
      if (txId != null) 'txId': txId,
      if (amountMinor != null) 'amountMinor': amountMinor,
      if (role != null) 'role': role,
      if (sourcesJson != null) 'sourcesJson': sourcesJson,
      if (holdAccountId != null) 'holdAccountId': holdAccountId,
      if (holdMinor != null) 'holdMinor': holdMinor,
      if (rereservedMinor != null) 'rereservedMinor': rereservedMinor,
      if (createdAt != null) 'createdAt': createdAt,
      if (updatedAt != null) 'updatedAt': updatedAt,
      if (revision != null) 'revision': revision,
      if (rowid != null) 'rowid': rowid,
    });
  }

  GoalLinksCompanion copyWith({
    Value<String>? id,
    Value<String>? goalId,
    Value<int>? cycle,
    Value<String>? txId,
    Value<int>? amountMinor,
    Value<String>? role,
    Value<String>? sourcesJson,
    Value<String?>? holdAccountId,
    Value<int>? holdMinor,
    Value<int>? rereservedMinor,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<int>? revision,
    Value<int>? rowid,
  }) {
    return GoalLinksCompanion(
      id: id ?? this.id,
      goalId: goalId ?? this.goalId,
      cycle: cycle ?? this.cycle,
      txId: txId ?? this.txId,
      amountMinor: amountMinor ?? this.amountMinor,
      role: role ?? this.role,
      sourcesJson: sourcesJson ?? this.sourcesJson,
      holdAccountId: holdAccountId ?? this.holdAccountId,
      holdMinor: holdMinor ?? this.holdMinor,
      rereservedMinor: rereservedMinor ?? this.rereservedMinor,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      revision: revision ?? this.revision,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (goalId.present) {
      map['goalId'] = Variable<String>(goalId.value);
    }
    if (cycle.present) {
      map['cycle'] = Variable<int>(cycle.value);
    }
    if (txId.present) {
      map['txId'] = Variable<String>(txId.value);
    }
    if (amountMinor.present) {
      map['amountMinor'] = Variable<int>(amountMinor.value);
    }
    if (role.present) {
      map['role'] = Variable<String>(role.value);
    }
    if (sourcesJson.present) {
      map['sourcesJson'] = Variable<String>(sourcesJson.value);
    }
    if (holdAccountId.present) {
      map['holdAccountId'] = Variable<String>(holdAccountId.value);
    }
    if (holdMinor.present) {
      map['holdMinor'] = Variable<int>(holdMinor.value);
    }
    if (rereservedMinor.present) {
      map['rereservedMinor'] = Variable<int>(rereservedMinor.value);
    }
    if (createdAt.present) {
      map['createdAt'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updatedAt'] = Variable<int>(updatedAt.value);
    }
    if (revision.present) {
      map['revision'] = Variable<int>(revision.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('GoalLinksCompanion(')
          ..write('id: $id, ')
          ..write('goalId: $goalId, ')
          ..write('cycle: $cycle, ')
          ..write('txId: $txId, ')
          ..write('amountMinor: $amountMinor, ')
          ..write('role: $role, ')
          ..write('sourcesJson: $sourcesJson, ')
          ..write('holdAccountId: $holdAccountId, ')
          ..write('holdMinor: $holdMinor, ')
          ..write('rereservedMinor: $rereservedMinor, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('revision: $revision, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class GoalOptions extends Table with TableInfo<GoalOptions, GoalOptionsRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  GoalOptions(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _goalIdMeta = const VerificationMeta('goalId');
  late final GeneratedColumn<String> goalId = GeneratedColumn<String>(
    'goalId',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _jsonMeta = const VerificationMeta('json');
  late final GeneratedColumn<String> json = GeneratedColumn<String>(
    'json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [goalId, json];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'goal_options';
  @override
  VerificationContext validateIntegrity(
    Insertable<GoalOptionsRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('goalId')) {
      context.handle(
        _goalIdMeta,
        goalId.isAcceptableOrUnknown(data['goalId']!, _goalIdMeta),
      );
    } else if (isInserting) {
      context.missing(_goalIdMeta);
    }
    if (data.containsKey('json')) {
      context.handle(
        _jsonMeta,
        json.isAcceptableOrUnknown(data['json']!, _jsonMeta),
      );
    } else if (isInserting) {
      context.missing(_jsonMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {goalId};
  @override
  GoalOptionsRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return GoalOptionsRow(
      goalId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}goalId'],
      )!,
      json: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}json'],
      )!,
    );
  }

  @override
  GoalOptions createAlias(String alias) {
    return GoalOptions(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(goalId)'];
  @override
  bool get dontWriteConstraints => true;
}

class GoalOptionsRow extends DataClass implements Insertable<GoalOptionsRow> {
  final String goalId;
  final String json;
  const GoalOptionsRow({required this.goalId, required this.json});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['goalId'] = Variable<String>(goalId);
    map['json'] = Variable<String>(json);
    return map;
  }

  GoalOptionsCompanion toCompanion(bool nullToAbsent) {
    return GoalOptionsCompanion(goalId: Value(goalId), json: Value(json));
  }

  factory GoalOptionsRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return GoalOptionsRow(
      goalId: serializer.fromJson<String>(json['goalId']),
      json: serializer.fromJson<String>(json['json']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'goalId': serializer.toJson<String>(goalId),
      'json': serializer.toJson<String>(json),
    };
  }

  GoalOptionsRow copyWith({String? goalId, String? json}) =>
      GoalOptionsRow(goalId: goalId ?? this.goalId, json: json ?? this.json);
  GoalOptionsRow copyWithCompanion(GoalOptionsCompanion data) {
    return GoalOptionsRow(
      goalId: data.goalId.present ? data.goalId.value : this.goalId,
      json: data.json.present ? data.json.value : this.json,
    );
  }

  @override
  String toString() {
    return (StringBuffer('GoalOptionsRow(')
          ..write('goalId: $goalId, ')
          ..write('json: $json')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(goalId, json);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is GoalOptionsRow &&
          other.goalId == this.goalId &&
          other.json == this.json);
}

class GoalOptionsCompanion extends UpdateCompanion<GoalOptionsRow> {
  final Value<String> goalId;
  final Value<String> json;
  final Value<int> rowid;
  const GoalOptionsCompanion({
    this.goalId = const Value.absent(),
    this.json = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  GoalOptionsCompanion.insert({
    required String goalId,
    required String json,
    this.rowid = const Value.absent(),
  }) : goalId = Value(goalId),
       json = Value(json);
  static Insertable<GoalOptionsRow> custom({
    Expression<String>? goalId,
    Expression<String>? json,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (goalId != null) 'goalId': goalId,
      if (json != null) 'json': json,
      if (rowid != null) 'rowid': rowid,
    });
  }

  GoalOptionsCompanion copyWith({
    Value<String>? goalId,
    Value<String>? json,
    Value<int>? rowid,
  }) {
    return GoalOptionsCompanion(
      goalId: goalId ?? this.goalId,
      json: json ?? this.json,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (goalId.present) {
      map['goalId'] = Variable<String>(goalId.value);
    }
    if (json.present) {
      map['json'] = Variable<String>(json.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('GoalOptionsCompanion(')
          ..write('goalId: $goalId, ')
          ..write('json: $json, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class AgentHistory extends Table with TableInfo<AgentHistory, AgentHistoryRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  AgentHistory(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'createdAt',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _jsonMeta = const VerificationMeta('json');
  late final GeneratedColumn<String> json = GeneratedColumn<String>(
    'json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [id, createdAt, json];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'agent_history';
  @override
  VerificationContext validateIntegrity(
    Insertable<AgentHistoryRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('createdAt')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['createdAt']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('json')) {
      context.handle(
        _jsonMeta,
        json.isAcceptableOrUnknown(data['json']!, _jsonMeta),
      );
    } else if (isInserting) {
      context.missing(_jsonMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AgentHistoryRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AgentHistoryRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}createdAt'],
      )!,
      json: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}json'],
      )!,
    );
  }

  @override
  AgentHistory createAlias(String alias) {
    return AgentHistory(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(id)'];
  @override
  bool get dontWriteConstraints => true;
}

class AgentHistoryRow extends DataClass implements Insertable<AgentHistoryRow> {
  final String id;
  final int createdAt;
  final String json;
  const AgentHistoryRow({
    required this.id,
    required this.createdAt,
    required this.json,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['createdAt'] = Variable<int>(createdAt);
    map['json'] = Variable<String>(json);
    return map;
  }

  AgentHistoryCompanion toCompanion(bool nullToAbsent) {
    return AgentHistoryCompanion(
      id: Value(id),
      createdAt: Value(createdAt),
      json: Value(json),
    );
  }

  factory AgentHistoryRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AgentHistoryRow(
      id: serializer.fromJson<String>(json['id']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      json: serializer.fromJson<String>(json['json']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'createdAt': serializer.toJson<int>(createdAt),
      'json': serializer.toJson<String>(json),
    };
  }

  AgentHistoryRow copyWith({String? id, int? createdAt, String? json}) =>
      AgentHistoryRow(
        id: id ?? this.id,
        createdAt: createdAt ?? this.createdAt,
        json: json ?? this.json,
      );
  AgentHistoryRow copyWithCompanion(AgentHistoryCompanion data) {
    return AgentHistoryRow(
      id: data.id.present ? data.id.value : this.id,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      json: data.json.present ? data.json.value : this.json,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AgentHistoryRow(')
          ..write('id: $id, ')
          ..write('createdAt: $createdAt, ')
          ..write('json: $json')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, createdAt, json);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AgentHistoryRow &&
          other.id == this.id &&
          other.createdAt == this.createdAt &&
          other.json == this.json);
}

class AgentHistoryCompanion extends UpdateCompanion<AgentHistoryRow> {
  final Value<String> id;
  final Value<int> createdAt;
  final Value<String> json;
  final Value<int> rowid;
  const AgentHistoryCompanion({
    this.id = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.json = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AgentHistoryCompanion.insert({
    required String id,
    required int createdAt,
    required String json,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       createdAt = Value(createdAt),
       json = Value(json);
  static Insertable<AgentHistoryRow> custom({
    Expression<String>? id,
    Expression<int>? createdAt,
    Expression<String>? json,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (createdAt != null) 'createdAt': createdAt,
      if (json != null) 'json': json,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AgentHistoryCompanion copyWith({
    Value<String>? id,
    Value<int>? createdAt,
    Value<String>? json,
    Value<int>? rowid,
  }) {
    return AgentHistoryCompanion(
      id: id ?? this.id,
      createdAt: createdAt ?? this.createdAt,
      json: json ?? this.json,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (createdAt.present) {
      map['createdAt'] = Variable<int>(createdAt.value);
    }
    if (json.present) {
      map['json'] = Variable<String>(json.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AgentHistoryCompanion(')
          ..write('id: $id, ')
          ..write('createdAt: $createdAt, ')
          ..write('json: $json, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class AgentConnections extends Table
    with TableInfo<AgentConnections, AgentConnectionRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  AgentConnections(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _scopesMeta = const VerificationMeta('scopes');
  late final GeneratedColumn<String> scopes = GeneratedColumn<String>(
    'scopes',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _hiddenAccountIdsMeta = const VerificationMeta(
    'hiddenAccountIds',
  );
  late final GeneratedColumn<String> hiddenAccountIds = GeneratedColumn<String>(
    'hiddenAccountIds',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _hideNotesMeta = const VerificationMeta(
    'hideNotes',
  );
  late final GeneratedColumn<int> hideNotes = GeneratedColumn<int>(
    'hideNotes',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _askOnPhoneMeta = const VerificationMeta(
    'askOnPhone',
  );
  late final GeneratedColumn<int> askOnPhone = GeneratedColumn<int>(
    'askOnPhone',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _keyHashMeta = const VerificationMeta(
    'keyHash',
  );
  late final GeneratedColumn<String> keyHash = GeneratedColumn<String>(
    'keyHash',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'createdAt',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _lastUsedAtMeta = const VerificationMeta(
    'lastUsedAt',
  );
  late final GeneratedColumn<int> lastUsedAt = GeneratedColumn<int>(
    'lastUsedAt',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _revokedAtMeta = const VerificationMeta(
    'revokedAt',
  );
  late final GeneratedColumn<int> revokedAt = GeneratedColumn<int>(
    'revokedAt',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    scopes,
    hiddenAccountIds,
    hideNotes,
    askOnPhone,
    keyHash,
    createdAt,
    lastUsedAt,
    revokedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'agent_connections';
  @override
  VerificationContext validateIntegrity(
    Insertable<AgentConnectionRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('scopes')) {
      context.handle(
        _scopesMeta,
        scopes.isAcceptableOrUnknown(data['scopes']!, _scopesMeta),
      );
    } else if (isInserting) {
      context.missing(_scopesMeta);
    }
    if (data.containsKey('hiddenAccountIds')) {
      context.handle(
        _hiddenAccountIdsMeta,
        hiddenAccountIds.isAcceptableOrUnknown(
          data['hiddenAccountIds']!,
          _hiddenAccountIdsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_hiddenAccountIdsMeta);
    }
    if (data.containsKey('hideNotes')) {
      context.handle(
        _hideNotesMeta,
        hideNotes.isAcceptableOrUnknown(data['hideNotes']!, _hideNotesMeta),
      );
    } else if (isInserting) {
      context.missing(_hideNotesMeta);
    }
    if (data.containsKey('askOnPhone')) {
      context.handle(
        _askOnPhoneMeta,
        askOnPhone.isAcceptableOrUnknown(data['askOnPhone']!, _askOnPhoneMeta),
      );
    } else if (isInserting) {
      context.missing(_askOnPhoneMeta);
    }
    if (data.containsKey('keyHash')) {
      context.handle(
        _keyHashMeta,
        keyHash.isAcceptableOrUnknown(data['keyHash']!, _keyHashMeta),
      );
    } else if (isInserting) {
      context.missing(_keyHashMeta);
    }
    if (data.containsKey('createdAt')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['createdAt']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('lastUsedAt')) {
      context.handle(
        _lastUsedAtMeta,
        lastUsedAt.isAcceptableOrUnknown(data['lastUsedAt']!, _lastUsedAtMeta),
      );
    }
    if (data.containsKey('revokedAt')) {
      context.handle(
        _revokedAtMeta,
        revokedAt.isAcceptableOrUnknown(data['revokedAt']!, _revokedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AgentConnectionRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AgentConnectionRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      scopes: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}scopes'],
      )!,
      hiddenAccountIds: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}hiddenAccountIds'],
      )!,
      hideNotes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}hideNotes'],
      )!,
      askOnPhone: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}askOnPhone'],
      )!,
      keyHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}keyHash'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}createdAt'],
      )!,
      lastUsedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}lastUsedAt'],
      ),
      revokedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}revokedAt'],
      ),
    );
  }

  @override
  AgentConnections createAlias(String alias) {
    return AgentConnections(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(id)'];
  @override
  bool get dontWriteConstraints => true;
}

class AgentConnectionRow extends DataClass
    implements Insertable<AgentConnectionRow> {
  final String id;
  final String name;
  final String scopes;
  final String hiddenAccountIds;
  final int hideNotes;
  final int askOnPhone;
  final String keyHash;
  final int createdAt;
  final int? lastUsedAt;
  final int? revokedAt;
  const AgentConnectionRow({
    required this.id,
    required this.name,
    required this.scopes,
    required this.hiddenAccountIds,
    required this.hideNotes,
    required this.askOnPhone,
    required this.keyHash,
    required this.createdAt,
    this.lastUsedAt,
    this.revokedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name'] = Variable<String>(name);
    map['scopes'] = Variable<String>(scopes);
    map['hiddenAccountIds'] = Variable<String>(hiddenAccountIds);
    map['hideNotes'] = Variable<int>(hideNotes);
    map['askOnPhone'] = Variable<int>(askOnPhone);
    map['keyHash'] = Variable<String>(keyHash);
    map['createdAt'] = Variable<int>(createdAt);
    if (!nullToAbsent || lastUsedAt != null) {
      map['lastUsedAt'] = Variable<int>(lastUsedAt);
    }
    if (!nullToAbsent || revokedAt != null) {
      map['revokedAt'] = Variable<int>(revokedAt);
    }
    return map;
  }

  AgentConnectionsCompanion toCompanion(bool nullToAbsent) {
    return AgentConnectionsCompanion(
      id: Value(id),
      name: Value(name),
      scopes: Value(scopes),
      hiddenAccountIds: Value(hiddenAccountIds),
      hideNotes: Value(hideNotes),
      askOnPhone: Value(askOnPhone),
      keyHash: Value(keyHash),
      createdAt: Value(createdAt),
      lastUsedAt: lastUsedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastUsedAt),
      revokedAt: revokedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(revokedAt),
    );
  }

  factory AgentConnectionRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AgentConnectionRow(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      scopes: serializer.fromJson<String>(json['scopes']),
      hiddenAccountIds: serializer.fromJson<String>(json['hiddenAccountIds']),
      hideNotes: serializer.fromJson<int>(json['hideNotes']),
      askOnPhone: serializer.fromJson<int>(json['askOnPhone']),
      keyHash: serializer.fromJson<String>(json['keyHash']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      lastUsedAt: serializer.fromJson<int?>(json['lastUsedAt']),
      revokedAt: serializer.fromJson<int?>(json['revokedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String>(name),
      'scopes': serializer.toJson<String>(scopes),
      'hiddenAccountIds': serializer.toJson<String>(hiddenAccountIds),
      'hideNotes': serializer.toJson<int>(hideNotes),
      'askOnPhone': serializer.toJson<int>(askOnPhone),
      'keyHash': serializer.toJson<String>(keyHash),
      'createdAt': serializer.toJson<int>(createdAt),
      'lastUsedAt': serializer.toJson<int?>(lastUsedAt),
      'revokedAt': serializer.toJson<int?>(revokedAt),
    };
  }

  AgentConnectionRow copyWith({
    String? id,
    String? name,
    String? scopes,
    String? hiddenAccountIds,
    int? hideNotes,
    int? askOnPhone,
    String? keyHash,
    int? createdAt,
    Value<int?> lastUsedAt = const Value.absent(),
    Value<int?> revokedAt = const Value.absent(),
  }) => AgentConnectionRow(
    id: id ?? this.id,
    name: name ?? this.name,
    scopes: scopes ?? this.scopes,
    hiddenAccountIds: hiddenAccountIds ?? this.hiddenAccountIds,
    hideNotes: hideNotes ?? this.hideNotes,
    askOnPhone: askOnPhone ?? this.askOnPhone,
    keyHash: keyHash ?? this.keyHash,
    createdAt: createdAt ?? this.createdAt,
    lastUsedAt: lastUsedAt.present ? lastUsedAt.value : this.lastUsedAt,
    revokedAt: revokedAt.present ? revokedAt.value : this.revokedAt,
  );
  AgentConnectionRow copyWithCompanion(AgentConnectionsCompanion data) {
    return AgentConnectionRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      scopes: data.scopes.present ? data.scopes.value : this.scopes,
      hiddenAccountIds: data.hiddenAccountIds.present
          ? data.hiddenAccountIds.value
          : this.hiddenAccountIds,
      hideNotes: data.hideNotes.present ? data.hideNotes.value : this.hideNotes,
      askOnPhone: data.askOnPhone.present
          ? data.askOnPhone.value
          : this.askOnPhone,
      keyHash: data.keyHash.present ? data.keyHash.value : this.keyHash,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      lastUsedAt: data.lastUsedAt.present
          ? data.lastUsedAt.value
          : this.lastUsedAt,
      revokedAt: data.revokedAt.present ? data.revokedAt.value : this.revokedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AgentConnectionRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('scopes: $scopes, ')
          ..write('hiddenAccountIds: $hiddenAccountIds, ')
          ..write('hideNotes: $hideNotes, ')
          ..write('askOnPhone: $askOnPhone, ')
          ..write('keyHash: $keyHash, ')
          ..write('createdAt: $createdAt, ')
          ..write('lastUsedAt: $lastUsedAt, ')
          ..write('revokedAt: $revokedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    scopes,
    hiddenAccountIds,
    hideNotes,
    askOnPhone,
    keyHash,
    createdAt,
    lastUsedAt,
    revokedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AgentConnectionRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.scopes == this.scopes &&
          other.hiddenAccountIds == this.hiddenAccountIds &&
          other.hideNotes == this.hideNotes &&
          other.askOnPhone == this.askOnPhone &&
          other.keyHash == this.keyHash &&
          other.createdAt == this.createdAt &&
          other.lastUsedAt == this.lastUsedAt &&
          other.revokedAt == this.revokedAt);
}

class AgentConnectionsCompanion extends UpdateCompanion<AgentConnectionRow> {
  final Value<String> id;
  final Value<String> name;
  final Value<String> scopes;
  final Value<String> hiddenAccountIds;
  final Value<int> hideNotes;
  final Value<int> askOnPhone;
  final Value<String> keyHash;
  final Value<int> createdAt;
  final Value<int?> lastUsedAt;
  final Value<int?> revokedAt;
  final Value<int> rowid;
  const AgentConnectionsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.scopes = const Value.absent(),
    this.hiddenAccountIds = const Value.absent(),
    this.hideNotes = const Value.absent(),
    this.askOnPhone = const Value.absent(),
    this.keyHash = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.lastUsedAt = const Value.absent(),
    this.revokedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AgentConnectionsCompanion.insert({
    required String id,
    required String name,
    required String scopes,
    required String hiddenAccountIds,
    required int hideNotes,
    required int askOnPhone,
    required String keyHash,
    required int createdAt,
    this.lastUsedAt = const Value.absent(),
    this.revokedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name),
       scopes = Value(scopes),
       hiddenAccountIds = Value(hiddenAccountIds),
       hideNotes = Value(hideNotes),
       askOnPhone = Value(askOnPhone),
       keyHash = Value(keyHash),
       createdAt = Value(createdAt);
  static Insertable<AgentConnectionRow> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<String>? scopes,
    Expression<String>? hiddenAccountIds,
    Expression<int>? hideNotes,
    Expression<int>? askOnPhone,
    Expression<String>? keyHash,
    Expression<int>? createdAt,
    Expression<int>? lastUsedAt,
    Expression<int>? revokedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (scopes != null) 'scopes': scopes,
      if (hiddenAccountIds != null) 'hiddenAccountIds': hiddenAccountIds,
      if (hideNotes != null) 'hideNotes': hideNotes,
      if (askOnPhone != null) 'askOnPhone': askOnPhone,
      if (keyHash != null) 'keyHash': keyHash,
      if (createdAt != null) 'createdAt': createdAt,
      if (lastUsedAt != null) 'lastUsedAt': lastUsedAt,
      if (revokedAt != null) 'revokedAt': revokedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AgentConnectionsCompanion copyWith({
    Value<String>? id,
    Value<String>? name,
    Value<String>? scopes,
    Value<String>? hiddenAccountIds,
    Value<int>? hideNotes,
    Value<int>? askOnPhone,
    Value<String>? keyHash,
    Value<int>? createdAt,
    Value<int?>? lastUsedAt,
    Value<int?>? revokedAt,
    Value<int>? rowid,
  }) {
    return AgentConnectionsCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      scopes: scopes ?? this.scopes,
      hiddenAccountIds: hiddenAccountIds ?? this.hiddenAccountIds,
      hideNotes: hideNotes ?? this.hideNotes,
      askOnPhone: askOnPhone ?? this.askOnPhone,
      keyHash: keyHash ?? this.keyHash,
      createdAt: createdAt ?? this.createdAt,
      lastUsedAt: lastUsedAt ?? this.lastUsedAt,
      revokedAt: revokedAt ?? this.revokedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (scopes.present) {
      map['scopes'] = Variable<String>(scopes.value);
    }
    if (hiddenAccountIds.present) {
      map['hiddenAccountIds'] = Variable<String>(hiddenAccountIds.value);
    }
    if (hideNotes.present) {
      map['hideNotes'] = Variable<int>(hideNotes.value);
    }
    if (askOnPhone.present) {
      map['askOnPhone'] = Variable<int>(askOnPhone.value);
    }
    if (keyHash.present) {
      map['keyHash'] = Variable<String>(keyHash.value);
    }
    if (createdAt.present) {
      map['createdAt'] = Variable<int>(createdAt.value);
    }
    if (lastUsedAt.present) {
      map['lastUsedAt'] = Variable<int>(lastUsedAt.value);
    }
    if (revokedAt.present) {
      map['revokedAt'] = Variable<int>(revokedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AgentConnectionsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('scopes: $scopes, ')
          ..write('hiddenAccountIds: $hiddenAccountIds, ')
          ..write('hideNotes: $hideNotes, ')
          ..write('askOnPhone: $askOnPhone, ')
          ..write('keyHash: $keyHash, ')
          ..write('createdAt: $createdAt, ')
          ..write('lastUsedAt: $lastUsedAt, ')
          ..write('revokedAt: $revokedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class AgentRemoteGrants extends Table
    with TableInfo<AgentRemoteGrants, AgentRemoteGrantRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  AgentRemoteGrants(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL PRIMARY KEY',
  );
  static const VerificationMeta _issuerMeta = const VerificationMeta('issuer');
  late final GeneratedColumn<String> issuer = GeneratedColumn<String>(
    'issuer',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _installIdMeta = const VerificationMeta(
    'installId',
  );
  late final GeneratedColumn<String> installId = GeneratedColumn<String>(
    'installId',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _clientIdMeta = const VerificationMeta(
    'clientId',
  );
  late final GeneratedColumn<String> clientId = GeneratedColumn<String>(
    'clientId',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _clientLabelMeta = const VerificationMeta(
    'clientLabel',
  );
  late final GeneratedColumn<String> clientLabel = GeneratedColumn<String>(
    'clientLabel',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _accountIdsMeta = const VerificationMeta(
    'accountIds',
  );
  late final GeneratedColumn<String> accountIds = GeneratedColumn<String>(
    'accountIds',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _hideNotesMeta = const VerificationMeta(
    'hideNotes',
  );
  late final GeneratedColumn<bool> hideNotes = GeneratedColumn<bool>(
    'hideNotes',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'createdAt',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _activatedAtMeta = const VerificationMeta(
    'activatedAt',
  );
  late final GeneratedColumn<int> activatedAt = GeneratedColumn<int>(
    'activatedAt',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _lastUsedAtMeta = const VerificationMeta(
    'lastUsedAt',
  );
  late final GeneratedColumn<int> lastUsedAt = GeneratedColumn<int>(
    'lastUsedAt',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _revokedAtMeta = const VerificationMeta(
    'revokedAt',
  );
  late final GeneratedColumn<int> revokedAt = GeneratedColumn<int>(
    'revokedAt',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    issuer,
    installId,
    clientId,
    clientLabel,
    accountIds,
    hideNotes,
    createdAt,
    activatedAt,
    lastUsedAt,
    revokedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'agent_remote_grants';
  @override
  VerificationContext validateIntegrity(
    Insertable<AgentRemoteGrantRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('issuer')) {
      context.handle(
        _issuerMeta,
        issuer.isAcceptableOrUnknown(data['issuer']!, _issuerMeta),
      );
    } else if (isInserting) {
      context.missing(_issuerMeta);
    }
    if (data.containsKey('installId')) {
      context.handle(
        _installIdMeta,
        installId.isAcceptableOrUnknown(data['installId']!, _installIdMeta),
      );
    } else if (isInserting) {
      context.missing(_installIdMeta);
    }
    if (data.containsKey('clientId')) {
      context.handle(
        _clientIdMeta,
        clientId.isAcceptableOrUnknown(data['clientId']!, _clientIdMeta),
      );
    } else if (isInserting) {
      context.missing(_clientIdMeta);
    }
    if (data.containsKey('clientLabel')) {
      context.handle(
        _clientLabelMeta,
        clientLabel.isAcceptableOrUnknown(
          data['clientLabel']!,
          _clientLabelMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_clientLabelMeta);
    }
    if (data.containsKey('accountIds')) {
      context.handle(
        _accountIdsMeta,
        accountIds.isAcceptableOrUnknown(data['accountIds']!, _accountIdsMeta),
      );
    } else if (isInserting) {
      context.missing(_accountIdsMeta);
    }
    if (data.containsKey('hideNotes')) {
      context.handle(
        _hideNotesMeta,
        hideNotes.isAcceptableOrUnknown(data['hideNotes']!, _hideNotesMeta),
      );
    } else if (isInserting) {
      context.missing(_hideNotesMeta);
    }
    if (data.containsKey('createdAt')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['createdAt']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('activatedAt')) {
      context.handle(
        _activatedAtMeta,
        activatedAt.isAcceptableOrUnknown(
          data['activatedAt']!,
          _activatedAtMeta,
        ),
      );
    }
    if (data.containsKey('lastUsedAt')) {
      context.handle(
        _lastUsedAtMeta,
        lastUsedAt.isAcceptableOrUnknown(data['lastUsedAt']!, _lastUsedAtMeta),
      );
    }
    if (data.containsKey('revokedAt')) {
      context.handle(
        _revokedAtMeta,
        revokedAt.isAcceptableOrUnknown(data['revokedAt']!, _revokedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AgentRemoteGrantRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AgentRemoteGrantRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      issuer: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}issuer'],
      )!,
      installId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}installId'],
      )!,
      clientId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}clientId'],
      )!,
      clientLabel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}clientLabel'],
      )!,
      accountIds: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}accountIds'],
      )!,
      hideNotes: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}hideNotes'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}createdAt'],
      )!,
      activatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}activatedAt'],
      ),
      lastUsedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}lastUsedAt'],
      ),
      revokedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}revokedAt'],
      ),
    );
  }

  @override
  AgentRemoteGrants createAlias(String alias) {
    return AgentRemoteGrants(attachedDatabase, alias);
  }

  @override
  bool get dontWriteConstraints => true;
}

class AgentRemoteGrantRow extends DataClass
    implements Insertable<AgentRemoteGrantRow> {
  final String id;
  final String issuer;
  final String installId;
  final String clientId;
  final String clientLabel;
  final String accountIds;
  final bool hideNotes;
  final int createdAt;
  final int? activatedAt;
  final int? lastUsedAt;
  final int? revokedAt;
  const AgentRemoteGrantRow({
    required this.id,
    required this.issuer,
    required this.installId,
    required this.clientId,
    required this.clientLabel,
    required this.accountIds,
    required this.hideNotes,
    required this.createdAt,
    this.activatedAt,
    this.lastUsedAt,
    this.revokedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['issuer'] = Variable<String>(issuer);
    map['installId'] = Variable<String>(installId);
    map['clientId'] = Variable<String>(clientId);
    map['clientLabel'] = Variable<String>(clientLabel);
    map['accountIds'] = Variable<String>(accountIds);
    map['hideNotes'] = Variable<bool>(hideNotes);
    map['createdAt'] = Variable<int>(createdAt);
    if (!nullToAbsent || activatedAt != null) {
      map['activatedAt'] = Variable<int>(activatedAt);
    }
    if (!nullToAbsent || lastUsedAt != null) {
      map['lastUsedAt'] = Variable<int>(lastUsedAt);
    }
    if (!nullToAbsent || revokedAt != null) {
      map['revokedAt'] = Variable<int>(revokedAt);
    }
    return map;
  }

  AgentRemoteGrantsCompanion toCompanion(bool nullToAbsent) {
    return AgentRemoteGrantsCompanion(
      id: Value(id),
      issuer: Value(issuer),
      installId: Value(installId),
      clientId: Value(clientId),
      clientLabel: Value(clientLabel),
      accountIds: Value(accountIds),
      hideNotes: Value(hideNotes),
      createdAt: Value(createdAt),
      activatedAt: activatedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(activatedAt),
      lastUsedAt: lastUsedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastUsedAt),
      revokedAt: revokedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(revokedAt),
    );
  }

  factory AgentRemoteGrantRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AgentRemoteGrantRow(
      id: serializer.fromJson<String>(json['id']),
      issuer: serializer.fromJson<String>(json['issuer']),
      installId: serializer.fromJson<String>(json['installId']),
      clientId: serializer.fromJson<String>(json['clientId']),
      clientLabel: serializer.fromJson<String>(json['clientLabel']),
      accountIds: serializer.fromJson<String>(json['accountIds']),
      hideNotes: serializer.fromJson<bool>(json['hideNotes']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      activatedAt: serializer.fromJson<int?>(json['activatedAt']),
      lastUsedAt: serializer.fromJson<int?>(json['lastUsedAt']),
      revokedAt: serializer.fromJson<int?>(json['revokedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'issuer': serializer.toJson<String>(issuer),
      'installId': serializer.toJson<String>(installId),
      'clientId': serializer.toJson<String>(clientId),
      'clientLabel': serializer.toJson<String>(clientLabel),
      'accountIds': serializer.toJson<String>(accountIds),
      'hideNotes': serializer.toJson<bool>(hideNotes),
      'createdAt': serializer.toJson<int>(createdAt),
      'activatedAt': serializer.toJson<int?>(activatedAt),
      'lastUsedAt': serializer.toJson<int?>(lastUsedAt),
      'revokedAt': serializer.toJson<int?>(revokedAt),
    };
  }

  AgentRemoteGrantRow copyWith({
    String? id,
    String? issuer,
    String? installId,
    String? clientId,
    String? clientLabel,
    String? accountIds,
    bool? hideNotes,
    int? createdAt,
    Value<int?> activatedAt = const Value.absent(),
    Value<int?> lastUsedAt = const Value.absent(),
    Value<int?> revokedAt = const Value.absent(),
  }) => AgentRemoteGrantRow(
    id: id ?? this.id,
    issuer: issuer ?? this.issuer,
    installId: installId ?? this.installId,
    clientId: clientId ?? this.clientId,
    clientLabel: clientLabel ?? this.clientLabel,
    accountIds: accountIds ?? this.accountIds,
    hideNotes: hideNotes ?? this.hideNotes,
    createdAt: createdAt ?? this.createdAt,
    activatedAt: activatedAt.present ? activatedAt.value : this.activatedAt,
    lastUsedAt: lastUsedAt.present ? lastUsedAt.value : this.lastUsedAt,
    revokedAt: revokedAt.present ? revokedAt.value : this.revokedAt,
  );
  AgentRemoteGrantRow copyWithCompanion(AgentRemoteGrantsCompanion data) {
    return AgentRemoteGrantRow(
      id: data.id.present ? data.id.value : this.id,
      issuer: data.issuer.present ? data.issuer.value : this.issuer,
      installId: data.installId.present ? data.installId.value : this.installId,
      clientId: data.clientId.present ? data.clientId.value : this.clientId,
      clientLabel: data.clientLabel.present
          ? data.clientLabel.value
          : this.clientLabel,
      accountIds: data.accountIds.present
          ? data.accountIds.value
          : this.accountIds,
      hideNotes: data.hideNotes.present ? data.hideNotes.value : this.hideNotes,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      activatedAt: data.activatedAt.present
          ? data.activatedAt.value
          : this.activatedAt,
      lastUsedAt: data.lastUsedAt.present
          ? data.lastUsedAt.value
          : this.lastUsedAt,
      revokedAt: data.revokedAt.present ? data.revokedAt.value : this.revokedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AgentRemoteGrantRow(')
          ..write('id: $id, ')
          ..write('issuer: $issuer, ')
          ..write('installId: $installId, ')
          ..write('clientId: $clientId, ')
          ..write('clientLabel: $clientLabel, ')
          ..write('accountIds: $accountIds, ')
          ..write('hideNotes: $hideNotes, ')
          ..write('createdAt: $createdAt, ')
          ..write('activatedAt: $activatedAt, ')
          ..write('lastUsedAt: $lastUsedAt, ')
          ..write('revokedAt: $revokedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    issuer,
    installId,
    clientId,
    clientLabel,
    accountIds,
    hideNotes,
    createdAt,
    activatedAt,
    lastUsedAt,
    revokedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AgentRemoteGrantRow &&
          other.id == this.id &&
          other.issuer == this.issuer &&
          other.installId == this.installId &&
          other.clientId == this.clientId &&
          other.clientLabel == this.clientLabel &&
          other.accountIds == this.accountIds &&
          other.hideNotes == this.hideNotes &&
          other.createdAt == this.createdAt &&
          other.activatedAt == this.activatedAt &&
          other.lastUsedAt == this.lastUsedAt &&
          other.revokedAt == this.revokedAt);
}

class AgentRemoteGrantsCompanion extends UpdateCompanion<AgentRemoteGrantRow> {
  final Value<String> id;
  final Value<String> issuer;
  final Value<String> installId;
  final Value<String> clientId;
  final Value<String> clientLabel;
  final Value<String> accountIds;
  final Value<bool> hideNotes;
  final Value<int> createdAt;
  final Value<int?> activatedAt;
  final Value<int?> lastUsedAt;
  final Value<int?> revokedAt;
  final Value<int> rowid;
  const AgentRemoteGrantsCompanion({
    this.id = const Value.absent(),
    this.issuer = const Value.absent(),
    this.installId = const Value.absent(),
    this.clientId = const Value.absent(),
    this.clientLabel = const Value.absent(),
    this.accountIds = const Value.absent(),
    this.hideNotes = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.activatedAt = const Value.absent(),
    this.lastUsedAt = const Value.absent(),
    this.revokedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AgentRemoteGrantsCompanion.insert({
    required String id,
    required String issuer,
    required String installId,
    required String clientId,
    required String clientLabel,
    required String accountIds,
    required bool hideNotes,
    required int createdAt,
    this.activatedAt = const Value.absent(),
    this.lastUsedAt = const Value.absent(),
    this.revokedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       issuer = Value(issuer),
       installId = Value(installId),
       clientId = Value(clientId),
       clientLabel = Value(clientLabel),
       accountIds = Value(accountIds),
       hideNotes = Value(hideNotes),
       createdAt = Value(createdAt);
  static Insertable<AgentRemoteGrantRow> custom({
    Expression<String>? id,
    Expression<String>? issuer,
    Expression<String>? installId,
    Expression<String>? clientId,
    Expression<String>? clientLabel,
    Expression<String>? accountIds,
    Expression<bool>? hideNotes,
    Expression<int>? createdAt,
    Expression<int>? activatedAt,
    Expression<int>? lastUsedAt,
    Expression<int>? revokedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (issuer != null) 'issuer': issuer,
      if (installId != null) 'installId': installId,
      if (clientId != null) 'clientId': clientId,
      if (clientLabel != null) 'clientLabel': clientLabel,
      if (accountIds != null) 'accountIds': accountIds,
      if (hideNotes != null) 'hideNotes': hideNotes,
      if (createdAt != null) 'createdAt': createdAt,
      if (activatedAt != null) 'activatedAt': activatedAt,
      if (lastUsedAt != null) 'lastUsedAt': lastUsedAt,
      if (revokedAt != null) 'revokedAt': revokedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AgentRemoteGrantsCompanion copyWith({
    Value<String>? id,
    Value<String>? issuer,
    Value<String>? installId,
    Value<String>? clientId,
    Value<String>? clientLabel,
    Value<String>? accountIds,
    Value<bool>? hideNotes,
    Value<int>? createdAt,
    Value<int?>? activatedAt,
    Value<int?>? lastUsedAt,
    Value<int?>? revokedAt,
    Value<int>? rowid,
  }) {
    return AgentRemoteGrantsCompanion(
      id: id ?? this.id,
      issuer: issuer ?? this.issuer,
      installId: installId ?? this.installId,
      clientId: clientId ?? this.clientId,
      clientLabel: clientLabel ?? this.clientLabel,
      accountIds: accountIds ?? this.accountIds,
      hideNotes: hideNotes ?? this.hideNotes,
      createdAt: createdAt ?? this.createdAt,
      activatedAt: activatedAt ?? this.activatedAt,
      lastUsedAt: lastUsedAt ?? this.lastUsedAt,
      revokedAt: revokedAt ?? this.revokedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (issuer.present) {
      map['issuer'] = Variable<String>(issuer.value);
    }
    if (installId.present) {
      map['installId'] = Variable<String>(installId.value);
    }
    if (clientId.present) {
      map['clientId'] = Variable<String>(clientId.value);
    }
    if (clientLabel.present) {
      map['clientLabel'] = Variable<String>(clientLabel.value);
    }
    if (accountIds.present) {
      map['accountIds'] = Variable<String>(accountIds.value);
    }
    if (hideNotes.present) {
      map['hideNotes'] = Variable<bool>(hideNotes.value);
    }
    if (createdAt.present) {
      map['createdAt'] = Variable<int>(createdAt.value);
    }
    if (activatedAt.present) {
      map['activatedAt'] = Variable<int>(activatedAt.value);
    }
    if (lastUsedAt.present) {
      map['lastUsedAt'] = Variable<int>(lastUsedAt.value);
    }
    if (revokedAt.present) {
      map['revokedAt'] = Variable<int>(revokedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AgentRemoteGrantsCompanion(')
          ..write('id: $id, ')
          ..write('issuer: $issuer, ')
          ..write('installId: $installId, ')
          ..write('clientId: $clientId, ')
          ..write('clientLabel: $clientLabel, ')
          ..write('accountIds: $accountIds, ')
          ..write('hideNotes: $hideNotes, ')
          ..write('createdAt: $createdAt, ')
          ..write('activatedAt: $activatedAt, ')
          ..write('lastUsedAt: $lastUsedAt, ')
          ..write('revokedAt: $revokedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class AgentRemoteActivity extends Table
    with TableInfo<AgentRemoteActivity, AgentRemoteActivityRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  AgentRemoteActivity(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    $customConstraints: 'NOT NULL PRIMARY KEY AUTOINCREMENT',
  );
  static const VerificationMeta _grantIdMeta = const VerificationMeta(
    'grantId',
  );
  late final GeneratedColumn<String> grantId = GeneratedColumn<String>(
    'grantId',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _clientLabelMeta = const VerificationMeta(
    'clientLabel',
  );
  late final GeneratedColumn<String> clientLabel = GeneratedColumn<String>(
    'clientLabel',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _toolMeta = const VerificationMeta('tool');
  late final GeneratedColumn<String> tool = GeneratedColumn<String>(
    'tool',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _outcomeMeta = const VerificationMeta(
    'outcome',
  );
  late final GeneratedColumn<String> outcome = GeneratedColumn<String>(
    'outcome',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'createdAt',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    grantId,
    clientLabel,
    tool,
    outcome,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'agent_remote_activity';
  @override
  VerificationContext validateIntegrity(
    Insertable<AgentRemoteActivityRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('grantId')) {
      context.handle(
        _grantIdMeta,
        grantId.isAcceptableOrUnknown(data['grantId']!, _grantIdMeta),
      );
    } else if (isInserting) {
      context.missing(_grantIdMeta);
    }
    if (data.containsKey('clientLabel')) {
      context.handle(
        _clientLabelMeta,
        clientLabel.isAcceptableOrUnknown(
          data['clientLabel']!,
          _clientLabelMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_clientLabelMeta);
    }
    if (data.containsKey('tool')) {
      context.handle(
        _toolMeta,
        tool.isAcceptableOrUnknown(data['tool']!, _toolMeta),
      );
    } else if (isInserting) {
      context.missing(_toolMeta);
    }
    if (data.containsKey('outcome')) {
      context.handle(
        _outcomeMeta,
        outcome.isAcceptableOrUnknown(data['outcome']!, _outcomeMeta),
      );
    } else if (isInserting) {
      context.missing(_outcomeMeta);
    }
    if (data.containsKey('createdAt')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['createdAt']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AgentRemoteActivityRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AgentRemoteActivityRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      grantId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}grantId'],
      )!,
      clientLabel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}clientLabel'],
      )!,
      tool: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}tool'],
      )!,
      outcome: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}outcome'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}createdAt'],
      )!,
    );
  }

  @override
  AgentRemoteActivity createAlias(String alias) {
    return AgentRemoteActivity(attachedDatabase, alias);
  }

  @override
  bool get dontWriteConstraints => true;
}

class AgentRemoteActivityRow extends DataClass
    implements Insertable<AgentRemoteActivityRow> {
  final int id;
  final String grantId;
  final String clientLabel;
  final String tool;
  final String outcome;
  final int createdAt;
  const AgentRemoteActivityRow({
    required this.id,
    required this.grantId,
    required this.clientLabel,
    required this.tool,
    required this.outcome,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['grantId'] = Variable<String>(grantId);
    map['clientLabel'] = Variable<String>(clientLabel);
    map['tool'] = Variable<String>(tool);
    map['outcome'] = Variable<String>(outcome);
    map['createdAt'] = Variable<int>(createdAt);
    return map;
  }

  AgentRemoteActivityCompanion toCompanion(bool nullToAbsent) {
    return AgentRemoteActivityCompanion(
      id: Value(id),
      grantId: Value(grantId),
      clientLabel: Value(clientLabel),
      tool: Value(tool),
      outcome: Value(outcome),
      createdAt: Value(createdAt),
    );
  }

  factory AgentRemoteActivityRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AgentRemoteActivityRow(
      id: serializer.fromJson<int>(json['id']),
      grantId: serializer.fromJson<String>(json['grantId']),
      clientLabel: serializer.fromJson<String>(json['clientLabel']),
      tool: serializer.fromJson<String>(json['tool']),
      outcome: serializer.fromJson<String>(json['outcome']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'grantId': serializer.toJson<String>(grantId),
      'clientLabel': serializer.toJson<String>(clientLabel),
      'tool': serializer.toJson<String>(tool),
      'outcome': serializer.toJson<String>(outcome),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  AgentRemoteActivityRow copyWith({
    int? id,
    String? grantId,
    String? clientLabel,
    String? tool,
    String? outcome,
    int? createdAt,
  }) => AgentRemoteActivityRow(
    id: id ?? this.id,
    grantId: grantId ?? this.grantId,
    clientLabel: clientLabel ?? this.clientLabel,
    tool: tool ?? this.tool,
    outcome: outcome ?? this.outcome,
    createdAt: createdAt ?? this.createdAt,
  );
  AgentRemoteActivityRow copyWithCompanion(AgentRemoteActivityCompanion data) {
    return AgentRemoteActivityRow(
      id: data.id.present ? data.id.value : this.id,
      grantId: data.grantId.present ? data.grantId.value : this.grantId,
      clientLabel: data.clientLabel.present
          ? data.clientLabel.value
          : this.clientLabel,
      tool: data.tool.present ? data.tool.value : this.tool,
      outcome: data.outcome.present ? data.outcome.value : this.outcome,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AgentRemoteActivityRow(')
          ..write('id: $id, ')
          ..write('grantId: $grantId, ')
          ..write('clientLabel: $clientLabel, ')
          ..write('tool: $tool, ')
          ..write('outcome: $outcome, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, grantId, clientLabel, tool, outcome, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AgentRemoteActivityRow &&
          other.id == this.id &&
          other.grantId == this.grantId &&
          other.clientLabel == this.clientLabel &&
          other.tool == this.tool &&
          other.outcome == this.outcome &&
          other.createdAt == this.createdAt);
}

class AgentRemoteActivityCompanion
    extends UpdateCompanion<AgentRemoteActivityRow> {
  final Value<int> id;
  final Value<String> grantId;
  final Value<String> clientLabel;
  final Value<String> tool;
  final Value<String> outcome;
  final Value<int> createdAt;
  const AgentRemoteActivityCompanion({
    this.id = const Value.absent(),
    this.grantId = const Value.absent(),
    this.clientLabel = const Value.absent(),
    this.tool = const Value.absent(),
    this.outcome = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  AgentRemoteActivityCompanion.insert({
    this.id = const Value.absent(),
    required String grantId,
    required String clientLabel,
    required String tool,
    required String outcome,
    required int createdAt,
  }) : grantId = Value(grantId),
       clientLabel = Value(clientLabel),
       tool = Value(tool),
       outcome = Value(outcome),
       createdAt = Value(createdAt);
  static Insertable<AgentRemoteActivityRow> custom({
    Expression<int>? id,
    Expression<String>? grantId,
    Expression<String>? clientLabel,
    Expression<String>? tool,
    Expression<String>? outcome,
    Expression<int>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (grantId != null) 'grantId': grantId,
      if (clientLabel != null) 'clientLabel': clientLabel,
      if (tool != null) 'tool': tool,
      if (outcome != null) 'outcome': outcome,
      if (createdAt != null) 'createdAt': createdAt,
    });
  }

  AgentRemoteActivityCompanion copyWith({
    Value<int>? id,
    Value<String>? grantId,
    Value<String>? clientLabel,
    Value<String>? tool,
    Value<String>? outcome,
    Value<int>? createdAt,
  }) {
    return AgentRemoteActivityCompanion(
      id: id ?? this.id,
      grantId: grantId ?? this.grantId,
      clientLabel: clientLabel ?? this.clientLabel,
      tool: tool ?? this.tool,
      outcome: outcome ?? this.outcome,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (grantId.present) {
      map['grantId'] = Variable<String>(grantId.value);
    }
    if (clientLabel.present) {
      map['clientLabel'] = Variable<String>(clientLabel.value);
    }
    if (tool.present) {
      map['tool'] = Variable<String>(tool.value);
    }
    if (outcome.present) {
      map['outcome'] = Variable<String>(outcome.value);
    }
    if (createdAt.present) {
      map['createdAt'] = Variable<int>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AgentRemoteActivityCompanion(')
          ..write('id: $id, ')
          ..write('grantId: $grantId, ')
          ..write('clientLabel: $clientLabel, ')
          ..write('tool: $tool, ')
          ..write('outcome: $outcome, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class PaperRecords extends Table with TableInfo<PaperRecords, PaperRecordRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  PaperRecords(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _recordKeyMeta = const VerificationMeta(
    'recordKey',
  );
  late final GeneratedColumn<String> recordKey = GeneratedColumn<String>(
    'recordKey',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _jsonMeta = const VerificationMeta('json');
  late final GeneratedColumn<String> json = GeneratedColumn<String>(
    'json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [recordKey, json];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'paper_records';
  @override
  VerificationContext validateIntegrity(
    Insertable<PaperRecordRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('recordKey')) {
      context.handle(
        _recordKeyMeta,
        recordKey.isAcceptableOrUnknown(data['recordKey']!, _recordKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_recordKeyMeta);
    }
    if (data.containsKey('json')) {
      context.handle(
        _jsonMeta,
        json.isAcceptableOrUnknown(data['json']!, _jsonMeta),
      );
    } else if (isInserting) {
      context.missing(_jsonMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {recordKey};
  @override
  PaperRecordRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PaperRecordRow(
      recordKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}recordKey'],
      )!,
      json: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}json'],
      )!,
    );
  }

  @override
  PaperRecords createAlias(String alias) {
    return PaperRecords(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(recordKey)'];
  @override
  bool get dontWriteConstraints => true;
}

class PaperRecordRow extends DataClass implements Insertable<PaperRecordRow> {
  final String recordKey;
  final String json;
  const PaperRecordRow({required this.recordKey, required this.json});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['recordKey'] = Variable<String>(recordKey);
    map['json'] = Variable<String>(json);
    return map;
  }

  PaperRecordsCompanion toCompanion(bool nullToAbsent) {
    return PaperRecordsCompanion(
      recordKey: Value(recordKey),
      json: Value(json),
    );
  }

  factory PaperRecordRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PaperRecordRow(
      recordKey: serializer.fromJson<String>(json['recordKey']),
      json: serializer.fromJson<String>(json['json']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'recordKey': serializer.toJson<String>(recordKey),
      'json': serializer.toJson<String>(json),
    };
  }

  PaperRecordRow copyWith({String? recordKey, String? json}) => PaperRecordRow(
    recordKey: recordKey ?? this.recordKey,
    json: json ?? this.json,
  );
  PaperRecordRow copyWithCompanion(PaperRecordsCompanion data) {
    return PaperRecordRow(
      recordKey: data.recordKey.present ? data.recordKey.value : this.recordKey,
      json: data.json.present ? data.json.value : this.json,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PaperRecordRow(')
          ..write('recordKey: $recordKey, ')
          ..write('json: $json')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(recordKey, json);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PaperRecordRow &&
          other.recordKey == this.recordKey &&
          other.json == this.json);
}

class PaperRecordsCompanion extends UpdateCompanion<PaperRecordRow> {
  final Value<String> recordKey;
  final Value<String> json;
  final Value<int> rowid;
  const PaperRecordsCompanion({
    this.recordKey = const Value.absent(),
    this.json = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PaperRecordsCompanion.insert({
    required String recordKey,
    required String json,
    this.rowid = const Value.absent(),
  }) : recordKey = Value(recordKey),
       json = Value(json);
  static Insertable<PaperRecordRow> custom({
    Expression<String>? recordKey,
    Expression<String>? json,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (recordKey != null) 'recordKey': recordKey,
      if (json != null) 'json': json,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PaperRecordsCompanion copyWith({
    Value<String>? recordKey,
    Value<String>? json,
    Value<int>? rowid,
  }) {
    return PaperRecordsCompanion(
      recordKey: recordKey ?? this.recordKey,
      json: json ?? this.json,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (recordKey.present) {
      map['recordKey'] = Variable<String>(recordKey.value);
    }
    if (json.present) {
      map['json'] = Variable<String>(json.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PaperRecordsCompanion(')
          ..write('recordKey: $recordKey, ')
          ..write('json: $json, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class BudgetRecords extends Table
    with TableInfo<BudgetRecords, BudgetRecordRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  BudgetRecords(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _recordKeyMeta = const VerificationMeta(
    'recordKey',
  );
  late final GeneratedColumn<String> recordKey = GeneratedColumn<String>(
    'recordKey',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _jsonMeta = const VerificationMeta('json');
  late final GeneratedColumn<String> json = GeneratedColumn<String>(
    'json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [recordKey, json];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'budget_records';
  @override
  VerificationContext validateIntegrity(
    Insertable<BudgetRecordRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('recordKey')) {
      context.handle(
        _recordKeyMeta,
        recordKey.isAcceptableOrUnknown(data['recordKey']!, _recordKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_recordKeyMeta);
    }
    if (data.containsKey('json')) {
      context.handle(
        _jsonMeta,
        json.isAcceptableOrUnknown(data['json']!, _jsonMeta),
      );
    } else if (isInserting) {
      context.missing(_jsonMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {recordKey};
  @override
  BudgetRecordRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return BudgetRecordRow(
      recordKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}recordKey'],
      )!,
      json: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}json'],
      )!,
    );
  }

  @override
  BudgetRecords createAlias(String alias) {
    return BudgetRecords(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(recordKey)'];
  @override
  bool get dontWriteConstraints => true;
}

class BudgetRecordRow extends DataClass implements Insertable<BudgetRecordRow> {
  final String recordKey;
  final String json;
  const BudgetRecordRow({required this.recordKey, required this.json});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['recordKey'] = Variable<String>(recordKey);
    map['json'] = Variable<String>(json);
    return map;
  }

  BudgetRecordsCompanion toCompanion(bool nullToAbsent) {
    return BudgetRecordsCompanion(
      recordKey: Value(recordKey),
      json: Value(json),
    );
  }

  factory BudgetRecordRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return BudgetRecordRow(
      recordKey: serializer.fromJson<String>(json['recordKey']),
      json: serializer.fromJson<String>(json['json']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'recordKey': serializer.toJson<String>(recordKey),
      'json': serializer.toJson<String>(json),
    };
  }

  BudgetRecordRow copyWith({String? recordKey, String? json}) =>
      BudgetRecordRow(
        recordKey: recordKey ?? this.recordKey,
        json: json ?? this.json,
      );
  BudgetRecordRow copyWithCompanion(BudgetRecordsCompanion data) {
    return BudgetRecordRow(
      recordKey: data.recordKey.present ? data.recordKey.value : this.recordKey,
      json: data.json.present ? data.json.value : this.json,
    );
  }

  @override
  String toString() {
    return (StringBuffer('BudgetRecordRow(')
          ..write('recordKey: $recordKey, ')
          ..write('json: $json')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(recordKey, json);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is BudgetRecordRow &&
          other.recordKey == this.recordKey &&
          other.json == this.json);
}

class BudgetRecordsCompanion extends UpdateCompanion<BudgetRecordRow> {
  final Value<String> recordKey;
  final Value<String> json;
  final Value<int> rowid;
  const BudgetRecordsCompanion({
    this.recordKey = const Value.absent(),
    this.json = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  BudgetRecordsCompanion.insert({
    required String recordKey,
    required String json,
    this.rowid = const Value.absent(),
  }) : recordKey = Value(recordKey),
       json = Value(json);
  static Insertable<BudgetRecordRow> custom({
    Expression<String>? recordKey,
    Expression<String>? json,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (recordKey != null) 'recordKey': recordKey,
      if (json != null) 'json': json,
      if (rowid != null) 'rowid': rowid,
    });
  }

  BudgetRecordsCompanion copyWith({
    Value<String>? recordKey,
    Value<String>? json,
    Value<int>? rowid,
  }) {
    return BudgetRecordsCompanion(
      recordKey: recordKey ?? this.recordKey,
      json: json ?? this.json,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (recordKey.present) {
      map['recordKey'] = Variable<String>(recordKey.value);
    }
    if (json.present) {
      map['json'] = Variable<String>(json.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('BudgetRecordsCompanion(')
          ..write('recordKey: $recordKey, ')
          ..write('json: $json, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class CaptureEvents extends Table
    with TableInfo<CaptureEvents, CaptureEventRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  CaptureEvents(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _sourceKindMeta = const VerificationMeta(
    'sourceKind',
  );
  late final GeneratedColumn<String> sourceKind = GeneratedColumn<String>(
    'sourceKind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _sourceAppMeta = const VerificationMeta(
    'sourceApp',
  );
  late final GeneratedColumn<String> sourceApp = GeneratedColumn<String>(
    'sourceApp',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _senderMeta = const VerificationMeta('sender');
  late final GeneratedColumn<String> sender = GeneratedColumn<String>(
    'sender',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _deliveryKeyMeta = const VerificationMeta(
    'deliveryKey',
  );
  late final GeneratedColumn<String> deliveryKey = GeneratedColumn<String>(
    'deliveryKey',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _receivedAtMeta = const VerificationMeta(
    'receivedAt',
  );
  late final GeneratedColumn<int> receivedAt = GeneratedColumn<int>(
    'receivedAt',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _bodyMeta = const VerificationMeta('body');
  late final GeneratedColumn<String> body = GeneratedColumn<String>(
    'body',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _bodyHashMeta = const VerificationMeta(
    'bodyHash',
  );
  late final GeneratedColumn<String> bodyHash = GeneratedColumn<String>(
    'bodyHash',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _parseStatusMeta = const VerificationMeta(
    'parseStatus',
  );
  late final GeneratedColumn<String> parseStatus = GeneratedColumn<String>(
    'parseStatus',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _parseJsonMeta = const VerificationMeta(
    'parseJson',
  );
  late final GeneratedColumn<String> parseJson = GeneratedColumn<String>(
    'parseJson',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  static const VerificationMeta _itemIdMeta = const VerificationMeta('itemId');
  late final GeneratedColumn<String> itemId = GeneratedColumn<String>(
    'itemId',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    sourceKind,
    sourceApp,
    sender,
    deliveryKey,
    receivedAt,
    title,
    body,
    bodyHash,
    parseStatus,
    parseJson,
    itemId,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'capture_events';
  @override
  VerificationContext validateIntegrity(
    Insertable<CaptureEventRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('sourceKind')) {
      context.handle(
        _sourceKindMeta,
        sourceKind.isAcceptableOrUnknown(data['sourceKind']!, _sourceKindMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceKindMeta);
    }
    if (data.containsKey('sourceApp')) {
      context.handle(
        _sourceAppMeta,
        sourceApp.isAcceptableOrUnknown(data['sourceApp']!, _sourceAppMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceAppMeta);
    }
    if (data.containsKey('sender')) {
      context.handle(
        _senderMeta,
        sender.isAcceptableOrUnknown(data['sender']!, _senderMeta),
      );
    }
    if (data.containsKey('deliveryKey')) {
      context.handle(
        _deliveryKeyMeta,
        deliveryKey.isAcceptableOrUnknown(
          data['deliveryKey']!,
          _deliveryKeyMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_deliveryKeyMeta);
    }
    if (data.containsKey('receivedAt')) {
      context.handle(
        _receivedAtMeta,
        receivedAt.isAcceptableOrUnknown(data['receivedAt']!, _receivedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_receivedAtMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    }
    if (data.containsKey('body')) {
      context.handle(
        _bodyMeta,
        body.isAcceptableOrUnknown(data['body']!, _bodyMeta),
      );
    }
    if (data.containsKey('bodyHash')) {
      context.handle(
        _bodyHashMeta,
        bodyHash.isAcceptableOrUnknown(data['bodyHash']!, _bodyHashMeta),
      );
    } else if (isInserting) {
      context.missing(_bodyHashMeta);
    }
    if (data.containsKey('parseStatus')) {
      context.handle(
        _parseStatusMeta,
        parseStatus.isAcceptableOrUnknown(
          data['parseStatus']!,
          _parseStatusMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_parseStatusMeta);
    }
    if (data.containsKey('parseJson')) {
      context.handle(
        _parseJsonMeta,
        parseJson.isAcceptableOrUnknown(data['parseJson']!, _parseJsonMeta),
      );
    }
    if (data.containsKey('itemId')) {
      context.handle(
        _itemIdMeta,
        itemId.isAcceptableOrUnknown(data['itemId']!, _itemIdMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  CaptureEventRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CaptureEventRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      sourceKind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sourceKind'],
      )!,
      sourceApp: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sourceApp'],
      )!,
      sender: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sender'],
      ),
      deliveryKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}deliveryKey'],
      )!,
      receivedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}receivedAt'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      ),
      body: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body'],
      ),
      bodyHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}bodyHash'],
      )!,
      parseStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}parseStatus'],
      )!,
      parseJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}parseJson'],
      ),
      itemId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}itemId'],
      ),
    );
  }

  @override
  CaptureEvents createAlias(String alias) {
    return CaptureEvents(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(id)'];
  @override
  bool get dontWriteConstraints => true;
}

class CaptureEventRow extends DataClass implements Insertable<CaptureEventRow> {
  final String id;
  final String sourceKind;
  final String sourceApp;
  final String? sender;
  final String deliveryKey;
  final int receivedAt;
  final String? title;
  final String? body;
  final String bodyHash;
  final String parseStatus;
  final String? parseJson;
  final String? itemId;
  const CaptureEventRow({
    required this.id,
    required this.sourceKind,
    required this.sourceApp,
    this.sender,
    required this.deliveryKey,
    required this.receivedAt,
    this.title,
    this.body,
    required this.bodyHash,
    required this.parseStatus,
    this.parseJson,
    this.itemId,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['sourceKind'] = Variable<String>(sourceKind);
    map['sourceApp'] = Variable<String>(sourceApp);
    if (!nullToAbsent || sender != null) {
      map['sender'] = Variable<String>(sender);
    }
    map['deliveryKey'] = Variable<String>(deliveryKey);
    map['receivedAt'] = Variable<int>(receivedAt);
    if (!nullToAbsent || title != null) {
      map['title'] = Variable<String>(title);
    }
    if (!nullToAbsent || body != null) {
      map['body'] = Variable<String>(body);
    }
    map['bodyHash'] = Variable<String>(bodyHash);
    map['parseStatus'] = Variable<String>(parseStatus);
    if (!nullToAbsent || parseJson != null) {
      map['parseJson'] = Variable<String>(parseJson);
    }
    if (!nullToAbsent || itemId != null) {
      map['itemId'] = Variable<String>(itemId);
    }
    return map;
  }

  CaptureEventsCompanion toCompanion(bool nullToAbsent) {
    return CaptureEventsCompanion(
      id: Value(id),
      sourceKind: Value(sourceKind),
      sourceApp: Value(sourceApp),
      sender: sender == null && nullToAbsent
          ? const Value.absent()
          : Value(sender),
      deliveryKey: Value(deliveryKey),
      receivedAt: Value(receivedAt),
      title: title == null && nullToAbsent
          ? const Value.absent()
          : Value(title),
      body: body == null && nullToAbsent ? const Value.absent() : Value(body),
      bodyHash: Value(bodyHash),
      parseStatus: Value(parseStatus),
      parseJson: parseJson == null && nullToAbsent
          ? const Value.absent()
          : Value(parseJson),
      itemId: itemId == null && nullToAbsent
          ? const Value.absent()
          : Value(itemId),
    );
  }

  factory CaptureEventRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CaptureEventRow(
      id: serializer.fromJson<String>(json['id']),
      sourceKind: serializer.fromJson<String>(json['sourceKind']),
      sourceApp: serializer.fromJson<String>(json['sourceApp']),
      sender: serializer.fromJson<String?>(json['sender']),
      deliveryKey: serializer.fromJson<String>(json['deliveryKey']),
      receivedAt: serializer.fromJson<int>(json['receivedAt']),
      title: serializer.fromJson<String?>(json['title']),
      body: serializer.fromJson<String?>(json['body']),
      bodyHash: serializer.fromJson<String>(json['bodyHash']),
      parseStatus: serializer.fromJson<String>(json['parseStatus']),
      parseJson: serializer.fromJson<String?>(json['parseJson']),
      itemId: serializer.fromJson<String?>(json['itemId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'sourceKind': serializer.toJson<String>(sourceKind),
      'sourceApp': serializer.toJson<String>(sourceApp),
      'sender': serializer.toJson<String?>(sender),
      'deliveryKey': serializer.toJson<String>(deliveryKey),
      'receivedAt': serializer.toJson<int>(receivedAt),
      'title': serializer.toJson<String?>(title),
      'body': serializer.toJson<String?>(body),
      'bodyHash': serializer.toJson<String>(bodyHash),
      'parseStatus': serializer.toJson<String>(parseStatus),
      'parseJson': serializer.toJson<String?>(parseJson),
      'itemId': serializer.toJson<String?>(itemId),
    };
  }

  CaptureEventRow copyWith({
    String? id,
    String? sourceKind,
    String? sourceApp,
    Value<String?> sender = const Value.absent(),
    String? deliveryKey,
    int? receivedAt,
    Value<String?> title = const Value.absent(),
    Value<String?> body = const Value.absent(),
    String? bodyHash,
    String? parseStatus,
    Value<String?> parseJson = const Value.absent(),
    Value<String?> itemId = const Value.absent(),
  }) => CaptureEventRow(
    id: id ?? this.id,
    sourceKind: sourceKind ?? this.sourceKind,
    sourceApp: sourceApp ?? this.sourceApp,
    sender: sender.present ? sender.value : this.sender,
    deliveryKey: deliveryKey ?? this.deliveryKey,
    receivedAt: receivedAt ?? this.receivedAt,
    title: title.present ? title.value : this.title,
    body: body.present ? body.value : this.body,
    bodyHash: bodyHash ?? this.bodyHash,
    parseStatus: parseStatus ?? this.parseStatus,
    parseJson: parseJson.present ? parseJson.value : this.parseJson,
    itemId: itemId.present ? itemId.value : this.itemId,
  );
  CaptureEventRow copyWithCompanion(CaptureEventsCompanion data) {
    return CaptureEventRow(
      id: data.id.present ? data.id.value : this.id,
      sourceKind: data.sourceKind.present
          ? data.sourceKind.value
          : this.sourceKind,
      sourceApp: data.sourceApp.present ? data.sourceApp.value : this.sourceApp,
      sender: data.sender.present ? data.sender.value : this.sender,
      deliveryKey: data.deliveryKey.present
          ? data.deliveryKey.value
          : this.deliveryKey,
      receivedAt: data.receivedAt.present
          ? data.receivedAt.value
          : this.receivedAt,
      title: data.title.present ? data.title.value : this.title,
      body: data.body.present ? data.body.value : this.body,
      bodyHash: data.bodyHash.present ? data.bodyHash.value : this.bodyHash,
      parseStatus: data.parseStatus.present
          ? data.parseStatus.value
          : this.parseStatus,
      parseJson: data.parseJson.present ? data.parseJson.value : this.parseJson,
      itemId: data.itemId.present ? data.itemId.value : this.itemId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CaptureEventRow(')
          ..write('id: $id, ')
          ..write('sourceKind: $sourceKind, ')
          ..write('sourceApp: $sourceApp, ')
          ..write('sender: $sender, ')
          ..write('deliveryKey: $deliveryKey, ')
          ..write('receivedAt: $receivedAt, ')
          ..write('title: $title, ')
          ..write('body: $body, ')
          ..write('bodyHash: $bodyHash, ')
          ..write('parseStatus: $parseStatus, ')
          ..write('parseJson: $parseJson, ')
          ..write('itemId: $itemId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    sourceKind,
    sourceApp,
    sender,
    deliveryKey,
    receivedAt,
    title,
    body,
    bodyHash,
    parseStatus,
    parseJson,
    itemId,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CaptureEventRow &&
          other.id == this.id &&
          other.sourceKind == this.sourceKind &&
          other.sourceApp == this.sourceApp &&
          other.sender == this.sender &&
          other.deliveryKey == this.deliveryKey &&
          other.receivedAt == this.receivedAt &&
          other.title == this.title &&
          other.body == this.body &&
          other.bodyHash == this.bodyHash &&
          other.parseStatus == this.parseStatus &&
          other.parseJson == this.parseJson &&
          other.itemId == this.itemId);
}

class CaptureEventsCompanion extends UpdateCompanion<CaptureEventRow> {
  final Value<String> id;
  final Value<String> sourceKind;
  final Value<String> sourceApp;
  final Value<String?> sender;
  final Value<String> deliveryKey;
  final Value<int> receivedAt;
  final Value<String?> title;
  final Value<String?> body;
  final Value<String> bodyHash;
  final Value<String> parseStatus;
  final Value<String?> parseJson;
  final Value<String?> itemId;
  final Value<int> rowid;
  const CaptureEventsCompanion({
    this.id = const Value.absent(),
    this.sourceKind = const Value.absent(),
    this.sourceApp = const Value.absent(),
    this.sender = const Value.absent(),
    this.deliveryKey = const Value.absent(),
    this.receivedAt = const Value.absent(),
    this.title = const Value.absent(),
    this.body = const Value.absent(),
    this.bodyHash = const Value.absent(),
    this.parseStatus = const Value.absent(),
    this.parseJson = const Value.absent(),
    this.itemId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CaptureEventsCompanion.insert({
    required String id,
    required String sourceKind,
    required String sourceApp,
    this.sender = const Value.absent(),
    required String deliveryKey,
    required int receivedAt,
    this.title = const Value.absent(),
    this.body = const Value.absent(),
    required String bodyHash,
    required String parseStatus,
    this.parseJson = const Value.absent(),
    this.itemId = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       sourceKind = Value(sourceKind),
       sourceApp = Value(sourceApp),
       deliveryKey = Value(deliveryKey),
       receivedAt = Value(receivedAt),
       bodyHash = Value(bodyHash),
       parseStatus = Value(parseStatus);
  static Insertable<CaptureEventRow> custom({
    Expression<String>? id,
    Expression<String>? sourceKind,
    Expression<String>? sourceApp,
    Expression<String>? sender,
    Expression<String>? deliveryKey,
    Expression<int>? receivedAt,
    Expression<String>? title,
    Expression<String>? body,
    Expression<String>? bodyHash,
    Expression<String>? parseStatus,
    Expression<String>? parseJson,
    Expression<String>? itemId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (sourceKind != null) 'sourceKind': sourceKind,
      if (sourceApp != null) 'sourceApp': sourceApp,
      if (sender != null) 'sender': sender,
      if (deliveryKey != null) 'deliveryKey': deliveryKey,
      if (receivedAt != null) 'receivedAt': receivedAt,
      if (title != null) 'title': title,
      if (body != null) 'body': body,
      if (bodyHash != null) 'bodyHash': bodyHash,
      if (parseStatus != null) 'parseStatus': parseStatus,
      if (parseJson != null) 'parseJson': parseJson,
      if (itemId != null) 'itemId': itemId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CaptureEventsCompanion copyWith({
    Value<String>? id,
    Value<String>? sourceKind,
    Value<String>? sourceApp,
    Value<String?>? sender,
    Value<String>? deliveryKey,
    Value<int>? receivedAt,
    Value<String?>? title,
    Value<String?>? body,
    Value<String>? bodyHash,
    Value<String>? parseStatus,
    Value<String?>? parseJson,
    Value<String?>? itemId,
    Value<int>? rowid,
  }) {
    return CaptureEventsCompanion(
      id: id ?? this.id,
      sourceKind: sourceKind ?? this.sourceKind,
      sourceApp: sourceApp ?? this.sourceApp,
      sender: sender ?? this.sender,
      deliveryKey: deliveryKey ?? this.deliveryKey,
      receivedAt: receivedAt ?? this.receivedAt,
      title: title ?? this.title,
      body: body ?? this.body,
      bodyHash: bodyHash ?? this.bodyHash,
      parseStatus: parseStatus ?? this.parseStatus,
      parseJson: parseJson ?? this.parseJson,
      itemId: itemId ?? this.itemId,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (sourceKind.present) {
      map['sourceKind'] = Variable<String>(sourceKind.value);
    }
    if (sourceApp.present) {
      map['sourceApp'] = Variable<String>(sourceApp.value);
    }
    if (sender.present) {
      map['sender'] = Variable<String>(sender.value);
    }
    if (deliveryKey.present) {
      map['deliveryKey'] = Variable<String>(deliveryKey.value);
    }
    if (receivedAt.present) {
      map['receivedAt'] = Variable<int>(receivedAt.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (body.present) {
      map['body'] = Variable<String>(body.value);
    }
    if (bodyHash.present) {
      map['bodyHash'] = Variable<String>(bodyHash.value);
    }
    if (parseStatus.present) {
      map['parseStatus'] = Variable<String>(parseStatus.value);
    }
    if (parseJson.present) {
      map['parseJson'] = Variable<String>(parseJson.value);
    }
    if (itemId.present) {
      map['itemId'] = Variable<String>(itemId.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CaptureEventsCompanion(')
          ..write('id: $id, ')
          ..write('sourceKind: $sourceKind, ')
          ..write('sourceApp: $sourceApp, ')
          ..write('sender: $sender, ')
          ..write('deliveryKey: $deliveryKey, ')
          ..write('receivedAt: $receivedAt, ')
          ..write('title: $title, ')
          ..write('body: $body, ')
          ..write('bodyHash: $bodyHash, ')
          ..write('parseStatus: $parseStatus, ')
          ..write('parseJson: $parseJson, ')
          ..write('itemId: $itemId, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class CaptureItems extends Table with TableInfo<CaptureItems, CaptureItemRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  CaptureItems(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _paymentKeyMeta = const VerificationMeta(
    'paymentKey',
  );
  late final GeneratedColumn<String> paymentKey = GeneratedColumn<String>(
    'paymentKey',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _stateMeta = const VerificationMeta('state');
  late final GeneratedColumn<String> state = GeneratedColumn<String>(
    'state',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _proposalJsonMeta = const VerificationMeta(
    'proposalJson',
  );
  late final GeneratedColumn<String> proposalJson = GeneratedColumn<String>(
    'proposalJson',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _matchJsonMeta = const VerificationMeta(
    'matchJson',
  );
  late final GeneratedColumn<String> matchJson = GeneratedColumn<String>(
    'matchJson',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _occurredAtMeta = const VerificationMeta(
    'occurredAt',
  );
  late final GeneratedColumn<int> occurredAt = GeneratedColumn<int>(
    'occurredAt',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'createdAt',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updatedAt',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _revisionMeta = const VerificationMeta(
    'revision',
  );
  late final GeneratedColumn<int> revision = GeneratedColumn<int>(
    'revision',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    paymentKey,
    state,
    proposalJson,
    matchJson,
    occurredAt,
    createdAt,
    updatedAt,
    revision,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'capture_items';
  @override
  VerificationContext validateIntegrity(
    Insertable<CaptureItemRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('paymentKey')) {
      context.handle(
        _paymentKeyMeta,
        paymentKey.isAcceptableOrUnknown(data['paymentKey']!, _paymentKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_paymentKeyMeta);
    }
    if (data.containsKey('state')) {
      context.handle(
        _stateMeta,
        state.isAcceptableOrUnknown(data['state']!, _stateMeta),
      );
    } else if (isInserting) {
      context.missing(_stateMeta);
    }
    if (data.containsKey('proposalJson')) {
      context.handle(
        _proposalJsonMeta,
        proposalJson.isAcceptableOrUnknown(
          data['proposalJson']!,
          _proposalJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_proposalJsonMeta);
    }
    if (data.containsKey('matchJson')) {
      context.handle(
        _matchJsonMeta,
        matchJson.isAcceptableOrUnknown(data['matchJson']!, _matchJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_matchJsonMeta);
    }
    if (data.containsKey('occurredAt')) {
      context.handle(
        _occurredAtMeta,
        occurredAt.isAcceptableOrUnknown(data['occurredAt']!, _occurredAtMeta),
      );
    } else if (isInserting) {
      context.missing(_occurredAtMeta);
    }
    if (data.containsKey('createdAt')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['createdAt']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updatedAt')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updatedAt']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('revision')) {
      context.handle(
        _revisionMeta,
        revision.isAcceptableOrUnknown(data['revision']!, _revisionMeta),
      );
    } else if (isInserting) {
      context.missing(_revisionMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  CaptureItemRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CaptureItemRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      paymentKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}paymentKey'],
      )!,
      state: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}state'],
      )!,
      proposalJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}proposalJson'],
      )!,
      matchJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}matchJson'],
      )!,
      occurredAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}occurredAt'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}createdAt'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updatedAt'],
      )!,
      revision: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}revision'],
      )!,
    );
  }

  @override
  CaptureItems createAlias(String alias) {
    return CaptureItems(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(id)'];
  @override
  bool get dontWriteConstraints => true;
}

class CaptureItemRow extends DataClass implements Insertable<CaptureItemRow> {
  final String id;
  final String paymentKey;
  final String state;
  final String proposalJson;
  final String matchJson;
  final int occurredAt;
  final int createdAt;
  final int updatedAt;
  final int revision;
  const CaptureItemRow({
    required this.id,
    required this.paymentKey,
    required this.state,
    required this.proposalJson,
    required this.matchJson,
    required this.occurredAt,
    required this.createdAt,
    required this.updatedAt,
    required this.revision,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['paymentKey'] = Variable<String>(paymentKey);
    map['state'] = Variable<String>(state);
    map['proposalJson'] = Variable<String>(proposalJson);
    map['matchJson'] = Variable<String>(matchJson);
    map['occurredAt'] = Variable<int>(occurredAt);
    map['createdAt'] = Variable<int>(createdAt);
    map['updatedAt'] = Variable<int>(updatedAt);
    map['revision'] = Variable<int>(revision);
    return map;
  }

  CaptureItemsCompanion toCompanion(bool nullToAbsent) {
    return CaptureItemsCompanion(
      id: Value(id),
      paymentKey: Value(paymentKey),
      state: Value(state),
      proposalJson: Value(proposalJson),
      matchJson: Value(matchJson),
      occurredAt: Value(occurredAt),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      revision: Value(revision),
    );
  }

  factory CaptureItemRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CaptureItemRow(
      id: serializer.fromJson<String>(json['id']),
      paymentKey: serializer.fromJson<String>(json['paymentKey']),
      state: serializer.fromJson<String>(json['state']),
      proposalJson: serializer.fromJson<String>(json['proposalJson']),
      matchJson: serializer.fromJson<String>(json['matchJson']),
      occurredAt: serializer.fromJson<int>(json['occurredAt']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      revision: serializer.fromJson<int>(json['revision']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'paymentKey': serializer.toJson<String>(paymentKey),
      'state': serializer.toJson<String>(state),
      'proposalJson': serializer.toJson<String>(proposalJson),
      'matchJson': serializer.toJson<String>(matchJson),
      'occurredAt': serializer.toJson<int>(occurredAt),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'revision': serializer.toJson<int>(revision),
    };
  }

  CaptureItemRow copyWith({
    String? id,
    String? paymentKey,
    String? state,
    String? proposalJson,
    String? matchJson,
    int? occurredAt,
    int? createdAt,
    int? updatedAt,
    int? revision,
  }) => CaptureItemRow(
    id: id ?? this.id,
    paymentKey: paymentKey ?? this.paymentKey,
    state: state ?? this.state,
    proposalJson: proposalJson ?? this.proposalJson,
    matchJson: matchJson ?? this.matchJson,
    occurredAt: occurredAt ?? this.occurredAt,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    revision: revision ?? this.revision,
  );
  CaptureItemRow copyWithCompanion(CaptureItemsCompanion data) {
    return CaptureItemRow(
      id: data.id.present ? data.id.value : this.id,
      paymentKey: data.paymentKey.present
          ? data.paymentKey.value
          : this.paymentKey,
      state: data.state.present ? data.state.value : this.state,
      proposalJson: data.proposalJson.present
          ? data.proposalJson.value
          : this.proposalJson,
      matchJson: data.matchJson.present ? data.matchJson.value : this.matchJson,
      occurredAt: data.occurredAt.present
          ? data.occurredAt.value
          : this.occurredAt,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      revision: data.revision.present ? data.revision.value : this.revision,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CaptureItemRow(')
          ..write('id: $id, ')
          ..write('paymentKey: $paymentKey, ')
          ..write('state: $state, ')
          ..write('proposalJson: $proposalJson, ')
          ..write('matchJson: $matchJson, ')
          ..write('occurredAt: $occurredAt, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('revision: $revision')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    paymentKey,
    state,
    proposalJson,
    matchJson,
    occurredAt,
    createdAt,
    updatedAt,
    revision,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CaptureItemRow &&
          other.id == this.id &&
          other.paymentKey == this.paymentKey &&
          other.state == this.state &&
          other.proposalJson == this.proposalJson &&
          other.matchJson == this.matchJson &&
          other.occurredAt == this.occurredAt &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.revision == this.revision);
}

class CaptureItemsCompanion extends UpdateCompanion<CaptureItemRow> {
  final Value<String> id;
  final Value<String> paymentKey;
  final Value<String> state;
  final Value<String> proposalJson;
  final Value<String> matchJson;
  final Value<int> occurredAt;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int> revision;
  final Value<int> rowid;
  const CaptureItemsCompanion({
    this.id = const Value.absent(),
    this.paymentKey = const Value.absent(),
    this.state = const Value.absent(),
    this.proposalJson = const Value.absent(),
    this.matchJson = const Value.absent(),
    this.occurredAt = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.revision = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CaptureItemsCompanion.insert({
    required String id,
    required String paymentKey,
    required String state,
    required String proposalJson,
    required String matchJson,
    required int occurredAt,
    required int createdAt,
    required int updatedAt,
    required int revision,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       paymentKey = Value(paymentKey),
       state = Value(state),
       proposalJson = Value(proposalJson),
       matchJson = Value(matchJson),
       occurredAt = Value(occurredAt),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt),
       revision = Value(revision);
  static Insertable<CaptureItemRow> custom({
    Expression<String>? id,
    Expression<String>? paymentKey,
    Expression<String>? state,
    Expression<String>? proposalJson,
    Expression<String>? matchJson,
    Expression<int>? occurredAt,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? revision,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (paymentKey != null) 'paymentKey': paymentKey,
      if (state != null) 'state': state,
      if (proposalJson != null) 'proposalJson': proposalJson,
      if (matchJson != null) 'matchJson': matchJson,
      if (occurredAt != null) 'occurredAt': occurredAt,
      if (createdAt != null) 'createdAt': createdAt,
      if (updatedAt != null) 'updatedAt': updatedAt,
      if (revision != null) 'revision': revision,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CaptureItemsCompanion copyWith({
    Value<String>? id,
    Value<String>? paymentKey,
    Value<String>? state,
    Value<String>? proposalJson,
    Value<String>? matchJson,
    Value<int>? occurredAt,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<int>? revision,
    Value<int>? rowid,
  }) {
    return CaptureItemsCompanion(
      id: id ?? this.id,
      paymentKey: paymentKey ?? this.paymentKey,
      state: state ?? this.state,
      proposalJson: proposalJson ?? this.proposalJson,
      matchJson: matchJson ?? this.matchJson,
      occurredAt: occurredAt ?? this.occurredAt,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      revision: revision ?? this.revision,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (paymentKey.present) {
      map['paymentKey'] = Variable<String>(paymentKey.value);
    }
    if (state.present) {
      map['state'] = Variable<String>(state.value);
    }
    if (proposalJson.present) {
      map['proposalJson'] = Variable<String>(proposalJson.value);
    }
    if (matchJson.present) {
      map['matchJson'] = Variable<String>(matchJson.value);
    }
    if (occurredAt.present) {
      map['occurredAt'] = Variable<int>(occurredAt.value);
    }
    if (createdAt.present) {
      map['createdAt'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updatedAt'] = Variable<int>(updatedAt.value);
    }
    if (revision.present) {
      map['revision'] = Variable<int>(revision.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CaptureItemsCompanion(')
          ..write('id: $id, ')
          ..write('paymentKey: $paymentKey, ')
          ..write('state: $state, ')
          ..write('proposalJson: $proposalJson, ')
          ..write('matchJson: $matchJson, ')
          ..write('occurredAt: $occurredAt, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('revision: $revision, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class CaptureRecords extends Table
    with TableInfo<CaptureRecords, CaptureRecordRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  CaptureRecords(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _recordKeyMeta = const VerificationMeta(
    'recordKey',
  );
  late final GeneratedColumn<String> recordKey = GeneratedColumn<String>(
    'recordKey',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _jsonMeta = const VerificationMeta('json');
  late final GeneratedColumn<String> json = GeneratedColumn<String>(
    'json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [recordKey, json];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'capture_records';
  @override
  VerificationContext validateIntegrity(
    Insertable<CaptureRecordRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('recordKey')) {
      context.handle(
        _recordKeyMeta,
        recordKey.isAcceptableOrUnknown(data['recordKey']!, _recordKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_recordKeyMeta);
    }
    if (data.containsKey('json')) {
      context.handle(
        _jsonMeta,
        json.isAcceptableOrUnknown(data['json']!, _jsonMeta),
      );
    } else if (isInserting) {
      context.missing(_jsonMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {recordKey};
  @override
  CaptureRecordRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CaptureRecordRow(
      recordKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}recordKey'],
      )!,
      json: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}json'],
      )!,
    );
  }

  @override
  CaptureRecords createAlias(String alias) {
    return CaptureRecords(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(recordKey)'];
  @override
  bool get dontWriteConstraints => true;
}

class CaptureRecordRow extends DataClass
    implements Insertable<CaptureRecordRow> {
  final String recordKey;
  final String json;
  const CaptureRecordRow({required this.recordKey, required this.json});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['recordKey'] = Variable<String>(recordKey);
    map['json'] = Variable<String>(json);
    return map;
  }

  CaptureRecordsCompanion toCompanion(bool nullToAbsent) {
    return CaptureRecordsCompanion(
      recordKey: Value(recordKey),
      json: Value(json),
    );
  }

  factory CaptureRecordRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CaptureRecordRow(
      recordKey: serializer.fromJson<String>(json['recordKey']),
      json: serializer.fromJson<String>(json['json']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'recordKey': serializer.toJson<String>(recordKey),
      'json': serializer.toJson<String>(json),
    };
  }

  CaptureRecordRow copyWith({String? recordKey, String? json}) =>
      CaptureRecordRow(
        recordKey: recordKey ?? this.recordKey,
        json: json ?? this.json,
      );
  CaptureRecordRow copyWithCompanion(CaptureRecordsCompanion data) {
    return CaptureRecordRow(
      recordKey: data.recordKey.present ? data.recordKey.value : this.recordKey,
      json: data.json.present ? data.json.value : this.json,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CaptureRecordRow(')
          ..write('recordKey: $recordKey, ')
          ..write('json: $json')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(recordKey, json);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CaptureRecordRow &&
          other.recordKey == this.recordKey &&
          other.json == this.json);
}

class CaptureRecordsCompanion extends UpdateCompanion<CaptureRecordRow> {
  final Value<String> recordKey;
  final Value<String> json;
  final Value<int> rowid;
  const CaptureRecordsCompanion({
    this.recordKey = const Value.absent(),
    this.json = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CaptureRecordsCompanion.insert({
    required String recordKey,
    required String json,
    this.rowid = const Value.absent(),
  }) : recordKey = Value(recordKey),
       json = Value(json);
  static Insertable<CaptureRecordRow> custom({
    Expression<String>? recordKey,
    Expression<String>? json,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (recordKey != null) 'recordKey': recordKey,
      if (json != null) 'json': json,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CaptureRecordsCompanion copyWith({
    Value<String>? recordKey,
    Value<String>? json,
    Value<int>? rowid,
  }) {
    return CaptureRecordsCompanion(
      recordKey: recordKey ?? this.recordKey,
      json: json ?? this.json,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (recordKey.present) {
      map['recordKey'] = Variable<String>(recordKey.value);
    }
    if (json.present) {
      map['json'] = Variable<String>(json.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CaptureRecordsCompanion(')
          ..write('recordKey: $recordKey, ')
          ..write('json: $json, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class TradingRecords extends Table
    with TableInfo<TradingRecords, TradingRecordRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  TradingRecords(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _recordKeyMeta = const VerificationMeta(
    'recordKey',
  );
  late final GeneratedColumn<String> recordKey = GeneratedColumn<String>(
    'recordKey',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  static const VerificationMeta _jsonMeta = const VerificationMeta('json');
  late final GeneratedColumn<String> json = GeneratedColumn<String>(
    'json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: 'NOT NULL',
  );
  @override
  List<GeneratedColumn> get $columns => [recordKey, json];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'trading_records';
  @override
  VerificationContext validateIntegrity(
    Insertable<TradingRecordRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('recordKey')) {
      context.handle(
        _recordKeyMeta,
        recordKey.isAcceptableOrUnknown(data['recordKey']!, _recordKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_recordKeyMeta);
    }
    if (data.containsKey('json')) {
      context.handle(
        _jsonMeta,
        json.isAcceptableOrUnknown(data['json']!, _jsonMeta),
      );
    } else if (isInserting) {
      context.missing(_jsonMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {recordKey};
  @override
  TradingRecordRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TradingRecordRow(
      recordKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}recordKey'],
      )!,
      json: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}json'],
      )!,
    );
  }

  @override
  TradingRecords createAlias(String alias) {
    return TradingRecords(attachedDatabase, alias);
  }

  @override
  List<String> get customConstraints => const ['PRIMARY KEY(recordKey)'];
  @override
  bool get dontWriteConstraints => true;
}

class TradingRecordRow extends DataClass
    implements Insertable<TradingRecordRow> {
  final String recordKey;
  final String json;
  const TradingRecordRow({required this.recordKey, required this.json});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['recordKey'] = Variable<String>(recordKey);
    map['json'] = Variable<String>(json);
    return map;
  }

  TradingRecordsCompanion toCompanion(bool nullToAbsent) {
    return TradingRecordsCompanion(
      recordKey: Value(recordKey),
      json: Value(json),
    );
  }

  factory TradingRecordRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TradingRecordRow(
      recordKey: serializer.fromJson<String>(json['recordKey']),
      json: serializer.fromJson<String>(json['json']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'recordKey': serializer.toJson<String>(recordKey),
      'json': serializer.toJson<String>(json),
    };
  }

  TradingRecordRow copyWith({String? recordKey, String? json}) =>
      TradingRecordRow(
        recordKey: recordKey ?? this.recordKey,
        json: json ?? this.json,
      );
  TradingRecordRow copyWithCompanion(TradingRecordsCompanion data) {
    return TradingRecordRow(
      recordKey: data.recordKey.present ? data.recordKey.value : this.recordKey,
      json: data.json.present ? data.json.value : this.json,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TradingRecordRow(')
          ..write('recordKey: $recordKey, ')
          ..write('json: $json')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(recordKey, json);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TradingRecordRow &&
          other.recordKey == this.recordKey &&
          other.json == this.json);
}

class TradingRecordsCompanion extends UpdateCompanion<TradingRecordRow> {
  final Value<String> recordKey;
  final Value<String> json;
  final Value<int> rowid;
  const TradingRecordsCompanion({
    this.recordKey = const Value.absent(),
    this.json = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  TradingRecordsCompanion.insert({
    required String recordKey,
    required String json,
    this.rowid = const Value.absent(),
  }) : recordKey = Value(recordKey),
       json = Value(json);
  static Insertable<TradingRecordRow> custom({
    Expression<String>? recordKey,
    Expression<String>? json,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (recordKey != null) 'recordKey': recordKey,
      if (json != null) 'json': json,
      if (rowid != null) 'rowid': rowid,
    });
  }

  TradingRecordsCompanion copyWith({
    Value<String>? recordKey,
    Value<String>? json,
    Value<int>? rowid,
  }) {
    return TradingRecordsCompanion(
      recordKey: recordKey ?? this.recordKey,
      json: json ?? this.json,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (recordKey.present) {
      map['recordKey'] = Variable<String>(recordKey.value);
    }
    if (json.present) {
      map['json'] = Variable<String>(json.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TradingRecordsCompanion(')
          ..write('recordKey: $recordKey, ')
          ..write('json: $json, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$OrbitDatabase extends GeneratedDatabase {
  _$OrbitDatabase(QueryExecutor e) : super(e);
  $OrbitDatabaseManager get managers => $OrbitDatabaseManager(this);
  late final Groups groups = Groups(this);
  late final Accounts accounts = Accounts(this);
  late final Index indexAccountsGroupId = Index(
    'index_accounts_groupId',
    'CREATE INDEX IF NOT EXISTS index_accounts_groupId ON accounts (groupId)',
  );
  late final Categories categories = Categories(this);
  late final Index indexCategoriesParentId = Index(
    'index_categories_parentId',
    'CREATE INDEX IF NOT EXISTS index_categories_parentId ON categories (parentId)',
  );
  late final Txs txs = Txs(this);
  late final Index indexTxsDate = Index(
    'index_txs_date',
    'CREATE INDEX IF NOT EXISTS index_txs_date ON txs (date)',
  );
  late final Index indexTxsAccountId = Index(
    'index_txs_accountId',
    'CREATE INDEX IF NOT EXISTS index_txs_accountId ON txs (accountId)',
  );
  late final Index indexTxsToAccountId = Index(
    'index_txs_toAccountId',
    'CREATE INDEX IF NOT EXISTS index_txs_toAccountId ON txs (toAccountId)',
  );
  late final Index indexTxsCategoryId = Index(
    'index_txs_categoryId',
    'CREATE INDEX IF NOT EXISTS index_txs_categoryId ON txs (categoryId)',
  );
  late final Index indexTxsSplitId = Index(
    'index_txs_splitId',
    'CREATE INDEX IF NOT EXISTS index_txs_splitId ON txs (splitId)',
  );
  late final Recurring recurring = Recurring(this);
  late final Currencies currencies = Currencies(this);
  late final Bookmarks bookmarks = Bookmarks(this);
  late final Budgets budgets = Budgets(this);
  late final Tags tags = Tags(this);
  late final Memos memos = Memos(this);
  late final Trash trash = Trash(this);
  late final RestoreReceipt restoreReceipt = RestoreReceipt(this);
  late final SavedSearches savedSearches = SavedSearches(this);
  late final Goals goals = Goals(this);
  late final GoalAllocations goalAllocations = GoalAllocations(this);
  late final GoalEvents goalEvents = GoalEvents(this);
  late final CategorisationRules categorisationRules = CategorisationRules(
    this,
  );
  late final SharedRecords sharedRecords = SharedRecords(this);
  late final InvestmentRecords investmentRecords = InvestmentRecords(this);
  late final EntrySources entrySources = EntrySources(this);
  late final MonthlyReview monthlyReview = MonthlyReview(this);
  late final SharedSourceRecords sharedSourceRecords = SharedSourceRecords(
    this,
  );
  late final GoalLinks goalLinks = GoalLinks(this);
  late final Index indexGoalLinksTxId = Index(
    'index_goal_links_txId',
    'CREATE INDEX IF NOT EXISTS index_goal_links_txId ON goal_links (txId)',
  );
  late final Index indexGoalLinksGoalId = Index(
    'index_goal_links_goalId',
    'CREATE INDEX IF NOT EXISTS index_goal_links_goalId ON goal_links (goalId)',
  );
  late final GoalOptions goalOptions = GoalOptions(this);
  late final AgentHistory agentHistory = AgentHistory(this);
  late final Index indexAgentHistoryCreatedAt = Index(
    'index_agent_history_createdAt',
    'CREATE INDEX IF NOT EXISTS index_agent_history_createdAt ON agent_history (createdAt)',
  );
  late final AgentConnections agentConnections = AgentConnections(this);
  late final Index indexAgentConnectionsKeyHash = Index(
    'index_agent_connections_keyHash',
    'CREATE UNIQUE INDEX IF NOT EXISTS index_agent_connections_keyHash ON agent_connections (keyHash)',
  );
  late final AgentRemoteGrants agentRemoteGrants = AgentRemoteGrants(this);
  late final AgentRemoteActivity agentRemoteActivity = AgentRemoteActivity(
    this,
  );
  late final Index indexAgentRemoteActivityCreatedAt = Index(
    'index_agent_remote_activity_createdAt',
    'CREATE INDEX IF NOT EXISTS index_agent_remote_activity_createdAt ON agent_remote_activity (createdAt)',
  );
  late final PaperRecords paperRecords = PaperRecords(this);
  late final BudgetRecords budgetRecords = BudgetRecords(this);
  late final CaptureEvents captureEvents = CaptureEvents(this);
  late final Index indexCaptureEventsDelivery = Index(
    'index_capture_events_delivery',
    'CREATE UNIQUE INDEX IF NOT EXISTS index_capture_events_delivery ON capture_events (sourceKind, deliveryKey, bodyHash)',
  );
  late final Index indexCaptureEventsItemId = Index(
    'index_capture_events_itemId',
    'CREATE INDEX IF NOT EXISTS index_capture_events_itemId ON capture_events (itemId)',
  );
  late final CaptureItems captureItems = CaptureItems(this);
  late final Index indexCaptureItemsPaymentKey = Index(
    'index_capture_items_paymentKey',
    'CREATE UNIQUE INDEX IF NOT EXISTS index_capture_items_paymentKey ON capture_items (paymentKey)',
  );
  late final Index indexCaptureItemsState = Index(
    'index_capture_items_state',
    'CREATE INDEX IF NOT EXISTS index_capture_items_state ON capture_items (state)',
  );
  late final CaptureRecords captureRecords = CaptureRecords(this);
  late final TradingRecords tradingRecords = TradingRecords(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    groups,
    accounts,
    indexAccountsGroupId,
    categories,
    indexCategoriesParentId,
    txs,
    indexTxsDate,
    indexTxsAccountId,
    indexTxsToAccountId,
    indexTxsCategoryId,
    indexTxsSplitId,
    recurring,
    currencies,
    bookmarks,
    budgets,
    tags,
    memos,
    trash,
    restoreReceipt,
    savedSearches,
    goals,
    goalAllocations,
    goalEvents,
    categorisationRules,
    sharedRecords,
    investmentRecords,
    entrySources,
    monthlyReview,
    sharedSourceRecords,
    goalLinks,
    indexGoalLinksTxId,
    indexGoalLinksGoalId,
    goalOptions,
    agentHistory,
    indexAgentHistoryCreatedAt,
    agentConnections,
    indexAgentConnectionsKeyHash,
    agentRemoteGrants,
    agentRemoteActivity,
    indexAgentRemoteActivityCreatedAt,
    paperRecords,
    budgetRecords,
    captureEvents,
    indexCaptureEventsDelivery,
    indexCaptureEventsItemId,
    captureItems,
    indexCaptureItemsPaymentKey,
    indexCaptureItemsState,
    captureRecords,
    tradingRecords,
  ];
}

typedef $GroupsCreateCompanionBuilder = GroupsCompanion Function({
  required String id,
  required String name,
  required String kind,
  required int sortOrder,
  Value<int> rowid,
});
typedef $GroupsUpdateCompanionBuilder = GroupsCompanion Function({
  Value<String> id,
  Value<String> name,
  Value<String> kind,
  Value<int> sortOrder,
  Value<int> rowid,
});

class $GroupsFilterComposer extends Composer<_$OrbitDatabase, Groups> {
  $GroupsFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );
}

class $GroupsOrderingComposer extends Composer<_$OrbitDatabase, Groups> {
  $GroupsOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );
}

class $GroupsAnnotationComposer extends Composer<_$OrbitDatabase, Groups> {
  $GroupsAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);
}

class $GroupsTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          Groups,
          GroupRow,
          $GroupsFilterComposer,
          $GroupsOrderingComposer,
          $GroupsAnnotationComposer,
          $GroupsCreateCompanionBuilder,
          $GroupsUpdateCompanionBuilder,
          (GroupRow, BaseReferences<_$OrbitDatabase, Groups, GroupRow>),
          GroupRow,
          PrefetchHooks Function()
        > {
  $GroupsTableManager(_$OrbitDatabase db, Groups table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $GroupsFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $GroupsOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $GroupsAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => GroupsCompanion(
                id: id,
                name: name,
                kind: kind,
                sortOrder: sortOrder,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String name,
                required String kind,
                required int sortOrder,
                Value<int> rowid = const Value.absent(),
              }) => GroupsCompanion.insert(
                id: id,
                name: name,
                kind: kind,
                sortOrder: sortOrder,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<Groups, GroupRow>(table),
                  BaseReferences<_$OrbitDatabase, Groups, GroupRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $GroupsProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      Groups,
      GroupRow,
      $GroupsFilterComposer,
      $GroupsOrderingComposer,
      $GroupsAnnotationComposer,
      $GroupsCreateCompanionBuilder,
      $GroupsUpdateCompanionBuilder,
      (GroupRow, BaseReferences<_$OrbitDatabase, Groups, GroupRow>),
      GroupRow,
      PrefetchHooks Function()
    >;
typedef $AccountsCreateCompanionBuilder = AccountsCompanion Function({
  required String id,
  required String name,
  required String groupId,
  required String currency,
  required int hidden,
  required int sortOrder,
  Value<String?> note,
  Value<int?> statementDay,
  Value<int?> paymentDay,
  Value<String?> payFromAccountId,
  required int transferAsExpense,
  required int deleted,
  Value<int> includeInTotals,
  Value<int> rowid,
});
typedef $AccountsUpdateCompanionBuilder = AccountsCompanion Function({
  Value<String> id,
  Value<String> name,
  Value<String> groupId,
  Value<String> currency,
  Value<int> hidden,
  Value<int> sortOrder,
  Value<String?> note,
  Value<int?> statementDay,
  Value<int?> paymentDay,
  Value<String?> payFromAccountId,
  Value<int> transferAsExpense,
  Value<int> deleted,
  Value<int> includeInTotals,
  Value<int> rowid,
});

class $AccountsFilterComposer extends Composer<_$OrbitDatabase, Accounts> {
  $AccountsFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get groupId => $composableBuilder(
    column: $table.groupId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get currency => $composableBuilder(
    column: $table.currency,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get hidden => $composableBuilder(
    column: $table.hidden,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get statementDay => $composableBuilder(
    column: $table.statementDay,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get paymentDay => $composableBuilder(
    column: $table.paymentDay,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payFromAccountId => $composableBuilder(
    column: $table.payFromAccountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get transferAsExpense => $composableBuilder(
    column: $table.transferAsExpense,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deleted => $composableBuilder(
    column: $table.deleted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get includeInTotals => $composableBuilder(
    column: $table.includeInTotals,
    builder: (column) => ColumnFilters(column),
  );
}

class $AccountsOrderingComposer extends Composer<_$OrbitDatabase, Accounts> {
  $AccountsOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get groupId => $composableBuilder(
    column: $table.groupId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get currency => $composableBuilder(
    column: $table.currency,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get hidden => $composableBuilder(
    column: $table.hidden,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get statementDay => $composableBuilder(
    column: $table.statementDay,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get paymentDay => $composableBuilder(
    column: $table.paymentDay,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payFromAccountId => $composableBuilder(
    column: $table.payFromAccountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get transferAsExpense => $composableBuilder(
    column: $table.transferAsExpense,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deleted => $composableBuilder(
    column: $table.deleted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get includeInTotals => $composableBuilder(
    column: $table.includeInTotals,
    builder: (column) => ColumnOrderings(column),
  );
}

class $AccountsAnnotationComposer extends Composer<_$OrbitDatabase, Accounts> {
  $AccountsAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get groupId =>
      $composableBuilder(column: $table.groupId, builder: (column) => column);

  GeneratedColumn<String> get currency =>
      $composableBuilder(column: $table.currency, builder: (column) => column);

  GeneratedColumn<int> get hidden =>
      $composableBuilder(column: $table.hidden, builder: (column) => column);

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);

  GeneratedColumn<String> get note =>
      $composableBuilder(column: $table.note, builder: (column) => column);

  GeneratedColumn<int> get statementDay => $composableBuilder(
    column: $table.statementDay,
    builder: (column) => column,
  );

  GeneratedColumn<int> get paymentDay => $composableBuilder(
    column: $table.paymentDay,
    builder: (column) => column,
  );

  GeneratedColumn<String> get payFromAccountId => $composableBuilder(
    column: $table.payFromAccountId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get transferAsExpense => $composableBuilder(
    column: $table.transferAsExpense,
    builder: (column) => column,
  );

  GeneratedColumn<int> get deleted =>
      $composableBuilder(column: $table.deleted, builder: (column) => column);

  GeneratedColumn<int> get includeInTotals => $composableBuilder(
    column: $table.includeInTotals,
    builder: (column) => column,
  );
}

class $AccountsTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          Accounts,
          AccountRow,
          $AccountsFilterComposer,
          $AccountsOrderingComposer,
          $AccountsAnnotationComposer,
          $AccountsCreateCompanionBuilder,
          $AccountsUpdateCompanionBuilder,
          (AccountRow, BaseReferences<_$OrbitDatabase, Accounts, AccountRow>),
          AccountRow,
          PrefetchHooks Function()
        > {
  $AccountsTableManager(_$OrbitDatabase db, Accounts table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $AccountsFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $AccountsOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $AccountsAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> groupId = const Value.absent(),
                Value<String> currency = const Value.absent(),
                Value<int> hidden = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<String?> note = const Value.absent(),
                Value<int?> statementDay = const Value.absent(),
                Value<int?> paymentDay = const Value.absent(),
                Value<String?> payFromAccountId = const Value.absent(),
                Value<int> transferAsExpense = const Value.absent(),
                Value<int> deleted = const Value.absent(),
                Value<int> includeInTotals = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AccountsCompanion(
                id: id,
                name: name,
                groupId: groupId,
                currency: currency,
                hidden: hidden,
                sortOrder: sortOrder,
                note: note,
                statementDay: statementDay,
                paymentDay: paymentDay,
                payFromAccountId: payFromAccountId,
                transferAsExpense: transferAsExpense,
                deleted: deleted,
                includeInTotals: includeInTotals,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String name,
                required String groupId,
                required String currency,
                required int hidden,
                required int sortOrder,
                Value<String?> note = const Value.absent(),
                Value<int?> statementDay = const Value.absent(),
                Value<int?> paymentDay = const Value.absent(),
                Value<String?> payFromAccountId = const Value.absent(),
                required int transferAsExpense,
                required int deleted,
                Value<int> includeInTotals = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AccountsCompanion.insert(
                id: id,
                name: name,
                groupId: groupId,
                currency: currency,
                hidden: hidden,
                sortOrder: sortOrder,
                note: note,
                statementDay: statementDay,
                paymentDay: paymentDay,
                payFromAccountId: payFromAccountId,
                transferAsExpense: transferAsExpense,
                deleted: deleted,
                includeInTotals: includeInTotals,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<Accounts, AccountRow>(table),
                  BaseReferences<_$OrbitDatabase, Accounts, AccountRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $AccountsProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      Accounts,
      AccountRow,
      $AccountsFilterComposer,
      $AccountsOrderingComposer,
      $AccountsAnnotationComposer,
      $AccountsCreateCompanionBuilder,
      $AccountsUpdateCompanionBuilder,
      (AccountRow, BaseReferences<_$OrbitDatabase, Accounts, AccountRow>),
      AccountRow,
      PrefetchHooks Function()
    >;
typedef $CategoriesCreateCompanionBuilder = CategoriesCompanion Function({
  required String id,
  required String name,
  required String type,
  Value<String?> parentId,
  required int sortOrder,
  required int archived,
  Value<int> rowid,
});
typedef $CategoriesUpdateCompanionBuilder = CategoriesCompanion Function({
  Value<String> id,
  Value<String> name,
  Value<String> type,
  Value<String?> parentId,
  Value<int> sortOrder,
  Value<int> archived,
  Value<int> rowid,
});

class $CategoriesFilterComposer extends Composer<_$OrbitDatabase, Categories> {
  $CategoriesFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get parentId => $composableBuilder(
    column: $table.parentId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get archived => $composableBuilder(
    column: $table.archived,
    builder: (column) => ColumnFilters(column),
  );
}

class $CategoriesOrderingComposer
    extends Composer<_$OrbitDatabase, Categories> {
  $CategoriesOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get parentId => $composableBuilder(
    column: $table.parentId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get archived => $composableBuilder(
    column: $table.archived,
    builder: (column) => ColumnOrderings(column),
  );
}

class $CategoriesAnnotationComposer
    extends Composer<_$OrbitDatabase, Categories> {
  $CategoriesAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get type =>
      $composableBuilder(column: $table.type, builder: (column) => column);

  GeneratedColumn<String> get parentId =>
      $composableBuilder(column: $table.parentId, builder: (column) => column);

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);

  GeneratedColumn<int> get archived =>
      $composableBuilder(column: $table.archived, builder: (column) => column);
}

class $CategoriesTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          Categories,
          CategoryRow,
          $CategoriesFilterComposer,
          $CategoriesOrderingComposer,
          $CategoriesAnnotationComposer,
          $CategoriesCreateCompanionBuilder,
          $CategoriesUpdateCompanionBuilder,
          (
            CategoryRow,
            BaseReferences<_$OrbitDatabase, Categories, CategoryRow>,
          ),
          CategoryRow,
          PrefetchHooks Function()
        > {
  $CategoriesTableManager(_$OrbitDatabase db, Categories table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $CategoriesFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $CategoriesOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $CategoriesAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> type = const Value.absent(),
                Value<String?> parentId = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<int> archived = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CategoriesCompanion(
                id: id,
                name: name,
                type: type,
                parentId: parentId,
                sortOrder: sortOrder,
                archived: archived,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String name,
                required String type,
                Value<String?> parentId = const Value.absent(),
                required int sortOrder,
                required int archived,
                Value<int> rowid = const Value.absent(),
              }) => CategoriesCompanion.insert(
                id: id,
                name: name,
                type: type,
                parentId: parentId,
                sortOrder: sortOrder,
                archived: archived,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<Categories, CategoryRow>(table),
                  BaseReferences<_$OrbitDatabase, Categories, CategoryRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $CategoriesProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      Categories,
      CategoryRow,
      $CategoriesFilterComposer,
      $CategoriesOrderingComposer,
      $CategoriesAnnotationComposer,
      $CategoriesCreateCompanionBuilder,
      $CategoriesUpdateCompanionBuilder,
      (CategoryRow, BaseReferences<_$OrbitDatabase, Categories, CategoryRow>),
      CategoryRow,
      PrefetchHooks Function()
    >;
typedef $TxsCreateCompanionBuilder = TxsCompanion Function({
  required String id,
  required String type,
  required int date,
  required String accountId,
  Value<String?> toAccountId,
  required int amount,
  Value<int?> toAmount,
  Value<String?> categoryId,
  required String note,
  required String description,
  Value<String?> currency,
  Value<double?> originalAmount,
  Value<String?> recurringId,
  required int createdAt,
  required int updatedAt,
  required String tags,
  Value<String?> splitId,
  Value<int?> splitPart,
  Value<int?> splitTotal,
  Value<String?> feeId,
  Value<int> rowid,
});
typedef $TxsUpdateCompanionBuilder = TxsCompanion Function({
  Value<String> id,
  Value<String> type,
  Value<int> date,
  Value<String> accountId,
  Value<String?> toAccountId,
  Value<int> amount,
  Value<int?> toAmount,
  Value<String?> categoryId,
  Value<String> note,
  Value<String> description,
  Value<String?> currency,
  Value<double?> originalAmount,
  Value<String?> recurringId,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<String> tags,
  Value<String?> splitId,
  Value<int?> splitPart,
  Value<int?> splitTotal,
  Value<String?> feeId,
  Value<int> rowid,
});

class $TxsFilterComposer extends Composer<_$OrbitDatabase, Txs> {
  $TxsFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get date => $composableBuilder(
    column: $table.date,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get toAccountId => $composableBuilder(
    column: $table.toAccountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get amount => $composableBuilder(
    column: $table.amount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get toAmount => $composableBuilder(
    column: $table.toAmount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get categoryId => $composableBuilder(
    column: $table.categoryId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get currency => $composableBuilder(
    column: $table.currency,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get originalAmount => $composableBuilder(
    column: $table.originalAmount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get recurringId => $composableBuilder(
    column: $table.recurringId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get tags => $composableBuilder(
    column: $table.tags,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get splitId => $composableBuilder(
    column: $table.splitId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get splitPart => $composableBuilder(
    column: $table.splitPart,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get splitTotal => $composableBuilder(
    column: $table.splitTotal,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get feeId => $composableBuilder(
    column: $table.feeId,
    builder: (column) => ColumnFilters(column),
  );
}

class $TxsOrderingComposer extends Composer<_$OrbitDatabase, Txs> {
  $TxsOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get date => $composableBuilder(
    column: $table.date,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get toAccountId => $composableBuilder(
    column: $table.toAccountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get amount => $composableBuilder(
    column: $table.amount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get toAmount => $composableBuilder(
    column: $table.toAmount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get categoryId => $composableBuilder(
    column: $table.categoryId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get currency => $composableBuilder(
    column: $table.currency,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get originalAmount => $composableBuilder(
    column: $table.originalAmount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get recurringId => $composableBuilder(
    column: $table.recurringId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get tags => $composableBuilder(
    column: $table.tags,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get splitId => $composableBuilder(
    column: $table.splitId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get splitPart => $composableBuilder(
    column: $table.splitPart,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get splitTotal => $composableBuilder(
    column: $table.splitTotal,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get feeId => $composableBuilder(
    column: $table.feeId,
    builder: (column) => ColumnOrderings(column),
  );
}

class $TxsAnnotationComposer extends Composer<_$OrbitDatabase, Txs> {
  $TxsAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get type =>
      $composableBuilder(column: $table.type, builder: (column) => column);

  GeneratedColumn<int> get date =>
      $composableBuilder(column: $table.date, builder: (column) => column);

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<String> get toAccountId => $composableBuilder(
    column: $table.toAccountId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get amount =>
      $composableBuilder(column: $table.amount, builder: (column) => column);

  GeneratedColumn<int> get toAmount =>
      $composableBuilder(column: $table.toAmount, builder: (column) => column);

  GeneratedColumn<String> get categoryId => $composableBuilder(
    column: $table.categoryId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get note =>
      $composableBuilder(column: $table.note, builder: (column) => column);

  GeneratedColumn<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => column,
  );

  GeneratedColumn<String> get currency =>
      $composableBuilder(column: $table.currency, builder: (column) => column);

  GeneratedColumn<double> get originalAmount => $composableBuilder(
    column: $table.originalAmount,
    builder: (column) => column,
  );

  GeneratedColumn<String> get recurringId => $composableBuilder(
    column: $table.recurringId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<String> get tags =>
      $composableBuilder(column: $table.tags, builder: (column) => column);

  GeneratedColumn<String> get splitId =>
      $composableBuilder(column: $table.splitId, builder: (column) => column);

  GeneratedColumn<int> get splitPart =>
      $composableBuilder(column: $table.splitPart, builder: (column) => column);

  GeneratedColumn<int> get splitTotal => $composableBuilder(
    column: $table.splitTotal,
    builder: (column) => column,
  );

  GeneratedColumn<String> get feeId =>
      $composableBuilder(column: $table.feeId, builder: (column) => column);
}

class $TxsTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          Txs,
          TxRow,
          $TxsFilterComposer,
          $TxsOrderingComposer,
          $TxsAnnotationComposer,
          $TxsCreateCompanionBuilder,
          $TxsUpdateCompanionBuilder,
          (TxRow, BaseReferences<_$OrbitDatabase, Txs, TxRow>),
          TxRow,
          PrefetchHooks Function()
        > {
  $TxsTableManager(_$OrbitDatabase db, Txs table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $TxsFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $TxsOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $TxsAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> type = const Value.absent(),
                Value<int> date = const Value.absent(),
                Value<String> accountId = const Value.absent(),
                Value<String?> toAccountId = const Value.absent(),
                Value<int> amount = const Value.absent(),
                Value<int?> toAmount = const Value.absent(),
                Value<String?> categoryId = const Value.absent(),
                Value<String> note = const Value.absent(),
                Value<String> description = const Value.absent(),
                Value<String?> currency = const Value.absent(),
                Value<double?> originalAmount = const Value.absent(),
                Value<String?> recurringId = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<String> tags = const Value.absent(),
                Value<String?> splitId = const Value.absent(),
                Value<int?> splitPart = const Value.absent(),
                Value<int?> splitTotal = const Value.absent(),
                Value<String?> feeId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TxsCompanion(
                id: id,
                type: type,
                date: date,
                accountId: accountId,
                toAccountId: toAccountId,
                amount: amount,
                toAmount: toAmount,
                categoryId: categoryId,
                note: note,
                description: description,
                currency: currency,
                originalAmount: originalAmount,
                recurringId: recurringId,
                createdAt: createdAt,
                updatedAt: updatedAt,
                tags: tags,
                splitId: splitId,
                splitPart: splitPart,
                splitTotal: splitTotal,
                feeId: feeId,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String type,
                required int date,
                required String accountId,
                Value<String?> toAccountId = const Value.absent(),
                required int amount,
                Value<int?> toAmount = const Value.absent(),
                Value<String?> categoryId = const Value.absent(),
                required String note,
                required String description,
                Value<String?> currency = const Value.absent(),
                Value<double?> originalAmount = const Value.absent(),
                Value<String?> recurringId = const Value.absent(),
                required int createdAt,
                required int updatedAt,
                required String tags,
                Value<String?> splitId = const Value.absent(),
                Value<int?> splitPart = const Value.absent(),
                Value<int?> splitTotal = const Value.absent(),
                Value<String?> feeId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TxsCompanion.insert(
                id: id,
                type: type,
                date: date,
                accountId: accountId,
                toAccountId: toAccountId,
                amount: amount,
                toAmount: toAmount,
                categoryId: categoryId,
                note: note,
                description: description,
                currency: currency,
                originalAmount: originalAmount,
                recurringId: recurringId,
                createdAt: createdAt,
                updatedAt: updatedAt,
                tags: tags,
                splitId: splitId,
                splitPart: splitPart,
                splitTotal: splitTotal,
                feeId: feeId,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<Txs, TxRow>(table),
                  BaseReferences<_$OrbitDatabase, Txs, TxRow>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $TxsProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      Txs,
      TxRow,
      $TxsFilterComposer,
      $TxsOrderingComposer,
      $TxsAnnotationComposer,
      $TxsCreateCompanionBuilder,
      $TxsUpdateCompanionBuilder,
      (TxRow, BaseReferences<_$OrbitDatabase, Txs, TxRow>),
      TxRow,
      PrefetchHooks Function()
    >;
typedef $RecurringCreateCompanionBuilder = RecurringCompanion Function({
  required String id,
  required String type,
  required String accountId,
  Value<String?> toAccountId,
  required int amount,
  Value<String?> categoryId,
  required String note,
  required String frequency,
  required int nextDate,
  Value<int?> endDate,
  required int active,
  Value<String?> currency,
  required String description,
  Value<String> tags,
  Value<int> rowid,
});
typedef $RecurringUpdateCompanionBuilder = RecurringCompanion Function({
  Value<String> id,
  Value<String> type,
  Value<String> accountId,
  Value<String?> toAccountId,
  Value<int> amount,
  Value<String?> categoryId,
  Value<String> note,
  Value<String> frequency,
  Value<int> nextDate,
  Value<int?> endDate,
  Value<int> active,
  Value<String?> currency,
  Value<String> description,
  Value<String> tags,
  Value<int> rowid,
});

class $RecurringFilterComposer extends Composer<_$OrbitDatabase, Recurring> {
  $RecurringFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get toAccountId => $composableBuilder(
    column: $table.toAccountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get amount => $composableBuilder(
    column: $table.amount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get categoryId => $composableBuilder(
    column: $table.categoryId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get frequency => $composableBuilder(
    column: $table.frequency,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get nextDate => $composableBuilder(
    column: $table.nextDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get endDate => $composableBuilder(
    column: $table.endDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get active => $composableBuilder(
    column: $table.active,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get currency => $composableBuilder(
    column: $table.currency,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get tags => $composableBuilder(
    column: $table.tags,
    builder: (column) => ColumnFilters(column),
  );
}

class $RecurringOrderingComposer extends Composer<_$OrbitDatabase, Recurring> {
  $RecurringOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get toAccountId => $composableBuilder(
    column: $table.toAccountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get amount => $composableBuilder(
    column: $table.amount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get categoryId => $composableBuilder(
    column: $table.categoryId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get frequency => $composableBuilder(
    column: $table.frequency,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get nextDate => $composableBuilder(
    column: $table.nextDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get endDate => $composableBuilder(
    column: $table.endDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get active => $composableBuilder(
    column: $table.active,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get currency => $composableBuilder(
    column: $table.currency,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get tags => $composableBuilder(
    column: $table.tags,
    builder: (column) => ColumnOrderings(column),
  );
}

class $RecurringAnnotationComposer
    extends Composer<_$OrbitDatabase, Recurring> {
  $RecurringAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get type =>
      $composableBuilder(column: $table.type, builder: (column) => column);

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<String> get toAccountId => $composableBuilder(
    column: $table.toAccountId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get amount =>
      $composableBuilder(column: $table.amount, builder: (column) => column);

  GeneratedColumn<String> get categoryId => $composableBuilder(
    column: $table.categoryId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get note =>
      $composableBuilder(column: $table.note, builder: (column) => column);

  GeneratedColumn<String> get frequency =>
      $composableBuilder(column: $table.frequency, builder: (column) => column);

  GeneratedColumn<int> get nextDate =>
      $composableBuilder(column: $table.nextDate, builder: (column) => column);

  GeneratedColumn<int> get endDate =>
      $composableBuilder(column: $table.endDate, builder: (column) => column);

  GeneratedColumn<int> get active =>
      $composableBuilder(column: $table.active, builder: (column) => column);

  GeneratedColumn<String> get currency =>
      $composableBuilder(column: $table.currency, builder: (column) => column);

  GeneratedColumn<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => column,
  );

  GeneratedColumn<String> get tags =>
      $composableBuilder(column: $table.tags, builder: (column) => column);
}

class $RecurringTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          Recurring,
          RecurringRow,
          $RecurringFilterComposer,
          $RecurringOrderingComposer,
          $RecurringAnnotationComposer,
          $RecurringCreateCompanionBuilder,
          $RecurringUpdateCompanionBuilder,
          (
            RecurringRow,
            BaseReferences<_$OrbitDatabase, Recurring, RecurringRow>,
          ),
          RecurringRow,
          PrefetchHooks Function()
        > {
  $RecurringTableManager(_$OrbitDatabase db, Recurring table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $RecurringFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $RecurringOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $RecurringAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> type = const Value.absent(),
                Value<String> accountId = const Value.absent(),
                Value<String?> toAccountId = const Value.absent(),
                Value<int> amount = const Value.absent(),
                Value<String?> categoryId = const Value.absent(),
                Value<String> note = const Value.absent(),
                Value<String> frequency = const Value.absent(),
                Value<int> nextDate = const Value.absent(),
                Value<int?> endDate = const Value.absent(),
                Value<int> active = const Value.absent(),
                Value<String?> currency = const Value.absent(),
                Value<String> description = const Value.absent(),
                Value<String> tags = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => RecurringCompanion(
                id: id,
                type: type,
                accountId: accountId,
                toAccountId: toAccountId,
                amount: amount,
                categoryId: categoryId,
                note: note,
                frequency: frequency,
                nextDate: nextDate,
                endDate: endDate,
                active: active,
                currency: currency,
                description: description,
                tags: tags,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String type,
                required String accountId,
                Value<String?> toAccountId = const Value.absent(),
                required int amount,
                Value<String?> categoryId = const Value.absent(),
                required String note,
                required String frequency,
                required int nextDate,
                Value<int?> endDate = const Value.absent(),
                required int active,
                Value<String?> currency = const Value.absent(),
                required String description,
                Value<String> tags = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => RecurringCompanion.insert(
                id: id,
                type: type,
                accountId: accountId,
                toAccountId: toAccountId,
                amount: amount,
                categoryId: categoryId,
                note: note,
                frequency: frequency,
                nextDate: nextDate,
                endDate: endDate,
                active: active,
                currency: currency,
                description: description,
                tags: tags,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<Recurring, RecurringRow>(table),
                  BaseReferences<_$OrbitDatabase, Recurring, RecurringRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $RecurringProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      Recurring,
      RecurringRow,
      $RecurringFilterComposer,
      $RecurringOrderingComposer,
      $RecurringAnnotationComposer,
      $RecurringCreateCompanionBuilder,
      $RecurringUpdateCompanionBuilder,
      (RecurringRow, BaseReferences<_$OrbitDatabase, Recurring, RecurringRow>),
      RecurringRow,
      PrefetchHooks Function()
    >;
typedef $CurrenciesCreateCompanionBuilder = CurrenciesCompanion Function({
  required String code,
  required String name,
  required String symbol,
  required double rate,
  required int main,
  Value<int> rowid,
});
typedef $CurrenciesUpdateCompanionBuilder = CurrenciesCompanion Function({
  Value<String> code,
  Value<String> name,
  Value<String> symbol,
  Value<double> rate,
  Value<int> main,
  Value<int> rowid,
});

class $CurrenciesFilterComposer extends Composer<_$OrbitDatabase, Currencies> {
  $CurrenciesFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get code => $composableBuilder(
    column: $table.code,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get symbol => $composableBuilder(
    column: $table.symbol,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get rate => $composableBuilder(
    column: $table.rate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get main => $composableBuilder(
    column: $table.main,
    builder: (column) => ColumnFilters(column),
  );
}

class $CurrenciesOrderingComposer
    extends Composer<_$OrbitDatabase, Currencies> {
  $CurrenciesOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get code => $composableBuilder(
    column: $table.code,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get symbol => $composableBuilder(
    column: $table.symbol,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get rate => $composableBuilder(
    column: $table.rate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get main => $composableBuilder(
    column: $table.main,
    builder: (column) => ColumnOrderings(column),
  );
}

class $CurrenciesAnnotationComposer
    extends Composer<_$OrbitDatabase, Currencies> {
  $CurrenciesAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get code =>
      $composableBuilder(column: $table.code, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get symbol =>
      $composableBuilder(column: $table.symbol, builder: (column) => column);

  GeneratedColumn<double> get rate =>
      $composableBuilder(column: $table.rate, builder: (column) => column);

  GeneratedColumn<int> get main =>
      $composableBuilder(column: $table.main, builder: (column) => column);
}

class $CurrenciesTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          Currencies,
          CurrencyRow,
          $CurrenciesFilterComposer,
          $CurrenciesOrderingComposer,
          $CurrenciesAnnotationComposer,
          $CurrenciesCreateCompanionBuilder,
          $CurrenciesUpdateCompanionBuilder,
          (
            CurrencyRow,
            BaseReferences<_$OrbitDatabase, Currencies, CurrencyRow>,
          ),
          CurrencyRow,
          PrefetchHooks Function()
        > {
  $CurrenciesTableManager(_$OrbitDatabase db, Currencies table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $CurrenciesFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $CurrenciesOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $CurrenciesAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> code = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> symbol = const Value.absent(),
                Value<double> rate = const Value.absent(),
                Value<int> main = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CurrenciesCompanion(
                code: code,
                name: name,
                symbol: symbol,
                rate: rate,
                main: main,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String code,
                required String name,
                required String symbol,
                required double rate,
                required int main,
                Value<int> rowid = const Value.absent(),
              }) => CurrenciesCompanion.insert(
                code: code,
                name: name,
                symbol: symbol,
                rate: rate,
                main: main,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<Currencies, CurrencyRow>(table),
                  BaseReferences<_$OrbitDatabase, Currencies, CurrencyRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $CurrenciesProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      Currencies,
      CurrencyRow,
      $CurrenciesFilterComposer,
      $CurrenciesOrderingComposer,
      $CurrenciesAnnotationComposer,
      $CurrenciesCreateCompanionBuilder,
      $CurrenciesUpdateCompanionBuilder,
      (CurrencyRow, BaseReferences<_$OrbitDatabase, Currencies, CurrencyRow>),
      CurrencyRow,
      PrefetchHooks Function()
    >;
typedef $BookmarksCreateCompanionBuilder = BookmarksCompanion Function({
  required String id,
  required String type,
  Value<String?> accountId,
  Value<String?> toAccountId,
  Value<int?> amount,
  Value<String?> categoryId,
  required String note,
  required String description,
  required int sortOrder,
  Value<int> rowid,
});
typedef $BookmarksUpdateCompanionBuilder = BookmarksCompanion Function({
  Value<String> id,
  Value<String> type,
  Value<String?> accountId,
  Value<String?> toAccountId,
  Value<int?> amount,
  Value<String?> categoryId,
  Value<String> note,
  Value<String> description,
  Value<int> sortOrder,
  Value<int> rowid,
});

class $BookmarksFilterComposer extends Composer<_$OrbitDatabase, Bookmarks> {
  $BookmarksFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get toAccountId => $composableBuilder(
    column: $table.toAccountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get amount => $composableBuilder(
    column: $table.amount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get categoryId => $composableBuilder(
    column: $table.categoryId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );
}

class $BookmarksOrderingComposer extends Composer<_$OrbitDatabase, Bookmarks> {
  $BookmarksOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get toAccountId => $composableBuilder(
    column: $table.toAccountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get amount => $composableBuilder(
    column: $table.amount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get categoryId => $composableBuilder(
    column: $table.categoryId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );
}

class $BookmarksAnnotationComposer
    extends Composer<_$OrbitDatabase, Bookmarks> {
  $BookmarksAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get type =>
      $composableBuilder(column: $table.type, builder: (column) => column);

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<String> get toAccountId => $composableBuilder(
    column: $table.toAccountId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get amount =>
      $composableBuilder(column: $table.amount, builder: (column) => column);

  GeneratedColumn<String> get categoryId => $composableBuilder(
    column: $table.categoryId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get note =>
      $composableBuilder(column: $table.note, builder: (column) => column);

  GeneratedColumn<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => column,
  );

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);
}

class $BookmarksTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          Bookmarks,
          BookmarkRow,
          $BookmarksFilterComposer,
          $BookmarksOrderingComposer,
          $BookmarksAnnotationComposer,
          $BookmarksCreateCompanionBuilder,
          $BookmarksUpdateCompanionBuilder,
          (
            BookmarkRow,
            BaseReferences<_$OrbitDatabase, Bookmarks, BookmarkRow>,
          ),
          BookmarkRow,
          PrefetchHooks Function()
        > {
  $BookmarksTableManager(_$OrbitDatabase db, Bookmarks table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $BookmarksFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $BookmarksOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $BookmarksAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> type = const Value.absent(),
                Value<String?> accountId = const Value.absent(),
                Value<String?> toAccountId = const Value.absent(),
                Value<int?> amount = const Value.absent(),
                Value<String?> categoryId = const Value.absent(),
                Value<String> note = const Value.absent(),
                Value<String> description = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => BookmarksCompanion(
                id: id,
                type: type,
                accountId: accountId,
                toAccountId: toAccountId,
                amount: amount,
                categoryId: categoryId,
                note: note,
                description: description,
                sortOrder: sortOrder,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String type,
                Value<String?> accountId = const Value.absent(),
                Value<String?> toAccountId = const Value.absent(),
                Value<int?> amount = const Value.absent(),
                Value<String?> categoryId = const Value.absent(),
                required String note,
                required String description,
                required int sortOrder,
                Value<int> rowid = const Value.absent(),
              }) => BookmarksCompanion.insert(
                id: id,
                type: type,
                accountId: accountId,
                toAccountId: toAccountId,
                amount: amount,
                categoryId: categoryId,
                note: note,
                description: description,
                sortOrder: sortOrder,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<Bookmarks, BookmarkRow>(table),
                  BaseReferences<_$OrbitDatabase, Bookmarks, BookmarkRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $BookmarksProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      Bookmarks,
      BookmarkRow,
      $BookmarksFilterComposer,
      $BookmarksOrderingComposer,
      $BookmarksAnnotationComposer,
      $BookmarksCreateCompanionBuilder,
      $BookmarksUpdateCompanionBuilder,
      (BookmarkRow, BaseReferences<_$OrbitDatabase, Bookmarks, BookmarkRow>),
      BookmarkRow,
      PrefetchHooks Function()
    >;
typedef $BudgetsCreateCompanionBuilder = BudgetsCompanion Function({
  required String id,
  Value<String?> categoryId,
  required int amount,
  required int sortOrder,
  Value<String> periods,
  Value<int> rowid,
});
typedef $BudgetsUpdateCompanionBuilder = BudgetsCompanion Function({
  Value<String> id,
  Value<String?> categoryId,
  Value<int> amount,
  Value<int> sortOrder,
  Value<String> periods,
  Value<int> rowid,
});

class $BudgetsFilterComposer extends Composer<_$OrbitDatabase, Budgets> {
  $BudgetsFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get categoryId => $composableBuilder(
    column: $table.categoryId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get amount => $composableBuilder(
    column: $table.amount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get periods => $composableBuilder(
    column: $table.periods,
    builder: (column) => ColumnFilters(column),
  );
}

class $BudgetsOrderingComposer extends Composer<_$OrbitDatabase, Budgets> {
  $BudgetsOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get categoryId => $composableBuilder(
    column: $table.categoryId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get amount => $composableBuilder(
    column: $table.amount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get periods => $composableBuilder(
    column: $table.periods,
    builder: (column) => ColumnOrderings(column),
  );
}

class $BudgetsAnnotationComposer extends Composer<_$OrbitDatabase, Budgets> {
  $BudgetsAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get categoryId => $composableBuilder(
    column: $table.categoryId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get amount =>
      $composableBuilder(column: $table.amount, builder: (column) => column);

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);

  GeneratedColumn<String> get periods =>
      $composableBuilder(column: $table.periods, builder: (column) => column);
}

class $BudgetsTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          Budgets,
          BudgetRow,
          $BudgetsFilterComposer,
          $BudgetsOrderingComposer,
          $BudgetsAnnotationComposer,
          $BudgetsCreateCompanionBuilder,
          $BudgetsUpdateCompanionBuilder,
          (BudgetRow, BaseReferences<_$OrbitDatabase, Budgets, BudgetRow>),
          BudgetRow,
          PrefetchHooks Function()
        > {
  $BudgetsTableManager(_$OrbitDatabase db, Budgets table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $BudgetsFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $BudgetsOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $BudgetsAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String?> categoryId = const Value.absent(),
                Value<int> amount = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<String> periods = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => BudgetsCompanion(
                id: id,
                categoryId: categoryId,
                amount: amount,
                sortOrder: sortOrder,
                periods: periods,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                Value<String?> categoryId = const Value.absent(),
                required int amount,
                required int sortOrder,
                Value<String> periods = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => BudgetsCompanion.insert(
                id: id,
                categoryId: categoryId,
                amount: amount,
                sortOrder: sortOrder,
                periods: periods,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<Budgets, BudgetRow>(table),
                  BaseReferences<_$OrbitDatabase, Budgets, BudgetRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $BudgetsProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      Budgets,
      BudgetRow,
      $BudgetsFilterComposer,
      $BudgetsOrderingComposer,
      $BudgetsAnnotationComposer,
      $BudgetsCreateCompanionBuilder,
      $BudgetsUpdateCompanionBuilder,
      (BudgetRow, BaseReferences<_$OrbitDatabase, Budgets, BudgetRow>),
      BudgetRow,
      PrefetchHooks Function()
    >;
typedef $TagsCreateCompanionBuilder = TagsCompanion Function({
  required String id,
  required String name,
  required int sortOrder,
  Value<int> rowid,
});
typedef $TagsUpdateCompanionBuilder = TagsCompanion Function({
  Value<String> id,
  Value<String> name,
  Value<int> sortOrder,
  Value<int> rowid,
});

class $TagsFilterComposer extends Composer<_$OrbitDatabase, Tags> {
  $TagsFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );
}

class $TagsOrderingComposer extends Composer<_$OrbitDatabase, Tags> {
  $TagsOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );
}

class $TagsAnnotationComposer extends Composer<_$OrbitDatabase, Tags> {
  $TagsAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);
}

class $TagsTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          Tags,
          TagRow,
          $TagsFilterComposer,
          $TagsOrderingComposer,
          $TagsAnnotationComposer,
          $TagsCreateCompanionBuilder,
          $TagsUpdateCompanionBuilder,
          (TagRow, BaseReferences<_$OrbitDatabase, Tags, TagRow>),
          TagRow,
          PrefetchHooks Function()
        > {
  $TagsTableManager(_$OrbitDatabase db, Tags table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $TagsFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $TagsOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $TagsAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TagsCompanion(
                id: id,
                name: name,
                sortOrder: sortOrder,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String name,
                required int sortOrder,
                Value<int> rowid = const Value.absent(),
              }) => TagsCompanion.insert(
                id: id,
                name: name,
                sortOrder: sortOrder,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<Tags, TagRow>(table),
                  BaseReferences<_$OrbitDatabase, Tags, TagRow>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $TagsProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      Tags,
      TagRow,
      $TagsFilterComposer,
      $TagsOrderingComposer,
      $TagsAnnotationComposer,
      $TagsCreateCompanionBuilder,
      $TagsUpdateCompanionBuilder,
      (TagRow, BaseReferences<_$OrbitDatabase, Tags, TagRow>),
      TagRow,
      PrefetchHooks Function()
    >;
typedef $MemosCreateCompanionBuilder = MemosCompanion Function({
  required String id,
  required int date,
  required String title,
  required String text$,
  required int color,
  required int pinned,
  Value<int> rowid,
});
typedef $MemosUpdateCompanionBuilder = MemosCompanion Function({
  Value<String> id,
  Value<int> date,
  Value<String> title,
  Value<String> text$,
  Value<int> color,
  Value<int> pinned,
  Value<int> rowid,
});

class $MemosFilterComposer extends Composer<_$OrbitDatabase, Memos> {
  $MemosFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get date => $composableBuilder(
    column: $table.date,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get text$ => $composableBuilder(
    column: $table.text$,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get color => $composableBuilder(
    column: $table.color,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get pinned => $composableBuilder(
    column: $table.pinned,
    builder: (column) => ColumnFilters(column),
  );
}

class $MemosOrderingComposer extends Composer<_$OrbitDatabase, Memos> {
  $MemosOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get date => $composableBuilder(
    column: $table.date,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get text$ => $composableBuilder(
    column: $table.text$,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get color => $composableBuilder(
    column: $table.color,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get pinned => $composableBuilder(
    column: $table.pinned,
    builder: (column) => ColumnOrderings(column),
  );
}

class $MemosAnnotationComposer extends Composer<_$OrbitDatabase, Memos> {
  $MemosAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get date =>
      $composableBuilder(column: $table.date, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get text$ =>
      $composableBuilder(column: $table.text$, builder: (column) => column);

  GeneratedColumn<int> get color =>
      $composableBuilder(column: $table.color, builder: (column) => column);

  GeneratedColumn<int> get pinned =>
      $composableBuilder(column: $table.pinned, builder: (column) => column);
}

class $MemosTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          Memos,
          MemoRow,
          $MemosFilterComposer,
          $MemosOrderingComposer,
          $MemosAnnotationComposer,
          $MemosCreateCompanionBuilder,
          $MemosUpdateCompanionBuilder,
          (MemoRow, BaseReferences<_$OrbitDatabase, Memos, MemoRow>),
          MemoRow,
          PrefetchHooks Function()
        > {
  $MemosTableManager(_$OrbitDatabase db, Memos table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $MemosFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $MemosOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $MemosAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<int> date = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> text$ = const Value.absent(),
                Value<int> color = const Value.absent(),
                Value<int> pinned = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MemosCompanion(
                id: id,
                date: date,
                title: title,
                text$: text$,
                color: color,
                pinned: pinned,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required int date,
                required String title,
                required String text$,
                required int color,
                required int pinned,
                Value<int> rowid = const Value.absent(),
              }) => MemosCompanion.insert(
                id: id,
                date: date,
                title: title,
                text$: text$,
                color: color,
                pinned: pinned,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<Memos, MemoRow>(table),
                  BaseReferences<_$OrbitDatabase, Memos, MemoRow>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $MemosProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      Memos,
      MemoRow,
      $MemosFilterComposer,
      $MemosOrderingComposer,
      $MemosAnnotationComposer,
      $MemosCreateCompanionBuilder,
      $MemosUpdateCompanionBuilder,
      (MemoRow, BaseReferences<_$OrbitDatabase, Memos, MemoRow>),
      MemoRow,
      PrefetchHooks Function()
    >;
typedef $TrashCreateCompanionBuilder = TrashCompanion Function({
  required String id,
  required String json,
  required int deletedAt,
  Value<int> rowid,
});
typedef $TrashUpdateCompanionBuilder = TrashCompanion Function({
  Value<String> id,
  Value<String> json,
  Value<int> deletedAt,
  Value<int> rowid,
});

class $TrashFilterComposer extends Composer<_$OrbitDatabase, Trash> {
  $TrashFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $TrashOrderingComposer extends Composer<_$OrbitDatabase, Trash> {
  $TrashOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $TrashAnnotationComposer extends Composer<_$OrbitDatabase, Trash> {
  $TrashAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get json =>
      $composableBuilder(column: $table.json, builder: (column) => column);

  GeneratedColumn<int> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);
}

class $TrashTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          Trash,
          TrashRow,
          $TrashFilterComposer,
          $TrashOrderingComposer,
          $TrashAnnotationComposer,
          $TrashCreateCompanionBuilder,
          $TrashUpdateCompanionBuilder,
          (TrashRow, BaseReferences<_$OrbitDatabase, Trash, TrashRow>),
          TrashRow,
          PrefetchHooks Function()
        > {
  $TrashTableManager(_$OrbitDatabase db, Trash table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $TrashFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $TrashOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $TrashAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> json = const Value.absent(),
                Value<int> deletedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TrashCompanion(
                id: id,
                json: json,
                deletedAt: deletedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String json,
                required int deletedAt,
                Value<int> rowid = const Value.absent(),
              }) => TrashCompanion.insert(
                id: id,
                json: json,
                deletedAt: deletedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<Trash, TrashRow>(table),
                  BaseReferences<_$OrbitDatabase, Trash, TrashRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $TrashProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      Trash,
      TrashRow,
      $TrashFilterComposer,
      $TrashOrderingComposer,
      $TrashAnnotationComposer,
      $TrashCreateCompanionBuilder,
      $TrashUpdateCompanionBuilder,
      (TrashRow, BaseReferences<_$OrbitDatabase, Trash, TrashRow>),
      TrashRow,
      PrefetchHooks Function()
    >;
typedef $RestoreReceiptCreateCompanionBuilder =
    RestoreReceiptCompanion Function({
      Value<int> id,
      required String operationId,
      required String candidateFingerprint,
    });
typedef $RestoreReceiptUpdateCompanionBuilder =
    RestoreReceiptCompanion Function({
      Value<int> id,
      Value<String> operationId,
      Value<String> candidateFingerprint,
    });

class $RestoreReceiptFilterComposer
    extends Composer<_$OrbitDatabase, RestoreReceipt> {
  $RestoreReceiptFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get operationId => $composableBuilder(
    column: $table.operationId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get candidateFingerprint => $composableBuilder(
    column: $table.candidateFingerprint,
    builder: (column) => ColumnFilters(column),
  );
}

class $RestoreReceiptOrderingComposer
    extends Composer<_$OrbitDatabase, RestoreReceipt> {
  $RestoreReceiptOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get operationId => $composableBuilder(
    column: $table.operationId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get candidateFingerprint => $composableBuilder(
    column: $table.candidateFingerprint,
    builder: (column) => ColumnOrderings(column),
  );
}

class $RestoreReceiptAnnotationComposer
    extends Composer<_$OrbitDatabase, RestoreReceipt> {
  $RestoreReceiptAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get operationId => $composableBuilder(
    column: $table.operationId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get candidateFingerprint => $composableBuilder(
    column: $table.candidateFingerprint,
    builder: (column) => column,
  );
}

class $RestoreReceiptTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          RestoreReceipt,
          RestoreReceiptRow,
          $RestoreReceiptFilterComposer,
          $RestoreReceiptOrderingComposer,
          $RestoreReceiptAnnotationComposer,
          $RestoreReceiptCreateCompanionBuilder,
          $RestoreReceiptUpdateCompanionBuilder,
          (
            RestoreReceiptRow,
            BaseReferences<_$OrbitDatabase, RestoreReceipt, RestoreReceiptRow>,
          ),
          RestoreReceiptRow,
          PrefetchHooks Function()
        > {
  $RestoreReceiptTableManager(_$OrbitDatabase db, RestoreReceipt table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $RestoreReceiptFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $RestoreReceiptOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $RestoreReceiptAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> operationId = const Value.absent(),
                Value<String> candidateFingerprint = const Value.absent(),
              }) => RestoreReceiptCompanion(
                id: id,
                operationId: operationId,
                candidateFingerprint: candidateFingerprint,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String operationId,
                required String candidateFingerprint,
              }) => RestoreReceiptCompanion.insert(
                id: id,
                operationId: operationId,
                candidateFingerprint: candidateFingerprint,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<RestoreReceipt, RestoreReceiptRow>(table),
                  BaseReferences<
                    _$OrbitDatabase,
                    RestoreReceipt,
                    RestoreReceiptRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $RestoreReceiptProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      RestoreReceipt,
      RestoreReceiptRow,
      $RestoreReceiptFilterComposer,
      $RestoreReceiptOrderingComposer,
      $RestoreReceiptAnnotationComposer,
      $RestoreReceiptCreateCompanionBuilder,
      $RestoreReceiptUpdateCompanionBuilder,
      (
        RestoreReceiptRow,
        BaseReferences<_$OrbitDatabase, RestoreReceipt, RestoreReceiptRow>,
      ),
      RestoreReceiptRow,
      PrefetchHooks Function()
    >;
typedef $SavedSearchesCreateCompanionBuilder = SavedSearchesCompanion Function({
  required String id,
  required String name,
  required String queryJson,
  required int createdAt,
  required int updatedAt,
  Value<int> rowid,
});
typedef $SavedSearchesUpdateCompanionBuilder = SavedSearchesCompanion Function({
  Value<String> id,
  Value<String> name,
  Value<String> queryJson,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int> rowid,
});

class $SavedSearchesFilterComposer
    extends Composer<_$OrbitDatabase, SavedSearches> {
  $SavedSearchesFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get queryJson => $composableBuilder(
    column: $table.queryJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $SavedSearchesOrderingComposer
    extends Composer<_$OrbitDatabase, SavedSearches> {
  $SavedSearchesOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get queryJson => $composableBuilder(
    column: $table.queryJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $SavedSearchesAnnotationComposer
    extends Composer<_$OrbitDatabase, SavedSearches> {
  $SavedSearchesAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get queryJson =>
      $composableBuilder(column: $table.queryJson, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $SavedSearchesTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          SavedSearches,
          SavedSearchRow,
          $SavedSearchesFilterComposer,
          $SavedSearchesOrderingComposer,
          $SavedSearchesAnnotationComposer,
          $SavedSearchesCreateCompanionBuilder,
          $SavedSearchesUpdateCompanionBuilder,
          (
            SavedSearchRow,
            BaseReferences<_$OrbitDatabase, SavedSearches, SavedSearchRow>,
          ),
          SavedSearchRow,
          PrefetchHooks Function()
        > {
  $SavedSearchesTableManager(_$OrbitDatabase db, SavedSearches table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $SavedSearchesFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $SavedSearchesOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $SavedSearchesAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> queryJson = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SavedSearchesCompanion(
                id: id,
                name: name,
                queryJson: queryJson,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String name,
                required String queryJson,
                required int createdAt,
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => SavedSearchesCompanion.insert(
                id: id,
                name: name,
                queryJson: queryJson,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<SavedSearches, SavedSearchRow>(table),
                  BaseReferences<
                    _$OrbitDatabase,
                    SavedSearches,
                    SavedSearchRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $SavedSearchesProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      SavedSearches,
      SavedSearchRow,
      $SavedSearchesFilterComposer,
      $SavedSearchesOrderingComposer,
      $SavedSearchesAnnotationComposer,
      $SavedSearchesCreateCompanionBuilder,
      $SavedSearchesUpdateCompanionBuilder,
      (
        SavedSearchRow,
        BaseReferences<_$OrbitDatabase, SavedSearches, SavedSearchRow>,
      ),
      SavedSearchRow,
      PrefetchHooks Function()
    >;
typedef $GoalsCreateCompanionBuilder = GoalsCompanion Function({
  required String id,
  required String name,
  required String kind,
  required String currency,
  required int targetMinor,
  Value<String?> dueDate,
  required String nextContributionDate,
  required int archived,
  required int cycle,
  required int revision,
  required int createdAt,
  required int updatedAt,
  Value<int> rowid,
});
typedef $GoalsUpdateCompanionBuilder = GoalsCompanion Function({
  Value<String> id,
  Value<String> name,
  Value<String> kind,
  Value<String> currency,
  Value<int> targetMinor,
  Value<String?> dueDate,
  Value<String> nextContributionDate,
  Value<int> archived,
  Value<int> cycle,
  Value<int> revision,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int> rowid,
});

class $GoalsFilterComposer extends Composer<_$OrbitDatabase, Goals> {
  $GoalsFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get currency => $composableBuilder(
    column: $table.currency,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get targetMinor => $composableBuilder(
    column: $table.targetMinor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get dueDate => $composableBuilder(
    column: $table.dueDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get nextContributionDate => $composableBuilder(
    column: $table.nextContributionDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get archived => $composableBuilder(
    column: $table.archived,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get cycle => $composableBuilder(
    column: $table.cycle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $GoalsOrderingComposer extends Composer<_$OrbitDatabase, Goals> {
  $GoalsOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get currency => $composableBuilder(
    column: $table.currency,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get targetMinor => $composableBuilder(
    column: $table.targetMinor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get dueDate => $composableBuilder(
    column: $table.dueDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get nextContributionDate => $composableBuilder(
    column: $table.nextContributionDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get archived => $composableBuilder(
    column: $table.archived,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get cycle => $composableBuilder(
    column: $table.cycle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $GoalsAnnotationComposer extends Composer<_$OrbitDatabase, Goals> {
  $GoalsAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get currency =>
      $composableBuilder(column: $table.currency, builder: (column) => column);

  GeneratedColumn<int> get targetMinor => $composableBuilder(
    column: $table.targetMinor,
    builder: (column) => column,
  );

  GeneratedColumn<String> get dueDate =>
      $composableBuilder(column: $table.dueDate, builder: (column) => column);

  GeneratedColumn<String> get nextContributionDate => $composableBuilder(
    column: $table.nextContributionDate,
    builder: (column) => column,
  );

  GeneratedColumn<int> get archived =>
      $composableBuilder(column: $table.archived, builder: (column) => column);

  GeneratedColumn<int> get cycle =>
      $composableBuilder(column: $table.cycle, builder: (column) => column);

  GeneratedColumn<int> get revision =>
      $composableBuilder(column: $table.revision, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $GoalsTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          Goals,
          GoalRow,
          $GoalsFilterComposer,
          $GoalsOrderingComposer,
          $GoalsAnnotationComposer,
          $GoalsCreateCompanionBuilder,
          $GoalsUpdateCompanionBuilder,
          (GoalRow, BaseReferences<_$OrbitDatabase, Goals, GoalRow>),
          GoalRow,
          PrefetchHooks Function()
        > {
  $GoalsTableManager(_$OrbitDatabase db, Goals table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $GoalsFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $GoalsOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $GoalsAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String> currency = const Value.absent(),
                Value<int> targetMinor = const Value.absent(),
                Value<String?> dueDate = const Value.absent(),
                Value<String> nextContributionDate = const Value.absent(),
                Value<int> archived = const Value.absent(),
                Value<int> cycle = const Value.absent(),
                Value<int> revision = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => GoalsCompanion(
                id: id,
                name: name,
                kind: kind,
                currency: currency,
                targetMinor: targetMinor,
                dueDate: dueDate,
                nextContributionDate: nextContributionDate,
                archived: archived,
                cycle: cycle,
                revision: revision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String name,
                required String kind,
                required String currency,
                required int targetMinor,
                Value<String?> dueDate = const Value.absent(),
                required String nextContributionDate,
                required int archived,
                required int cycle,
                required int revision,
                required int createdAt,
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => GoalsCompanion.insert(
                id: id,
                name: name,
                kind: kind,
                currency: currency,
                targetMinor: targetMinor,
                dueDate: dueDate,
                nextContributionDate: nextContributionDate,
                archived: archived,
                cycle: cycle,
                revision: revision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<Goals, GoalRow>(table),
                  BaseReferences<_$OrbitDatabase, Goals, GoalRow>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $GoalsProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      Goals,
      GoalRow,
      $GoalsFilterComposer,
      $GoalsOrderingComposer,
      $GoalsAnnotationComposer,
      $GoalsCreateCompanionBuilder,
      $GoalsUpdateCompanionBuilder,
      (GoalRow, BaseReferences<_$OrbitDatabase, Goals, GoalRow>),
      GoalRow,
      PrefetchHooks Function()
    >;
typedef $GoalAllocationsCreateCompanionBuilder =
    GoalAllocationsCompanion Function({
      required String goalId,
      required String accountId,
      required int amountMinor,
      Value<int> rowid,
    });
typedef $GoalAllocationsUpdateCompanionBuilder =
    GoalAllocationsCompanion Function({
      Value<String> goalId,
      Value<String> accountId,
      Value<int> amountMinor,
      Value<int> rowid,
    });

class $GoalAllocationsFilterComposer
    extends Composer<_$OrbitDatabase, GoalAllocations> {
  $GoalAllocationsFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get goalId => $composableBuilder(
    column: $table.goalId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get amountMinor => $composableBuilder(
    column: $table.amountMinor,
    builder: (column) => ColumnFilters(column),
  );
}

class $GoalAllocationsOrderingComposer
    extends Composer<_$OrbitDatabase, GoalAllocations> {
  $GoalAllocationsOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get goalId => $composableBuilder(
    column: $table.goalId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get amountMinor => $composableBuilder(
    column: $table.amountMinor,
    builder: (column) => ColumnOrderings(column),
  );
}

class $GoalAllocationsAnnotationComposer
    extends Composer<_$OrbitDatabase, GoalAllocations> {
  $GoalAllocationsAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get goalId =>
      $composableBuilder(column: $table.goalId, builder: (column) => column);

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<int> get amountMinor => $composableBuilder(
    column: $table.amountMinor,
    builder: (column) => column,
  );
}

class $GoalAllocationsTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          GoalAllocations,
          GoalAllocationRow,
          $GoalAllocationsFilterComposer,
          $GoalAllocationsOrderingComposer,
          $GoalAllocationsAnnotationComposer,
          $GoalAllocationsCreateCompanionBuilder,
          $GoalAllocationsUpdateCompanionBuilder,
          (
            GoalAllocationRow,
            BaseReferences<_$OrbitDatabase, GoalAllocations, GoalAllocationRow>,
          ),
          GoalAllocationRow,
          PrefetchHooks Function()
        > {
  $GoalAllocationsTableManager(_$OrbitDatabase db, GoalAllocations table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $GoalAllocationsFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $GoalAllocationsOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $GoalAllocationsAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> goalId = const Value.absent(),
                Value<String> accountId = const Value.absent(),
                Value<int> amountMinor = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => GoalAllocationsCompanion(
                goalId: goalId,
                accountId: accountId,
                amountMinor: amountMinor,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String goalId,
                required String accountId,
                required int amountMinor,
                Value<int> rowid = const Value.absent(),
              }) => GoalAllocationsCompanion.insert(
                goalId: goalId,
                accountId: accountId,
                amountMinor: amountMinor,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<GoalAllocations, GoalAllocationRow>(table),
                  BaseReferences<
                    _$OrbitDatabase,
                    GoalAllocations,
                    GoalAllocationRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $GoalAllocationsProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      GoalAllocations,
      GoalAllocationRow,
      $GoalAllocationsFilterComposer,
      $GoalAllocationsOrderingComposer,
      $GoalAllocationsAnnotationComposer,
      $GoalAllocationsCreateCompanionBuilder,
      $GoalAllocationsUpdateCompanionBuilder,
      (
        GoalAllocationRow,
        BaseReferences<_$OrbitDatabase, GoalAllocations, GoalAllocationRow>,
      ),
      GoalAllocationRow,
      PrefetchHooks Function()
    >;
typedef $GoalEventsCreateCompanionBuilder = GoalEventsCompanion Function({
  required String id,
  required String goalId,
  Value<String?> accountId,
  required int cycle,
  required String kind,
  required int deltaMinor,
  required int timestamp,
  required String snapshotJson,
  Value<int> rowid,
});
typedef $GoalEventsUpdateCompanionBuilder = GoalEventsCompanion Function({
  Value<String> id,
  Value<String> goalId,
  Value<String?> accountId,
  Value<int> cycle,
  Value<String> kind,
  Value<int> deltaMinor,
  Value<int> timestamp,
  Value<String> snapshotJson,
  Value<int> rowid,
});

class $GoalEventsFilterComposer extends Composer<_$OrbitDatabase, GoalEvents> {
  $GoalEventsFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get goalId => $composableBuilder(
    column: $table.goalId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get cycle => $composableBuilder(
    column: $table.cycle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deltaMinor => $composableBuilder(
    column: $table.deltaMinor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get timestamp => $composableBuilder(
    column: $table.timestamp,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get snapshotJson => $composableBuilder(
    column: $table.snapshotJson,
    builder: (column) => ColumnFilters(column),
  );
}

class $GoalEventsOrderingComposer
    extends Composer<_$OrbitDatabase, GoalEvents> {
  $GoalEventsOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get goalId => $composableBuilder(
    column: $table.goalId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get cycle => $composableBuilder(
    column: $table.cycle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deltaMinor => $composableBuilder(
    column: $table.deltaMinor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get timestamp => $composableBuilder(
    column: $table.timestamp,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get snapshotJson => $composableBuilder(
    column: $table.snapshotJson,
    builder: (column) => ColumnOrderings(column),
  );
}

class $GoalEventsAnnotationComposer
    extends Composer<_$OrbitDatabase, GoalEvents> {
  $GoalEventsAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get goalId =>
      $composableBuilder(column: $table.goalId, builder: (column) => column);

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<int> get cycle =>
      $composableBuilder(column: $table.cycle, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<int> get deltaMinor => $composableBuilder(
    column: $table.deltaMinor,
    builder: (column) => column,
  );

  GeneratedColumn<int> get timestamp =>
      $composableBuilder(column: $table.timestamp, builder: (column) => column);

  GeneratedColumn<String> get snapshotJson => $composableBuilder(
    column: $table.snapshotJson,
    builder: (column) => column,
  );
}

class $GoalEventsTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          GoalEvents,
          GoalEventRow,
          $GoalEventsFilterComposer,
          $GoalEventsOrderingComposer,
          $GoalEventsAnnotationComposer,
          $GoalEventsCreateCompanionBuilder,
          $GoalEventsUpdateCompanionBuilder,
          (
            GoalEventRow,
            BaseReferences<_$OrbitDatabase, GoalEvents, GoalEventRow>,
          ),
          GoalEventRow,
          PrefetchHooks Function()
        > {
  $GoalEventsTableManager(_$OrbitDatabase db, GoalEvents table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $GoalEventsFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $GoalEventsOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $GoalEventsAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> goalId = const Value.absent(),
                Value<String?> accountId = const Value.absent(),
                Value<int> cycle = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<int> deltaMinor = const Value.absent(),
                Value<int> timestamp = const Value.absent(),
                Value<String> snapshotJson = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => GoalEventsCompanion(
                id: id,
                goalId: goalId,
                accountId: accountId,
                cycle: cycle,
                kind: kind,
                deltaMinor: deltaMinor,
                timestamp: timestamp,
                snapshotJson: snapshotJson,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String goalId,
                Value<String?> accountId = const Value.absent(),
                required int cycle,
                required String kind,
                required int deltaMinor,
                required int timestamp,
                required String snapshotJson,
                Value<int> rowid = const Value.absent(),
              }) => GoalEventsCompanion.insert(
                id: id,
                goalId: goalId,
                accountId: accountId,
                cycle: cycle,
                kind: kind,
                deltaMinor: deltaMinor,
                timestamp: timestamp,
                snapshotJson: snapshotJson,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<GoalEvents, GoalEventRow>(table),
                  BaseReferences<_$OrbitDatabase, GoalEvents, GoalEventRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $GoalEventsProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      GoalEvents,
      GoalEventRow,
      $GoalEventsFilterComposer,
      $GoalEventsOrderingComposer,
      $GoalEventsAnnotationComposer,
      $GoalEventsCreateCompanionBuilder,
      $GoalEventsUpdateCompanionBuilder,
      (GoalEventRow, BaseReferences<_$OrbitDatabase, GoalEvents, GoalEventRow>),
      GoalEventRow,
      PrefetchHooks Function()
    >;
typedef $CategorisationRulesCreateCompanionBuilder =
    CategorisationRulesCompanion Function({
      required String id,
      required String ruleJson,
      Value<int> rowid,
    });
typedef $CategorisationRulesUpdateCompanionBuilder =
    CategorisationRulesCompanion Function({
      Value<String> id,
      Value<String> ruleJson,
      Value<int> rowid,
    });

class $CategorisationRulesFilterComposer
    extends Composer<_$OrbitDatabase, CategorisationRules> {
  $CategorisationRulesFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ruleJson => $composableBuilder(
    column: $table.ruleJson,
    builder: (column) => ColumnFilters(column),
  );
}

class $CategorisationRulesOrderingComposer
    extends Composer<_$OrbitDatabase, CategorisationRules> {
  $CategorisationRulesOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ruleJson => $composableBuilder(
    column: $table.ruleJson,
    builder: (column) => ColumnOrderings(column),
  );
}

class $CategorisationRulesAnnotationComposer
    extends Composer<_$OrbitDatabase, CategorisationRules> {
  $CategorisationRulesAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get ruleJson =>
      $composableBuilder(column: $table.ruleJson, builder: (column) => column);
}

class $CategorisationRulesTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          CategorisationRules,
          CategorisationRuleRow,
          $CategorisationRulesFilterComposer,
          $CategorisationRulesOrderingComposer,
          $CategorisationRulesAnnotationComposer,
          $CategorisationRulesCreateCompanionBuilder,
          $CategorisationRulesUpdateCompanionBuilder,
          (
            CategorisationRuleRow,
            BaseReferences<
              _$OrbitDatabase,
              CategorisationRules,
              CategorisationRuleRow
            >,
          ),
          CategorisationRuleRow,
          PrefetchHooks Function()
        > {
  $CategorisationRulesTableManager(
    _$OrbitDatabase db,
    CategorisationRules table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $CategorisationRulesFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $CategorisationRulesOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $CategorisationRulesAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> ruleJson = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CategorisationRulesCompanion(
                id: id,
                ruleJson: ruleJson,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String ruleJson,
                Value<int> rowid = const Value.absent(),
              }) => CategorisationRulesCompanion.insert(
                id: id,
                ruleJson: ruleJson,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<CategorisationRules, CategorisationRuleRow>(
                    table,
                  ),
                  BaseReferences<
                    _$OrbitDatabase,
                    CategorisationRules,
                    CategorisationRuleRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $CategorisationRulesProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      CategorisationRules,
      CategorisationRuleRow,
      $CategorisationRulesFilterComposer,
      $CategorisationRulesOrderingComposer,
      $CategorisationRulesAnnotationComposer,
      $CategorisationRulesCreateCompanionBuilder,
      $CategorisationRulesUpdateCompanionBuilder,
      (
        CategorisationRuleRow,
        BaseReferences<
          _$OrbitDatabase,
          CategorisationRules,
          CategorisationRuleRow
        >,
      ),
      CategorisationRuleRow,
      PrefetchHooks Function()
    >;
typedef $SharedRecordsCreateCompanionBuilder = SharedRecordsCompanion Function({
  required String recordKey,
  required String json,
  Value<int> rowid,
});
typedef $SharedRecordsUpdateCompanionBuilder = SharedRecordsCompanion Function({
  Value<String> recordKey,
  Value<String> json,
  Value<int> rowid,
});

class $SharedRecordsFilterComposer
    extends Composer<_$OrbitDatabase, SharedRecords> {
  $SharedRecordsFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get recordKey => $composableBuilder(
    column: $table.recordKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnFilters(column),
  );
}

class $SharedRecordsOrderingComposer
    extends Composer<_$OrbitDatabase, SharedRecords> {
  $SharedRecordsOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get recordKey => $composableBuilder(
    column: $table.recordKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnOrderings(column),
  );
}

class $SharedRecordsAnnotationComposer
    extends Composer<_$OrbitDatabase, SharedRecords> {
  $SharedRecordsAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get recordKey =>
      $composableBuilder(column: $table.recordKey, builder: (column) => column);

  GeneratedColumn<String> get json =>
      $composableBuilder(column: $table.json, builder: (column) => column);
}

class $SharedRecordsTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          SharedRecords,
          SharedRecordRow,
          $SharedRecordsFilterComposer,
          $SharedRecordsOrderingComposer,
          $SharedRecordsAnnotationComposer,
          $SharedRecordsCreateCompanionBuilder,
          $SharedRecordsUpdateCompanionBuilder,
          (
            SharedRecordRow,
            BaseReferences<_$OrbitDatabase, SharedRecords, SharedRecordRow>,
          ),
          SharedRecordRow,
          PrefetchHooks Function()
        > {
  $SharedRecordsTableManager(_$OrbitDatabase db, SharedRecords table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $SharedRecordsFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $SharedRecordsOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $SharedRecordsAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> recordKey = const Value.absent(),
                Value<String> json = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SharedRecordsCompanion(
                recordKey: recordKey,
                json: json,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String recordKey,
                required String json,
                Value<int> rowid = const Value.absent(),
              }) => SharedRecordsCompanion.insert(
                recordKey: recordKey,
                json: json,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<SharedRecords, SharedRecordRow>(table),
                  BaseReferences<
                    _$OrbitDatabase,
                    SharedRecords,
                    SharedRecordRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $SharedRecordsProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      SharedRecords,
      SharedRecordRow,
      $SharedRecordsFilterComposer,
      $SharedRecordsOrderingComposer,
      $SharedRecordsAnnotationComposer,
      $SharedRecordsCreateCompanionBuilder,
      $SharedRecordsUpdateCompanionBuilder,
      (
        SharedRecordRow,
        BaseReferences<_$OrbitDatabase, SharedRecords, SharedRecordRow>,
      ),
      SharedRecordRow,
      PrefetchHooks Function()
    >;
typedef $InvestmentRecordsCreateCompanionBuilder =
    InvestmentRecordsCompanion Function({
      required String recordKey,
      required String json,
      Value<int> rowid,
    });
typedef $InvestmentRecordsUpdateCompanionBuilder =
    InvestmentRecordsCompanion Function({
      Value<String> recordKey,
      Value<String> json,
      Value<int> rowid,
    });

class $InvestmentRecordsFilterComposer
    extends Composer<_$OrbitDatabase, InvestmentRecords> {
  $InvestmentRecordsFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get recordKey => $composableBuilder(
    column: $table.recordKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnFilters(column),
  );
}

class $InvestmentRecordsOrderingComposer
    extends Composer<_$OrbitDatabase, InvestmentRecords> {
  $InvestmentRecordsOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get recordKey => $composableBuilder(
    column: $table.recordKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnOrderings(column),
  );
}

class $InvestmentRecordsAnnotationComposer
    extends Composer<_$OrbitDatabase, InvestmentRecords> {
  $InvestmentRecordsAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get recordKey =>
      $composableBuilder(column: $table.recordKey, builder: (column) => column);

  GeneratedColumn<String> get json =>
      $composableBuilder(column: $table.json, builder: (column) => column);
}

class $InvestmentRecordsTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          InvestmentRecords,
          InvestmentRecordRow,
          $InvestmentRecordsFilterComposer,
          $InvestmentRecordsOrderingComposer,
          $InvestmentRecordsAnnotationComposer,
          $InvestmentRecordsCreateCompanionBuilder,
          $InvestmentRecordsUpdateCompanionBuilder,
          (
            InvestmentRecordRow,
            BaseReferences<
              _$OrbitDatabase,
              InvestmentRecords,
              InvestmentRecordRow
            >,
          ),
          InvestmentRecordRow,
          PrefetchHooks Function()
        > {
  $InvestmentRecordsTableManager(_$OrbitDatabase db, InvestmentRecords table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $InvestmentRecordsFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $InvestmentRecordsOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $InvestmentRecordsAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> recordKey = const Value.absent(),
                Value<String> json = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => InvestmentRecordsCompanion(
                recordKey: recordKey,
                json: json,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String recordKey,
                required String json,
                Value<int> rowid = const Value.absent(),
              }) => InvestmentRecordsCompanion.insert(
                recordKey: recordKey,
                json: json,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<InvestmentRecords, InvestmentRecordRow>(table),
                  BaseReferences<
                    _$OrbitDatabase,
                    InvestmentRecords,
                    InvestmentRecordRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $InvestmentRecordsProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      InvestmentRecords,
      InvestmentRecordRow,
      $InvestmentRecordsFilterComposer,
      $InvestmentRecordsOrderingComposer,
      $InvestmentRecordsAnnotationComposer,
      $InvestmentRecordsCreateCompanionBuilder,
      $InvestmentRecordsUpdateCompanionBuilder,
      (
        InvestmentRecordRow,
        BaseReferences<_$OrbitDatabase, InvestmentRecords, InvestmentRecordRow>,
      ),
      InvestmentRecordRow,
      PrefetchHooks Function()
    >;
typedef $EntrySourcesCreateCompanionBuilder = EntrySourcesCompanion Function({
  required String kind,
  required String externalId,
  required int revision,
  required String txIds,
  required int updatedAt,
  Value<int> rowid,
});
typedef $EntrySourcesUpdateCompanionBuilder = EntrySourcesCompanion Function({
  Value<String> kind,
  Value<String> externalId,
  Value<int> revision,
  Value<String> txIds,
  Value<int> updatedAt,
  Value<int> rowid,
});

class $EntrySourcesFilterComposer
    extends Composer<_$OrbitDatabase, EntrySources> {
  $EntrySourcesFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get externalId => $composableBuilder(
    column: $table.externalId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get txIds => $composableBuilder(
    column: $table.txIds,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $EntrySourcesOrderingComposer
    extends Composer<_$OrbitDatabase, EntrySources> {
  $EntrySourcesOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get externalId => $composableBuilder(
    column: $table.externalId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get txIds => $composableBuilder(
    column: $table.txIds,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $EntrySourcesAnnotationComposer
    extends Composer<_$OrbitDatabase, EntrySources> {
  $EntrySourcesAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get externalId => $composableBuilder(
    column: $table.externalId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get revision =>
      $composableBuilder(column: $table.revision, builder: (column) => column);

  GeneratedColumn<String> get txIds =>
      $composableBuilder(column: $table.txIds, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $EntrySourcesTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          EntrySources,
          EntrySourceRow,
          $EntrySourcesFilterComposer,
          $EntrySourcesOrderingComposer,
          $EntrySourcesAnnotationComposer,
          $EntrySourcesCreateCompanionBuilder,
          $EntrySourcesUpdateCompanionBuilder,
          (
            EntrySourceRow,
            BaseReferences<_$OrbitDatabase, EntrySources, EntrySourceRow>,
          ),
          EntrySourceRow,
          PrefetchHooks Function()
        > {
  $EntrySourcesTableManager(_$OrbitDatabase db, EntrySources table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $EntrySourcesFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $EntrySourcesOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $EntrySourcesAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> kind = const Value.absent(),
                Value<String> externalId = const Value.absent(),
                Value<int> revision = const Value.absent(),
                Value<String> txIds = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => EntrySourcesCompanion(
                kind: kind,
                externalId: externalId,
                revision: revision,
                txIds: txIds,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String kind,
                required String externalId,
                required int revision,
                required String txIds,
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => EntrySourcesCompanion.insert(
                kind: kind,
                externalId: externalId,
                revision: revision,
                txIds: txIds,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<EntrySources, EntrySourceRow>(table),
                  BaseReferences<_$OrbitDatabase, EntrySources, EntrySourceRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $EntrySourcesProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      EntrySources,
      EntrySourceRow,
      $EntrySourcesFilterComposer,
      $EntrySourcesOrderingComposer,
      $EntrySourcesAnnotationComposer,
      $EntrySourcesCreateCompanionBuilder,
      $EntrySourcesUpdateCompanionBuilder,
      (
        EntrySourceRow,
        BaseReferences<_$OrbitDatabase, EntrySources, EntrySourceRow>,
      ),
      EntrySourceRow,
      PrefetchHooks Function()
    >;
typedef $MonthlyReviewCreateCompanionBuilder = MonthlyReviewCompanion Function({
  required String month,
  required String note,
  Value<int?> reviewedAt,
  Value<String?> fingerprint,
  required int updatedAt,
  Value<int> rowid,
});
typedef $MonthlyReviewUpdateCompanionBuilder = MonthlyReviewCompanion Function({
  Value<String> month,
  Value<String> note,
  Value<int?> reviewedAt,
  Value<String?> fingerprint,
  Value<int> updatedAt,
  Value<int> rowid,
});

class $MonthlyReviewFilterComposer
    extends Composer<_$OrbitDatabase, MonthlyReview> {
  $MonthlyReviewFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get month => $composableBuilder(
    column: $table.month,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get reviewedAt => $composableBuilder(
    column: $table.reviewedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fingerprint => $composableBuilder(
    column: $table.fingerprint,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $MonthlyReviewOrderingComposer
    extends Composer<_$OrbitDatabase, MonthlyReview> {
  $MonthlyReviewOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get month => $composableBuilder(
    column: $table.month,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get reviewedAt => $composableBuilder(
    column: $table.reviewedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fingerprint => $composableBuilder(
    column: $table.fingerprint,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $MonthlyReviewAnnotationComposer
    extends Composer<_$OrbitDatabase, MonthlyReview> {
  $MonthlyReviewAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get month =>
      $composableBuilder(column: $table.month, builder: (column) => column);

  GeneratedColumn<String> get note =>
      $composableBuilder(column: $table.note, builder: (column) => column);

  GeneratedColumn<int> get reviewedAt => $composableBuilder(
    column: $table.reviewedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get fingerprint => $composableBuilder(
    column: $table.fingerprint,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $MonthlyReviewTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          MonthlyReview,
          MonthlyReviewData,
          $MonthlyReviewFilterComposer,
          $MonthlyReviewOrderingComposer,
          $MonthlyReviewAnnotationComposer,
          $MonthlyReviewCreateCompanionBuilder,
          $MonthlyReviewUpdateCompanionBuilder,
          (
            MonthlyReviewData,
            BaseReferences<_$OrbitDatabase, MonthlyReview, MonthlyReviewData>,
          ),
          MonthlyReviewData,
          PrefetchHooks Function()
        > {
  $MonthlyReviewTableManager(_$OrbitDatabase db, MonthlyReview table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $MonthlyReviewFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $MonthlyReviewOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $MonthlyReviewAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> month = const Value.absent(),
                Value<String> note = const Value.absent(),
                Value<int?> reviewedAt = const Value.absent(),
                Value<String?> fingerprint = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MonthlyReviewCompanion(
                month: month,
                note: note,
                reviewedAt: reviewedAt,
                fingerprint: fingerprint,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String month,
                required String note,
                Value<int?> reviewedAt = const Value.absent(),
                Value<String?> fingerprint = const Value.absent(),
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => MonthlyReviewCompanion.insert(
                month: month,
                note: note,
                reviewedAt: reviewedAt,
                fingerprint: fingerprint,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<MonthlyReview, MonthlyReviewData>(table),
                  BaseReferences<
                    _$OrbitDatabase,
                    MonthlyReview,
                    MonthlyReviewData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $MonthlyReviewProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      MonthlyReview,
      MonthlyReviewData,
      $MonthlyReviewFilterComposer,
      $MonthlyReviewOrderingComposer,
      $MonthlyReviewAnnotationComposer,
      $MonthlyReviewCreateCompanionBuilder,
      $MonthlyReviewUpdateCompanionBuilder,
      (
        MonthlyReviewData,
        BaseReferences<_$OrbitDatabase, MonthlyReview, MonthlyReviewData>,
      ),
      MonthlyReviewData,
      PrefetchHooks Function()
    >;
typedef $SharedSourceRecordsCreateCompanionBuilder =
    SharedSourceRecordsCompanion Function({
      required String recordKey,
      required String json,
      Value<int> rowid,
    });
typedef $SharedSourceRecordsUpdateCompanionBuilder =
    SharedSourceRecordsCompanion Function({
      Value<String> recordKey,
      Value<String> json,
      Value<int> rowid,
    });

class $SharedSourceRecordsFilterComposer
    extends Composer<_$OrbitDatabase, SharedSourceRecords> {
  $SharedSourceRecordsFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get recordKey => $composableBuilder(
    column: $table.recordKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnFilters(column),
  );
}

class $SharedSourceRecordsOrderingComposer
    extends Composer<_$OrbitDatabase, SharedSourceRecords> {
  $SharedSourceRecordsOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get recordKey => $composableBuilder(
    column: $table.recordKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnOrderings(column),
  );
}

class $SharedSourceRecordsAnnotationComposer
    extends Composer<_$OrbitDatabase, SharedSourceRecords> {
  $SharedSourceRecordsAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get recordKey =>
      $composableBuilder(column: $table.recordKey, builder: (column) => column);

  GeneratedColumn<String> get json =>
      $composableBuilder(column: $table.json, builder: (column) => column);
}

class $SharedSourceRecordsTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          SharedSourceRecords,
          SharedSourceRecordRow,
          $SharedSourceRecordsFilterComposer,
          $SharedSourceRecordsOrderingComposer,
          $SharedSourceRecordsAnnotationComposer,
          $SharedSourceRecordsCreateCompanionBuilder,
          $SharedSourceRecordsUpdateCompanionBuilder,
          (
            SharedSourceRecordRow,
            BaseReferences<
              _$OrbitDatabase,
              SharedSourceRecords,
              SharedSourceRecordRow
            >,
          ),
          SharedSourceRecordRow,
          PrefetchHooks Function()
        > {
  $SharedSourceRecordsTableManager(
    _$OrbitDatabase db,
    SharedSourceRecords table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $SharedSourceRecordsFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $SharedSourceRecordsOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $SharedSourceRecordsAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> recordKey = const Value.absent(),
                Value<String> json = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SharedSourceRecordsCompanion(
                recordKey: recordKey,
                json: json,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String recordKey,
                required String json,
                Value<int> rowid = const Value.absent(),
              }) => SharedSourceRecordsCompanion.insert(
                recordKey: recordKey,
                json: json,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<SharedSourceRecords, SharedSourceRecordRow>(
                    table,
                  ),
                  BaseReferences<
                    _$OrbitDatabase,
                    SharedSourceRecords,
                    SharedSourceRecordRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $SharedSourceRecordsProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      SharedSourceRecords,
      SharedSourceRecordRow,
      $SharedSourceRecordsFilterComposer,
      $SharedSourceRecordsOrderingComposer,
      $SharedSourceRecordsAnnotationComposer,
      $SharedSourceRecordsCreateCompanionBuilder,
      $SharedSourceRecordsUpdateCompanionBuilder,
      (
        SharedSourceRecordRow,
        BaseReferences<
          _$OrbitDatabase,
          SharedSourceRecords,
          SharedSourceRecordRow
        >,
      ),
      SharedSourceRecordRow,
      PrefetchHooks Function()
    >;
typedef $GoalLinksCreateCompanionBuilder = GoalLinksCompanion Function({
  required String id,
  required String goalId,
  required int cycle,
  required String txId,
  required int amountMinor,
  required String role,
  required String sourcesJson,
  Value<String?> holdAccountId,
  required int holdMinor,
  required int rereservedMinor,
  required int createdAt,
  required int updatedAt,
  required int revision,
  Value<int> rowid,
});
typedef $GoalLinksUpdateCompanionBuilder = GoalLinksCompanion Function({
  Value<String> id,
  Value<String> goalId,
  Value<int> cycle,
  Value<String> txId,
  Value<int> amountMinor,
  Value<String> role,
  Value<String> sourcesJson,
  Value<String?> holdAccountId,
  Value<int> holdMinor,
  Value<int> rereservedMinor,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int> revision,
  Value<int> rowid,
});

class $GoalLinksFilterComposer extends Composer<_$OrbitDatabase, GoalLinks> {
  $GoalLinksFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get goalId => $composableBuilder(
    column: $table.goalId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get cycle => $composableBuilder(
    column: $table.cycle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get txId => $composableBuilder(
    column: $table.txId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get amountMinor => $composableBuilder(
    column: $table.amountMinor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get role => $composableBuilder(
    column: $table.role,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourcesJson => $composableBuilder(
    column: $table.sourcesJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get holdAccountId => $composableBuilder(
    column: $table.holdAccountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get holdMinor => $composableBuilder(
    column: $table.holdMinor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get rereservedMinor => $composableBuilder(
    column: $table.rereservedMinor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnFilters(column),
  );
}

class $GoalLinksOrderingComposer extends Composer<_$OrbitDatabase, GoalLinks> {
  $GoalLinksOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get goalId => $composableBuilder(
    column: $table.goalId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get cycle => $composableBuilder(
    column: $table.cycle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get txId => $composableBuilder(
    column: $table.txId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get amountMinor => $composableBuilder(
    column: $table.amountMinor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get role => $composableBuilder(
    column: $table.role,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourcesJson => $composableBuilder(
    column: $table.sourcesJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get holdAccountId => $composableBuilder(
    column: $table.holdAccountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get holdMinor => $composableBuilder(
    column: $table.holdMinor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get rereservedMinor => $composableBuilder(
    column: $table.rereservedMinor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnOrderings(column),
  );
}

class $GoalLinksAnnotationComposer
    extends Composer<_$OrbitDatabase, GoalLinks> {
  $GoalLinksAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get goalId =>
      $composableBuilder(column: $table.goalId, builder: (column) => column);

  GeneratedColumn<int> get cycle =>
      $composableBuilder(column: $table.cycle, builder: (column) => column);

  GeneratedColumn<String> get txId =>
      $composableBuilder(column: $table.txId, builder: (column) => column);

  GeneratedColumn<int> get amountMinor => $composableBuilder(
    column: $table.amountMinor,
    builder: (column) => column,
  );

  GeneratedColumn<String> get role =>
      $composableBuilder(column: $table.role, builder: (column) => column);

  GeneratedColumn<String> get sourcesJson => $composableBuilder(
    column: $table.sourcesJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get holdAccountId => $composableBuilder(
    column: $table.holdAccountId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get holdMinor =>
      $composableBuilder(column: $table.holdMinor, builder: (column) => column);

  GeneratedColumn<int> get rereservedMinor => $composableBuilder(
    column: $table.rereservedMinor,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<int> get revision =>
      $composableBuilder(column: $table.revision, builder: (column) => column);
}

class $GoalLinksTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          GoalLinks,
          GoalLinkRow,
          $GoalLinksFilterComposer,
          $GoalLinksOrderingComposer,
          $GoalLinksAnnotationComposer,
          $GoalLinksCreateCompanionBuilder,
          $GoalLinksUpdateCompanionBuilder,
          (
            GoalLinkRow,
            BaseReferences<_$OrbitDatabase, GoalLinks, GoalLinkRow>,
          ),
          GoalLinkRow,
          PrefetchHooks Function()
        > {
  $GoalLinksTableManager(_$OrbitDatabase db, GoalLinks table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $GoalLinksFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $GoalLinksOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $GoalLinksAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> goalId = const Value.absent(),
                Value<int> cycle = const Value.absent(),
                Value<String> txId = const Value.absent(),
                Value<int> amountMinor = const Value.absent(),
                Value<String> role = const Value.absent(),
                Value<String> sourcesJson = const Value.absent(),
                Value<String?> holdAccountId = const Value.absent(),
                Value<int> holdMinor = const Value.absent(),
                Value<int> rereservedMinor = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> revision = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => GoalLinksCompanion(
                id: id,
                goalId: goalId,
                cycle: cycle,
                txId: txId,
                amountMinor: amountMinor,
                role: role,
                sourcesJson: sourcesJson,
                holdAccountId: holdAccountId,
                holdMinor: holdMinor,
                rereservedMinor: rereservedMinor,
                createdAt: createdAt,
                updatedAt: updatedAt,
                revision: revision,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String goalId,
                required int cycle,
                required String txId,
                required int amountMinor,
                required String role,
                required String sourcesJson,
                Value<String?> holdAccountId = const Value.absent(),
                required int holdMinor,
                required int rereservedMinor,
                required int createdAt,
                required int updatedAt,
                required int revision,
                Value<int> rowid = const Value.absent(),
              }) => GoalLinksCompanion.insert(
                id: id,
                goalId: goalId,
                cycle: cycle,
                txId: txId,
                amountMinor: amountMinor,
                role: role,
                sourcesJson: sourcesJson,
                holdAccountId: holdAccountId,
                holdMinor: holdMinor,
                rereservedMinor: rereservedMinor,
                createdAt: createdAt,
                updatedAt: updatedAt,
                revision: revision,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<GoalLinks, GoalLinkRow>(table),
                  BaseReferences<_$OrbitDatabase, GoalLinks, GoalLinkRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $GoalLinksProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      GoalLinks,
      GoalLinkRow,
      $GoalLinksFilterComposer,
      $GoalLinksOrderingComposer,
      $GoalLinksAnnotationComposer,
      $GoalLinksCreateCompanionBuilder,
      $GoalLinksUpdateCompanionBuilder,
      (GoalLinkRow, BaseReferences<_$OrbitDatabase, GoalLinks, GoalLinkRow>),
      GoalLinkRow,
      PrefetchHooks Function()
    >;
typedef $GoalOptionsCreateCompanionBuilder = GoalOptionsCompanion Function({
  required String goalId,
  required String json,
  Value<int> rowid,
});
typedef $GoalOptionsUpdateCompanionBuilder = GoalOptionsCompanion Function({
  Value<String> goalId,
  Value<String> json,
  Value<int> rowid,
});

class $GoalOptionsFilterComposer
    extends Composer<_$OrbitDatabase, GoalOptions> {
  $GoalOptionsFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get goalId => $composableBuilder(
    column: $table.goalId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnFilters(column),
  );
}

class $GoalOptionsOrderingComposer
    extends Composer<_$OrbitDatabase, GoalOptions> {
  $GoalOptionsOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get goalId => $composableBuilder(
    column: $table.goalId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnOrderings(column),
  );
}

class $GoalOptionsAnnotationComposer
    extends Composer<_$OrbitDatabase, GoalOptions> {
  $GoalOptionsAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get goalId =>
      $composableBuilder(column: $table.goalId, builder: (column) => column);

  GeneratedColumn<String> get json =>
      $composableBuilder(column: $table.json, builder: (column) => column);
}

class $GoalOptionsTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          GoalOptions,
          GoalOptionsRow,
          $GoalOptionsFilterComposer,
          $GoalOptionsOrderingComposer,
          $GoalOptionsAnnotationComposer,
          $GoalOptionsCreateCompanionBuilder,
          $GoalOptionsUpdateCompanionBuilder,
          (
            GoalOptionsRow,
            BaseReferences<_$OrbitDatabase, GoalOptions, GoalOptionsRow>,
          ),
          GoalOptionsRow,
          PrefetchHooks Function()
        > {
  $GoalOptionsTableManager(_$OrbitDatabase db, GoalOptions table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $GoalOptionsFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $GoalOptionsOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $GoalOptionsAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> goalId = const Value.absent(),
            Value<String> json = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => GoalOptionsCompanion(goalId: goalId, json: json, rowid: rowid),
          createCompanionCallback:
              ({
                required String goalId,
                required String json,
                Value<int> rowid = const Value.absent(),
              }) => GoalOptionsCompanion.insert(
                goalId: goalId,
                json: json,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<GoalOptions, GoalOptionsRow>(table),
                  BaseReferences<_$OrbitDatabase, GoalOptions, GoalOptionsRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $GoalOptionsProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      GoalOptions,
      GoalOptionsRow,
      $GoalOptionsFilterComposer,
      $GoalOptionsOrderingComposer,
      $GoalOptionsAnnotationComposer,
      $GoalOptionsCreateCompanionBuilder,
      $GoalOptionsUpdateCompanionBuilder,
      (
        GoalOptionsRow,
        BaseReferences<_$OrbitDatabase, GoalOptions, GoalOptionsRow>,
      ),
      GoalOptionsRow,
      PrefetchHooks Function()
    >;
typedef $AgentHistoryCreateCompanionBuilder = AgentHistoryCompanion Function({
  required String id,
  required int createdAt,
  required String json,
  Value<int> rowid,
});
typedef $AgentHistoryUpdateCompanionBuilder = AgentHistoryCompanion Function({
  Value<String> id,
  Value<int> createdAt,
  Value<String> json,
  Value<int> rowid,
});

class $AgentHistoryFilterComposer
    extends Composer<_$OrbitDatabase, AgentHistory> {
  $AgentHistoryFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnFilters(column),
  );
}

class $AgentHistoryOrderingComposer
    extends Composer<_$OrbitDatabase, AgentHistory> {
  $AgentHistoryOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnOrderings(column),
  );
}

class $AgentHistoryAnnotationComposer
    extends Composer<_$OrbitDatabase, AgentHistory> {
  $AgentHistoryAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<String> get json =>
      $composableBuilder(column: $table.json, builder: (column) => column);
}

class $AgentHistoryTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          AgentHistory,
          AgentHistoryRow,
          $AgentHistoryFilterComposer,
          $AgentHistoryOrderingComposer,
          $AgentHistoryAnnotationComposer,
          $AgentHistoryCreateCompanionBuilder,
          $AgentHistoryUpdateCompanionBuilder,
          (
            AgentHistoryRow,
            BaseReferences<_$OrbitDatabase, AgentHistory, AgentHistoryRow>,
          ),
          AgentHistoryRow,
          PrefetchHooks Function()
        > {
  $AgentHistoryTableManager(_$OrbitDatabase db, AgentHistory table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $AgentHistoryFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $AgentHistoryOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $AgentHistoryAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<String> json = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AgentHistoryCompanion(
                id: id,
                createdAt: createdAt,
                json: json,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required int createdAt,
                required String json,
                Value<int> rowid = const Value.absent(),
              }) => AgentHistoryCompanion.insert(
                id: id,
                createdAt: createdAt,
                json: json,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<AgentHistory, AgentHistoryRow>(table),
                  BaseReferences<
                    _$OrbitDatabase,
                    AgentHistory,
                    AgentHistoryRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $AgentHistoryProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      AgentHistory,
      AgentHistoryRow,
      $AgentHistoryFilterComposer,
      $AgentHistoryOrderingComposer,
      $AgentHistoryAnnotationComposer,
      $AgentHistoryCreateCompanionBuilder,
      $AgentHistoryUpdateCompanionBuilder,
      (
        AgentHistoryRow,
        BaseReferences<_$OrbitDatabase, AgentHistory, AgentHistoryRow>,
      ),
      AgentHistoryRow,
      PrefetchHooks Function()
    >;
typedef $AgentConnectionsCreateCompanionBuilder =
    AgentConnectionsCompanion Function({
      required String id,
      required String name,
      required String scopes,
      required String hiddenAccountIds,
      required int hideNotes,
      required int askOnPhone,
      required String keyHash,
      required int createdAt,
      Value<int?> lastUsedAt,
      Value<int?> revokedAt,
      Value<int> rowid,
    });
typedef $AgentConnectionsUpdateCompanionBuilder =
    AgentConnectionsCompanion Function({
      Value<String> id,
      Value<String> name,
      Value<String> scopes,
      Value<String> hiddenAccountIds,
      Value<int> hideNotes,
      Value<int> askOnPhone,
      Value<String> keyHash,
      Value<int> createdAt,
      Value<int?> lastUsedAt,
      Value<int?> revokedAt,
      Value<int> rowid,
    });

class $AgentConnectionsFilterComposer
    extends Composer<_$OrbitDatabase, AgentConnections> {
  $AgentConnectionsFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get scopes => $composableBuilder(
    column: $table.scopes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get hiddenAccountIds => $composableBuilder(
    column: $table.hiddenAccountIds,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get hideNotes => $composableBuilder(
    column: $table.hideNotes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get askOnPhone => $composableBuilder(
    column: $table.askOnPhone,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get keyHash => $composableBuilder(
    column: $table.keyHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastUsedAt => $composableBuilder(
    column: $table.lastUsedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get revokedAt => $composableBuilder(
    column: $table.revokedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $AgentConnectionsOrderingComposer
    extends Composer<_$OrbitDatabase, AgentConnections> {
  $AgentConnectionsOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get scopes => $composableBuilder(
    column: $table.scopes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get hiddenAccountIds => $composableBuilder(
    column: $table.hiddenAccountIds,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get hideNotes => $composableBuilder(
    column: $table.hideNotes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get askOnPhone => $composableBuilder(
    column: $table.askOnPhone,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get keyHash => $composableBuilder(
    column: $table.keyHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastUsedAt => $composableBuilder(
    column: $table.lastUsedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get revokedAt => $composableBuilder(
    column: $table.revokedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $AgentConnectionsAnnotationComposer
    extends Composer<_$OrbitDatabase, AgentConnections> {
  $AgentConnectionsAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get scopes =>
      $composableBuilder(column: $table.scopes, builder: (column) => column);

  GeneratedColumn<String> get hiddenAccountIds => $composableBuilder(
    column: $table.hiddenAccountIds,
    builder: (column) => column,
  );

  GeneratedColumn<int> get hideNotes =>
      $composableBuilder(column: $table.hideNotes, builder: (column) => column);

  GeneratedColumn<int> get askOnPhone => $composableBuilder(
    column: $table.askOnPhone,
    builder: (column) => column,
  );

  GeneratedColumn<String> get keyHash =>
      $composableBuilder(column: $table.keyHash, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get lastUsedAt => $composableBuilder(
    column: $table.lastUsedAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get revokedAt =>
      $composableBuilder(column: $table.revokedAt, builder: (column) => column);
}

class $AgentConnectionsTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          AgentConnections,
          AgentConnectionRow,
          $AgentConnectionsFilterComposer,
          $AgentConnectionsOrderingComposer,
          $AgentConnectionsAnnotationComposer,
          $AgentConnectionsCreateCompanionBuilder,
          $AgentConnectionsUpdateCompanionBuilder,
          (
            AgentConnectionRow,
            BaseReferences<
              _$OrbitDatabase,
              AgentConnections,
              AgentConnectionRow
            >,
          ),
          AgentConnectionRow,
          PrefetchHooks Function()
        > {
  $AgentConnectionsTableManager(_$OrbitDatabase db, AgentConnections table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $AgentConnectionsFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $AgentConnectionsOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $AgentConnectionsAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> scopes = const Value.absent(),
                Value<String> hiddenAccountIds = const Value.absent(),
                Value<int> hideNotes = const Value.absent(),
                Value<int> askOnPhone = const Value.absent(),
                Value<String> keyHash = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int?> lastUsedAt = const Value.absent(),
                Value<int?> revokedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AgentConnectionsCompanion(
                id: id,
                name: name,
                scopes: scopes,
                hiddenAccountIds: hiddenAccountIds,
                hideNotes: hideNotes,
                askOnPhone: askOnPhone,
                keyHash: keyHash,
                createdAt: createdAt,
                lastUsedAt: lastUsedAt,
                revokedAt: revokedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String name,
                required String scopes,
                required String hiddenAccountIds,
                required int hideNotes,
                required int askOnPhone,
                required String keyHash,
                required int createdAt,
                Value<int?> lastUsedAt = const Value.absent(),
                Value<int?> revokedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AgentConnectionsCompanion.insert(
                id: id,
                name: name,
                scopes: scopes,
                hiddenAccountIds: hiddenAccountIds,
                hideNotes: hideNotes,
                askOnPhone: askOnPhone,
                keyHash: keyHash,
                createdAt: createdAt,
                lastUsedAt: lastUsedAt,
                revokedAt: revokedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<AgentConnections, AgentConnectionRow>(table),
                  BaseReferences<
                    _$OrbitDatabase,
                    AgentConnections,
                    AgentConnectionRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $AgentConnectionsProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      AgentConnections,
      AgentConnectionRow,
      $AgentConnectionsFilterComposer,
      $AgentConnectionsOrderingComposer,
      $AgentConnectionsAnnotationComposer,
      $AgentConnectionsCreateCompanionBuilder,
      $AgentConnectionsUpdateCompanionBuilder,
      (
        AgentConnectionRow,
        BaseReferences<_$OrbitDatabase, AgentConnections, AgentConnectionRow>,
      ),
      AgentConnectionRow,
      PrefetchHooks Function()
    >;
typedef $AgentRemoteGrantsCreateCompanionBuilder =
    AgentRemoteGrantsCompanion Function({
      required String id,
      required String issuer,
      required String installId,
      required String clientId,
      required String clientLabel,
      required String accountIds,
      required bool hideNotes,
      required int createdAt,
      Value<int?> activatedAt,
      Value<int?> lastUsedAt,
      Value<int?> revokedAt,
      Value<int> rowid,
    });
typedef $AgentRemoteGrantsUpdateCompanionBuilder =
    AgentRemoteGrantsCompanion Function({
      Value<String> id,
      Value<String> issuer,
      Value<String> installId,
      Value<String> clientId,
      Value<String> clientLabel,
      Value<String> accountIds,
      Value<bool> hideNotes,
      Value<int> createdAt,
      Value<int?> activatedAt,
      Value<int?> lastUsedAt,
      Value<int?> revokedAt,
      Value<int> rowid,
    });

class $AgentRemoteGrantsFilterComposer
    extends Composer<_$OrbitDatabase, AgentRemoteGrants> {
  $AgentRemoteGrantsFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get issuer => $composableBuilder(
    column: $table.issuer,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get installId => $composableBuilder(
    column: $table.installId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get clientId => $composableBuilder(
    column: $table.clientId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get clientLabel => $composableBuilder(
    column: $table.clientLabel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountIds => $composableBuilder(
    column: $table.accountIds,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get hideNotes => $composableBuilder(
    column: $table.hideNotes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get activatedAt => $composableBuilder(
    column: $table.activatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastUsedAt => $composableBuilder(
    column: $table.lastUsedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get revokedAt => $composableBuilder(
    column: $table.revokedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $AgentRemoteGrantsOrderingComposer
    extends Composer<_$OrbitDatabase, AgentRemoteGrants> {
  $AgentRemoteGrantsOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get issuer => $composableBuilder(
    column: $table.issuer,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get installId => $composableBuilder(
    column: $table.installId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get clientId => $composableBuilder(
    column: $table.clientId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get clientLabel => $composableBuilder(
    column: $table.clientLabel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountIds => $composableBuilder(
    column: $table.accountIds,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get hideNotes => $composableBuilder(
    column: $table.hideNotes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get activatedAt => $composableBuilder(
    column: $table.activatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastUsedAt => $composableBuilder(
    column: $table.lastUsedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get revokedAt => $composableBuilder(
    column: $table.revokedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $AgentRemoteGrantsAnnotationComposer
    extends Composer<_$OrbitDatabase, AgentRemoteGrants> {
  $AgentRemoteGrantsAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get issuer =>
      $composableBuilder(column: $table.issuer, builder: (column) => column);

  GeneratedColumn<String> get installId =>
      $composableBuilder(column: $table.installId, builder: (column) => column);

  GeneratedColumn<String> get clientId =>
      $composableBuilder(column: $table.clientId, builder: (column) => column);

  GeneratedColumn<String> get clientLabel => $composableBuilder(
    column: $table.clientLabel,
    builder: (column) => column,
  );

  GeneratedColumn<String> get accountIds => $composableBuilder(
    column: $table.accountIds,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get hideNotes =>
      $composableBuilder(column: $table.hideNotes, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get activatedAt => $composableBuilder(
    column: $table.activatedAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lastUsedAt => $composableBuilder(
    column: $table.lastUsedAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get revokedAt =>
      $composableBuilder(column: $table.revokedAt, builder: (column) => column);
}

class $AgentRemoteGrantsTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          AgentRemoteGrants,
          AgentRemoteGrantRow,
          $AgentRemoteGrantsFilterComposer,
          $AgentRemoteGrantsOrderingComposer,
          $AgentRemoteGrantsAnnotationComposer,
          $AgentRemoteGrantsCreateCompanionBuilder,
          $AgentRemoteGrantsUpdateCompanionBuilder,
          (
            AgentRemoteGrantRow,
            BaseReferences<
              _$OrbitDatabase,
              AgentRemoteGrants,
              AgentRemoteGrantRow
            >,
          ),
          AgentRemoteGrantRow,
          PrefetchHooks Function()
        > {
  $AgentRemoteGrantsTableManager(_$OrbitDatabase db, AgentRemoteGrants table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $AgentRemoteGrantsFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $AgentRemoteGrantsOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $AgentRemoteGrantsAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> issuer = const Value.absent(),
                Value<String> installId = const Value.absent(),
                Value<String> clientId = const Value.absent(),
                Value<String> clientLabel = const Value.absent(),
                Value<String> accountIds = const Value.absent(),
                Value<bool> hideNotes = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int?> activatedAt = const Value.absent(),
                Value<int?> lastUsedAt = const Value.absent(),
                Value<int?> revokedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AgentRemoteGrantsCompanion(
                id: id,
                issuer: issuer,
                installId: installId,
                clientId: clientId,
                clientLabel: clientLabel,
                accountIds: accountIds,
                hideNotes: hideNotes,
                createdAt: createdAt,
                activatedAt: activatedAt,
                lastUsedAt: lastUsedAt,
                revokedAt: revokedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String issuer,
                required String installId,
                required String clientId,
                required String clientLabel,
                required String accountIds,
                required bool hideNotes,
                required int createdAt,
                Value<int?> activatedAt = const Value.absent(),
                Value<int?> lastUsedAt = const Value.absent(),
                Value<int?> revokedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AgentRemoteGrantsCompanion.insert(
                id: id,
                issuer: issuer,
                installId: installId,
                clientId: clientId,
                clientLabel: clientLabel,
                accountIds: accountIds,
                hideNotes: hideNotes,
                createdAt: createdAt,
                activatedAt: activatedAt,
                lastUsedAt: lastUsedAt,
                revokedAt: revokedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<AgentRemoteGrants, AgentRemoteGrantRow>(table),
                  BaseReferences<
                    _$OrbitDatabase,
                    AgentRemoteGrants,
                    AgentRemoteGrantRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $AgentRemoteGrantsProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      AgentRemoteGrants,
      AgentRemoteGrantRow,
      $AgentRemoteGrantsFilterComposer,
      $AgentRemoteGrantsOrderingComposer,
      $AgentRemoteGrantsAnnotationComposer,
      $AgentRemoteGrantsCreateCompanionBuilder,
      $AgentRemoteGrantsUpdateCompanionBuilder,
      (
        AgentRemoteGrantRow,
        BaseReferences<_$OrbitDatabase, AgentRemoteGrants, AgentRemoteGrantRow>,
      ),
      AgentRemoteGrantRow,
      PrefetchHooks Function()
    >;
typedef $AgentRemoteActivityCreateCompanionBuilder =
    AgentRemoteActivityCompanion Function({
      Value<int> id,
      required String grantId,
      required String clientLabel,
      required String tool,
      required String outcome,
      required int createdAt,
    });
typedef $AgentRemoteActivityUpdateCompanionBuilder =
    AgentRemoteActivityCompanion Function({
      Value<int> id,
      Value<String> grantId,
      Value<String> clientLabel,
      Value<String> tool,
      Value<String> outcome,
      Value<int> createdAt,
    });

class $AgentRemoteActivityFilterComposer
    extends Composer<_$OrbitDatabase, AgentRemoteActivity> {
  $AgentRemoteActivityFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get grantId => $composableBuilder(
    column: $table.grantId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get clientLabel => $composableBuilder(
    column: $table.clientLabel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get tool => $composableBuilder(
    column: $table.tool,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get outcome => $composableBuilder(
    column: $table.outcome,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $AgentRemoteActivityOrderingComposer
    extends Composer<_$OrbitDatabase, AgentRemoteActivity> {
  $AgentRemoteActivityOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get grantId => $composableBuilder(
    column: $table.grantId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get clientLabel => $composableBuilder(
    column: $table.clientLabel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get tool => $composableBuilder(
    column: $table.tool,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get outcome => $composableBuilder(
    column: $table.outcome,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $AgentRemoteActivityAnnotationComposer
    extends Composer<_$OrbitDatabase, AgentRemoteActivity> {
  $AgentRemoteActivityAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get grantId =>
      $composableBuilder(column: $table.grantId, builder: (column) => column);

  GeneratedColumn<String> get clientLabel => $composableBuilder(
    column: $table.clientLabel,
    builder: (column) => column,
  );

  GeneratedColumn<String> get tool =>
      $composableBuilder(column: $table.tool, builder: (column) => column);

  GeneratedColumn<String> get outcome =>
      $composableBuilder(column: $table.outcome, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $AgentRemoteActivityTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          AgentRemoteActivity,
          AgentRemoteActivityRow,
          $AgentRemoteActivityFilterComposer,
          $AgentRemoteActivityOrderingComposer,
          $AgentRemoteActivityAnnotationComposer,
          $AgentRemoteActivityCreateCompanionBuilder,
          $AgentRemoteActivityUpdateCompanionBuilder,
          (
            AgentRemoteActivityRow,
            BaseReferences<
              _$OrbitDatabase,
              AgentRemoteActivity,
              AgentRemoteActivityRow
            >,
          ),
          AgentRemoteActivityRow,
          PrefetchHooks Function()
        > {
  $AgentRemoteActivityTableManager(
    _$OrbitDatabase db,
    AgentRemoteActivity table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $AgentRemoteActivityFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $AgentRemoteActivityOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $AgentRemoteActivityAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> grantId = const Value.absent(),
                Value<String> clientLabel = const Value.absent(),
                Value<String> tool = const Value.absent(),
                Value<String> outcome = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
              }) => AgentRemoteActivityCompanion(
                id: id,
                grantId: grantId,
                clientLabel: clientLabel,
                tool: tool,
                outcome: outcome,
                createdAt: createdAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String grantId,
                required String clientLabel,
                required String tool,
                required String outcome,
                required int createdAt,
              }) => AgentRemoteActivityCompanion.insert(
                id: id,
                grantId: grantId,
                clientLabel: clientLabel,
                tool: tool,
                outcome: outcome,
                createdAt: createdAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<AgentRemoteActivity, AgentRemoteActivityRow>(
                    table,
                  ),
                  BaseReferences<
                    _$OrbitDatabase,
                    AgentRemoteActivity,
                    AgentRemoteActivityRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $AgentRemoteActivityProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      AgentRemoteActivity,
      AgentRemoteActivityRow,
      $AgentRemoteActivityFilterComposer,
      $AgentRemoteActivityOrderingComposer,
      $AgentRemoteActivityAnnotationComposer,
      $AgentRemoteActivityCreateCompanionBuilder,
      $AgentRemoteActivityUpdateCompanionBuilder,
      (
        AgentRemoteActivityRow,
        BaseReferences<
          _$OrbitDatabase,
          AgentRemoteActivity,
          AgentRemoteActivityRow
        >,
      ),
      AgentRemoteActivityRow,
      PrefetchHooks Function()
    >;
typedef $PaperRecordsCreateCompanionBuilder = PaperRecordsCompanion Function({
  required String recordKey,
  required String json,
  Value<int> rowid,
});
typedef $PaperRecordsUpdateCompanionBuilder = PaperRecordsCompanion Function({
  Value<String> recordKey,
  Value<String> json,
  Value<int> rowid,
});

class $PaperRecordsFilterComposer
    extends Composer<_$OrbitDatabase, PaperRecords> {
  $PaperRecordsFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get recordKey => $composableBuilder(
    column: $table.recordKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnFilters(column),
  );
}

class $PaperRecordsOrderingComposer
    extends Composer<_$OrbitDatabase, PaperRecords> {
  $PaperRecordsOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get recordKey => $composableBuilder(
    column: $table.recordKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnOrderings(column),
  );
}

class $PaperRecordsAnnotationComposer
    extends Composer<_$OrbitDatabase, PaperRecords> {
  $PaperRecordsAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get recordKey =>
      $composableBuilder(column: $table.recordKey, builder: (column) => column);

  GeneratedColumn<String> get json =>
      $composableBuilder(column: $table.json, builder: (column) => column);
}

class $PaperRecordsTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          PaperRecords,
          PaperRecordRow,
          $PaperRecordsFilterComposer,
          $PaperRecordsOrderingComposer,
          $PaperRecordsAnnotationComposer,
          $PaperRecordsCreateCompanionBuilder,
          $PaperRecordsUpdateCompanionBuilder,
          (
            PaperRecordRow,
            BaseReferences<_$OrbitDatabase, PaperRecords, PaperRecordRow>,
          ),
          PaperRecordRow,
          PrefetchHooks Function()
        > {
  $PaperRecordsTableManager(_$OrbitDatabase db, PaperRecords table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $PaperRecordsFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $PaperRecordsOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $PaperRecordsAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> recordKey = const Value.absent(),
                Value<String> json = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PaperRecordsCompanion(
                recordKey: recordKey,
                json: json,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String recordKey,
                required String json,
                Value<int> rowid = const Value.absent(),
              }) => PaperRecordsCompanion.insert(
                recordKey: recordKey,
                json: json,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<PaperRecords, PaperRecordRow>(table),
                  BaseReferences<_$OrbitDatabase, PaperRecords, PaperRecordRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $PaperRecordsProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      PaperRecords,
      PaperRecordRow,
      $PaperRecordsFilterComposer,
      $PaperRecordsOrderingComposer,
      $PaperRecordsAnnotationComposer,
      $PaperRecordsCreateCompanionBuilder,
      $PaperRecordsUpdateCompanionBuilder,
      (
        PaperRecordRow,
        BaseReferences<_$OrbitDatabase, PaperRecords, PaperRecordRow>,
      ),
      PaperRecordRow,
      PrefetchHooks Function()
    >;
typedef $BudgetRecordsCreateCompanionBuilder = BudgetRecordsCompanion Function({
  required String recordKey,
  required String json,
  Value<int> rowid,
});
typedef $BudgetRecordsUpdateCompanionBuilder = BudgetRecordsCompanion Function({
  Value<String> recordKey,
  Value<String> json,
  Value<int> rowid,
});

class $BudgetRecordsFilterComposer
    extends Composer<_$OrbitDatabase, BudgetRecords> {
  $BudgetRecordsFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get recordKey => $composableBuilder(
    column: $table.recordKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnFilters(column),
  );
}

class $BudgetRecordsOrderingComposer
    extends Composer<_$OrbitDatabase, BudgetRecords> {
  $BudgetRecordsOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get recordKey => $composableBuilder(
    column: $table.recordKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnOrderings(column),
  );
}

class $BudgetRecordsAnnotationComposer
    extends Composer<_$OrbitDatabase, BudgetRecords> {
  $BudgetRecordsAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get recordKey =>
      $composableBuilder(column: $table.recordKey, builder: (column) => column);

  GeneratedColumn<String> get json =>
      $composableBuilder(column: $table.json, builder: (column) => column);
}

class $BudgetRecordsTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          BudgetRecords,
          BudgetRecordRow,
          $BudgetRecordsFilterComposer,
          $BudgetRecordsOrderingComposer,
          $BudgetRecordsAnnotationComposer,
          $BudgetRecordsCreateCompanionBuilder,
          $BudgetRecordsUpdateCompanionBuilder,
          (
            BudgetRecordRow,
            BaseReferences<_$OrbitDatabase, BudgetRecords, BudgetRecordRow>,
          ),
          BudgetRecordRow,
          PrefetchHooks Function()
        > {
  $BudgetRecordsTableManager(_$OrbitDatabase db, BudgetRecords table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $BudgetRecordsFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $BudgetRecordsOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $BudgetRecordsAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> recordKey = const Value.absent(),
                Value<String> json = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => BudgetRecordsCompanion(
                recordKey: recordKey,
                json: json,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String recordKey,
                required String json,
                Value<int> rowid = const Value.absent(),
              }) => BudgetRecordsCompanion.insert(
                recordKey: recordKey,
                json: json,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<BudgetRecords, BudgetRecordRow>(table),
                  BaseReferences<
                    _$OrbitDatabase,
                    BudgetRecords,
                    BudgetRecordRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $BudgetRecordsProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      BudgetRecords,
      BudgetRecordRow,
      $BudgetRecordsFilterComposer,
      $BudgetRecordsOrderingComposer,
      $BudgetRecordsAnnotationComposer,
      $BudgetRecordsCreateCompanionBuilder,
      $BudgetRecordsUpdateCompanionBuilder,
      (
        BudgetRecordRow,
        BaseReferences<_$OrbitDatabase, BudgetRecords, BudgetRecordRow>,
      ),
      BudgetRecordRow,
      PrefetchHooks Function()
    >;
typedef $CaptureEventsCreateCompanionBuilder = CaptureEventsCompanion Function({
  required String id,
  required String sourceKind,
  required String sourceApp,
  Value<String?> sender,
  required String deliveryKey,
  required int receivedAt,
  Value<String?> title,
  Value<String?> body,
  required String bodyHash,
  required String parseStatus,
  Value<String?> parseJson,
  Value<String?> itemId,
  Value<int> rowid,
});
typedef $CaptureEventsUpdateCompanionBuilder = CaptureEventsCompanion Function({
  Value<String> id,
  Value<String> sourceKind,
  Value<String> sourceApp,
  Value<String?> sender,
  Value<String> deliveryKey,
  Value<int> receivedAt,
  Value<String?> title,
  Value<String?> body,
  Value<String> bodyHash,
  Value<String> parseStatus,
  Value<String?> parseJson,
  Value<String?> itemId,
  Value<int> rowid,
});

class $CaptureEventsFilterComposer
    extends Composer<_$OrbitDatabase, CaptureEvents> {
  $CaptureEventsFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceKind => $composableBuilder(
    column: $table.sourceKind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceApp => $composableBuilder(
    column: $table.sourceApp,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sender => $composableBuilder(
    column: $table.sender,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get deliveryKey => $composableBuilder(
    column: $table.deliveryKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get receivedAt => $composableBuilder(
    column: $table.receivedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get bodyHash => $composableBuilder(
    column: $table.bodyHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get parseStatus => $composableBuilder(
    column: $table.parseStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get parseJson => $composableBuilder(
    column: $table.parseJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get itemId => $composableBuilder(
    column: $table.itemId,
    builder: (column) => ColumnFilters(column),
  );
}

class $CaptureEventsOrderingComposer
    extends Composer<_$OrbitDatabase, CaptureEvents> {
  $CaptureEventsOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceKind => $composableBuilder(
    column: $table.sourceKind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceApp => $composableBuilder(
    column: $table.sourceApp,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sender => $composableBuilder(
    column: $table.sender,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get deliveryKey => $composableBuilder(
    column: $table.deliveryKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get receivedAt => $composableBuilder(
    column: $table.receivedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get bodyHash => $composableBuilder(
    column: $table.bodyHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get parseStatus => $composableBuilder(
    column: $table.parseStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get parseJson => $composableBuilder(
    column: $table.parseJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get itemId => $composableBuilder(
    column: $table.itemId,
    builder: (column) => ColumnOrderings(column),
  );
}

class $CaptureEventsAnnotationComposer
    extends Composer<_$OrbitDatabase, CaptureEvents> {
  $CaptureEventsAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get sourceKind => $composableBuilder(
    column: $table.sourceKind,
    builder: (column) => column,
  );

  GeneratedColumn<String> get sourceApp =>
      $composableBuilder(column: $table.sourceApp, builder: (column) => column);

  GeneratedColumn<String> get sender =>
      $composableBuilder(column: $table.sender, builder: (column) => column);

  GeneratedColumn<String> get deliveryKey => $composableBuilder(
    column: $table.deliveryKey,
    builder: (column) => column,
  );

  GeneratedColumn<int> get receivedAt => $composableBuilder(
    column: $table.receivedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get body =>
      $composableBuilder(column: $table.body, builder: (column) => column);

  GeneratedColumn<String> get bodyHash =>
      $composableBuilder(column: $table.bodyHash, builder: (column) => column);

  GeneratedColumn<String> get parseStatus => $composableBuilder(
    column: $table.parseStatus,
    builder: (column) => column,
  );

  GeneratedColumn<String> get parseJson =>
      $composableBuilder(column: $table.parseJson, builder: (column) => column);

  GeneratedColumn<String> get itemId =>
      $composableBuilder(column: $table.itemId, builder: (column) => column);
}

class $CaptureEventsTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          CaptureEvents,
          CaptureEventRow,
          $CaptureEventsFilterComposer,
          $CaptureEventsOrderingComposer,
          $CaptureEventsAnnotationComposer,
          $CaptureEventsCreateCompanionBuilder,
          $CaptureEventsUpdateCompanionBuilder,
          (
            CaptureEventRow,
            BaseReferences<_$OrbitDatabase, CaptureEvents, CaptureEventRow>,
          ),
          CaptureEventRow,
          PrefetchHooks Function()
        > {
  $CaptureEventsTableManager(_$OrbitDatabase db, CaptureEvents table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $CaptureEventsFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $CaptureEventsOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $CaptureEventsAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> sourceKind = const Value.absent(),
                Value<String> sourceApp = const Value.absent(),
                Value<String?> sender = const Value.absent(),
                Value<String> deliveryKey = const Value.absent(),
                Value<int> receivedAt = const Value.absent(),
                Value<String?> title = const Value.absent(),
                Value<String?> body = const Value.absent(),
                Value<String> bodyHash = const Value.absent(),
                Value<String> parseStatus = const Value.absent(),
                Value<String?> parseJson = const Value.absent(),
                Value<String?> itemId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CaptureEventsCompanion(
                id: id,
                sourceKind: sourceKind,
                sourceApp: sourceApp,
                sender: sender,
                deliveryKey: deliveryKey,
                receivedAt: receivedAt,
                title: title,
                body: body,
                bodyHash: bodyHash,
                parseStatus: parseStatus,
                parseJson: parseJson,
                itemId: itemId,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String sourceKind,
                required String sourceApp,
                Value<String?> sender = const Value.absent(),
                required String deliveryKey,
                required int receivedAt,
                Value<String?> title = const Value.absent(),
                Value<String?> body = const Value.absent(),
                required String bodyHash,
                required String parseStatus,
                Value<String?> parseJson = const Value.absent(),
                Value<String?> itemId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CaptureEventsCompanion.insert(
                id: id,
                sourceKind: sourceKind,
                sourceApp: sourceApp,
                sender: sender,
                deliveryKey: deliveryKey,
                receivedAt: receivedAt,
                title: title,
                body: body,
                bodyHash: bodyHash,
                parseStatus: parseStatus,
                parseJson: parseJson,
                itemId: itemId,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<CaptureEvents, CaptureEventRow>(table),
                  BaseReferences<
                    _$OrbitDatabase,
                    CaptureEvents,
                    CaptureEventRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $CaptureEventsProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      CaptureEvents,
      CaptureEventRow,
      $CaptureEventsFilterComposer,
      $CaptureEventsOrderingComposer,
      $CaptureEventsAnnotationComposer,
      $CaptureEventsCreateCompanionBuilder,
      $CaptureEventsUpdateCompanionBuilder,
      (
        CaptureEventRow,
        BaseReferences<_$OrbitDatabase, CaptureEvents, CaptureEventRow>,
      ),
      CaptureEventRow,
      PrefetchHooks Function()
    >;
typedef $CaptureItemsCreateCompanionBuilder = CaptureItemsCompanion Function({
  required String id,
  required String paymentKey,
  required String state,
  required String proposalJson,
  required String matchJson,
  required int occurredAt,
  required int createdAt,
  required int updatedAt,
  required int revision,
  Value<int> rowid,
});
typedef $CaptureItemsUpdateCompanionBuilder = CaptureItemsCompanion Function({
  Value<String> id,
  Value<String> paymentKey,
  Value<String> state,
  Value<String> proposalJson,
  Value<String> matchJson,
  Value<int> occurredAt,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int> revision,
  Value<int> rowid,
});

class $CaptureItemsFilterComposer
    extends Composer<_$OrbitDatabase, CaptureItems> {
  $CaptureItemsFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get paymentKey => $composableBuilder(
    column: $table.paymentKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get state => $composableBuilder(
    column: $table.state,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get proposalJson => $composableBuilder(
    column: $table.proposalJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get matchJson => $composableBuilder(
    column: $table.matchJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnFilters(column),
  );
}

class $CaptureItemsOrderingComposer
    extends Composer<_$OrbitDatabase, CaptureItems> {
  $CaptureItemsOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get paymentKey => $composableBuilder(
    column: $table.paymentKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get state => $composableBuilder(
    column: $table.state,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get proposalJson => $composableBuilder(
    column: $table.proposalJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get matchJson => $composableBuilder(
    column: $table.matchJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnOrderings(column),
  );
}

class $CaptureItemsAnnotationComposer
    extends Composer<_$OrbitDatabase, CaptureItems> {
  $CaptureItemsAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get paymentKey => $composableBuilder(
    column: $table.paymentKey,
    builder: (column) => column,
  );

  GeneratedColumn<String> get state =>
      $composableBuilder(column: $table.state, builder: (column) => column);

  GeneratedColumn<String> get proposalJson => $composableBuilder(
    column: $table.proposalJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get matchJson =>
      $composableBuilder(column: $table.matchJson, builder: (column) => column);

  GeneratedColumn<int> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<int> get revision =>
      $composableBuilder(column: $table.revision, builder: (column) => column);
}

class $CaptureItemsTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          CaptureItems,
          CaptureItemRow,
          $CaptureItemsFilterComposer,
          $CaptureItemsOrderingComposer,
          $CaptureItemsAnnotationComposer,
          $CaptureItemsCreateCompanionBuilder,
          $CaptureItemsUpdateCompanionBuilder,
          (
            CaptureItemRow,
            BaseReferences<_$OrbitDatabase, CaptureItems, CaptureItemRow>,
          ),
          CaptureItemRow,
          PrefetchHooks Function()
        > {
  $CaptureItemsTableManager(_$OrbitDatabase db, CaptureItems table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $CaptureItemsFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $CaptureItemsOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $CaptureItemsAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> paymentKey = const Value.absent(),
                Value<String> state = const Value.absent(),
                Value<String> proposalJson = const Value.absent(),
                Value<String> matchJson = const Value.absent(),
                Value<int> occurredAt = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> revision = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CaptureItemsCompanion(
                id: id,
                paymentKey: paymentKey,
                state: state,
                proposalJson: proposalJson,
                matchJson: matchJson,
                occurredAt: occurredAt,
                createdAt: createdAt,
                updatedAt: updatedAt,
                revision: revision,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String paymentKey,
                required String state,
                required String proposalJson,
                required String matchJson,
                required int occurredAt,
                required int createdAt,
                required int updatedAt,
                required int revision,
                Value<int> rowid = const Value.absent(),
              }) => CaptureItemsCompanion.insert(
                id: id,
                paymentKey: paymentKey,
                state: state,
                proposalJson: proposalJson,
                matchJson: matchJson,
                occurredAt: occurredAt,
                createdAt: createdAt,
                updatedAt: updatedAt,
                revision: revision,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<CaptureItems, CaptureItemRow>(table),
                  BaseReferences<_$OrbitDatabase, CaptureItems, CaptureItemRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $CaptureItemsProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      CaptureItems,
      CaptureItemRow,
      $CaptureItemsFilterComposer,
      $CaptureItemsOrderingComposer,
      $CaptureItemsAnnotationComposer,
      $CaptureItemsCreateCompanionBuilder,
      $CaptureItemsUpdateCompanionBuilder,
      (
        CaptureItemRow,
        BaseReferences<_$OrbitDatabase, CaptureItems, CaptureItemRow>,
      ),
      CaptureItemRow,
      PrefetchHooks Function()
    >;
typedef $CaptureRecordsCreateCompanionBuilder =
    CaptureRecordsCompanion Function({
      required String recordKey,
      required String json,
      Value<int> rowid,
    });
typedef $CaptureRecordsUpdateCompanionBuilder =
    CaptureRecordsCompanion Function({
      Value<String> recordKey,
      Value<String> json,
      Value<int> rowid,
    });

class $CaptureRecordsFilterComposer
    extends Composer<_$OrbitDatabase, CaptureRecords> {
  $CaptureRecordsFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get recordKey => $composableBuilder(
    column: $table.recordKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnFilters(column),
  );
}

class $CaptureRecordsOrderingComposer
    extends Composer<_$OrbitDatabase, CaptureRecords> {
  $CaptureRecordsOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get recordKey => $composableBuilder(
    column: $table.recordKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnOrderings(column),
  );
}

class $CaptureRecordsAnnotationComposer
    extends Composer<_$OrbitDatabase, CaptureRecords> {
  $CaptureRecordsAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get recordKey =>
      $composableBuilder(column: $table.recordKey, builder: (column) => column);

  GeneratedColumn<String> get json =>
      $composableBuilder(column: $table.json, builder: (column) => column);
}

class $CaptureRecordsTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          CaptureRecords,
          CaptureRecordRow,
          $CaptureRecordsFilterComposer,
          $CaptureRecordsOrderingComposer,
          $CaptureRecordsAnnotationComposer,
          $CaptureRecordsCreateCompanionBuilder,
          $CaptureRecordsUpdateCompanionBuilder,
          (
            CaptureRecordRow,
            BaseReferences<_$OrbitDatabase, CaptureRecords, CaptureRecordRow>,
          ),
          CaptureRecordRow,
          PrefetchHooks Function()
        > {
  $CaptureRecordsTableManager(_$OrbitDatabase db, CaptureRecords table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $CaptureRecordsFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $CaptureRecordsOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $CaptureRecordsAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> recordKey = const Value.absent(),
                Value<String> json = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CaptureRecordsCompanion(
                recordKey: recordKey,
                json: json,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String recordKey,
                required String json,
                Value<int> rowid = const Value.absent(),
              }) => CaptureRecordsCompanion.insert(
                recordKey: recordKey,
                json: json,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<CaptureRecords, CaptureRecordRow>(table),
                  BaseReferences<
                    _$OrbitDatabase,
                    CaptureRecords,
                    CaptureRecordRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $CaptureRecordsProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      CaptureRecords,
      CaptureRecordRow,
      $CaptureRecordsFilterComposer,
      $CaptureRecordsOrderingComposer,
      $CaptureRecordsAnnotationComposer,
      $CaptureRecordsCreateCompanionBuilder,
      $CaptureRecordsUpdateCompanionBuilder,
      (
        CaptureRecordRow,
        BaseReferences<_$OrbitDatabase, CaptureRecords, CaptureRecordRow>,
      ),
      CaptureRecordRow,
      PrefetchHooks Function()
    >;
typedef $TradingRecordsCreateCompanionBuilder =
    TradingRecordsCompanion Function({
      required String recordKey,
      required String json,
      Value<int> rowid,
    });
typedef $TradingRecordsUpdateCompanionBuilder =
    TradingRecordsCompanion Function({
      Value<String> recordKey,
      Value<String> json,
      Value<int> rowid,
    });

class $TradingRecordsFilterComposer
    extends Composer<_$OrbitDatabase, TradingRecords> {
  $TradingRecordsFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get recordKey => $composableBuilder(
    column: $table.recordKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnFilters(column),
  );
}

class $TradingRecordsOrderingComposer
    extends Composer<_$OrbitDatabase, TradingRecords> {
  $TradingRecordsOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get recordKey => $composableBuilder(
    column: $table.recordKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnOrderings(column),
  );
}

class $TradingRecordsAnnotationComposer
    extends Composer<_$OrbitDatabase, TradingRecords> {
  $TradingRecordsAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get recordKey =>
      $composableBuilder(column: $table.recordKey, builder: (column) => column);

  GeneratedColumn<String> get json =>
      $composableBuilder(column: $table.json, builder: (column) => column);
}

class $TradingRecordsTableManager
    extends
        RootTableManager<
          _$OrbitDatabase,
          TradingRecords,
          TradingRecordRow,
          $TradingRecordsFilterComposer,
          $TradingRecordsOrderingComposer,
          $TradingRecordsAnnotationComposer,
          $TradingRecordsCreateCompanionBuilder,
          $TradingRecordsUpdateCompanionBuilder,
          (
            TradingRecordRow,
            BaseReferences<_$OrbitDatabase, TradingRecords, TradingRecordRow>,
          ),
          TradingRecordRow,
          PrefetchHooks Function()
        > {
  $TradingRecordsTableManager(_$OrbitDatabase db, TradingRecords table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $TradingRecordsFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $TradingRecordsOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $TradingRecordsAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> recordKey = const Value.absent(),
                Value<String> json = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TradingRecordsCompanion(
                recordKey: recordKey,
                json: json,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String recordKey,
                required String json,
                Value<int> rowid = const Value.absent(),
              }) => TradingRecordsCompanion.insert(
                recordKey: recordKey,
                json: json,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<TradingRecords, TradingRecordRow>(table),
                  BaseReferences<
                    _$OrbitDatabase,
                    TradingRecords,
                    TradingRecordRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $TradingRecordsProcessedTableManager =
    ProcessedTableManager<
      _$OrbitDatabase,
      TradingRecords,
      TradingRecordRow,
      $TradingRecordsFilterComposer,
      $TradingRecordsOrderingComposer,
      $TradingRecordsAnnotationComposer,
      $TradingRecordsCreateCompanionBuilder,
      $TradingRecordsUpdateCompanionBuilder,
      (
        TradingRecordRow,
        BaseReferences<_$OrbitDatabase, TradingRecords, TradingRecordRow>,
      ),
      TradingRecordRow,
      PrefetchHooks Function()
    >;

class $OrbitDatabaseManager {
  final _$OrbitDatabase _db;
  $OrbitDatabaseManager(this._db);
  $GroupsTableManager get groups => $GroupsTableManager(_db, _db.groups);
  $AccountsTableManager get accounts =>
      $AccountsTableManager(_db, _db.accounts);
  $CategoriesTableManager get categories =>
      $CategoriesTableManager(_db, _db.categories);
  $TxsTableManager get txs => $TxsTableManager(_db, _db.txs);
  $RecurringTableManager get recurring =>
      $RecurringTableManager(_db, _db.recurring);
  $CurrenciesTableManager get currencies =>
      $CurrenciesTableManager(_db, _db.currencies);
  $BookmarksTableManager get bookmarks =>
      $BookmarksTableManager(_db, _db.bookmarks);
  $BudgetsTableManager get budgets => $BudgetsTableManager(_db, _db.budgets);
  $TagsTableManager get tags => $TagsTableManager(_db, _db.tags);
  $MemosTableManager get memos => $MemosTableManager(_db, _db.memos);
  $TrashTableManager get trash => $TrashTableManager(_db, _db.trash);
  $RestoreReceiptTableManager get restoreReceipt =>
      $RestoreReceiptTableManager(_db, _db.restoreReceipt);
  $SavedSearchesTableManager get savedSearches =>
      $SavedSearchesTableManager(_db, _db.savedSearches);
  $GoalsTableManager get goals => $GoalsTableManager(_db, _db.goals);
  $GoalAllocationsTableManager get goalAllocations =>
      $GoalAllocationsTableManager(_db, _db.goalAllocations);
  $GoalEventsTableManager get goalEvents =>
      $GoalEventsTableManager(_db, _db.goalEvents);
  $CategorisationRulesTableManager get categorisationRules =>
      $CategorisationRulesTableManager(_db, _db.categorisationRules);
  $SharedRecordsTableManager get sharedRecords =>
      $SharedRecordsTableManager(_db, _db.sharedRecords);
  $InvestmentRecordsTableManager get investmentRecords =>
      $InvestmentRecordsTableManager(_db, _db.investmentRecords);
  $EntrySourcesTableManager get entrySources =>
      $EntrySourcesTableManager(_db, _db.entrySources);
  $MonthlyReviewTableManager get monthlyReview =>
      $MonthlyReviewTableManager(_db, _db.monthlyReview);
  $SharedSourceRecordsTableManager get sharedSourceRecords =>
      $SharedSourceRecordsTableManager(_db, _db.sharedSourceRecords);
  $GoalLinksTableManager get goalLinks =>
      $GoalLinksTableManager(_db, _db.goalLinks);
  $GoalOptionsTableManager get goalOptions =>
      $GoalOptionsTableManager(_db, _db.goalOptions);
  $AgentHistoryTableManager get agentHistory =>
      $AgentHistoryTableManager(_db, _db.agentHistory);
  $AgentConnectionsTableManager get agentConnections =>
      $AgentConnectionsTableManager(_db, _db.agentConnections);
  $AgentRemoteGrantsTableManager get agentRemoteGrants =>
      $AgentRemoteGrantsTableManager(_db, _db.agentRemoteGrants);
  $AgentRemoteActivityTableManager get agentRemoteActivity =>
      $AgentRemoteActivityTableManager(_db, _db.agentRemoteActivity);
  $PaperRecordsTableManager get paperRecords =>
      $PaperRecordsTableManager(_db, _db.paperRecords);
  $BudgetRecordsTableManager get budgetRecords =>
      $BudgetRecordsTableManager(_db, _db.budgetRecords);
  $CaptureEventsTableManager get captureEvents =>
      $CaptureEventsTableManager(_db, _db.captureEvents);
  $CaptureItemsTableManager get captureItems =>
      $CaptureItemsTableManager(_db, _db.captureItems);
  $CaptureRecordsTableManager get captureRecords =>
      $CaptureRecordsTableManager(_db, _db.captureRecords);
  $TradingRecordsTableManager get tradingRecords =>
      $TradingRecordsTableManager(_db, _db.tradingRecords);
}
