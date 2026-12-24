// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'global_database.dart';

// ignore_for_file: type=lint
class $GlobalAppSettingsTable extends GlobalAppSettings
    with TableInfo<$GlobalAppSettingsTable, GlobalAppSettingRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $GlobalAppSettingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
      'key', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _valueJsonMeta =
      const VerificationMeta('valueJson');
  @override
  late final GeneratedColumn<String> valueJson = GeneratedColumn<String>(
      'value_json', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _updatedAtMeta =
      const VerificationMeta('updatedAt');
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
      'updated_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [key, valueJson, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'app_settings';
  @override
  VerificationContext validateIntegrity(
      Insertable<GlobalAppSettingRow> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
          _keyMeta, key.isAcceptableOrUnknown(data['key']!, _keyMeta));
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value_json')) {
      context.handle(_valueJsonMeta,
          valueJson.isAcceptableOrUnknown(data['value_json']!, _valueJsonMeta));
    } else if (isInserting) {
      context.missing(_valueJsonMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(_updatedAtMeta,
          updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta));
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  GlobalAppSettingRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return GlobalAppSettingRow(
      key: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}key'])!,
      valueJson: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}value_json'])!,
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}updated_at'])!,
    );
  }

  @override
  $GlobalAppSettingsTable createAlias(String alias) {
    return $GlobalAppSettingsTable(attachedDatabase, alias);
  }
}

class GlobalAppSettingRow extends DataClass
    implements Insertable<GlobalAppSettingRow> {
  final String key;
  final String valueJson;
  final int updatedAt;
  const GlobalAppSettingRow(
      {required this.key, required this.valueJson, required this.updatedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value_json'] = Variable<String>(valueJson);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  GlobalAppSettingsCompanion toCompanion(bool nullToAbsent) {
    return GlobalAppSettingsCompanion(
      key: Value(key),
      valueJson: Value(valueJson),
      updatedAt: Value(updatedAt),
    );
  }

  factory GlobalAppSettingRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return GlobalAppSettingRow(
      key: serializer.fromJson<String>(json['key']),
      valueJson: serializer.fromJson<String>(json['valueJson']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'valueJson': serializer.toJson<String>(valueJson),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  GlobalAppSettingRow copyWith(
          {String? key, String? valueJson, int? updatedAt}) =>
      GlobalAppSettingRow(
        key: key ?? this.key,
        valueJson: valueJson ?? this.valueJson,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  GlobalAppSettingRow copyWithCompanion(GlobalAppSettingsCompanion data) {
    return GlobalAppSettingRow(
      key: data.key.present ? data.key.value : this.key,
      valueJson: data.valueJson.present ? data.valueJson.value : this.valueJson,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('GlobalAppSettingRow(')
          ..write('key: $key, ')
          ..write('valueJson: $valueJson, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, valueJson, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is GlobalAppSettingRow &&
          other.key == this.key &&
          other.valueJson == this.valueJson &&
          other.updatedAt == this.updatedAt);
}

class GlobalAppSettingsCompanion extends UpdateCompanion<GlobalAppSettingRow> {
  final Value<String> key;
  final Value<String> valueJson;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const GlobalAppSettingsCompanion({
    this.key = const Value.absent(),
    this.valueJson = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  GlobalAppSettingsCompanion.insert({
    required String key,
    required String valueJson,
    required int updatedAt,
    this.rowid = const Value.absent(),
  })  : key = Value(key),
        valueJson = Value(valueJson),
        updatedAt = Value(updatedAt);
  static Insertable<GlobalAppSettingRow> custom({
    Expression<String>? key,
    Expression<String>? valueJson,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (valueJson != null) 'value_json': valueJson,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  GlobalAppSettingsCompanion copyWith(
      {Value<String>? key,
      Value<String>? valueJson,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return GlobalAppSettingsCompanion(
      key: key ?? this.key,
      valueJson: valueJson ?? this.valueJson,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (valueJson.present) {
      map['value_json'] = Variable<String>(valueJson.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('GlobalAppSettingsCompanion(')
          ..write('key: $key, ')
          ..write('valueJson: $valueJson, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LanguageLevelMirrorsTable extends LanguageLevelMirrors
    with TableInfo<$LanguageLevelMirrorsTable, LanguageLevelMirrorRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LanguageLevelMirrorsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _languageCodeMeta =
      const VerificationMeta('languageCode');
  @override
  late final GeneratedColumn<String> languageCode = GeneratedColumn<String>(
      'language_code', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _levelLabelMeta =
      const VerificationMeta('levelLabel');
  @override
  late final GeneratedColumn<String> levelLabel = GeneratedColumn<String>(
      'level_label', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _updatedAtMeta =
      const VerificationMeta('updatedAt');
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
      'updated_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [languageCode, levelLabel, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'language_level_mirrors';
  @override
  VerificationContext validateIntegrity(
      Insertable<LanguageLevelMirrorRow> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('language_code')) {
      context.handle(
          _languageCodeMeta,
          languageCode.isAcceptableOrUnknown(
              data['language_code']!, _languageCodeMeta));
    } else if (isInserting) {
      context.missing(_languageCodeMeta);
    }
    if (data.containsKey('level_label')) {
      context.handle(
          _levelLabelMeta,
          levelLabel.isAcceptableOrUnknown(
              data['level_label']!, _levelLabelMeta));
    } else if (isInserting) {
      context.missing(_levelLabelMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(_updatedAtMeta,
          updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta));
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {languageCode};
  @override
  LanguageLevelMirrorRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LanguageLevelMirrorRow(
      languageCode: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}language_code'])!,
      levelLabel: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}level_label'])!,
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}updated_at'])!,
    );
  }

  @override
  $LanguageLevelMirrorsTable createAlias(String alias) {
    return $LanguageLevelMirrorsTable(attachedDatabase, alias);
  }
}

class LanguageLevelMirrorRow extends DataClass
    implements Insertable<LanguageLevelMirrorRow> {
  final String languageCode;
  final String levelLabel;
  final int updatedAt;
  const LanguageLevelMirrorRow(
      {required this.languageCode,
      required this.levelLabel,
      required this.updatedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['language_code'] = Variable<String>(languageCode);
    map['level_label'] = Variable<String>(levelLabel);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  LanguageLevelMirrorsCompanion toCompanion(bool nullToAbsent) {
    return LanguageLevelMirrorsCompanion(
      languageCode: Value(languageCode),
      levelLabel: Value(levelLabel),
      updatedAt: Value(updatedAt),
    );
  }

  factory LanguageLevelMirrorRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LanguageLevelMirrorRow(
      languageCode: serializer.fromJson<String>(json['languageCode']),
      levelLabel: serializer.fromJson<String>(json['levelLabel']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'languageCode': serializer.toJson<String>(languageCode),
      'levelLabel': serializer.toJson<String>(levelLabel),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  LanguageLevelMirrorRow copyWith(
          {String? languageCode, String? levelLabel, int? updatedAt}) =>
      LanguageLevelMirrorRow(
        languageCode: languageCode ?? this.languageCode,
        levelLabel: levelLabel ?? this.levelLabel,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  LanguageLevelMirrorRow copyWithCompanion(LanguageLevelMirrorsCompanion data) {
    return LanguageLevelMirrorRow(
      languageCode: data.languageCode.present
          ? data.languageCode.value
          : this.languageCode,
      levelLabel:
          data.levelLabel.present ? data.levelLabel.value : this.levelLabel,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LanguageLevelMirrorRow(')
          ..write('languageCode: $languageCode, ')
          ..write('levelLabel: $levelLabel, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(languageCode, levelLabel, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LanguageLevelMirrorRow &&
          other.languageCode == this.languageCode &&
          other.levelLabel == this.levelLabel &&
          other.updatedAt == this.updatedAt);
}

class LanguageLevelMirrorsCompanion
    extends UpdateCompanion<LanguageLevelMirrorRow> {
  final Value<String> languageCode;
  final Value<String> levelLabel;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const LanguageLevelMirrorsCompanion({
    this.languageCode = const Value.absent(),
    this.levelLabel = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LanguageLevelMirrorsCompanion.insert({
    required String languageCode,
    required String levelLabel,
    required int updatedAt,
    this.rowid = const Value.absent(),
  })  : languageCode = Value(languageCode),
        levelLabel = Value(levelLabel),
        updatedAt = Value(updatedAt);
  static Insertable<LanguageLevelMirrorRow> custom({
    Expression<String>? languageCode,
    Expression<String>? levelLabel,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (languageCode != null) 'language_code': languageCode,
      if (levelLabel != null) 'level_label': levelLabel,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LanguageLevelMirrorsCompanion copyWith(
      {Value<String>? languageCode,
      Value<String>? levelLabel,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return LanguageLevelMirrorsCompanion(
      languageCode: languageCode ?? this.languageCode,
      levelLabel: levelLabel ?? this.levelLabel,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (languageCode.present) {
      map['language_code'] = Variable<String>(languageCode.value);
    }
    if (levelLabel.present) {
      map['level_label'] = Variable<String>(levelLabel.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LanguageLevelMirrorsCompanion(')
          ..write('languageCode: $languageCode, ')
          ..write('levelLabel: $levelLabel, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $GlobalRemoteConnectionsTable extends GlobalRemoteConnections
    with TableInfo<$GlobalRemoteConnectionsTable, GlobalRemoteConnectionRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $GlobalRemoteConnectionsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
      'id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _protocolMeta =
      const VerificationMeta('protocol');
  @override
  late final GeneratedColumn<String> protocol = GeneratedColumn<String>(
      'protocol', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
      'name', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _endpointUrlMeta =
      const VerificationMeta('endpointUrl');
  @override
  late final GeneratedColumn<String> endpointUrl = GeneratedColumn<String>(
      'endpoint_url', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _authEncryptedMeta =
      const VerificationMeta('authEncrypted');
  @override
  late final GeneratedColumn<Uint8List> authEncrypted =
      GeneratedColumn<Uint8List>('auth_encrypted', aliasedName, true,
          type: DriftSqlType.blob, requiredDuringInsert: false);
  static const VerificationMeta _lastBrowseDirMeta =
      const VerificationMeta('lastBrowseDir');
  @override
  late final GeneratedColumn<String> lastBrowseDir = GeneratedColumn<String>(
      'last_browse_dir', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _updatedAtMeta =
      const VerificationMeta('updatedAt');
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
      'updated_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [
        id,
        protocol,
        name,
        endpointUrl,
        authEncrypted,
        lastBrowseDir,
        updatedAt
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'remote_connections';
  @override
  VerificationContext validateIntegrity(
      Insertable<GlobalRemoteConnectionRow> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('protocol')) {
      context.handle(_protocolMeta,
          protocol.isAcceptableOrUnknown(data['protocol']!, _protocolMeta));
    } else if (isInserting) {
      context.missing(_protocolMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
          _nameMeta, name.isAcceptableOrUnknown(data['name']!, _nameMeta));
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('endpoint_url')) {
      context.handle(
          _endpointUrlMeta,
          endpointUrl.isAcceptableOrUnknown(
              data['endpoint_url']!, _endpointUrlMeta));
    } else if (isInserting) {
      context.missing(_endpointUrlMeta);
    }
    if (data.containsKey('auth_encrypted')) {
      context.handle(
          _authEncryptedMeta,
          authEncrypted.isAcceptableOrUnknown(
              data['auth_encrypted']!, _authEncryptedMeta));
    }
    if (data.containsKey('last_browse_dir')) {
      context.handle(
          _lastBrowseDirMeta,
          lastBrowseDir.isAcceptableOrUnknown(
              data['last_browse_dir']!, _lastBrowseDirMeta));
    }
    if (data.containsKey('updated_at')) {
      context.handle(_updatedAtMeta,
          updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta));
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  GlobalRemoteConnectionRow map(Map<String, dynamic> data,
      {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return GlobalRemoteConnectionRow(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      protocol: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}protocol'])!,
      name: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}name'])!,
      endpointUrl: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}endpoint_url'])!,
      authEncrypted: attachedDatabase.typeMapping
          .read(DriftSqlType.blob, data['${effectivePrefix}auth_encrypted']),
      lastBrowseDir: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}last_browse_dir']),
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}updated_at'])!,
    );
  }

  @override
  $GlobalRemoteConnectionsTable createAlias(String alias) {
    return $GlobalRemoteConnectionsTable(attachedDatabase, alias);
  }
}

class GlobalRemoteConnectionRow extends DataClass
    implements Insertable<GlobalRemoteConnectionRow> {
  final String id;
  final String protocol;
  final String name;
  final String endpointUrl;
  final Uint8List? authEncrypted;
  final String? lastBrowseDir;
  final int updatedAt;
  const GlobalRemoteConnectionRow(
      {required this.id,
      required this.protocol,
      required this.name,
      required this.endpointUrl,
      this.authEncrypted,
      this.lastBrowseDir,
      required this.updatedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['protocol'] = Variable<String>(protocol);
    map['name'] = Variable<String>(name);
    map['endpoint_url'] = Variable<String>(endpointUrl);
    if (!nullToAbsent || authEncrypted != null) {
      map['auth_encrypted'] = Variable<Uint8List>(authEncrypted);
    }
    if (!nullToAbsent || lastBrowseDir != null) {
      map['last_browse_dir'] = Variable<String>(lastBrowseDir);
    }
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  GlobalRemoteConnectionsCompanion toCompanion(bool nullToAbsent) {
    return GlobalRemoteConnectionsCompanion(
      id: Value(id),
      protocol: Value(protocol),
      name: Value(name),
      endpointUrl: Value(endpointUrl),
      authEncrypted: authEncrypted == null && nullToAbsent
          ? const Value.absent()
          : Value(authEncrypted),
      lastBrowseDir: lastBrowseDir == null && nullToAbsent
          ? const Value.absent()
          : Value(lastBrowseDir),
      updatedAt: Value(updatedAt),
    );
  }

  factory GlobalRemoteConnectionRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return GlobalRemoteConnectionRow(
      id: serializer.fromJson<String>(json['id']),
      protocol: serializer.fromJson<String>(json['protocol']),
      name: serializer.fromJson<String>(json['name']),
      endpointUrl: serializer.fromJson<String>(json['endpointUrl']),
      authEncrypted: serializer.fromJson<Uint8List?>(json['authEncrypted']),
      lastBrowseDir: serializer.fromJson<String?>(json['lastBrowseDir']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'protocol': serializer.toJson<String>(protocol),
      'name': serializer.toJson<String>(name),
      'endpointUrl': serializer.toJson<String>(endpointUrl),
      'authEncrypted': serializer.toJson<Uint8List?>(authEncrypted),
      'lastBrowseDir': serializer.toJson<String?>(lastBrowseDir),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  GlobalRemoteConnectionRow copyWith(
          {String? id,
          String? protocol,
          String? name,
          String? endpointUrl,
          Value<Uint8List?> authEncrypted = const Value.absent(),
          Value<String?> lastBrowseDir = const Value.absent(),
          int? updatedAt}) =>
      GlobalRemoteConnectionRow(
        id: id ?? this.id,
        protocol: protocol ?? this.protocol,
        name: name ?? this.name,
        endpointUrl: endpointUrl ?? this.endpointUrl,
        authEncrypted:
            authEncrypted.present ? authEncrypted.value : this.authEncrypted,
        lastBrowseDir:
            lastBrowseDir.present ? lastBrowseDir.value : this.lastBrowseDir,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  GlobalRemoteConnectionRow copyWithCompanion(
      GlobalRemoteConnectionsCompanion data) {
    return GlobalRemoteConnectionRow(
      id: data.id.present ? data.id.value : this.id,
      protocol: data.protocol.present ? data.protocol.value : this.protocol,
      name: data.name.present ? data.name.value : this.name,
      endpointUrl:
          data.endpointUrl.present ? data.endpointUrl.value : this.endpointUrl,
      authEncrypted: data.authEncrypted.present
          ? data.authEncrypted.value
          : this.authEncrypted,
      lastBrowseDir: data.lastBrowseDir.present
          ? data.lastBrowseDir.value
          : this.lastBrowseDir,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('GlobalRemoteConnectionRow(')
          ..write('id: $id, ')
          ..write('protocol: $protocol, ')
          ..write('name: $name, ')
          ..write('endpointUrl: $endpointUrl, ')
          ..write('authEncrypted: $authEncrypted, ')
          ..write('lastBrowseDir: $lastBrowseDir, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, protocol, name, endpointUrl,
      $driftBlobEquality.hash(authEncrypted), lastBrowseDir, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is GlobalRemoteConnectionRow &&
          other.id == this.id &&
          other.protocol == this.protocol &&
          other.name == this.name &&
          other.endpointUrl == this.endpointUrl &&
          $driftBlobEquality.equals(other.authEncrypted, this.authEncrypted) &&
          other.lastBrowseDir == this.lastBrowseDir &&
          other.updatedAt == this.updatedAt);
}

class GlobalRemoteConnectionsCompanion
    extends UpdateCompanion<GlobalRemoteConnectionRow> {
  final Value<String> id;
  final Value<String> protocol;
  final Value<String> name;
  final Value<String> endpointUrl;
  final Value<Uint8List?> authEncrypted;
  final Value<String?> lastBrowseDir;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const GlobalRemoteConnectionsCompanion({
    this.id = const Value.absent(),
    this.protocol = const Value.absent(),
    this.name = const Value.absent(),
    this.endpointUrl = const Value.absent(),
    this.authEncrypted = const Value.absent(),
    this.lastBrowseDir = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  GlobalRemoteConnectionsCompanion.insert({
    required String id,
    required String protocol,
    required String name,
    required String endpointUrl,
    this.authEncrypted = const Value.absent(),
    this.lastBrowseDir = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  })  : id = Value(id),
        protocol = Value(protocol),
        name = Value(name),
        endpointUrl = Value(endpointUrl),
        updatedAt = Value(updatedAt);
  static Insertable<GlobalRemoteConnectionRow> custom({
    Expression<String>? id,
    Expression<String>? protocol,
    Expression<String>? name,
    Expression<String>? endpointUrl,
    Expression<Uint8List>? authEncrypted,
    Expression<String>? lastBrowseDir,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (protocol != null) 'protocol': protocol,
      if (name != null) 'name': name,
      if (endpointUrl != null) 'endpoint_url': endpointUrl,
      if (authEncrypted != null) 'auth_encrypted': authEncrypted,
      if (lastBrowseDir != null) 'last_browse_dir': lastBrowseDir,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  GlobalRemoteConnectionsCompanion copyWith(
      {Value<String>? id,
      Value<String>? protocol,
      Value<String>? name,
      Value<String>? endpointUrl,
      Value<Uint8List?>? authEncrypted,
      Value<String?>? lastBrowseDir,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return GlobalRemoteConnectionsCompanion(
      id: id ?? this.id,
      protocol: protocol ?? this.protocol,
      name: name ?? this.name,
      endpointUrl: endpointUrl ?? this.endpointUrl,
      authEncrypted: authEncrypted ?? this.authEncrypted,
      lastBrowseDir: lastBrowseDir ?? this.lastBrowseDir,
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
    if (protocol.present) {
      map['protocol'] = Variable<String>(protocol.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (endpointUrl.present) {
      map['endpoint_url'] = Variable<String>(endpointUrl.value);
    }
    if (authEncrypted.present) {
      map['auth_encrypted'] = Variable<Uint8List>(authEncrypted.value);
    }
    if (lastBrowseDir.present) {
      map['last_browse_dir'] = Variable<String>(lastBrowseDir.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('GlobalRemoteConnectionsCompanion(')
          ..write('id: $id, ')
          ..write('protocol: $protocol, ')
          ..write('name: $name, ')
          ..write('endpointUrl: $endpointUrl, ')
          ..write('authEncrypted: $authEncrypted, ')
          ..write('lastBrowseDir: $lastBrowseDir, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $GlobalServiceProviderInstancesTable
    extends GlobalServiceProviderInstances
    with
        TableInfo<$GlobalServiceProviderInstancesTable,
            GlobalServiceProviderInstanceRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $GlobalServiceProviderInstancesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _instanceIdMeta =
      const VerificationMeta('instanceId');
  @override
  late final GeneratedColumn<String> instanceId = GeneratedColumn<String>(
      'instance_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _domainMeta = const VerificationMeta('domain');
  @override
  late final GeneratedColumn<String> domain = GeneratedColumn<String>(
      'domain', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _typeIdMeta = const VerificationMeta('typeId');
  @override
  late final GeneratedColumn<String> typeId = GeneratedColumn<String>(
      'type_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _displayNameMeta =
      const VerificationMeta('displayName');
  @override
  late final GeneratedColumn<String> displayName = GeneratedColumn<String>(
      'display_name', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _enabledMeta =
      const VerificationMeta('enabled');
  @override
  late final GeneratedColumn<bool> enabled = GeneratedColumn<bool>(
      'enabled', aliasedName, false,
      type: DriftSqlType.bool,
      requiredDuringInsert: false,
      defaultConstraints:
          GeneratedColumn.constraintIsAlways('CHECK ("enabled" IN (0, 1))'),
      defaultValue: const Constant(false));
  static const VerificationMeta _priorityMeta =
      const VerificationMeta('priority');
  @override
  late final GeneratedColumn<int> priority = GeneratedColumn<int>(
      'priority', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(100));
  static const VerificationMeta _configJsonMeta =
      const VerificationMeta('configJson');
  @override
  late final GeneratedColumn<String> configJson = GeneratedColumn<String>(
      'config_json', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant('{}'));
  static const VerificationMeta _schemaVersionMeta =
      const VerificationMeta('schemaVersion');
  @override
  late final GeneratedColumn<int> schemaVersion = GeneratedColumn<int>(
      'schema_version', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(1));
  static const VerificationMeta _credentialRefMeta =
      const VerificationMeta('credentialRef');
  @override
  late final GeneratedColumn<String> credentialRef = GeneratedColumn<String>(
      'credential_ref', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _syncScopeMeta =
      const VerificationMeta('syncScope');
  @override
  late final GeneratedColumn<String> syncScope = GeneratedColumn<String>(
      'sync_scope', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant('synced'));
  static const VerificationMeta _updatedAtMeta =
      const VerificationMeta('updatedAt');
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
      'updated_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [
        instanceId,
        domain,
        typeId,
        displayName,
        enabled,
        priority,
        configJson,
        schemaVersion,
        credentialRef,
        syncScope,
        updatedAt
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'service_provider_instances';
  @override
  VerificationContext validateIntegrity(
      Insertable<GlobalServiceProviderInstanceRow> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('instance_id')) {
      context.handle(
          _instanceIdMeta,
          instanceId.isAcceptableOrUnknown(
              data['instance_id']!, _instanceIdMeta));
    } else if (isInserting) {
      context.missing(_instanceIdMeta);
    }
    if (data.containsKey('domain')) {
      context.handle(_domainMeta,
          domain.isAcceptableOrUnknown(data['domain']!, _domainMeta));
    } else if (isInserting) {
      context.missing(_domainMeta);
    }
    if (data.containsKey('type_id')) {
      context.handle(_typeIdMeta,
          typeId.isAcceptableOrUnknown(data['type_id']!, _typeIdMeta));
    } else if (isInserting) {
      context.missing(_typeIdMeta);
    }
    if (data.containsKey('display_name')) {
      context.handle(
          _displayNameMeta,
          displayName.isAcceptableOrUnknown(
              data['display_name']!, _displayNameMeta));
    } else if (isInserting) {
      context.missing(_displayNameMeta);
    }
    if (data.containsKey('enabled')) {
      context.handle(_enabledMeta,
          enabled.isAcceptableOrUnknown(data['enabled']!, _enabledMeta));
    }
    if (data.containsKey('priority')) {
      context.handle(_priorityMeta,
          priority.isAcceptableOrUnknown(data['priority']!, _priorityMeta));
    }
    if (data.containsKey('config_json')) {
      context.handle(
          _configJsonMeta,
          configJson.isAcceptableOrUnknown(
              data['config_json']!, _configJsonMeta));
    }
    if (data.containsKey('schema_version')) {
      context.handle(
          _schemaVersionMeta,
          schemaVersion.isAcceptableOrUnknown(
              data['schema_version']!, _schemaVersionMeta));
    }
    if (data.containsKey('credential_ref')) {
      context.handle(
          _credentialRefMeta,
          credentialRef.isAcceptableOrUnknown(
              data['credential_ref']!, _credentialRefMeta));
    }
    if (data.containsKey('sync_scope')) {
      context.handle(_syncScopeMeta,
          syncScope.isAcceptableOrUnknown(data['sync_scope']!, _syncScopeMeta));
    }
    if (data.containsKey('updated_at')) {
      context.handle(_updatedAtMeta,
          updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta));
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {instanceId};
  @override
  GlobalServiceProviderInstanceRow map(Map<String, dynamic> data,
      {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return GlobalServiceProviderInstanceRow(
      instanceId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}instance_id'])!,
      domain: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}domain'])!,
      typeId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}type_id'])!,
      displayName: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}display_name'])!,
      enabled: attachedDatabase.typeMapping
          .read(DriftSqlType.bool, data['${effectivePrefix}enabled'])!,
      priority: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}priority'])!,
      configJson: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}config_json'])!,
      schemaVersion: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}schema_version'])!,
      credentialRef: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}credential_ref']),
      syncScope: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}sync_scope'])!,
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}updated_at'])!,
    );
  }

  @override
  $GlobalServiceProviderInstancesTable createAlias(String alias) {
    return $GlobalServiceProviderInstancesTable(attachedDatabase, alias);
  }
}

class GlobalServiceProviderInstanceRow extends DataClass
    implements Insertable<GlobalServiceProviderInstanceRow> {
  final String instanceId;
  final String domain;
  final String typeId;
  final String displayName;
  final bool enabled;
  final int priority;
  final String configJson;
  final int schemaVersion;
  final String? credentialRef;
  final String syncScope;
  final int updatedAt;
  const GlobalServiceProviderInstanceRow(
      {required this.instanceId,
      required this.domain,
      required this.typeId,
      required this.displayName,
      required this.enabled,
      required this.priority,
      required this.configJson,
      required this.schemaVersion,
      this.credentialRef,
      required this.syncScope,
      required this.updatedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['instance_id'] = Variable<String>(instanceId);
    map['domain'] = Variable<String>(domain);
    map['type_id'] = Variable<String>(typeId);
    map['display_name'] = Variable<String>(displayName);
    map['enabled'] = Variable<bool>(enabled);
    map['priority'] = Variable<int>(priority);
    map['config_json'] = Variable<String>(configJson);
    map['schema_version'] = Variable<int>(schemaVersion);
    if (!nullToAbsent || credentialRef != null) {
      map['credential_ref'] = Variable<String>(credentialRef);
    }
    map['sync_scope'] = Variable<String>(syncScope);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  GlobalServiceProviderInstancesCompanion toCompanion(bool nullToAbsent) {
    return GlobalServiceProviderInstancesCompanion(
      instanceId: Value(instanceId),
      domain: Value(domain),
      typeId: Value(typeId),
      displayName: Value(displayName),
      enabled: Value(enabled),
      priority: Value(priority),
      configJson: Value(configJson),
      schemaVersion: Value(schemaVersion),
      credentialRef: credentialRef == null && nullToAbsent
          ? const Value.absent()
          : Value(credentialRef),
      syncScope: Value(syncScope),
      updatedAt: Value(updatedAt),
    );
  }

  factory GlobalServiceProviderInstanceRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return GlobalServiceProviderInstanceRow(
      instanceId: serializer.fromJson<String>(json['instanceId']),
      domain: serializer.fromJson<String>(json['domain']),
      typeId: serializer.fromJson<String>(json['typeId']),
      displayName: serializer.fromJson<String>(json['displayName']),
      enabled: serializer.fromJson<bool>(json['enabled']),
      priority: serializer.fromJson<int>(json['priority']),
      configJson: serializer.fromJson<String>(json['configJson']),
      schemaVersion: serializer.fromJson<int>(json['schemaVersion']),
      credentialRef: serializer.fromJson<String?>(json['credentialRef']),
      syncScope: serializer.fromJson<String>(json['syncScope']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'instanceId': serializer.toJson<String>(instanceId),
      'domain': serializer.toJson<String>(domain),
      'typeId': serializer.toJson<String>(typeId),
      'displayName': serializer.toJson<String>(displayName),
      'enabled': serializer.toJson<bool>(enabled),
      'priority': serializer.toJson<int>(priority),
      'configJson': serializer.toJson<String>(configJson),
      'schemaVersion': serializer.toJson<int>(schemaVersion),
      'credentialRef': serializer.toJson<String?>(credentialRef),
      'syncScope': serializer.toJson<String>(syncScope),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  GlobalServiceProviderInstanceRow copyWith(
          {String? instanceId,
          String? domain,
          String? typeId,
          String? displayName,
          bool? enabled,
          int? priority,
          String? configJson,
          int? schemaVersion,
          Value<String?> credentialRef = const Value.absent(),
          String? syncScope,
          int? updatedAt}) =>
      GlobalServiceProviderInstanceRow(
        instanceId: instanceId ?? this.instanceId,
        domain: domain ?? this.domain,
        typeId: typeId ?? this.typeId,
        displayName: displayName ?? this.displayName,
        enabled: enabled ?? this.enabled,
        priority: priority ?? this.priority,
        configJson: configJson ?? this.configJson,
        schemaVersion: schemaVersion ?? this.schemaVersion,
        credentialRef:
            credentialRef.present ? credentialRef.value : this.credentialRef,
        syncScope: syncScope ?? this.syncScope,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  GlobalServiceProviderInstanceRow copyWithCompanion(
      GlobalServiceProviderInstancesCompanion data) {
    return GlobalServiceProviderInstanceRow(
      instanceId:
          data.instanceId.present ? data.instanceId.value : this.instanceId,
      domain: data.domain.present ? data.domain.value : this.domain,
      typeId: data.typeId.present ? data.typeId.value : this.typeId,
      displayName:
          data.displayName.present ? data.displayName.value : this.displayName,
      enabled: data.enabled.present ? data.enabled.value : this.enabled,
      priority: data.priority.present ? data.priority.value : this.priority,
      configJson:
          data.configJson.present ? data.configJson.value : this.configJson,
      schemaVersion: data.schemaVersion.present
          ? data.schemaVersion.value
          : this.schemaVersion,
      credentialRef: data.credentialRef.present
          ? data.credentialRef.value
          : this.credentialRef,
      syncScope: data.syncScope.present ? data.syncScope.value : this.syncScope,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('GlobalServiceProviderInstanceRow(')
          ..write('instanceId: $instanceId, ')
          ..write('domain: $domain, ')
          ..write('typeId: $typeId, ')
          ..write('displayName: $displayName, ')
          ..write('enabled: $enabled, ')
          ..write('priority: $priority, ')
          ..write('configJson: $configJson, ')
          ..write('schemaVersion: $schemaVersion, ')
          ..write('credentialRef: $credentialRef, ')
          ..write('syncScope: $syncScope, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      instanceId,
      domain,
      typeId,
      displayName,
      enabled,
      priority,
      configJson,
      schemaVersion,
      credentialRef,
      syncScope,
      updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is GlobalServiceProviderInstanceRow &&
          other.instanceId == this.instanceId &&
          other.domain == this.domain &&
          other.typeId == this.typeId &&
          other.displayName == this.displayName &&
          other.enabled == this.enabled &&
          other.priority == this.priority &&
          other.configJson == this.configJson &&
          other.schemaVersion == this.schemaVersion &&
          other.credentialRef == this.credentialRef &&
          other.syncScope == this.syncScope &&
          other.updatedAt == this.updatedAt);
}

class GlobalServiceProviderInstancesCompanion
    extends UpdateCompanion<GlobalServiceProviderInstanceRow> {
  final Value<String> instanceId;
  final Value<String> domain;
  final Value<String> typeId;
  final Value<String> displayName;
  final Value<bool> enabled;
  final Value<int> priority;
  final Value<String> configJson;
  final Value<int> schemaVersion;
  final Value<String?> credentialRef;
  final Value<String> syncScope;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const GlobalServiceProviderInstancesCompanion({
    this.instanceId = const Value.absent(),
    this.domain = const Value.absent(),
    this.typeId = const Value.absent(),
    this.displayName = const Value.absent(),
    this.enabled = const Value.absent(),
    this.priority = const Value.absent(),
    this.configJson = const Value.absent(),
    this.schemaVersion = const Value.absent(),
    this.credentialRef = const Value.absent(),
    this.syncScope = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  GlobalServiceProviderInstancesCompanion.insert({
    required String instanceId,
    required String domain,
    required String typeId,
    required String displayName,
    this.enabled = const Value.absent(),
    this.priority = const Value.absent(),
    this.configJson = const Value.absent(),
    this.schemaVersion = const Value.absent(),
    this.credentialRef = const Value.absent(),
    this.syncScope = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  })  : instanceId = Value(instanceId),
        domain = Value(domain),
        typeId = Value(typeId),
        displayName = Value(displayName),
        updatedAt = Value(updatedAt);
  static Insertable<GlobalServiceProviderInstanceRow> custom({
    Expression<String>? instanceId,
    Expression<String>? domain,
    Expression<String>? typeId,
    Expression<String>? displayName,
    Expression<bool>? enabled,
    Expression<int>? priority,
    Expression<String>? configJson,
    Expression<int>? schemaVersion,
    Expression<String>? credentialRef,
    Expression<String>? syncScope,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (instanceId != null) 'instance_id': instanceId,
      if (domain != null) 'domain': domain,
      if (typeId != null) 'type_id': typeId,
      if (displayName != null) 'display_name': displayName,
      if (enabled != null) 'enabled': enabled,
      if (priority != null) 'priority': priority,
      if (configJson != null) 'config_json': configJson,
      if (schemaVersion != null) 'schema_version': schemaVersion,
      if (credentialRef != null) 'credential_ref': credentialRef,
      if (syncScope != null) 'sync_scope': syncScope,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  GlobalServiceProviderInstancesCompanion copyWith(
      {Value<String>? instanceId,
      Value<String>? domain,
      Value<String>? typeId,
      Value<String>? displayName,
      Value<bool>? enabled,
      Value<int>? priority,
      Value<String>? configJson,
      Value<int>? schemaVersion,
      Value<String?>? credentialRef,
      Value<String>? syncScope,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return GlobalServiceProviderInstancesCompanion(
      instanceId: instanceId ?? this.instanceId,
      domain: domain ?? this.domain,
      typeId: typeId ?? this.typeId,
      displayName: displayName ?? this.displayName,
      enabled: enabled ?? this.enabled,
      priority: priority ?? this.priority,
      configJson: configJson ?? this.configJson,
      schemaVersion: schemaVersion ?? this.schemaVersion,
      credentialRef: credentialRef ?? this.credentialRef,
      syncScope: syncScope ?? this.syncScope,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (instanceId.present) {
      map['instance_id'] = Variable<String>(instanceId.value);
    }
    if (domain.present) {
      map['domain'] = Variable<String>(domain.value);
    }
    if (typeId.present) {
      map['type_id'] = Variable<String>(typeId.value);
    }
    if (displayName.present) {
      map['display_name'] = Variable<String>(displayName.value);
    }
    if (enabled.present) {
      map['enabled'] = Variable<bool>(enabled.value);
    }
    if (priority.present) {
      map['priority'] = Variable<int>(priority.value);
    }
    if (configJson.present) {
      map['config_json'] = Variable<String>(configJson.value);
    }
    if (schemaVersion.present) {
      map['schema_version'] = Variable<int>(schemaVersion.value);
    }
    if (credentialRef.present) {
      map['credential_ref'] = Variable<String>(credentialRef.value);
    }
    if (syncScope.present) {
      map['sync_scope'] = Variable<String>(syncScope.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('GlobalServiceProviderInstancesCompanion(')
          ..write('instanceId: $instanceId, ')
          ..write('domain: $domain, ')
          ..write('typeId: $typeId, ')
          ..write('displayName: $displayName, ')
          ..write('enabled: $enabled, ')
          ..write('priority: $priority, ')
          ..write('configJson: $configJson, ')
          ..write('schemaVersion: $schemaVersion, ')
          ..write('credentialRef: $credentialRef, ')
          ..write('syncScope: $syncScope, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $GlobalServiceSecretsTable extends GlobalServiceSecrets
    with TableInfo<$GlobalServiceSecretsTable, GlobalServiceSecretRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $GlobalServiceSecretsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _secretRefMeta =
      const VerificationMeta('secretRef');
  @override
  late final GeneratedColumn<String> secretRef = GeneratedColumn<String>(
      'secret_ref', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _cipherVersionMeta =
      const VerificationMeta('cipherVersion');
  @override
  late final GeneratedColumn<int> cipherVersion = GeneratedColumn<int>(
      'cipher_version', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(1));
  static const VerificationMeta _ciphertextBlobMeta =
      const VerificationMeta('ciphertextBlob');
  @override
  late final GeneratedColumn<Uint8List> ciphertextBlob =
      GeneratedColumn<Uint8List>('ciphertext_blob', aliasedName, false,
          type: DriftSqlType.blob, requiredDuringInsert: true);
  static const VerificationMeta _updatedAtMeta =
      const VerificationMeta('updatedAt');
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
      'updated_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns =>
      [secretRef, cipherVersion, ciphertextBlob, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'service_secrets';
  @override
  VerificationContext validateIntegrity(
      Insertable<GlobalServiceSecretRow> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('secret_ref')) {
      context.handle(_secretRefMeta,
          secretRef.isAcceptableOrUnknown(data['secret_ref']!, _secretRefMeta));
    } else if (isInserting) {
      context.missing(_secretRefMeta);
    }
    if (data.containsKey('cipher_version')) {
      context.handle(
          _cipherVersionMeta,
          cipherVersion.isAcceptableOrUnknown(
              data['cipher_version']!, _cipherVersionMeta));
    }
    if (data.containsKey('ciphertext_blob')) {
      context.handle(
          _ciphertextBlobMeta,
          ciphertextBlob.isAcceptableOrUnknown(
              data['ciphertext_blob']!, _ciphertextBlobMeta));
    } else if (isInserting) {
      context.missing(_ciphertextBlobMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(_updatedAtMeta,
          updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta));
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {secretRef};
  @override
  GlobalServiceSecretRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return GlobalServiceSecretRow(
      secretRef: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}secret_ref'])!,
      cipherVersion: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}cipher_version'])!,
      ciphertextBlob: attachedDatabase.typeMapping
          .read(DriftSqlType.blob, data['${effectivePrefix}ciphertext_blob'])!,
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}updated_at'])!,
    );
  }

  @override
  $GlobalServiceSecretsTable createAlias(String alias) {
    return $GlobalServiceSecretsTable(attachedDatabase, alias);
  }
}

class GlobalServiceSecretRow extends DataClass
    implements Insertable<GlobalServiceSecretRow> {
  final String secretRef;
  final int cipherVersion;
  final Uint8List ciphertextBlob;
  final int updatedAt;
  const GlobalServiceSecretRow(
      {required this.secretRef,
      required this.cipherVersion,
      required this.ciphertextBlob,
      required this.updatedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['secret_ref'] = Variable<String>(secretRef);
    map['cipher_version'] = Variable<int>(cipherVersion);
    map['ciphertext_blob'] = Variable<Uint8List>(ciphertextBlob);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  GlobalServiceSecretsCompanion toCompanion(bool nullToAbsent) {
    return GlobalServiceSecretsCompanion(
      secretRef: Value(secretRef),
      cipherVersion: Value(cipherVersion),
      ciphertextBlob: Value(ciphertextBlob),
      updatedAt: Value(updatedAt),
    );
  }

  factory GlobalServiceSecretRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return GlobalServiceSecretRow(
      secretRef: serializer.fromJson<String>(json['secretRef']),
      cipherVersion: serializer.fromJson<int>(json['cipherVersion']),
      ciphertextBlob: serializer.fromJson<Uint8List>(json['ciphertextBlob']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'secretRef': serializer.toJson<String>(secretRef),
      'cipherVersion': serializer.toJson<int>(cipherVersion),
      'ciphertextBlob': serializer.toJson<Uint8List>(ciphertextBlob),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  GlobalServiceSecretRow copyWith(
          {String? secretRef,
          int? cipherVersion,
          Uint8List? ciphertextBlob,
          int? updatedAt}) =>
      GlobalServiceSecretRow(
        secretRef: secretRef ?? this.secretRef,
        cipherVersion: cipherVersion ?? this.cipherVersion,
        ciphertextBlob: ciphertextBlob ?? this.ciphertextBlob,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  GlobalServiceSecretRow copyWithCompanion(GlobalServiceSecretsCompanion data) {
    return GlobalServiceSecretRow(
      secretRef: data.secretRef.present ? data.secretRef.value : this.secretRef,
      cipherVersion: data.cipherVersion.present
          ? data.cipherVersion.value
          : this.cipherVersion,
      ciphertextBlob: data.ciphertextBlob.present
          ? data.ciphertextBlob.value
          : this.ciphertextBlob,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('GlobalServiceSecretRow(')
          ..write('secretRef: $secretRef, ')
          ..write('cipherVersion: $cipherVersion, ')
          ..write('ciphertextBlob: $ciphertextBlob, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(secretRef, cipherVersion,
      $driftBlobEquality.hash(ciphertextBlob), updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is GlobalServiceSecretRow &&
          other.secretRef == this.secretRef &&
          other.cipherVersion == this.cipherVersion &&
          $driftBlobEquality.equals(
              other.ciphertextBlob, this.ciphertextBlob) &&
          other.updatedAt == this.updatedAt);
}

class GlobalServiceSecretsCompanion
    extends UpdateCompanion<GlobalServiceSecretRow> {
  final Value<String> secretRef;
  final Value<int> cipherVersion;
  final Value<Uint8List> ciphertextBlob;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const GlobalServiceSecretsCompanion({
    this.secretRef = const Value.absent(),
    this.cipherVersion = const Value.absent(),
    this.ciphertextBlob = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  GlobalServiceSecretsCompanion.insert({
    required String secretRef,
    this.cipherVersion = const Value.absent(),
    required Uint8List ciphertextBlob,
    required int updatedAt,
    this.rowid = const Value.absent(),
  })  : secretRef = Value(secretRef),
        ciphertextBlob = Value(ciphertextBlob),
        updatedAt = Value(updatedAt);
  static Insertable<GlobalServiceSecretRow> custom({
    Expression<String>? secretRef,
    Expression<int>? cipherVersion,
    Expression<Uint8List>? ciphertextBlob,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (secretRef != null) 'secret_ref': secretRef,
      if (cipherVersion != null) 'cipher_version': cipherVersion,
      if (ciphertextBlob != null) 'ciphertext_blob': ciphertextBlob,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  GlobalServiceSecretsCompanion copyWith(
      {Value<String>? secretRef,
      Value<int>? cipherVersion,
      Value<Uint8List>? ciphertextBlob,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return GlobalServiceSecretsCompanion(
      secretRef: secretRef ?? this.secretRef,
      cipherVersion: cipherVersion ?? this.cipherVersion,
      ciphertextBlob: ciphertextBlob ?? this.ciphertextBlob,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (secretRef.present) {
      map['secret_ref'] = Variable<String>(secretRef.value);
    }
    if (cipherVersion.present) {
      map['cipher_version'] = Variable<int>(cipherVersion.value);
    }
    if (ciphertextBlob.present) {
      map['ciphertext_blob'] = Variable<Uint8List>(ciphertextBlob.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('GlobalServiceSecretsCompanion(')
          ..write('secretRef: $secretRef, ')
          ..write('cipherVersion: $cipherVersion, ')
          ..write('ciphertextBlob: $ciphertextBlob, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SharedDownloadsTable extends SharedDownloads
    with TableInfo<$SharedDownloadsTable, SharedDownloadRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SharedDownloadsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
      'id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _downloadKeyMeta =
      const VerificationMeta('downloadKey');
  @override
  late final GeneratedColumn<String> downloadKey = GeneratedColumn<String>(
      'download_key', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: true,
      defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'));
  static const VerificationMeta _localRelPathMeta =
      const VerificationMeta('localRelPath');
  @override
  late final GeneratedColumn<String> localRelPath = GeneratedColumn<String>(
      'local_rel_path', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _byteSizeMeta =
      const VerificationMeta('byteSize');
  @override
  late final GeneratedColumn<int> byteSize = GeneratedColumn<int>(
      'byte_size', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _mimeTypeMeta =
      const VerificationMeta('mimeType');
  @override
  late final GeneratedColumn<String> mimeType = GeneratedColumn<String>(
      'mime_type', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _sourceConnIdMeta =
      const VerificationMeta('sourceConnId');
  @override
  late final GeneratedColumn<String> sourceConnId = GeneratedColumn<String>(
      'source_conn_id', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _sourceUriMeta =
      const VerificationMeta('sourceUri');
  @override
  late final GeneratedColumn<String> sourceUri = GeneratedColumn<String>(
      'source_uri', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _createdAtMeta =
      const VerificationMeta('createdAt');
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
      'created_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _updatedAtMeta =
      const VerificationMeta('updatedAt');
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
      'updated_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [
        id,
        downloadKey,
        localRelPath,
        byteSize,
        mimeType,
        sourceConnId,
        sourceUri,
        createdAt,
        updatedAt
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'shared_downloads';
  @override
  VerificationContext validateIntegrity(Insertable<SharedDownloadRow> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('download_key')) {
      context.handle(
          _downloadKeyMeta,
          downloadKey.isAcceptableOrUnknown(
              data['download_key']!, _downloadKeyMeta));
    } else if (isInserting) {
      context.missing(_downloadKeyMeta);
    }
    if (data.containsKey('local_rel_path')) {
      context.handle(
          _localRelPathMeta,
          localRelPath.isAcceptableOrUnknown(
              data['local_rel_path']!, _localRelPathMeta));
    } else if (isInserting) {
      context.missing(_localRelPathMeta);
    }
    if (data.containsKey('byte_size')) {
      context.handle(_byteSizeMeta,
          byteSize.isAcceptableOrUnknown(data['byte_size']!, _byteSizeMeta));
    } else if (isInserting) {
      context.missing(_byteSizeMeta);
    }
    if (data.containsKey('mime_type')) {
      context.handle(_mimeTypeMeta,
          mimeType.isAcceptableOrUnknown(data['mime_type']!, _mimeTypeMeta));
    } else if (isInserting) {
      context.missing(_mimeTypeMeta);
    }
    if (data.containsKey('source_conn_id')) {
      context.handle(
          _sourceConnIdMeta,
          sourceConnId.isAcceptableOrUnknown(
              data['source_conn_id']!, _sourceConnIdMeta));
    }
    if (data.containsKey('source_uri')) {
      context.handle(_sourceUriMeta,
          sourceUri.isAcceptableOrUnknown(data['source_uri']!, _sourceUriMeta));
    } else if (isInserting) {
      context.missing(_sourceUriMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(_createdAtMeta,
          createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta));
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(_updatedAtMeta,
          updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta));
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SharedDownloadRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SharedDownloadRow(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      downloadKey: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}download_key'])!,
      localRelPath: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}local_rel_path'])!,
      byteSize: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}byte_size'])!,
      mimeType: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}mime_type'])!,
      sourceConnId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}source_conn_id']),
      sourceUri: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}source_uri'])!,
      createdAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}created_at'])!,
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}updated_at'])!,
    );
  }

  @override
  $SharedDownloadsTable createAlias(String alias) {
    return $SharedDownloadsTable(attachedDatabase, alias);
  }
}

class SharedDownloadRow extends DataClass
    implements Insertable<SharedDownloadRow> {
  final String id;
  final String downloadKey;
  final String localRelPath;
  final int byteSize;
  final String mimeType;
  final String? sourceConnId;
  final String sourceUri;
  final int createdAt;
  final int updatedAt;
  const SharedDownloadRow(
      {required this.id,
      required this.downloadKey,
      required this.localRelPath,
      required this.byteSize,
      required this.mimeType,
      this.sourceConnId,
      required this.sourceUri,
      required this.createdAt,
      required this.updatedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['download_key'] = Variable<String>(downloadKey);
    map['local_rel_path'] = Variable<String>(localRelPath);
    map['byte_size'] = Variable<int>(byteSize);
    map['mime_type'] = Variable<String>(mimeType);
    if (!nullToAbsent || sourceConnId != null) {
      map['source_conn_id'] = Variable<String>(sourceConnId);
    }
    map['source_uri'] = Variable<String>(sourceUri);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  SharedDownloadsCompanion toCompanion(bool nullToAbsent) {
    return SharedDownloadsCompanion(
      id: Value(id),
      downloadKey: Value(downloadKey),
      localRelPath: Value(localRelPath),
      byteSize: Value(byteSize),
      mimeType: Value(mimeType),
      sourceConnId: sourceConnId == null && nullToAbsent
          ? const Value.absent()
          : Value(sourceConnId),
      sourceUri: Value(sourceUri),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory SharedDownloadRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SharedDownloadRow(
      id: serializer.fromJson<String>(json['id']),
      downloadKey: serializer.fromJson<String>(json['downloadKey']),
      localRelPath: serializer.fromJson<String>(json['localRelPath']),
      byteSize: serializer.fromJson<int>(json['byteSize']),
      mimeType: serializer.fromJson<String>(json['mimeType']),
      sourceConnId: serializer.fromJson<String?>(json['sourceConnId']),
      sourceUri: serializer.fromJson<String>(json['sourceUri']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'downloadKey': serializer.toJson<String>(downloadKey),
      'localRelPath': serializer.toJson<String>(localRelPath),
      'byteSize': serializer.toJson<int>(byteSize),
      'mimeType': serializer.toJson<String>(mimeType),
      'sourceConnId': serializer.toJson<String?>(sourceConnId),
      'sourceUri': serializer.toJson<String>(sourceUri),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  SharedDownloadRow copyWith(
          {String? id,
          String? downloadKey,
          String? localRelPath,
          int? byteSize,
          String? mimeType,
          Value<String?> sourceConnId = const Value.absent(),
          String? sourceUri,
          int? createdAt,
          int? updatedAt}) =>
      SharedDownloadRow(
        id: id ?? this.id,
        downloadKey: downloadKey ?? this.downloadKey,
        localRelPath: localRelPath ?? this.localRelPath,
        byteSize: byteSize ?? this.byteSize,
        mimeType: mimeType ?? this.mimeType,
        sourceConnId:
            sourceConnId.present ? sourceConnId.value : this.sourceConnId,
        sourceUri: sourceUri ?? this.sourceUri,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  SharedDownloadRow copyWithCompanion(SharedDownloadsCompanion data) {
    return SharedDownloadRow(
      id: data.id.present ? data.id.value : this.id,
      downloadKey:
          data.downloadKey.present ? data.downloadKey.value : this.downloadKey,
      localRelPath: data.localRelPath.present
          ? data.localRelPath.value
          : this.localRelPath,
      byteSize: data.byteSize.present ? data.byteSize.value : this.byteSize,
      mimeType: data.mimeType.present ? data.mimeType.value : this.mimeType,
      sourceConnId: data.sourceConnId.present
          ? data.sourceConnId.value
          : this.sourceConnId,
      sourceUri: data.sourceUri.present ? data.sourceUri.value : this.sourceUri,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SharedDownloadRow(')
          ..write('id: $id, ')
          ..write('downloadKey: $downloadKey, ')
          ..write('localRelPath: $localRelPath, ')
          ..write('byteSize: $byteSize, ')
          ..write('mimeType: $mimeType, ')
          ..write('sourceConnId: $sourceConnId, ')
          ..write('sourceUri: $sourceUri, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, downloadKey, localRelPath, byteSize,
      mimeType, sourceConnId, sourceUri, createdAt, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SharedDownloadRow &&
          other.id == this.id &&
          other.downloadKey == this.downloadKey &&
          other.localRelPath == this.localRelPath &&
          other.byteSize == this.byteSize &&
          other.mimeType == this.mimeType &&
          other.sourceConnId == this.sourceConnId &&
          other.sourceUri == this.sourceUri &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class SharedDownloadsCompanion extends UpdateCompanion<SharedDownloadRow> {
  final Value<String> id;
  final Value<String> downloadKey;
  final Value<String> localRelPath;
  final Value<int> byteSize;
  final Value<String> mimeType;
  final Value<String?> sourceConnId;
  final Value<String> sourceUri;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const SharedDownloadsCompanion({
    this.id = const Value.absent(),
    this.downloadKey = const Value.absent(),
    this.localRelPath = const Value.absent(),
    this.byteSize = const Value.absent(),
    this.mimeType = const Value.absent(),
    this.sourceConnId = const Value.absent(),
    this.sourceUri = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SharedDownloadsCompanion.insert({
    required String id,
    required String downloadKey,
    required String localRelPath,
    required int byteSize,
    required String mimeType,
    this.sourceConnId = const Value.absent(),
    required String sourceUri,
    required int createdAt,
    required int updatedAt,
    this.rowid = const Value.absent(),
  })  : id = Value(id),
        downloadKey = Value(downloadKey),
        localRelPath = Value(localRelPath),
        byteSize = Value(byteSize),
        mimeType = Value(mimeType),
        sourceUri = Value(sourceUri),
        createdAt = Value(createdAt),
        updatedAt = Value(updatedAt);
  static Insertable<SharedDownloadRow> custom({
    Expression<String>? id,
    Expression<String>? downloadKey,
    Expression<String>? localRelPath,
    Expression<int>? byteSize,
    Expression<String>? mimeType,
    Expression<String>? sourceConnId,
    Expression<String>? sourceUri,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (downloadKey != null) 'download_key': downloadKey,
      if (localRelPath != null) 'local_rel_path': localRelPath,
      if (byteSize != null) 'byte_size': byteSize,
      if (mimeType != null) 'mime_type': mimeType,
      if (sourceConnId != null) 'source_conn_id': sourceConnId,
      if (sourceUri != null) 'source_uri': sourceUri,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SharedDownloadsCompanion copyWith(
      {Value<String>? id,
      Value<String>? downloadKey,
      Value<String>? localRelPath,
      Value<int>? byteSize,
      Value<String>? mimeType,
      Value<String?>? sourceConnId,
      Value<String>? sourceUri,
      Value<int>? createdAt,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return SharedDownloadsCompanion(
      id: id ?? this.id,
      downloadKey: downloadKey ?? this.downloadKey,
      localRelPath: localRelPath ?? this.localRelPath,
      byteSize: byteSize ?? this.byteSize,
      mimeType: mimeType ?? this.mimeType,
      sourceConnId: sourceConnId ?? this.sourceConnId,
      sourceUri: sourceUri ?? this.sourceUri,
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
    if (downloadKey.present) {
      map['download_key'] = Variable<String>(downloadKey.value);
    }
    if (localRelPath.present) {
      map['local_rel_path'] = Variable<String>(localRelPath.value);
    }
    if (byteSize.present) {
      map['byte_size'] = Variable<int>(byteSize.value);
    }
    if (mimeType.present) {
      map['mime_type'] = Variable<String>(mimeType.value);
    }
    if (sourceConnId.present) {
      map['source_conn_id'] = Variable<String>(sourceConnId.value);
    }
    if (sourceUri.present) {
      map['source_uri'] = Variable<String>(sourceUri.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SharedDownloadsCompanion(')
          ..write('id: $id, ')
          ..write('downloadKey: $downloadKey, ')
          ..write('localRelPath: $localRelPath, ')
          ..write('byteSize: $byteSize, ')
          ..write('mimeType: $mimeType, ')
          ..write('sourceConnId: $sourceConnId, ')
          ..write('sourceUri: $sourceUri, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SharedDownloadRefsTable extends SharedDownloadRefs
    with TableInfo<$SharedDownloadRefsTable, SharedDownloadRefRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SharedDownloadRefsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _downloadIdMeta =
      const VerificationMeta('downloadId');
  @override
  late final GeneratedColumn<String> downloadId = GeneratedColumn<String>(
      'download_id', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: true,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'REFERENCES shared_downloads (id) ON DELETE RESTRICT'));
  static const VerificationMeta _libraryIdMeta =
      const VerificationMeta('libraryId');
  @override
  late final GeneratedColumn<String> libraryId = GeneratedColumn<String>(
      'library_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _ownerIdMeta =
      const VerificationMeta('ownerId');
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
      'owner_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _createdAtMeta =
      const VerificationMeta('createdAt');
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
      'created_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns =>
      [downloadId, libraryId, ownerId, createdAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'shared_download_refs';
  @override
  VerificationContext validateIntegrity(
      Insertable<SharedDownloadRefRow> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('download_id')) {
      context.handle(
          _downloadIdMeta,
          downloadId.isAcceptableOrUnknown(
              data['download_id']!, _downloadIdMeta));
    } else if (isInserting) {
      context.missing(_downloadIdMeta);
    }
    if (data.containsKey('library_id')) {
      context.handle(_libraryIdMeta,
          libraryId.isAcceptableOrUnknown(data['library_id']!, _libraryIdMeta));
    } else if (isInserting) {
      context.missing(_libraryIdMeta);
    }
    if (data.containsKey('owner_id')) {
      context.handle(_ownerIdMeta,
          ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta));
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(_createdAtMeta,
          createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta));
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {downloadId, libraryId, ownerId};
  @override
  SharedDownloadRefRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SharedDownloadRefRow(
      downloadId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}download_id'])!,
      libraryId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}library_id'])!,
      ownerId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}owner_id'])!,
      createdAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}created_at'])!,
    );
  }

  @override
  $SharedDownloadRefsTable createAlias(String alias) {
    return $SharedDownloadRefsTable(attachedDatabase, alias);
  }
}

class SharedDownloadRefRow extends DataClass
    implements Insertable<SharedDownloadRefRow> {
  final String downloadId;
  final String libraryId;
  final String ownerId;
  final int createdAt;
  const SharedDownloadRefRow(
      {required this.downloadId,
      required this.libraryId,
      required this.ownerId,
      required this.createdAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['download_id'] = Variable<String>(downloadId);
    map['library_id'] = Variable<String>(libraryId);
    map['owner_id'] = Variable<String>(ownerId);
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  SharedDownloadRefsCompanion toCompanion(bool nullToAbsent) {
    return SharedDownloadRefsCompanion(
      downloadId: Value(downloadId),
      libraryId: Value(libraryId),
      ownerId: Value(ownerId),
      createdAt: Value(createdAt),
    );
  }

  factory SharedDownloadRefRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SharedDownloadRefRow(
      downloadId: serializer.fromJson<String>(json['downloadId']),
      libraryId: serializer.fromJson<String>(json['libraryId']),
      ownerId: serializer.fromJson<String>(json['ownerId']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'downloadId': serializer.toJson<String>(downloadId),
      'libraryId': serializer.toJson<String>(libraryId),
      'ownerId': serializer.toJson<String>(ownerId),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  SharedDownloadRefRow copyWith(
          {String? downloadId,
          String? libraryId,
          String? ownerId,
          int? createdAt}) =>
      SharedDownloadRefRow(
        downloadId: downloadId ?? this.downloadId,
        libraryId: libraryId ?? this.libraryId,
        ownerId: ownerId ?? this.ownerId,
        createdAt: createdAt ?? this.createdAt,
      );
  SharedDownloadRefRow copyWithCompanion(SharedDownloadRefsCompanion data) {
    return SharedDownloadRefRow(
      downloadId:
          data.downloadId.present ? data.downloadId.value : this.downloadId,
      libraryId: data.libraryId.present ? data.libraryId.value : this.libraryId,
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SharedDownloadRefRow(')
          ..write('downloadId: $downloadId, ')
          ..write('libraryId: $libraryId, ')
          ..write('ownerId: $ownerId, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(downloadId, libraryId, ownerId, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SharedDownloadRefRow &&
          other.downloadId == this.downloadId &&
          other.libraryId == this.libraryId &&
          other.ownerId == this.ownerId &&
          other.createdAt == this.createdAt);
}

class SharedDownloadRefsCompanion
    extends UpdateCompanion<SharedDownloadRefRow> {
  final Value<String> downloadId;
  final Value<String> libraryId;
  final Value<String> ownerId;
  final Value<int> createdAt;
  final Value<int> rowid;
  const SharedDownloadRefsCompanion({
    this.downloadId = const Value.absent(),
    this.libraryId = const Value.absent(),
    this.ownerId = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SharedDownloadRefsCompanion.insert({
    required String downloadId,
    required String libraryId,
    required String ownerId,
    required int createdAt,
    this.rowid = const Value.absent(),
  })  : downloadId = Value(downloadId),
        libraryId = Value(libraryId),
        ownerId = Value(ownerId),
        createdAt = Value(createdAt);
  static Insertable<SharedDownloadRefRow> custom({
    Expression<String>? downloadId,
    Expression<String>? libraryId,
    Expression<String>? ownerId,
    Expression<int>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (downloadId != null) 'download_id': downloadId,
      if (libraryId != null) 'library_id': libraryId,
      if (ownerId != null) 'owner_id': ownerId,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SharedDownloadRefsCompanion copyWith(
      {Value<String>? downloadId,
      Value<String>? libraryId,
      Value<String>? ownerId,
      Value<int>? createdAt,
      Value<int>? rowid}) {
    return SharedDownloadRefsCompanion(
      downloadId: downloadId ?? this.downloadId,
      libraryId: libraryId ?? this.libraryId,
      ownerId: ownerId ?? this.ownerId,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (downloadId.present) {
      map['download_id'] = Variable<String>(downloadId.value);
    }
    if (libraryId.present) {
      map['library_id'] = Variable<String>(libraryId.value);
    }
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SharedDownloadRefsCompanion(')
          ..write('downloadId: $downloadId, ')
          ..write('libraryId: $libraryId, ')
          ..write('ownerId: $ownerId, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$GlobalDatabase extends GeneratedDatabase {
  _$GlobalDatabase(QueryExecutor e) : super(e);
  $GlobalDatabaseManager get managers => $GlobalDatabaseManager(this);
  late final $GlobalAppSettingsTable globalAppSettings =
      $GlobalAppSettingsTable(this);
  late final $LanguageLevelMirrorsTable languageLevelMirrors =
      $LanguageLevelMirrorsTable(this);
  late final $GlobalRemoteConnectionsTable globalRemoteConnections =
      $GlobalRemoteConnectionsTable(this);
  late final $GlobalServiceProviderInstancesTable
      globalServiceProviderInstances =
      $GlobalServiceProviderInstancesTable(this);
  late final $GlobalServiceSecretsTable globalServiceSecrets =
      $GlobalServiceSecretsTable(this);
  late final $SharedDownloadsTable sharedDownloads =
      $SharedDownloadsTable(this);
  late final $SharedDownloadRefsTable sharedDownloadRefs =
      $SharedDownloadRefsTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
        globalAppSettings,
        languageLevelMirrors,
        globalRemoteConnections,
        globalServiceProviderInstances,
        globalServiceSecrets,
        sharedDownloads,
        sharedDownloadRefs
      ];
}

typedef $$GlobalAppSettingsTableCreateCompanionBuilder
    = GlobalAppSettingsCompanion Function({
  required String key,
  required String valueJson,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$GlobalAppSettingsTableUpdateCompanionBuilder
    = GlobalAppSettingsCompanion Function({
  Value<String> key,
  Value<String> valueJson,
  Value<int> updatedAt,
  Value<int> rowid,
});

class $$GlobalAppSettingsTableFilterComposer
    extends Composer<_$GlobalDatabase, $GlobalAppSettingsTable> {
  $$GlobalAppSettingsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
      column: $table.key, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get valueJson => $composableBuilder(
      column: $table.valueJson, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));
}

class $$GlobalAppSettingsTableOrderingComposer
    extends Composer<_$GlobalDatabase, $GlobalAppSettingsTable> {
  $$GlobalAppSettingsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
      column: $table.key, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get valueJson => $composableBuilder(
      column: $table.valueJson, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));
}

class $$GlobalAppSettingsTableAnnotationComposer
    extends Composer<_$GlobalDatabase, $GlobalAppSettingsTable> {
  $$GlobalAppSettingsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get valueJson =>
      $composableBuilder(column: $table.valueJson, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$GlobalAppSettingsTableTableManager extends RootTableManager<
    _$GlobalDatabase,
    $GlobalAppSettingsTable,
    GlobalAppSettingRow,
    $$GlobalAppSettingsTableFilterComposer,
    $$GlobalAppSettingsTableOrderingComposer,
    $$GlobalAppSettingsTableAnnotationComposer,
    $$GlobalAppSettingsTableCreateCompanionBuilder,
    $$GlobalAppSettingsTableUpdateCompanionBuilder,
    (
      GlobalAppSettingRow,
      BaseReferences<_$GlobalDatabase, $GlobalAppSettingsTable,
          GlobalAppSettingRow>
    ),
    GlobalAppSettingRow,
    PrefetchHooks Function()> {
  $$GlobalAppSettingsTableTableManager(
      _$GlobalDatabase db, $GlobalAppSettingsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$GlobalAppSettingsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$GlobalAppSettingsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$GlobalAppSettingsTableAnnotationComposer(
                  $db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> key = const Value.absent(),
            Value<String> valueJson = const Value.absent(),
            Value<int> updatedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              GlobalAppSettingsCompanion(
            key: key,
            valueJson: valueJson,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String key,
            required String valueJson,
            required int updatedAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              GlobalAppSettingsCompanion.insert(
            key: key,
            valueJson: valueJson,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$GlobalAppSettingsTable, GlobalAppSettingRow>(
                        table),
                    BaseReferences<_$GlobalDatabase, $GlobalAppSettingsTable,
                        GlobalAppSettingRow>(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$GlobalAppSettingsTableProcessedTableManager = ProcessedTableManager<
    _$GlobalDatabase,
    $GlobalAppSettingsTable,
    GlobalAppSettingRow,
    $$GlobalAppSettingsTableFilterComposer,
    $$GlobalAppSettingsTableOrderingComposer,
    $$GlobalAppSettingsTableAnnotationComposer,
    $$GlobalAppSettingsTableCreateCompanionBuilder,
    $$GlobalAppSettingsTableUpdateCompanionBuilder,
    (
      GlobalAppSettingRow,
      BaseReferences<_$GlobalDatabase, $GlobalAppSettingsTable,
          GlobalAppSettingRow>
    ),
    GlobalAppSettingRow,
    PrefetchHooks Function()>;
typedef $$LanguageLevelMirrorsTableCreateCompanionBuilder
    = LanguageLevelMirrorsCompanion Function({
  required String languageCode,
  required String levelLabel,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$LanguageLevelMirrorsTableUpdateCompanionBuilder
    = LanguageLevelMirrorsCompanion Function({
  Value<String> languageCode,
  Value<String> levelLabel,
  Value<int> updatedAt,
  Value<int> rowid,
});

class $$LanguageLevelMirrorsTableFilterComposer
    extends Composer<_$GlobalDatabase, $LanguageLevelMirrorsTable> {
  $$LanguageLevelMirrorsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get languageCode => $composableBuilder(
      column: $table.languageCode, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get levelLabel => $composableBuilder(
      column: $table.levelLabel, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));
}

class $$LanguageLevelMirrorsTableOrderingComposer
    extends Composer<_$GlobalDatabase, $LanguageLevelMirrorsTable> {
  $$LanguageLevelMirrorsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get languageCode => $composableBuilder(
      column: $table.languageCode,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get levelLabel => $composableBuilder(
      column: $table.levelLabel, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));
}

class $$LanguageLevelMirrorsTableAnnotationComposer
    extends Composer<_$GlobalDatabase, $LanguageLevelMirrorsTable> {
  $$LanguageLevelMirrorsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get languageCode => $composableBuilder(
      column: $table.languageCode, builder: (column) => column);

  GeneratedColumn<String> get levelLabel => $composableBuilder(
      column: $table.levelLabel, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$LanguageLevelMirrorsTableTableManager extends RootTableManager<
    _$GlobalDatabase,
    $LanguageLevelMirrorsTable,
    LanguageLevelMirrorRow,
    $$LanguageLevelMirrorsTableFilterComposer,
    $$LanguageLevelMirrorsTableOrderingComposer,
    $$LanguageLevelMirrorsTableAnnotationComposer,
    $$LanguageLevelMirrorsTableCreateCompanionBuilder,
    $$LanguageLevelMirrorsTableUpdateCompanionBuilder,
    (
      LanguageLevelMirrorRow,
      BaseReferences<_$GlobalDatabase, $LanguageLevelMirrorsTable,
          LanguageLevelMirrorRow>
    ),
    LanguageLevelMirrorRow,
    PrefetchHooks Function()> {
  $$LanguageLevelMirrorsTableTableManager(
      _$GlobalDatabase db, $LanguageLevelMirrorsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LanguageLevelMirrorsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LanguageLevelMirrorsTableOrderingComposer(
                  $db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LanguageLevelMirrorsTableAnnotationComposer(
                  $db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> languageCode = const Value.absent(),
            Value<String> levelLabel = const Value.absent(),
            Value<int> updatedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              LanguageLevelMirrorsCompanion(
            languageCode: languageCode,
            levelLabel: levelLabel,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String languageCode,
            required String levelLabel,
            required int updatedAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              LanguageLevelMirrorsCompanion.insert(
            languageCode: languageCode,
            levelLabel: levelLabel,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$LanguageLevelMirrorsTable,
                        LanguageLevelMirrorRow>(table),
                    BaseReferences<_$GlobalDatabase, $LanguageLevelMirrorsTable,
                        LanguageLevelMirrorRow>(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$LanguageLevelMirrorsTableProcessedTableManager
    = ProcessedTableManager<
        _$GlobalDatabase,
        $LanguageLevelMirrorsTable,
        LanguageLevelMirrorRow,
        $$LanguageLevelMirrorsTableFilterComposer,
        $$LanguageLevelMirrorsTableOrderingComposer,
        $$LanguageLevelMirrorsTableAnnotationComposer,
        $$LanguageLevelMirrorsTableCreateCompanionBuilder,
        $$LanguageLevelMirrorsTableUpdateCompanionBuilder,
        (
          LanguageLevelMirrorRow,
          BaseReferences<_$GlobalDatabase, $LanguageLevelMirrorsTable,
              LanguageLevelMirrorRow>
        ),
        LanguageLevelMirrorRow,
        PrefetchHooks Function()>;
typedef $$GlobalRemoteConnectionsTableCreateCompanionBuilder
    = GlobalRemoteConnectionsCompanion Function({
  required String id,
  required String protocol,
  required String name,
  required String endpointUrl,
  Value<Uint8List?> authEncrypted,
  Value<String?> lastBrowseDir,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$GlobalRemoteConnectionsTableUpdateCompanionBuilder
    = GlobalRemoteConnectionsCompanion Function({
  Value<String> id,
  Value<String> protocol,
  Value<String> name,
  Value<String> endpointUrl,
  Value<Uint8List?> authEncrypted,
  Value<String?> lastBrowseDir,
  Value<int> updatedAt,
  Value<int> rowid,
});

class $$GlobalRemoteConnectionsTableFilterComposer
    extends Composer<_$GlobalDatabase, $GlobalRemoteConnectionsTable> {
  $$GlobalRemoteConnectionsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get protocol => $composableBuilder(
      column: $table.protocol, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get name => $composableBuilder(
      column: $table.name, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get endpointUrl => $composableBuilder(
      column: $table.endpointUrl, builder: (column) => ColumnFilters(column));

  ColumnFilters<Uint8List> get authEncrypted => $composableBuilder(
      column: $table.authEncrypted, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get lastBrowseDir => $composableBuilder(
      column: $table.lastBrowseDir, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));
}

class $$GlobalRemoteConnectionsTableOrderingComposer
    extends Composer<_$GlobalDatabase, $GlobalRemoteConnectionsTable> {
  $$GlobalRemoteConnectionsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get protocol => $composableBuilder(
      column: $table.protocol, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get name => $composableBuilder(
      column: $table.name, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get endpointUrl => $composableBuilder(
      column: $table.endpointUrl, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<Uint8List> get authEncrypted => $composableBuilder(
      column: $table.authEncrypted,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get lastBrowseDir => $composableBuilder(
      column: $table.lastBrowseDir,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));
}

class $$GlobalRemoteConnectionsTableAnnotationComposer
    extends Composer<_$GlobalDatabase, $GlobalRemoteConnectionsTable> {
  $$GlobalRemoteConnectionsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get protocol =>
      $composableBuilder(column: $table.protocol, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get endpointUrl => $composableBuilder(
      column: $table.endpointUrl, builder: (column) => column);

  GeneratedColumn<Uint8List> get authEncrypted => $composableBuilder(
      column: $table.authEncrypted, builder: (column) => column);

  GeneratedColumn<String> get lastBrowseDir => $composableBuilder(
      column: $table.lastBrowseDir, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$GlobalRemoteConnectionsTableTableManager extends RootTableManager<
    _$GlobalDatabase,
    $GlobalRemoteConnectionsTable,
    GlobalRemoteConnectionRow,
    $$GlobalRemoteConnectionsTableFilterComposer,
    $$GlobalRemoteConnectionsTableOrderingComposer,
    $$GlobalRemoteConnectionsTableAnnotationComposer,
    $$GlobalRemoteConnectionsTableCreateCompanionBuilder,
    $$GlobalRemoteConnectionsTableUpdateCompanionBuilder,
    (
      GlobalRemoteConnectionRow,
      BaseReferences<_$GlobalDatabase, $GlobalRemoteConnectionsTable,
          GlobalRemoteConnectionRow>
    ),
    GlobalRemoteConnectionRow,
    PrefetchHooks Function()> {
  $$GlobalRemoteConnectionsTableTableManager(
      _$GlobalDatabase db, $GlobalRemoteConnectionsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$GlobalRemoteConnectionsTableFilterComposer(
                  $db: db, $table: table),
          createOrderingComposer: () =>
              $$GlobalRemoteConnectionsTableOrderingComposer(
                  $db: db, $table: table),
          createComputedFieldComposer: () =>
              $$GlobalRemoteConnectionsTableAnnotationComposer(
                  $db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String> protocol = const Value.absent(),
            Value<String> name = const Value.absent(),
            Value<String> endpointUrl = const Value.absent(),
            Value<Uint8List?> authEncrypted = const Value.absent(),
            Value<String?> lastBrowseDir = const Value.absent(),
            Value<int> updatedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              GlobalRemoteConnectionsCompanion(
            id: id,
            protocol: protocol,
            name: name,
            endpointUrl: endpointUrl,
            authEncrypted: authEncrypted,
            lastBrowseDir: lastBrowseDir,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String id,
            required String protocol,
            required String name,
            required String endpointUrl,
            Value<Uint8List?> authEncrypted = const Value.absent(),
            Value<String?> lastBrowseDir = const Value.absent(),
            required int updatedAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              GlobalRemoteConnectionsCompanion.insert(
            id: id,
            protocol: protocol,
            name: name,
            endpointUrl: endpointUrl,
            authEncrypted: authEncrypted,
            lastBrowseDir: lastBrowseDir,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$GlobalRemoteConnectionsTable,
                        GlobalRemoteConnectionRow>(table),
                    BaseReferences<
                        _$GlobalDatabase,
                        $GlobalRemoteConnectionsTable,
                        GlobalRemoteConnectionRow>(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$GlobalRemoteConnectionsTableProcessedTableManager
    = ProcessedTableManager<
        _$GlobalDatabase,
        $GlobalRemoteConnectionsTable,
        GlobalRemoteConnectionRow,
        $$GlobalRemoteConnectionsTableFilterComposer,
        $$GlobalRemoteConnectionsTableOrderingComposer,
        $$GlobalRemoteConnectionsTableAnnotationComposer,
        $$GlobalRemoteConnectionsTableCreateCompanionBuilder,
        $$GlobalRemoteConnectionsTableUpdateCompanionBuilder,
        (
          GlobalRemoteConnectionRow,
          BaseReferences<_$GlobalDatabase, $GlobalRemoteConnectionsTable,
              GlobalRemoteConnectionRow>
        ),
        GlobalRemoteConnectionRow,
        PrefetchHooks Function()>;
typedef $$GlobalServiceProviderInstancesTableCreateCompanionBuilder
    = GlobalServiceProviderInstancesCompanion Function({
  required String instanceId,
  required String domain,
  required String typeId,
  required String displayName,
  Value<bool> enabled,
  Value<int> priority,
  Value<String> configJson,
  Value<int> schemaVersion,
  Value<String?> credentialRef,
  Value<String> syncScope,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$GlobalServiceProviderInstancesTableUpdateCompanionBuilder
    = GlobalServiceProviderInstancesCompanion Function({
  Value<String> instanceId,
  Value<String> domain,
  Value<String> typeId,
  Value<String> displayName,
  Value<bool> enabled,
  Value<int> priority,
  Value<String> configJson,
  Value<int> schemaVersion,
  Value<String?> credentialRef,
  Value<String> syncScope,
  Value<int> updatedAt,
  Value<int> rowid,
});

class $$GlobalServiceProviderInstancesTableFilterComposer
    extends Composer<_$GlobalDatabase, $GlobalServiceProviderInstancesTable> {
  $$GlobalServiceProviderInstancesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get instanceId => $composableBuilder(
      column: $table.instanceId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get domain => $composableBuilder(
      column: $table.domain, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get typeId => $composableBuilder(
      column: $table.typeId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get displayName => $composableBuilder(
      column: $table.displayName, builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get enabled => $composableBuilder(
      column: $table.enabled, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get priority => $composableBuilder(
      column: $table.priority, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get configJson => $composableBuilder(
      column: $table.configJson, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get schemaVersion => $composableBuilder(
      column: $table.schemaVersion, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get credentialRef => $composableBuilder(
      column: $table.credentialRef, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get syncScope => $composableBuilder(
      column: $table.syncScope, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));
}

class $$GlobalServiceProviderInstancesTableOrderingComposer
    extends Composer<_$GlobalDatabase, $GlobalServiceProviderInstancesTable> {
  $$GlobalServiceProviderInstancesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get instanceId => $composableBuilder(
      column: $table.instanceId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get domain => $composableBuilder(
      column: $table.domain, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get typeId => $composableBuilder(
      column: $table.typeId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get displayName => $composableBuilder(
      column: $table.displayName, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get enabled => $composableBuilder(
      column: $table.enabled, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get priority => $composableBuilder(
      column: $table.priority, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get configJson => $composableBuilder(
      column: $table.configJson, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get schemaVersion => $composableBuilder(
      column: $table.schemaVersion,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get credentialRef => $composableBuilder(
      column: $table.credentialRef,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get syncScope => $composableBuilder(
      column: $table.syncScope, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));
}

class $$GlobalServiceProviderInstancesTableAnnotationComposer
    extends Composer<_$GlobalDatabase, $GlobalServiceProviderInstancesTable> {
  $$GlobalServiceProviderInstancesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get instanceId => $composableBuilder(
      column: $table.instanceId, builder: (column) => column);

  GeneratedColumn<String> get domain =>
      $composableBuilder(column: $table.domain, builder: (column) => column);

  GeneratedColumn<String> get typeId =>
      $composableBuilder(column: $table.typeId, builder: (column) => column);

  GeneratedColumn<String> get displayName => $composableBuilder(
      column: $table.displayName, builder: (column) => column);

  GeneratedColumn<bool> get enabled =>
      $composableBuilder(column: $table.enabled, builder: (column) => column);

  GeneratedColumn<int> get priority =>
      $composableBuilder(column: $table.priority, builder: (column) => column);

  GeneratedColumn<String> get configJson => $composableBuilder(
      column: $table.configJson, builder: (column) => column);

  GeneratedColumn<int> get schemaVersion => $composableBuilder(
      column: $table.schemaVersion, builder: (column) => column);

  GeneratedColumn<String> get credentialRef => $composableBuilder(
      column: $table.credentialRef, builder: (column) => column);

  GeneratedColumn<String> get syncScope =>
      $composableBuilder(column: $table.syncScope, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$GlobalServiceProviderInstancesTableTableManager
    extends RootTableManager<
        _$GlobalDatabase,
        $GlobalServiceProviderInstancesTable,
        GlobalServiceProviderInstanceRow,
        $$GlobalServiceProviderInstancesTableFilterComposer,
        $$GlobalServiceProviderInstancesTableOrderingComposer,
        $$GlobalServiceProviderInstancesTableAnnotationComposer,
        $$GlobalServiceProviderInstancesTableCreateCompanionBuilder,
        $$GlobalServiceProviderInstancesTableUpdateCompanionBuilder,
        (
          GlobalServiceProviderInstanceRow,
          BaseReferences<_$GlobalDatabase, $GlobalServiceProviderInstancesTable,
              GlobalServiceProviderInstanceRow>
        ),
        GlobalServiceProviderInstanceRow,
        PrefetchHooks Function()> {
  $$GlobalServiceProviderInstancesTableTableManager(
      _$GlobalDatabase db, $GlobalServiceProviderInstancesTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$GlobalServiceProviderInstancesTableFilterComposer(
                  $db: db, $table: table),
          createOrderingComposer: () =>
              $$GlobalServiceProviderInstancesTableOrderingComposer(
                  $db: db, $table: table),
          createComputedFieldComposer: () =>
              $$GlobalServiceProviderInstancesTableAnnotationComposer(
                  $db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> instanceId = const Value.absent(),
            Value<String> domain = const Value.absent(),
            Value<String> typeId = const Value.absent(),
            Value<String> displayName = const Value.absent(),
            Value<bool> enabled = const Value.absent(),
            Value<int> priority = const Value.absent(),
            Value<String> configJson = const Value.absent(),
            Value<int> schemaVersion = const Value.absent(),
            Value<String?> credentialRef = const Value.absent(),
            Value<String> syncScope = const Value.absent(),
            Value<int> updatedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              GlobalServiceProviderInstancesCompanion(
            instanceId: instanceId,
            domain: domain,
            typeId: typeId,
            displayName: displayName,
            enabled: enabled,
            priority: priority,
            configJson: configJson,
            schemaVersion: schemaVersion,
            credentialRef: credentialRef,
            syncScope: syncScope,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String instanceId,
            required String domain,
            required String typeId,
            required String displayName,
            Value<bool> enabled = const Value.absent(),
            Value<int> priority = const Value.absent(),
            Value<String> configJson = const Value.absent(),
            Value<int> schemaVersion = const Value.absent(),
            Value<String?> credentialRef = const Value.absent(),
            Value<String> syncScope = const Value.absent(),
            required int updatedAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              GlobalServiceProviderInstancesCompanion.insert(
            instanceId: instanceId,
            domain: domain,
            typeId: typeId,
            displayName: displayName,
            enabled: enabled,
            priority: priority,
            configJson: configJson,
            schemaVersion: schemaVersion,
            credentialRef: credentialRef,
            syncScope: syncScope,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$GlobalServiceProviderInstancesTable,
                        GlobalServiceProviderInstanceRow>(table),
                    BaseReferences<
                        _$GlobalDatabase,
                        $GlobalServiceProviderInstancesTable,
                        GlobalServiceProviderInstanceRow>(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$GlobalServiceProviderInstancesTableProcessedTableManager
    = ProcessedTableManager<
        _$GlobalDatabase,
        $GlobalServiceProviderInstancesTable,
        GlobalServiceProviderInstanceRow,
        $$GlobalServiceProviderInstancesTableFilterComposer,
        $$GlobalServiceProviderInstancesTableOrderingComposer,
        $$GlobalServiceProviderInstancesTableAnnotationComposer,
        $$GlobalServiceProviderInstancesTableCreateCompanionBuilder,
        $$GlobalServiceProviderInstancesTableUpdateCompanionBuilder,
        (
          GlobalServiceProviderInstanceRow,
          BaseReferences<_$GlobalDatabase, $GlobalServiceProviderInstancesTable,
              GlobalServiceProviderInstanceRow>
        ),
        GlobalServiceProviderInstanceRow,
        PrefetchHooks Function()>;
typedef $$GlobalServiceSecretsTableCreateCompanionBuilder
    = GlobalServiceSecretsCompanion Function({
  required String secretRef,
  Value<int> cipherVersion,
  required Uint8List ciphertextBlob,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$GlobalServiceSecretsTableUpdateCompanionBuilder
    = GlobalServiceSecretsCompanion Function({
  Value<String> secretRef,
  Value<int> cipherVersion,
  Value<Uint8List> ciphertextBlob,
  Value<int> updatedAt,
  Value<int> rowid,
});

class $$GlobalServiceSecretsTableFilterComposer
    extends Composer<_$GlobalDatabase, $GlobalServiceSecretsTable> {
  $$GlobalServiceSecretsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get secretRef => $composableBuilder(
      column: $table.secretRef, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get cipherVersion => $composableBuilder(
      column: $table.cipherVersion, builder: (column) => ColumnFilters(column));

  ColumnFilters<Uint8List> get ciphertextBlob => $composableBuilder(
      column: $table.ciphertextBlob,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));
}

class $$GlobalServiceSecretsTableOrderingComposer
    extends Composer<_$GlobalDatabase, $GlobalServiceSecretsTable> {
  $$GlobalServiceSecretsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get secretRef => $composableBuilder(
      column: $table.secretRef, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get cipherVersion => $composableBuilder(
      column: $table.cipherVersion,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<Uint8List> get ciphertextBlob => $composableBuilder(
      column: $table.ciphertextBlob,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));
}

class $$GlobalServiceSecretsTableAnnotationComposer
    extends Composer<_$GlobalDatabase, $GlobalServiceSecretsTable> {
  $$GlobalServiceSecretsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get secretRef =>
      $composableBuilder(column: $table.secretRef, builder: (column) => column);

  GeneratedColumn<int> get cipherVersion => $composableBuilder(
      column: $table.cipherVersion, builder: (column) => column);

  GeneratedColumn<Uint8List> get ciphertextBlob => $composableBuilder(
      column: $table.ciphertextBlob, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$GlobalServiceSecretsTableTableManager extends RootTableManager<
    _$GlobalDatabase,
    $GlobalServiceSecretsTable,
    GlobalServiceSecretRow,
    $$GlobalServiceSecretsTableFilterComposer,
    $$GlobalServiceSecretsTableOrderingComposer,
    $$GlobalServiceSecretsTableAnnotationComposer,
    $$GlobalServiceSecretsTableCreateCompanionBuilder,
    $$GlobalServiceSecretsTableUpdateCompanionBuilder,
    (
      GlobalServiceSecretRow,
      BaseReferences<_$GlobalDatabase, $GlobalServiceSecretsTable,
          GlobalServiceSecretRow>
    ),
    GlobalServiceSecretRow,
    PrefetchHooks Function()> {
  $$GlobalServiceSecretsTableTableManager(
      _$GlobalDatabase db, $GlobalServiceSecretsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$GlobalServiceSecretsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$GlobalServiceSecretsTableOrderingComposer(
                  $db: db, $table: table),
          createComputedFieldComposer: () =>
              $$GlobalServiceSecretsTableAnnotationComposer(
                  $db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> secretRef = const Value.absent(),
            Value<int> cipherVersion = const Value.absent(),
            Value<Uint8List> ciphertextBlob = const Value.absent(),
            Value<int> updatedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              GlobalServiceSecretsCompanion(
            secretRef: secretRef,
            cipherVersion: cipherVersion,
            ciphertextBlob: ciphertextBlob,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String secretRef,
            Value<int> cipherVersion = const Value.absent(),
            required Uint8List ciphertextBlob,
            required int updatedAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              GlobalServiceSecretsCompanion.insert(
            secretRef: secretRef,
            cipherVersion: cipherVersion,
            ciphertextBlob: ciphertextBlob,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$GlobalServiceSecretsTable,
                        GlobalServiceSecretRow>(table),
                    BaseReferences<_$GlobalDatabase, $GlobalServiceSecretsTable,
                        GlobalServiceSecretRow>(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$GlobalServiceSecretsTableProcessedTableManager
    = ProcessedTableManager<
        _$GlobalDatabase,
        $GlobalServiceSecretsTable,
        GlobalServiceSecretRow,
        $$GlobalServiceSecretsTableFilterComposer,
        $$GlobalServiceSecretsTableOrderingComposer,
        $$GlobalServiceSecretsTableAnnotationComposer,
        $$GlobalServiceSecretsTableCreateCompanionBuilder,
        $$GlobalServiceSecretsTableUpdateCompanionBuilder,
        (
          GlobalServiceSecretRow,
          BaseReferences<_$GlobalDatabase, $GlobalServiceSecretsTable,
              GlobalServiceSecretRow>
        ),
        GlobalServiceSecretRow,
        PrefetchHooks Function()>;
typedef $$SharedDownloadsTableCreateCompanionBuilder = SharedDownloadsCompanion
    Function({
  required String id,
  required String downloadKey,
  required String localRelPath,
  required int byteSize,
  required String mimeType,
  Value<String?> sourceConnId,
  required String sourceUri,
  required int createdAt,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$SharedDownloadsTableUpdateCompanionBuilder = SharedDownloadsCompanion
    Function({
  Value<String> id,
  Value<String> downloadKey,
  Value<String> localRelPath,
  Value<int> byteSize,
  Value<String> mimeType,
  Value<String?> sourceConnId,
  Value<String> sourceUri,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int> rowid,
});

final class $$SharedDownloadsTableReferences extends BaseReferences<
    _$GlobalDatabase, $SharedDownloadsTable, SharedDownloadRow> {
  $$SharedDownloadsTableReferences(
      super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$SharedDownloadRefsTable,
      List<SharedDownloadRefRow>> _sharedDownloadRefsRefsTable(
          _$GlobalDatabase db) =>
      MultiTypedResultKey.fromTable(db.sharedDownloadRefs,
          aliasName: 'shared_downloads__id__shared_download_refs__download_id');

  $$SharedDownloadRefsTableProcessedTableManager get sharedDownloadRefsRefs {
    final manager = $$SharedDownloadRefsTableTableManager(
            $_db, $_db.sharedDownloadRefs)
        .filter((f) => f.downloadId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache =
        $_typedResult.readTableOrNull(_sharedDownloadRefsRefsTable($_db));
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: cache));
  }
}

class $$SharedDownloadsTableFilterComposer
    extends Composer<_$GlobalDatabase, $SharedDownloadsTable> {
  $$SharedDownloadsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get downloadKey => $composableBuilder(
      column: $table.downloadKey, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get localRelPath => $composableBuilder(
      column: $table.localRelPath, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get byteSize => $composableBuilder(
      column: $table.byteSize, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get mimeType => $composableBuilder(
      column: $table.mimeType, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get sourceConnId => $composableBuilder(
      column: $table.sourceConnId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get sourceUri => $composableBuilder(
      column: $table.sourceUri, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));

  Expression<bool> sharedDownloadRefsRefs(
      Expression<bool> Function($$SharedDownloadRefsTableFilterComposer f) f) {
    final $$SharedDownloadRefsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.id,
        referencedTable: $db.sharedDownloadRefs,
        getReferencedColumn: (t) => t.downloadId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$SharedDownloadRefsTableFilterComposer(
              $db: $db,
              $table: $db.sharedDownloadRefs,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$SharedDownloadsTableOrderingComposer
    extends Composer<_$GlobalDatabase, $SharedDownloadsTable> {
  $$SharedDownloadsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get downloadKey => $composableBuilder(
      column: $table.downloadKey, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get localRelPath => $composableBuilder(
      column: $table.localRelPath,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get byteSize => $composableBuilder(
      column: $table.byteSize, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get mimeType => $composableBuilder(
      column: $table.mimeType, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get sourceConnId => $composableBuilder(
      column: $table.sourceConnId,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get sourceUri => $composableBuilder(
      column: $table.sourceUri, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));
}

class $$SharedDownloadsTableAnnotationComposer
    extends Composer<_$GlobalDatabase, $SharedDownloadsTable> {
  $$SharedDownloadsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get downloadKey => $composableBuilder(
      column: $table.downloadKey, builder: (column) => column);

  GeneratedColumn<String> get localRelPath => $composableBuilder(
      column: $table.localRelPath, builder: (column) => column);

  GeneratedColumn<int> get byteSize =>
      $composableBuilder(column: $table.byteSize, builder: (column) => column);

  GeneratedColumn<String> get mimeType =>
      $composableBuilder(column: $table.mimeType, builder: (column) => column);

  GeneratedColumn<String> get sourceConnId => $composableBuilder(
      column: $table.sourceConnId, builder: (column) => column);

  GeneratedColumn<String> get sourceUri =>
      $composableBuilder(column: $table.sourceUri, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  Expression<T> sharedDownloadRefsRefs<T extends Object>(
      Expression<T> Function($$SharedDownloadRefsTableAnnotationComposer a) f) {
    final $$SharedDownloadRefsTableAnnotationComposer composer =
        $composerBuilder(
            composer: this,
            getCurrentColumn: (t) => t.id,
            referencedTable: $db.sharedDownloadRefs,
            getReferencedColumn: (t) => t.downloadId,
            builder: (joinBuilder,
                    {$addJoinBuilderToRootComposer,
                    $removeJoinBuilderFromRootComposer}) =>
                $$SharedDownloadRefsTableAnnotationComposer(
                  $db: $db,
                  $table: $db.sharedDownloadRefs,
                  $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                  joinBuilder: joinBuilder,
                  $removeJoinBuilderFromRootComposer:
                      $removeJoinBuilderFromRootComposer,
                ));
    return f(composer);
  }
}

class $$SharedDownloadsTableTableManager extends RootTableManager<
    _$GlobalDatabase,
    $SharedDownloadsTable,
    SharedDownloadRow,
    $$SharedDownloadsTableFilterComposer,
    $$SharedDownloadsTableOrderingComposer,
    $$SharedDownloadsTableAnnotationComposer,
    $$SharedDownloadsTableCreateCompanionBuilder,
    $$SharedDownloadsTableUpdateCompanionBuilder,
    (SharedDownloadRow, $$SharedDownloadsTableReferences),
    SharedDownloadRow,
    PrefetchHooks Function({bool sharedDownloadRefsRefs})> {
  $$SharedDownloadsTableTableManager(
      _$GlobalDatabase db, $SharedDownloadsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SharedDownloadsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SharedDownloadsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SharedDownloadsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String> downloadKey = const Value.absent(),
            Value<String> localRelPath = const Value.absent(),
            Value<int> byteSize = const Value.absent(),
            Value<String> mimeType = const Value.absent(),
            Value<String?> sourceConnId = const Value.absent(),
            Value<String> sourceUri = const Value.absent(),
            Value<int> createdAt = const Value.absent(),
            Value<int> updatedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              SharedDownloadsCompanion(
            id: id,
            downloadKey: downloadKey,
            localRelPath: localRelPath,
            byteSize: byteSize,
            mimeType: mimeType,
            sourceConnId: sourceConnId,
            sourceUri: sourceUri,
            createdAt: createdAt,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String id,
            required String downloadKey,
            required String localRelPath,
            required int byteSize,
            required String mimeType,
            Value<String?> sourceConnId = const Value.absent(),
            required String sourceUri,
            required int createdAt,
            required int updatedAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              SharedDownloadsCompanion.insert(
            id: id,
            downloadKey: downloadKey,
            localRelPath: localRelPath,
            byteSize: byteSize,
            mimeType: mimeType,
            sourceConnId: sourceConnId,
            sourceUri: sourceUri,
            createdAt: createdAt,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$SharedDownloadsTable, SharedDownloadRow>(
                        table),
                    $$SharedDownloadsTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: ({sharedDownloadRefsRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [
                if (sharedDownloadRefsRefs) db.sharedDownloadRefs
              ],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (sharedDownloadRefsRefs)
                    await $_getPrefetchedDataByColumns<
                            SharedDownloadRow,
                            $SharedDownloadsTable,
                            SharedDownloadRefRow,
                            $SharedDownloadRefsTable>(
                        currentTable: table,
                        referencedTable: $$SharedDownloadsTableReferences
                            ._sharedDownloadRefsRefsTable(db),
                        managerFromTypedResult: (p0) =>
                            $$SharedDownloadsTableReferences(db, table, p0)
                                .sharedDownloadRefsRefs,
                        currentColumn: 'id',
                        referencedColumn: 'download_id',
                        typedResults: items)
                ];
              },
            );
          },
        ));
}

typedef $$SharedDownloadsTableProcessedTableManager = ProcessedTableManager<
    _$GlobalDatabase,
    $SharedDownloadsTable,
    SharedDownloadRow,
    $$SharedDownloadsTableFilterComposer,
    $$SharedDownloadsTableOrderingComposer,
    $$SharedDownloadsTableAnnotationComposer,
    $$SharedDownloadsTableCreateCompanionBuilder,
    $$SharedDownloadsTableUpdateCompanionBuilder,
    (SharedDownloadRow, $$SharedDownloadsTableReferences),
    SharedDownloadRow,
    PrefetchHooks Function({bool sharedDownloadRefsRefs})>;
typedef $$SharedDownloadRefsTableCreateCompanionBuilder
    = SharedDownloadRefsCompanion Function({
  required String downloadId,
  required String libraryId,
  required String ownerId,
  required int createdAt,
  Value<int> rowid,
});
typedef $$SharedDownloadRefsTableUpdateCompanionBuilder
    = SharedDownloadRefsCompanion Function({
  Value<String> downloadId,
  Value<String> libraryId,
  Value<String> ownerId,
  Value<int> createdAt,
  Value<int> rowid,
});

final class $$SharedDownloadRefsTableReferences extends BaseReferences<
    _$GlobalDatabase, $SharedDownloadRefsTable, SharedDownloadRefRow> {
  $$SharedDownloadRefsTableReferences(
      super.$_db, super.$_table, super.$_typedResult);

  static $SharedDownloadsTable _downloadIdTable(_$GlobalDatabase db) => db
      .sharedDownloads
      .createAlias('shared_download_refs__download_id__shared_downloads__id');

  $$SharedDownloadsTableProcessedTableManager get downloadId {
    final $_column = $_itemColumn<String>('download_id')!;

    final manager =
        $$SharedDownloadsTableTableManager($_db, $_db.sharedDownloads)
            .filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_downloadIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: [item]));
  }
}

class $$SharedDownloadRefsTableFilterComposer
    extends Composer<_$GlobalDatabase, $SharedDownloadRefsTable> {
  $$SharedDownloadRefsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get libraryId => $composableBuilder(
      column: $table.libraryId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get ownerId => $composableBuilder(
      column: $table.ownerId, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnFilters(column));

  $$SharedDownloadsTableFilterComposer get downloadId {
    final $$SharedDownloadsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.downloadId,
        referencedTable: $db.sharedDownloads,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$SharedDownloadsTableFilterComposer(
              $db: $db,
              $table: $db.sharedDownloads,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$SharedDownloadRefsTableOrderingComposer
    extends Composer<_$GlobalDatabase, $SharedDownloadRefsTable> {
  $$SharedDownloadRefsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get libraryId => $composableBuilder(
      column: $table.libraryId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get ownerId => $composableBuilder(
      column: $table.ownerId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnOrderings(column));

  $$SharedDownloadsTableOrderingComposer get downloadId {
    final $$SharedDownloadsTableOrderingComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.downloadId,
        referencedTable: $db.sharedDownloads,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$SharedDownloadsTableOrderingComposer(
              $db: $db,
              $table: $db.sharedDownloads,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$SharedDownloadRefsTableAnnotationComposer
    extends Composer<_$GlobalDatabase, $SharedDownloadRefsTable> {
  $$SharedDownloadRefsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get libraryId =>
      $composableBuilder(column: $table.libraryId, builder: (column) => column);

  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$SharedDownloadsTableAnnotationComposer get downloadId {
    final $$SharedDownloadsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.downloadId,
        referencedTable: $db.sharedDownloads,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$SharedDownloadsTableAnnotationComposer(
              $db: $db,
              $table: $db.sharedDownloads,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$SharedDownloadRefsTableTableManager extends RootTableManager<
    _$GlobalDatabase,
    $SharedDownloadRefsTable,
    SharedDownloadRefRow,
    $$SharedDownloadRefsTableFilterComposer,
    $$SharedDownloadRefsTableOrderingComposer,
    $$SharedDownloadRefsTableAnnotationComposer,
    $$SharedDownloadRefsTableCreateCompanionBuilder,
    $$SharedDownloadRefsTableUpdateCompanionBuilder,
    (SharedDownloadRefRow, $$SharedDownloadRefsTableReferences),
    SharedDownloadRefRow,
    PrefetchHooks Function({bool downloadId})> {
  $$SharedDownloadRefsTableTableManager(
      _$GlobalDatabase db, $SharedDownloadRefsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SharedDownloadRefsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SharedDownloadRefsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SharedDownloadRefsTableAnnotationComposer(
                  $db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> downloadId = const Value.absent(),
            Value<String> libraryId = const Value.absent(),
            Value<String> ownerId = const Value.absent(),
            Value<int> createdAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              SharedDownloadRefsCompanion(
            downloadId: downloadId,
            libraryId: libraryId,
            ownerId: ownerId,
            createdAt: createdAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String downloadId,
            required String libraryId,
            required String ownerId,
            required int createdAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              SharedDownloadRefsCompanion.insert(
            downloadId: downloadId,
            libraryId: libraryId,
            ownerId: ownerId,
            createdAt: createdAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$SharedDownloadRefsTable, SharedDownloadRefRow>(
                        table),
                    $$SharedDownloadRefsTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: ({downloadId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins: <
                  T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic>>(state) {
                if (downloadId) {
                  state = state.withJoin(
                    currentTable: table,
                    currentColumn: table.downloadId,
                    referencedTable: $$SharedDownloadRefsTableReferences
                        ._downloadIdTable(db),
                    referencedColumn: $$SharedDownloadRefsTableReferences
                        ._downloadIdTable(db)
                        .id,
                  ) as T;
                }

                return state;
              },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ));
}

typedef $$SharedDownloadRefsTableProcessedTableManager = ProcessedTableManager<
    _$GlobalDatabase,
    $SharedDownloadRefsTable,
    SharedDownloadRefRow,
    $$SharedDownloadRefsTableFilterComposer,
    $$SharedDownloadRefsTableOrderingComposer,
    $$SharedDownloadRefsTableAnnotationComposer,
    $$SharedDownloadRefsTableCreateCompanionBuilder,
    $$SharedDownloadRefsTableUpdateCompanionBuilder,
    (SharedDownloadRefRow, $$SharedDownloadRefsTableReferences),
    SharedDownloadRefRow,
    PrefetchHooks Function({bool downloadId})>;

class $GlobalDatabaseManager {
  final _$GlobalDatabase _db;
  $GlobalDatabaseManager(this._db);
  $$GlobalAppSettingsTableTableManager get globalAppSettings =>
      $$GlobalAppSettingsTableTableManager(_db, _db.globalAppSettings);
  $$LanguageLevelMirrorsTableTableManager get languageLevelMirrors =>
      $$LanguageLevelMirrorsTableTableManager(_db, _db.languageLevelMirrors);
  $$GlobalRemoteConnectionsTableTableManager get globalRemoteConnections =>
      $$GlobalRemoteConnectionsTableTableManager(
          _db, _db.globalRemoteConnections);
  $$GlobalServiceProviderInstancesTableTableManager
      get globalServiceProviderInstances =>
          $$GlobalServiceProviderInstancesTableTableManager(
              _db, _db.globalServiceProviderInstances);
  $$GlobalServiceSecretsTableTableManager get globalServiceSecrets =>
      $$GlobalServiceSecretsTableTableManager(_db, _db.globalServiceSecrets);
  $$SharedDownloadsTableTableManager get sharedDownloads =>
      $$SharedDownloadsTableTableManager(_db, _db.sharedDownloads);
  $$SharedDownloadRefsTableTableManager get sharedDownloadRefs =>
      $$SharedDownloadRefsTableTableManager(_db, _db.sharedDownloadRefs);
}
