// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'echo_database.dart';

// ignore_for_file: type=lint
class $RemoteConnectionsTable extends RemoteConnections
    with TableInfo<$RemoteConnectionsTable, RemoteConnection> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RemoteConnectionsTable(this.attachedDatabase, [this._alias]);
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
  VerificationContext validateIntegrity(Insertable<RemoteConnection> instance,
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
  RemoteConnection map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return RemoteConnection(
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
  $RemoteConnectionsTable createAlias(String alias) {
    return $RemoteConnectionsTable(attachedDatabase, alias);
  }
}

class RemoteConnection extends DataClass
    implements Insertable<RemoteConnection> {
  final String id;
  final String protocol;
  final String name;
  final String endpointUrl;
  final Uint8List? authEncrypted;
  final String? lastBrowseDir;
  final int updatedAt;
  const RemoteConnection(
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

  RemoteConnectionsCompanion toCompanion(bool nullToAbsent) {
    return RemoteConnectionsCompanion(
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

  factory RemoteConnection.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return RemoteConnection(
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

  RemoteConnection copyWith(
          {String? id,
          String? protocol,
          String? name,
          String? endpointUrl,
          Value<Uint8List?> authEncrypted = const Value.absent(),
          Value<String?> lastBrowseDir = const Value.absent(),
          int? updatedAt}) =>
      RemoteConnection(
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
  RemoteConnection copyWithCompanion(RemoteConnectionsCompanion data) {
    return RemoteConnection(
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
    return (StringBuffer('RemoteConnection(')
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
      (other is RemoteConnection &&
          other.id == this.id &&
          other.protocol == this.protocol &&
          other.name == this.name &&
          other.endpointUrl == this.endpointUrl &&
          $driftBlobEquality.equals(other.authEncrypted, this.authEncrypted) &&
          other.lastBrowseDir == this.lastBrowseDir &&
          other.updatedAt == this.updatedAt);
}

class RemoteConnectionsCompanion extends UpdateCompanion<RemoteConnection> {
  final Value<String> id;
  final Value<String> protocol;
  final Value<String> name;
  final Value<String> endpointUrl;
  final Value<Uint8List?> authEncrypted;
  final Value<String?> lastBrowseDir;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const RemoteConnectionsCompanion({
    this.id = const Value.absent(),
    this.protocol = const Value.absent(),
    this.name = const Value.absent(),
    this.endpointUrl = const Value.absent(),
    this.authEncrypted = const Value.absent(),
    this.lastBrowseDir = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  RemoteConnectionsCompanion.insert({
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
  static Insertable<RemoteConnection> custom({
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

  RemoteConnectionsCompanion copyWith(
      {Value<String>? id,
      Value<String>? protocol,
      Value<String>? name,
      Value<String>? endpointUrl,
      Value<Uint8List?>? authEncrypted,
      Value<String?>? lastBrowseDir,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return RemoteConnectionsCompanion(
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
    return (StringBuffer('RemoteConnectionsCompanion(')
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

class $MediaContainersTable extends MediaContainers
    with TableInfo<$MediaContainersTable, MediaContainer> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MediaContainersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
      'id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
      'kind', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
      'title', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: true,
      defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'));
  static const VerificationMeta _coverBlobHashMeta =
      const VerificationMeta('coverBlobHash');
  @override
  late final GeneratedColumn<String> coverBlobHash = GeneratedColumn<String>(
      'cover_blob_hash', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _rssConnIdMeta =
      const VerificationMeta('rssConnId');
  @override
  late final GeneratedColumn<String> rssConnId = GeneratedColumn<String>(
      'rss_conn_id', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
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
  List<GeneratedColumn> get $columns =>
      [id, kind, title, coverBlobHash, rssConnId, createdAt, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'media_containers';
  @override
  VerificationContext validateIntegrity(Insertable<MediaContainer> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
          _kindMeta, kind.isAcceptableOrUnknown(data['kind']!, _kindMeta));
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
          _titleMeta, title.isAcceptableOrUnknown(data['title']!, _titleMeta));
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('cover_blob_hash')) {
      context.handle(
          _coverBlobHashMeta,
          coverBlobHash.isAcceptableOrUnknown(
              data['cover_blob_hash']!, _coverBlobHashMeta));
    }
    if (data.containsKey('rss_conn_id')) {
      context.handle(
          _rssConnIdMeta,
          rssConnId.isAcceptableOrUnknown(
              data['rss_conn_id']!, _rssConnIdMeta));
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
  MediaContainer map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MediaContainer(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      kind: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}kind'])!,
      title: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}title'])!,
      coverBlobHash: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}cover_blob_hash']),
      rssConnId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}rss_conn_id']),
      createdAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}created_at'])!,
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}updated_at'])!,
    );
  }

  @override
  $MediaContainersTable createAlias(String alias) {
    return $MediaContainersTable(attachedDatabase, alias);
  }
}

class MediaContainer extends DataClass implements Insertable<MediaContainer> {
  final String id;
  final String kind;
  final String title;
  final String? coverBlobHash;
  final String? rssConnId;
  final int createdAt;
  final int updatedAt;
  const MediaContainer(
      {required this.id,
      required this.kind,
      required this.title,
      this.coverBlobHash,
      this.rssConnId,
      required this.createdAt,
      required this.updatedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['kind'] = Variable<String>(kind);
    map['title'] = Variable<String>(title);
    if (!nullToAbsent || coverBlobHash != null) {
      map['cover_blob_hash'] = Variable<String>(coverBlobHash);
    }
    if (!nullToAbsent || rssConnId != null) {
      map['rss_conn_id'] = Variable<String>(rssConnId);
    }
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  MediaContainersCompanion toCompanion(bool nullToAbsent) {
    return MediaContainersCompanion(
      id: Value(id),
      kind: Value(kind),
      title: Value(title),
      coverBlobHash: coverBlobHash == null && nullToAbsent
          ? const Value.absent()
          : Value(coverBlobHash),
      rssConnId: rssConnId == null && nullToAbsent
          ? const Value.absent()
          : Value(rssConnId),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory MediaContainer.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MediaContainer(
      id: serializer.fromJson<String>(json['id']),
      kind: serializer.fromJson<String>(json['kind']),
      title: serializer.fromJson<String>(json['title']),
      coverBlobHash: serializer.fromJson<String?>(json['coverBlobHash']),
      rssConnId: serializer.fromJson<String?>(json['rssConnId']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'kind': serializer.toJson<String>(kind),
      'title': serializer.toJson<String>(title),
      'coverBlobHash': serializer.toJson<String?>(coverBlobHash),
      'rssConnId': serializer.toJson<String?>(rssConnId),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  MediaContainer copyWith(
          {String? id,
          String? kind,
          String? title,
          Value<String?> coverBlobHash = const Value.absent(),
          Value<String?> rssConnId = const Value.absent(),
          int? createdAt,
          int? updatedAt}) =>
      MediaContainer(
        id: id ?? this.id,
        kind: kind ?? this.kind,
        title: title ?? this.title,
        coverBlobHash:
            coverBlobHash.present ? coverBlobHash.value : this.coverBlobHash,
        rssConnId: rssConnId.present ? rssConnId.value : this.rssConnId,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  MediaContainer copyWithCompanion(MediaContainersCompanion data) {
    return MediaContainer(
      id: data.id.present ? data.id.value : this.id,
      kind: data.kind.present ? data.kind.value : this.kind,
      title: data.title.present ? data.title.value : this.title,
      coverBlobHash: data.coverBlobHash.present
          ? data.coverBlobHash.value
          : this.coverBlobHash,
      rssConnId: data.rssConnId.present ? data.rssConnId.value : this.rssConnId,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MediaContainer(')
          ..write('id: $id, ')
          ..write('kind: $kind, ')
          ..write('title: $title, ')
          ..write('coverBlobHash: $coverBlobHash, ')
          ..write('rssConnId: $rssConnId, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      id, kind, title, coverBlobHash, rssConnId, createdAt, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MediaContainer &&
          other.id == this.id &&
          other.kind == this.kind &&
          other.title == this.title &&
          other.coverBlobHash == this.coverBlobHash &&
          other.rssConnId == this.rssConnId &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class MediaContainersCompanion extends UpdateCompanion<MediaContainer> {
  final Value<String> id;
  final Value<String> kind;
  final Value<String> title;
  final Value<String?> coverBlobHash;
  final Value<String?> rssConnId;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const MediaContainersCompanion({
    this.id = const Value.absent(),
    this.kind = const Value.absent(),
    this.title = const Value.absent(),
    this.coverBlobHash = const Value.absent(),
    this.rssConnId = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MediaContainersCompanion.insert({
    required String id,
    required String kind,
    required String title,
    this.coverBlobHash = const Value.absent(),
    this.rssConnId = const Value.absent(),
    required int createdAt,
    required int updatedAt,
    this.rowid = const Value.absent(),
  })  : id = Value(id),
        kind = Value(kind),
        title = Value(title),
        createdAt = Value(createdAt),
        updatedAt = Value(updatedAt);
  static Insertable<MediaContainer> custom({
    Expression<String>? id,
    Expression<String>? kind,
    Expression<String>? title,
    Expression<String>? coverBlobHash,
    Expression<String>? rssConnId,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (kind != null) 'kind': kind,
      if (title != null) 'title': title,
      if (coverBlobHash != null) 'cover_blob_hash': coverBlobHash,
      if (rssConnId != null) 'rss_conn_id': rssConnId,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MediaContainersCompanion copyWith(
      {Value<String>? id,
      Value<String>? kind,
      Value<String>? title,
      Value<String?>? coverBlobHash,
      Value<String?>? rssConnId,
      Value<int>? createdAt,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return MediaContainersCompanion(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      title: title ?? this.title,
      coverBlobHash: coverBlobHash ?? this.coverBlobHash,
      rssConnId: rssConnId ?? this.rssConnId,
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
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (coverBlobHash.present) {
      map['cover_blob_hash'] = Variable<String>(coverBlobHash.value);
    }
    if (rssConnId.present) {
      map['rss_conn_id'] = Variable<String>(rssConnId.value);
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
    return (StringBuffer('MediaContainersCompanion(')
          ..write('id: $id, ')
          ..write('kind: $kind, ')
          ..write('title: $title, ')
          ..write('coverBlobHash: $coverBlobHash, ')
          ..write('rssConnId: $rssConnId, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $MediaItemsTable extends MediaItems
    with TableInfo<$MediaItemsTable, MediaItem> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MediaItemsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
      'id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _mediaTypeMeta =
      const VerificationMeta('mediaType');
  @override
  late final GeneratedColumn<String> mediaType = GeneratedColumn<String>(
      'media_type', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
      'title', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _containerIdMeta =
      const VerificationMeta('containerId');
  @override
  late final GeneratedColumn<String> containerId = GeneratedColumn<String>(
      'container_id', aliasedName, true,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'REFERENCES media_containers (id) ON DELETE SET NULL'));
  static const VerificationMeta _episodeOrderMeta =
      const VerificationMeta('episodeOrder');
  @override
  late final GeneratedColumn<int> episodeOrder = GeneratedColumn<int>(
      'episode_order', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _sourceSchemeMeta =
      const VerificationMeta('sourceScheme');
  @override
  late final GeneratedColumn<String> sourceScheme = GeneratedColumn<String>(
      'source_scheme', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _sourceUriMeta =
      const VerificationMeta('sourceUri');
  @override
  late final GeneratedColumn<String> sourceUri = GeneratedColumn<String>(
      'source_uri', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _sourceConnIdMeta =
      const VerificationMeta('sourceConnId');
  @override
  late final GeneratedColumn<String> sourceConnId = GeneratedColumn<String>(
      'source_conn_id', aliasedName, true,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'REFERENCES remote_connections (id) ON DELETE SET NULL'));
  static const VerificationMeta _hostDeviceIdMeta =
      const VerificationMeta('hostDeviceId');
  @override
  late final GeneratedColumn<String> hostDeviceId = GeneratedColumn<String>(
      'host_device_id', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _contentFingerprintMeta =
      const VerificationMeta('contentFingerprint');
  @override
  late final GeneratedColumn<String> contentFingerprint =
      GeneratedColumn<String>('content_fingerprint', aliasedName, true,
          type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _durationMsMeta =
      const VerificationMeta('durationMs');
  @override
  late final GeneratedColumn<int> durationMs = GeneratedColumn<int>(
      'duration_ms', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _lastPositionMsMeta =
      const VerificationMeta('lastPositionMs');
  @override
  late final GeneratedColumn<int> lastPositionMs = GeneratedColumn<int>(
      'last_position_ms', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _coverBlobHashMeta =
      const VerificationMeta('coverBlobHash');
  @override
  late final GeneratedColumn<String> coverBlobHash = GeneratedColumn<String>(
      'cover_blob_hash', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _isDeletedMeta =
      const VerificationMeta('isDeleted');
  @override
  late final GeneratedColumn<bool> isDeleted = GeneratedColumn<bool>(
      'is_deleted', aliasedName, false,
      type: DriftSqlType.bool,
      requiredDuringInsert: false,
      defaultConstraints:
          GeneratedColumn.constraintIsAlways('CHECK ("is_deleted" IN (0, 1))'),
      defaultValue: const Constant(false));
  static const VerificationMeta _updatedAtMeta =
      const VerificationMeta('updatedAt');
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
      'updated_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [
        id,
        mediaType,
        title,
        containerId,
        episodeOrder,
        sourceScheme,
        sourceUri,
        sourceConnId,
        hostDeviceId,
        contentFingerprint,
        durationMs,
        lastPositionMs,
        coverBlobHash,
        isDeleted,
        updatedAt
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'media_items';
  @override
  VerificationContext validateIntegrity(Insertable<MediaItem> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('media_type')) {
      context.handle(_mediaTypeMeta,
          mediaType.isAcceptableOrUnknown(data['media_type']!, _mediaTypeMeta));
    } else if (isInserting) {
      context.missing(_mediaTypeMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
          _titleMeta, title.isAcceptableOrUnknown(data['title']!, _titleMeta));
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('container_id')) {
      context.handle(
          _containerIdMeta,
          containerId.isAcceptableOrUnknown(
              data['container_id']!, _containerIdMeta));
    }
    if (data.containsKey('episode_order')) {
      context.handle(
          _episodeOrderMeta,
          episodeOrder.isAcceptableOrUnknown(
              data['episode_order']!, _episodeOrderMeta));
    }
    if (data.containsKey('source_scheme')) {
      context.handle(
          _sourceSchemeMeta,
          sourceScheme.isAcceptableOrUnknown(
              data['source_scheme']!, _sourceSchemeMeta));
    } else if (isInserting) {
      context.missing(_sourceSchemeMeta);
    }
    if (data.containsKey('source_uri')) {
      context.handle(_sourceUriMeta,
          sourceUri.isAcceptableOrUnknown(data['source_uri']!, _sourceUriMeta));
    } else if (isInserting) {
      context.missing(_sourceUriMeta);
    }
    if (data.containsKey('source_conn_id')) {
      context.handle(
          _sourceConnIdMeta,
          sourceConnId.isAcceptableOrUnknown(
              data['source_conn_id']!, _sourceConnIdMeta));
    }
    if (data.containsKey('host_device_id')) {
      context.handle(
          _hostDeviceIdMeta,
          hostDeviceId.isAcceptableOrUnknown(
              data['host_device_id']!, _hostDeviceIdMeta));
    }
    if (data.containsKey('content_fingerprint')) {
      context.handle(
          _contentFingerprintMeta,
          contentFingerprint.isAcceptableOrUnknown(
              data['content_fingerprint']!, _contentFingerprintMeta));
    }
    if (data.containsKey('duration_ms')) {
      context.handle(
          _durationMsMeta,
          durationMs.isAcceptableOrUnknown(
              data['duration_ms']!, _durationMsMeta));
    }
    if (data.containsKey('last_position_ms')) {
      context.handle(
          _lastPositionMsMeta,
          lastPositionMs.isAcceptableOrUnknown(
              data['last_position_ms']!, _lastPositionMsMeta));
    }
    if (data.containsKey('cover_blob_hash')) {
      context.handle(
          _coverBlobHashMeta,
          coverBlobHash.isAcceptableOrUnknown(
              data['cover_blob_hash']!, _coverBlobHashMeta));
    }
    if (data.containsKey('is_deleted')) {
      context.handle(_isDeletedMeta,
          isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta));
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
  MediaItem map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MediaItem(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      mediaType: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}media_type'])!,
      title: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}title'])!,
      containerId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}container_id']),
      episodeOrder: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}episode_order'])!,
      sourceScheme: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}source_scheme'])!,
      sourceUri: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}source_uri'])!,
      sourceConnId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}source_conn_id']),
      hostDeviceId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}host_device_id']),
      contentFingerprint: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}content_fingerprint']),
      durationMs: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}duration_ms'])!,
      lastPositionMs: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}last_position_ms'])!,
      coverBlobHash: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}cover_blob_hash']),
      isDeleted: attachedDatabase.typeMapping
          .read(DriftSqlType.bool, data['${effectivePrefix}is_deleted'])!,
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}updated_at'])!,
    );
  }

  @override
  $MediaItemsTable createAlias(String alias) {
    return $MediaItemsTable(attachedDatabase, alias);
  }
}

class MediaItem extends DataClass implements Insertable<MediaItem> {
  final String id;
  final String mediaType;
  final String title;
  final String? containerId;
  final int episodeOrder;
  final String sourceScheme;
  final String sourceUri;
  final String? sourceConnId;
  final String? hostDeviceId;
  final String? contentFingerprint;
  final int durationMs;
  final int lastPositionMs;
  final String? coverBlobHash;
  final bool isDeleted;
  final int updatedAt;
  const MediaItem(
      {required this.id,
      required this.mediaType,
      required this.title,
      this.containerId,
      required this.episodeOrder,
      required this.sourceScheme,
      required this.sourceUri,
      this.sourceConnId,
      this.hostDeviceId,
      this.contentFingerprint,
      required this.durationMs,
      required this.lastPositionMs,
      this.coverBlobHash,
      required this.isDeleted,
      required this.updatedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['media_type'] = Variable<String>(mediaType);
    map['title'] = Variable<String>(title);
    if (!nullToAbsent || containerId != null) {
      map['container_id'] = Variable<String>(containerId);
    }
    map['episode_order'] = Variable<int>(episodeOrder);
    map['source_scheme'] = Variable<String>(sourceScheme);
    map['source_uri'] = Variable<String>(sourceUri);
    if (!nullToAbsent || sourceConnId != null) {
      map['source_conn_id'] = Variable<String>(sourceConnId);
    }
    if (!nullToAbsent || hostDeviceId != null) {
      map['host_device_id'] = Variable<String>(hostDeviceId);
    }
    if (!nullToAbsent || contentFingerprint != null) {
      map['content_fingerprint'] = Variable<String>(contentFingerprint);
    }
    map['duration_ms'] = Variable<int>(durationMs);
    map['last_position_ms'] = Variable<int>(lastPositionMs);
    if (!nullToAbsent || coverBlobHash != null) {
      map['cover_blob_hash'] = Variable<String>(coverBlobHash);
    }
    map['is_deleted'] = Variable<bool>(isDeleted);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  MediaItemsCompanion toCompanion(bool nullToAbsent) {
    return MediaItemsCompanion(
      id: Value(id),
      mediaType: Value(mediaType),
      title: Value(title),
      containerId: containerId == null && nullToAbsent
          ? const Value.absent()
          : Value(containerId),
      episodeOrder: Value(episodeOrder),
      sourceScheme: Value(sourceScheme),
      sourceUri: Value(sourceUri),
      sourceConnId: sourceConnId == null && nullToAbsent
          ? const Value.absent()
          : Value(sourceConnId),
      hostDeviceId: hostDeviceId == null && nullToAbsent
          ? const Value.absent()
          : Value(hostDeviceId),
      contentFingerprint: contentFingerprint == null && nullToAbsent
          ? const Value.absent()
          : Value(contentFingerprint),
      durationMs: Value(durationMs),
      lastPositionMs: Value(lastPositionMs),
      coverBlobHash: coverBlobHash == null && nullToAbsent
          ? const Value.absent()
          : Value(coverBlobHash),
      isDeleted: Value(isDeleted),
      updatedAt: Value(updatedAt),
    );
  }

  factory MediaItem.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MediaItem(
      id: serializer.fromJson<String>(json['id']),
      mediaType: serializer.fromJson<String>(json['mediaType']),
      title: serializer.fromJson<String>(json['title']),
      containerId: serializer.fromJson<String?>(json['containerId']),
      episodeOrder: serializer.fromJson<int>(json['episodeOrder']),
      sourceScheme: serializer.fromJson<String>(json['sourceScheme']),
      sourceUri: serializer.fromJson<String>(json['sourceUri']),
      sourceConnId: serializer.fromJson<String?>(json['sourceConnId']),
      hostDeviceId: serializer.fromJson<String?>(json['hostDeviceId']),
      contentFingerprint:
          serializer.fromJson<String?>(json['contentFingerprint']),
      durationMs: serializer.fromJson<int>(json['durationMs']),
      lastPositionMs: serializer.fromJson<int>(json['lastPositionMs']),
      coverBlobHash: serializer.fromJson<String?>(json['coverBlobHash']),
      isDeleted: serializer.fromJson<bool>(json['isDeleted']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'mediaType': serializer.toJson<String>(mediaType),
      'title': serializer.toJson<String>(title),
      'containerId': serializer.toJson<String?>(containerId),
      'episodeOrder': serializer.toJson<int>(episodeOrder),
      'sourceScheme': serializer.toJson<String>(sourceScheme),
      'sourceUri': serializer.toJson<String>(sourceUri),
      'sourceConnId': serializer.toJson<String?>(sourceConnId),
      'hostDeviceId': serializer.toJson<String?>(hostDeviceId),
      'contentFingerprint': serializer.toJson<String?>(contentFingerprint),
      'durationMs': serializer.toJson<int>(durationMs),
      'lastPositionMs': serializer.toJson<int>(lastPositionMs),
      'coverBlobHash': serializer.toJson<String?>(coverBlobHash),
      'isDeleted': serializer.toJson<bool>(isDeleted),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  MediaItem copyWith(
          {String? id,
          String? mediaType,
          String? title,
          Value<String?> containerId = const Value.absent(),
          int? episodeOrder,
          String? sourceScheme,
          String? sourceUri,
          Value<String?> sourceConnId = const Value.absent(),
          Value<String?> hostDeviceId = const Value.absent(),
          Value<String?> contentFingerprint = const Value.absent(),
          int? durationMs,
          int? lastPositionMs,
          Value<String?> coverBlobHash = const Value.absent(),
          bool? isDeleted,
          int? updatedAt}) =>
      MediaItem(
        id: id ?? this.id,
        mediaType: mediaType ?? this.mediaType,
        title: title ?? this.title,
        containerId: containerId.present ? containerId.value : this.containerId,
        episodeOrder: episodeOrder ?? this.episodeOrder,
        sourceScheme: sourceScheme ?? this.sourceScheme,
        sourceUri: sourceUri ?? this.sourceUri,
        sourceConnId:
            sourceConnId.present ? sourceConnId.value : this.sourceConnId,
        hostDeviceId:
            hostDeviceId.present ? hostDeviceId.value : this.hostDeviceId,
        contentFingerprint: contentFingerprint.present
            ? contentFingerprint.value
            : this.contentFingerprint,
        durationMs: durationMs ?? this.durationMs,
        lastPositionMs: lastPositionMs ?? this.lastPositionMs,
        coverBlobHash:
            coverBlobHash.present ? coverBlobHash.value : this.coverBlobHash,
        isDeleted: isDeleted ?? this.isDeleted,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  MediaItem copyWithCompanion(MediaItemsCompanion data) {
    return MediaItem(
      id: data.id.present ? data.id.value : this.id,
      mediaType: data.mediaType.present ? data.mediaType.value : this.mediaType,
      title: data.title.present ? data.title.value : this.title,
      containerId:
          data.containerId.present ? data.containerId.value : this.containerId,
      episodeOrder: data.episodeOrder.present
          ? data.episodeOrder.value
          : this.episodeOrder,
      sourceScheme: data.sourceScheme.present
          ? data.sourceScheme.value
          : this.sourceScheme,
      sourceUri: data.sourceUri.present ? data.sourceUri.value : this.sourceUri,
      sourceConnId: data.sourceConnId.present
          ? data.sourceConnId.value
          : this.sourceConnId,
      hostDeviceId: data.hostDeviceId.present
          ? data.hostDeviceId.value
          : this.hostDeviceId,
      contentFingerprint: data.contentFingerprint.present
          ? data.contentFingerprint.value
          : this.contentFingerprint,
      durationMs:
          data.durationMs.present ? data.durationMs.value : this.durationMs,
      lastPositionMs: data.lastPositionMs.present
          ? data.lastPositionMs.value
          : this.lastPositionMs,
      coverBlobHash: data.coverBlobHash.present
          ? data.coverBlobHash.value
          : this.coverBlobHash,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MediaItem(')
          ..write('id: $id, ')
          ..write('mediaType: $mediaType, ')
          ..write('title: $title, ')
          ..write('containerId: $containerId, ')
          ..write('episodeOrder: $episodeOrder, ')
          ..write('sourceScheme: $sourceScheme, ')
          ..write('sourceUri: $sourceUri, ')
          ..write('sourceConnId: $sourceConnId, ')
          ..write('hostDeviceId: $hostDeviceId, ')
          ..write('contentFingerprint: $contentFingerprint, ')
          ..write('durationMs: $durationMs, ')
          ..write('lastPositionMs: $lastPositionMs, ')
          ..write('coverBlobHash: $coverBlobHash, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      id,
      mediaType,
      title,
      containerId,
      episodeOrder,
      sourceScheme,
      sourceUri,
      sourceConnId,
      hostDeviceId,
      contentFingerprint,
      durationMs,
      lastPositionMs,
      coverBlobHash,
      isDeleted,
      updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MediaItem &&
          other.id == this.id &&
          other.mediaType == this.mediaType &&
          other.title == this.title &&
          other.containerId == this.containerId &&
          other.episodeOrder == this.episodeOrder &&
          other.sourceScheme == this.sourceScheme &&
          other.sourceUri == this.sourceUri &&
          other.sourceConnId == this.sourceConnId &&
          other.hostDeviceId == this.hostDeviceId &&
          other.contentFingerprint == this.contentFingerprint &&
          other.durationMs == this.durationMs &&
          other.lastPositionMs == this.lastPositionMs &&
          other.coverBlobHash == this.coverBlobHash &&
          other.isDeleted == this.isDeleted &&
          other.updatedAt == this.updatedAt);
}

class MediaItemsCompanion extends UpdateCompanion<MediaItem> {
  final Value<String> id;
  final Value<String> mediaType;
  final Value<String> title;
  final Value<String?> containerId;
  final Value<int> episodeOrder;
  final Value<String> sourceScheme;
  final Value<String> sourceUri;
  final Value<String?> sourceConnId;
  final Value<String?> hostDeviceId;
  final Value<String?> contentFingerprint;
  final Value<int> durationMs;
  final Value<int> lastPositionMs;
  final Value<String?> coverBlobHash;
  final Value<bool> isDeleted;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const MediaItemsCompanion({
    this.id = const Value.absent(),
    this.mediaType = const Value.absent(),
    this.title = const Value.absent(),
    this.containerId = const Value.absent(),
    this.episodeOrder = const Value.absent(),
    this.sourceScheme = const Value.absent(),
    this.sourceUri = const Value.absent(),
    this.sourceConnId = const Value.absent(),
    this.hostDeviceId = const Value.absent(),
    this.contentFingerprint = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.lastPositionMs = const Value.absent(),
    this.coverBlobHash = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MediaItemsCompanion.insert({
    required String id,
    required String mediaType,
    required String title,
    this.containerId = const Value.absent(),
    this.episodeOrder = const Value.absent(),
    required String sourceScheme,
    required String sourceUri,
    this.sourceConnId = const Value.absent(),
    this.hostDeviceId = const Value.absent(),
    this.contentFingerprint = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.lastPositionMs = const Value.absent(),
    this.coverBlobHash = const Value.absent(),
    this.isDeleted = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  })  : id = Value(id),
        mediaType = Value(mediaType),
        title = Value(title),
        sourceScheme = Value(sourceScheme),
        sourceUri = Value(sourceUri),
        updatedAt = Value(updatedAt);
  static Insertable<MediaItem> custom({
    Expression<String>? id,
    Expression<String>? mediaType,
    Expression<String>? title,
    Expression<String>? containerId,
    Expression<int>? episodeOrder,
    Expression<String>? sourceScheme,
    Expression<String>? sourceUri,
    Expression<String>? sourceConnId,
    Expression<String>? hostDeviceId,
    Expression<String>? contentFingerprint,
    Expression<int>? durationMs,
    Expression<int>? lastPositionMs,
    Expression<String>? coverBlobHash,
    Expression<bool>? isDeleted,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (mediaType != null) 'media_type': mediaType,
      if (title != null) 'title': title,
      if (containerId != null) 'container_id': containerId,
      if (episodeOrder != null) 'episode_order': episodeOrder,
      if (sourceScheme != null) 'source_scheme': sourceScheme,
      if (sourceUri != null) 'source_uri': sourceUri,
      if (sourceConnId != null) 'source_conn_id': sourceConnId,
      if (hostDeviceId != null) 'host_device_id': hostDeviceId,
      if (contentFingerprint != null) 'content_fingerprint': contentFingerprint,
      if (durationMs != null) 'duration_ms': durationMs,
      if (lastPositionMs != null) 'last_position_ms': lastPositionMs,
      if (coverBlobHash != null) 'cover_blob_hash': coverBlobHash,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MediaItemsCompanion copyWith(
      {Value<String>? id,
      Value<String>? mediaType,
      Value<String>? title,
      Value<String?>? containerId,
      Value<int>? episodeOrder,
      Value<String>? sourceScheme,
      Value<String>? sourceUri,
      Value<String?>? sourceConnId,
      Value<String?>? hostDeviceId,
      Value<String?>? contentFingerprint,
      Value<int>? durationMs,
      Value<int>? lastPositionMs,
      Value<String?>? coverBlobHash,
      Value<bool>? isDeleted,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return MediaItemsCompanion(
      id: id ?? this.id,
      mediaType: mediaType ?? this.mediaType,
      title: title ?? this.title,
      containerId: containerId ?? this.containerId,
      episodeOrder: episodeOrder ?? this.episodeOrder,
      sourceScheme: sourceScheme ?? this.sourceScheme,
      sourceUri: sourceUri ?? this.sourceUri,
      sourceConnId: sourceConnId ?? this.sourceConnId,
      hostDeviceId: hostDeviceId ?? this.hostDeviceId,
      contentFingerprint: contentFingerprint ?? this.contentFingerprint,
      durationMs: durationMs ?? this.durationMs,
      lastPositionMs: lastPositionMs ?? this.lastPositionMs,
      coverBlobHash: coverBlobHash ?? this.coverBlobHash,
      isDeleted: isDeleted ?? this.isDeleted,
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
    if (mediaType.present) {
      map['media_type'] = Variable<String>(mediaType.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (containerId.present) {
      map['container_id'] = Variable<String>(containerId.value);
    }
    if (episodeOrder.present) {
      map['episode_order'] = Variable<int>(episodeOrder.value);
    }
    if (sourceScheme.present) {
      map['source_scheme'] = Variable<String>(sourceScheme.value);
    }
    if (sourceUri.present) {
      map['source_uri'] = Variable<String>(sourceUri.value);
    }
    if (sourceConnId.present) {
      map['source_conn_id'] = Variable<String>(sourceConnId.value);
    }
    if (hostDeviceId.present) {
      map['host_device_id'] = Variable<String>(hostDeviceId.value);
    }
    if (contentFingerprint.present) {
      map['content_fingerprint'] = Variable<String>(contentFingerprint.value);
    }
    if (durationMs.present) {
      map['duration_ms'] = Variable<int>(durationMs.value);
    }
    if (lastPositionMs.present) {
      map['last_position_ms'] = Variable<int>(lastPositionMs.value);
    }
    if (coverBlobHash.present) {
      map['cover_blob_hash'] = Variable<String>(coverBlobHash.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<bool>(isDeleted.value);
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
    return (StringBuffer('MediaItemsCompanion(')
          ..write('id: $id, ')
          ..write('mediaType: $mediaType, ')
          ..write('title: $title, ')
          ..write('containerId: $containerId, ')
          ..write('episodeOrder: $episodeOrder, ')
          ..write('sourceScheme: $sourceScheme, ')
          ..write('sourceUri: $sourceUri, ')
          ..write('sourceConnId: $sourceConnId, ')
          ..write('hostDeviceId: $hostDeviceId, ')
          ..write('contentFingerprint: $contentFingerprint, ')
          ..write('durationMs: $durationMs, ')
          ..write('lastPositionMs: $lastPositionMs, ')
          ..write('coverBlobHash: $coverBlobHash, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SubtitleBindingsTable extends SubtitleBindings
    with TableInfo<$SubtitleBindingsTable, SubtitleBinding> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SubtitleBindingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
      'id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _mediaIdMeta =
      const VerificationMeta('mediaId');
  @override
  late final GeneratedColumn<String> mediaId = GeneratedColumn<String>(
      'media_id', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: true,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'REFERENCES media_items (id) ON DELETE CASCADE'));
  static const VerificationMeta _slotMeta = const VerificationMeta('slot');
  @override
  late final GeneratedColumn<String> slot = GeneratedColumn<String>(
      'slot', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _originTypeMeta =
      const VerificationMeta('originType');
  @override
  late final GeneratedColumn<String> originType = GeneratedColumn<String>(
      'origin_type', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _languageCodeMeta =
      const VerificationMeta('languageCode');
  @override
  late final GeneratedColumn<String> languageCode = GeneratedColumn<String>(
      'language_code', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _fileBlobHashMeta =
      const VerificationMeta('fileBlobHash');
  @override
  late final GeneratedColumn<String> fileBlobHash = GeneratedColumn<String>(
      'file_blob_hash', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _offsetMsMeta =
      const VerificationMeta('offsetMs');
  @override
  late final GeneratedColumn<int> offsetMs = GeneratedColumn<int>(
      'offset_ms', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _updatedAtMeta =
      const VerificationMeta('updatedAt');
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
      'updated_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [
        id,
        mediaId,
        slot,
        originType,
        languageCode,
        fileBlobHash,
        offsetMs,
        updatedAt
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'subtitle_bindings';
  @override
  VerificationContext validateIntegrity(Insertable<SubtitleBinding> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('media_id')) {
      context.handle(_mediaIdMeta,
          mediaId.isAcceptableOrUnknown(data['media_id']!, _mediaIdMeta));
    } else if (isInserting) {
      context.missing(_mediaIdMeta);
    }
    if (data.containsKey('slot')) {
      context.handle(
          _slotMeta, slot.isAcceptableOrUnknown(data['slot']!, _slotMeta));
    } else if (isInserting) {
      context.missing(_slotMeta);
    }
    if (data.containsKey('origin_type')) {
      context.handle(
          _originTypeMeta,
          originType.isAcceptableOrUnknown(
              data['origin_type']!, _originTypeMeta));
    } else if (isInserting) {
      context.missing(_originTypeMeta);
    }
    if (data.containsKey('language_code')) {
      context.handle(
          _languageCodeMeta,
          languageCode.isAcceptableOrUnknown(
              data['language_code']!, _languageCodeMeta));
    } else if (isInserting) {
      context.missing(_languageCodeMeta);
    }
    if (data.containsKey('file_blob_hash')) {
      context.handle(
          _fileBlobHashMeta,
          fileBlobHash.isAcceptableOrUnknown(
              data['file_blob_hash']!, _fileBlobHashMeta));
    }
    if (data.containsKey('offset_ms')) {
      context.handle(_offsetMsMeta,
          offsetMs.isAcceptableOrUnknown(data['offset_ms']!, _offsetMsMeta));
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
  List<Set<GeneratedColumn>> get uniqueKeys => [
        {mediaId, slot},
      ];
  @override
  SubtitleBinding map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SubtitleBinding(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      mediaId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}media_id'])!,
      slot: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}slot'])!,
      originType: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}origin_type'])!,
      languageCode: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}language_code'])!,
      fileBlobHash: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}file_blob_hash']),
      offsetMs: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}offset_ms'])!,
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}updated_at'])!,
    );
  }

  @override
  $SubtitleBindingsTable createAlias(String alias) {
    return $SubtitleBindingsTable(attachedDatabase, alias);
  }
}

class SubtitleBinding extends DataClass implements Insertable<SubtitleBinding> {
  final String id;
  final String mediaId;
  final String slot;
  final String originType;
  final String languageCode;
  final String? fileBlobHash;
  final int offsetMs;
  final int updatedAt;
  const SubtitleBinding(
      {required this.id,
      required this.mediaId,
      required this.slot,
      required this.originType,
      required this.languageCode,
      this.fileBlobHash,
      required this.offsetMs,
      required this.updatedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['media_id'] = Variable<String>(mediaId);
    map['slot'] = Variable<String>(slot);
    map['origin_type'] = Variable<String>(originType);
    map['language_code'] = Variable<String>(languageCode);
    if (!nullToAbsent || fileBlobHash != null) {
      map['file_blob_hash'] = Variable<String>(fileBlobHash);
    }
    map['offset_ms'] = Variable<int>(offsetMs);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  SubtitleBindingsCompanion toCompanion(bool nullToAbsent) {
    return SubtitleBindingsCompanion(
      id: Value(id),
      mediaId: Value(mediaId),
      slot: Value(slot),
      originType: Value(originType),
      languageCode: Value(languageCode),
      fileBlobHash: fileBlobHash == null && nullToAbsent
          ? const Value.absent()
          : Value(fileBlobHash),
      offsetMs: Value(offsetMs),
      updatedAt: Value(updatedAt),
    );
  }

  factory SubtitleBinding.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SubtitleBinding(
      id: serializer.fromJson<String>(json['id']),
      mediaId: serializer.fromJson<String>(json['mediaId']),
      slot: serializer.fromJson<String>(json['slot']),
      originType: serializer.fromJson<String>(json['originType']),
      languageCode: serializer.fromJson<String>(json['languageCode']),
      fileBlobHash: serializer.fromJson<String?>(json['fileBlobHash']),
      offsetMs: serializer.fromJson<int>(json['offsetMs']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'mediaId': serializer.toJson<String>(mediaId),
      'slot': serializer.toJson<String>(slot),
      'originType': serializer.toJson<String>(originType),
      'languageCode': serializer.toJson<String>(languageCode),
      'fileBlobHash': serializer.toJson<String?>(fileBlobHash),
      'offsetMs': serializer.toJson<int>(offsetMs),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  SubtitleBinding copyWith(
          {String? id,
          String? mediaId,
          String? slot,
          String? originType,
          String? languageCode,
          Value<String?> fileBlobHash = const Value.absent(),
          int? offsetMs,
          int? updatedAt}) =>
      SubtitleBinding(
        id: id ?? this.id,
        mediaId: mediaId ?? this.mediaId,
        slot: slot ?? this.slot,
        originType: originType ?? this.originType,
        languageCode: languageCode ?? this.languageCode,
        fileBlobHash:
            fileBlobHash.present ? fileBlobHash.value : this.fileBlobHash,
        offsetMs: offsetMs ?? this.offsetMs,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  SubtitleBinding copyWithCompanion(SubtitleBindingsCompanion data) {
    return SubtitleBinding(
      id: data.id.present ? data.id.value : this.id,
      mediaId: data.mediaId.present ? data.mediaId.value : this.mediaId,
      slot: data.slot.present ? data.slot.value : this.slot,
      originType:
          data.originType.present ? data.originType.value : this.originType,
      languageCode: data.languageCode.present
          ? data.languageCode.value
          : this.languageCode,
      fileBlobHash: data.fileBlobHash.present
          ? data.fileBlobHash.value
          : this.fileBlobHash,
      offsetMs: data.offsetMs.present ? data.offsetMs.value : this.offsetMs,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SubtitleBinding(')
          ..write('id: $id, ')
          ..write('mediaId: $mediaId, ')
          ..write('slot: $slot, ')
          ..write('originType: $originType, ')
          ..write('languageCode: $languageCode, ')
          ..write('fileBlobHash: $fileBlobHash, ')
          ..write('offsetMs: $offsetMs, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, mediaId, slot, originType, languageCode,
      fileBlobHash, offsetMs, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SubtitleBinding &&
          other.id == this.id &&
          other.mediaId == this.mediaId &&
          other.slot == this.slot &&
          other.originType == this.originType &&
          other.languageCode == this.languageCode &&
          other.fileBlobHash == this.fileBlobHash &&
          other.offsetMs == this.offsetMs &&
          other.updatedAt == this.updatedAt);
}

class SubtitleBindingsCompanion extends UpdateCompanion<SubtitleBinding> {
  final Value<String> id;
  final Value<String> mediaId;
  final Value<String> slot;
  final Value<String> originType;
  final Value<String> languageCode;
  final Value<String?> fileBlobHash;
  final Value<int> offsetMs;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const SubtitleBindingsCompanion({
    this.id = const Value.absent(),
    this.mediaId = const Value.absent(),
    this.slot = const Value.absent(),
    this.originType = const Value.absent(),
    this.languageCode = const Value.absent(),
    this.fileBlobHash = const Value.absent(),
    this.offsetMs = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SubtitleBindingsCompanion.insert({
    required String id,
    required String mediaId,
    required String slot,
    required String originType,
    required String languageCode,
    this.fileBlobHash = const Value.absent(),
    this.offsetMs = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  })  : id = Value(id),
        mediaId = Value(mediaId),
        slot = Value(slot),
        originType = Value(originType),
        languageCode = Value(languageCode),
        updatedAt = Value(updatedAt);
  static Insertable<SubtitleBinding> custom({
    Expression<String>? id,
    Expression<String>? mediaId,
    Expression<String>? slot,
    Expression<String>? originType,
    Expression<String>? languageCode,
    Expression<String>? fileBlobHash,
    Expression<int>? offsetMs,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (mediaId != null) 'media_id': mediaId,
      if (slot != null) 'slot': slot,
      if (originType != null) 'origin_type': originType,
      if (languageCode != null) 'language_code': languageCode,
      if (fileBlobHash != null) 'file_blob_hash': fileBlobHash,
      if (offsetMs != null) 'offset_ms': offsetMs,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SubtitleBindingsCompanion copyWith(
      {Value<String>? id,
      Value<String>? mediaId,
      Value<String>? slot,
      Value<String>? originType,
      Value<String>? languageCode,
      Value<String?>? fileBlobHash,
      Value<int>? offsetMs,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return SubtitleBindingsCompanion(
      id: id ?? this.id,
      mediaId: mediaId ?? this.mediaId,
      slot: slot ?? this.slot,
      originType: originType ?? this.originType,
      languageCode: languageCode ?? this.languageCode,
      fileBlobHash: fileBlobHash ?? this.fileBlobHash,
      offsetMs: offsetMs ?? this.offsetMs,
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
    if (mediaId.present) {
      map['media_id'] = Variable<String>(mediaId.value);
    }
    if (slot.present) {
      map['slot'] = Variable<String>(slot.value);
    }
    if (originType.present) {
      map['origin_type'] = Variable<String>(originType.value);
    }
    if (languageCode.present) {
      map['language_code'] = Variable<String>(languageCode.value);
    }
    if (fileBlobHash.present) {
      map['file_blob_hash'] = Variable<String>(fileBlobHash.value);
    }
    if (offsetMs.present) {
      map['offset_ms'] = Variable<int>(offsetMs.value);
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
    return (StringBuffer('SubtitleBindingsCompanion(')
          ..write('id: $id, ')
          ..write('mediaId: $mediaId, ')
          ..write('slot: $slot, ')
          ..write('originType: $originType, ')
          ..write('languageCode: $languageCode, ')
          ..write('fileBlobHash: $fileBlobHash, ')
          ..write('offsetMs: $offsetMs, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SubtitlePatchesTable extends SubtitlePatches
    with TableInfo<$SubtitlePatchesTable, SubtitlePatche> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SubtitlePatchesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
      'id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _bindingIdMeta =
      const VerificationMeta('bindingId');
  @override
  late final GeneratedColumn<String> bindingId = GeneratedColumn<String>(
      'binding_id', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: true,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'REFERENCES subtitle_bindings (id) ON DELETE CASCADE'));
  static const VerificationMeta _cueIndexMeta =
      const VerificationMeta('cueIndex');
  @override
  late final GeneratedColumn<int> cueIndex = GeneratedColumn<int>(
      'cue_index', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _startMsMeta =
      const VerificationMeta('startMs');
  @override
  late final GeneratedColumn<int> startMs = GeneratedColumn<int>(
      'start_ms', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _endMsMeta = const VerificationMeta('endMs');
  @override
  late final GeneratedColumn<int> endMs = GeneratedColumn<int>(
      'end_ms', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _editedTextMeta =
      const VerificationMeta('editedText');
  @override
  late final GeneratedColumn<String> editedText = GeneratedColumn<String>(
      'edited_text', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _editedTransMeta =
      const VerificationMeta('editedTrans');
  @override
  late final GeneratedColumn<String> editedTrans = GeneratedColumn<String>(
      'edited_trans', aliasedName, true,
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
        bindingId,
        cueIndex,
        startMs,
        endMs,
        editedText,
        editedTrans,
        updatedAt
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'subtitle_patches';
  @override
  VerificationContext validateIntegrity(Insertable<SubtitlePatche> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('binding_id')) {
      context.handle(_bindingIdMeta,
          bindingId.isAcceptableOrUnknown(data['binding_id']!, _bindingIdMeta));
    } else if (isInserting) {
      context.missing(_bindingIdMeta);
    }
    if (data.containsKey('cue_index')) {
      context.handle(_cueIndexMeta,
          cueIndex.isAcceptableOrUnknown(data['cue_index']!, _cueIndexMeta));
    } else if (isInserting) {
      context.missing(_cueIndexMeta);
    }
    if (data.containsKey('start_ms')) {
      context.handle(_startMsMeta,
          startMs.isAcceptableOrUnknown(data['start_ms']!, _startMsMeta));
    }
    if (data.containsKey('end_ms')) {
      context.handle(
          _endMsMeta, endMs.isAcceptableOrUnknown(data['end_ms']!, _endMsMeta));
    }
    if (data.containsKey('edited_text')) {
      context.handle(
          _editedTextMeta,
          editedText.isAcceptableOrUnknown(
              data['edited_text']!, _editedTextMeta));
    }
    if (data.containsKey('edited_trans')) {
      context.handle(
          _editedTransMeta,
          editedTrans.isAcceptableOrUnknown(
              data['edited_trans']!, _editedTransMeta));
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
  List<Set<GeneratedColumn>> get uniqueKeys => [
        {bindingId, cueIndex},
      ];
  @override
  SubtitlePatche map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SubtitlePatche(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      bindingId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}binding_id'])!,
      cueIndex: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}cue_index'])!,
      startMs: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}start_ms']),
      endMs: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}end_ms']),
      editedText: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}edited_text']),
      editedTrans: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}edited_trans']),
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}updated_at'])!,
    );
  }

  @override
  $SubtitlePatchesTable createAlias(String alias) {
    return $SubtitlePatchesTable(attachedDatabase, alias);
  }
}

class SubtitlePatche extends DataClass implements Insertable<SubtitlePatche> {
  final String id;
  final String bindingId;
  final int cueIndex;
  final int? startMs;
  final int? endMs;
  final String? editedText;
  final String? editedTrans;
  final int updatedAt;
  const SubtitlePatche(
      {required this.id,
      required this.bindingId,
      required this.cueIndex,
      this.startMs,
      this.endMs,
      this.editedText,
      this.editedTrans,
      required this.updatedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['binding_id'] = Variable<String>(bindingId);
    map['cue_index'] = Variable<int>(cueIndex);
    if (!nullToAbsent || startMs != null) {
      map['start_ms'] = Variable<int>(startMs);
    }
    if (!nullToAbsent || endMs != null) {
      map['end_ms'] = Variable<int>(endMs);
    }
    if (!nullToAbsent || editedText != null) {
      map['edited_text'] = Variable<String>(editedText);
    }
    if (!nullToAbsent || editedTrans != null) {
      map['edited_trans'] = Variable<String>(editedTrans);
    }
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  SubtitlePatchesCompanion toCompanion(bool nullToAbsent) {
    return SubtitlePatchesCompanion(
      id: Value(id),
      bindingId: Value(bindingId),
      cueIndex: Value(cueIndex),
      startMs: startMs == null && nullToAbsent
          ? const Value.absent()
          : Value(startMs),
      endMs:
          endMs == null && nullToAbsent ? const Value.absent() : Value(endMs),
      editedText: editedText == null && nullToAbsent
          ? const Value.absent()
          : Value(editedText),
      editedTrans: editedTrans == null && nullToAbsent
          ? const Value.absent()
          : Value(editedTrans),
      updatedAt: Value(updatedAt),
    );
  }

  factory SubtitlePatche.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SubtitlePatche(
      id: serializer.fromJson<String>(json['id']),
      bindingId: serializer.fromJson<String>(json['bindingId']),
      cueIndex: serializer.fromJson<int>(json['cueIndex']),
      startMs: serializer.fromJson<int?>(json['startMs']),
      endMs: serializer.fromJson<int?>(json['endMs']),
      editedText: serializer.fromJson<String?>(json['editedText']),
      editedTrans: serializer.fromJson<String?>(json['editedTrans']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'bindingId': serializer.toJson<String>(bindingId),
      'cueIndex': serializer.toJson<int>(cueIndex),
      'startMs': serializer.toJson<int?>(startMs),
      'endMs': serializer.toJson<int?>(endMs),
      'editedText': serializer.toJson<String?>(editedText),
      'editedTrans': serializer.toJson<String?>(editedTrans),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  SubtitlePatche copyWith(
          {String? id,
          String? bindingId,
          int? cueIndex,
          Value<int?> startMs = const Value.absent(),
          Value<int?> endMs = const Value.absent(),
          Value<String?> editedText = const Value.absent(),
          Value<String?> editedTrans = const Value.absent(),
          int? updatedAt}) =>
      SubtitlePatche(
        id: id ?? this.id,
        bindingId: bindingId ?? this.bindingId,
        cueIndex: cueIndex ?? this.cueIndex,
        startMs: startMs.present ? startMs.value : this.startMs,
        endMs: endMs.present ? endMs.value : this.endMs,
        editedText: editedText.present ? editedText.value : this.editedText,
        editedTrans: editedTrans.present ? editedTrans.value : this.editedTrans,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  SubtitlePatche copyWithCompanion(SubtitlePatchesCompanion data) {
    return SubtitlePatche(
      id: data.id.present ? data.id.value : this.id,
      bindingId: data.bindingId.present ? data.bindingId.value : this.bindingId,
      cueIndex: data.cueIndex.present ? data.cueIndex.value : this.cueIndex,
      startMs: data.startMs.present ? data.startMs.value : this.startMs,
      endMs: data.endMs.present ? data.endMs.value : this.endMs,
      editedText:
          data.editedText.present ? data.editedText.value : this.editedText,
      editedTrans:
          data.editedTrans.present ? data.editedTrans.value : this.editedTrans,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SubtitlePatche(')
          ..write('id: $id, ')
          ..write('bindingId: $bindingId, ')
          ..write('cueIndex: $cueIndex, ')
          ..write('startMs: $startMs, ')
          ..write('endMs: $endMs, ')
          ..write('editedText: $editedText, ')
          ..write('editedTrans: $editedTrans, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, bindingId, cueIndex, startMs, endMs,
      editedText, editedTrans, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SubtitlePatche &&
          other.id == this.id &&
          other.bindingId == this.bindingId &&
          other.cueIndex == this.cueIndex &&
          other.startMs == this.startMs &&
          other.endMs == this.endMs &&
          other.editedText == this.editedText &&
          other.editedTrans == this.editedTrans &&
          other.updatedAt == this.updatedAt);
}

class SubtitlePatchesCompanion extends UpdateCompanion<SubtitlePatche> {
  final Value<String> id;
  final Value<String> bindingId;
  final Value<int> cueIndex;
  final Value<int?> startMs;
  final Value<int?> endMs;
  final Value<String?> editedText;
  final Value<String?> editedTrans;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const SubtitlePatchesCompanion({
    this.id = const Value.absent(),
    this.bindingId = const Value.absent(),
    this.cueIndex = const Value.absent(),
    this.startMs = const Value.absent(),
    this.endMs = const Value.absent(),
    this.editedText = const Value.absent(),
    this.editedTrans = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SubtitlePatchesCompanion.insert({
    required String id,
    required String bindingId,
    required int cueIndex,
    this.startMs = const Value.absent(),
    this.endMs = const Value.absent(),
    this.editedText = const Value.absent(),
    this.editedTrans = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  })  : id = Value(id),
        bindingId = Value(bindingId),
        cueIndex = Value(cueIndex),
        updatedAt = Value(updatedAt);
  static Insertable<SubtitlePatche> custom({
    Expression<String>? id,
    Expression<String>? bindingId,
    Expression<int>? cueIndex,
    Expression<int>? startMs,
    Expression<int>? endMs,
    Expression<String>? editedText,
    Expression<String>? editedTrans,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (bindingId != null) 'binding_id': bindingId,
      if (cueIndex != null) 'cue_index': cueIndex,
      if (startMs != null) 'start_ms': startMs,
      if (endMs != null) 'end_ms': endMs,
      if (editedText != null) 'edited_text': editedText,
      if (editedTrans != null) 'edited_trans': editedTrans,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SubtitlePatchesCompanion copyWith(
      {Value<String>? id,
      Value<String>? bindingId,
      Value<int>? cueIndex,
      Value<int?>? startMs,
      Value<int?>? endMs,
      Value<String?>? editedText,
      Value<String?>? editedTrans,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return SubtitlePatchesCompanion(
      id: id ?? this.id,
      bindingId: bindingId ?? this.bindingId,
      cueIndex: cueIndex ?? this.cueIndex,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      editedText: editedText ?? this.editedText,
      editedTrans: editedTrans ?? this.editedTrans,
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
    if (bindingId.present) {
      map['binding_id'] = Variable<String>(bindingId.value);
    }
    if (cueIndex.present) {
      map['cue_index'] = Variable<int>(cueIndex.value);
    }
    if (startMs.present) {
      map['start_ms'] = Variable<int>(startMs.value);
    }
    if (endMs.present) {
      map['end_ms'] = Variable<int>(endMs.value);
    }
    if (editedText.present) {
      map['edited_text'] = Variable<String>(editedText.value);
    }
    if (editedTrans.present) {
      map['edited_trans'] = Variable<String>(editedTrans.value);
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
    return (StringBuffer('SubtitlePatchesCompanion(')
          ..write('id: $id, ')
          ..write('bindingId: $bindingId, ')
          ..write('cueIndex: $cueIndex, ')
          ..write('startMs: $startMs, ')
          ..write('endMs: $endMs, ')
          ..write('editedText: $editedText, ')
          ..write('editedTrans: $editedTrans, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AssetBlobsTable extends AssetBlobs
    with TableInfo<$AssetBlobsTable, AssetBlob> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AssetBlobsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _sha256Meta = const VerificationMeta('sha256');
  @override
  late final GeneratedColumn<String> sha256 = GeneratedColumn<String>(
      'sha256', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _mimeTypeMeta =
      const VerificationMeta('mimeType');
  @override
  late final GeneratedColumn<String> mimeType = GeneratedColumn<String>(
      'mime_type', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _byteSizeMeta =
      const VerificationMeta('byteSize');
  @override
  late final GeneratedColumn<int> byteSize = GeneratedColumn<int>(
      'byte_size', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _localRelPathMeta =
      const VerificationMeta('localRelPath');
  @override
  late final GeneratedColumn<String> localRelPath = GeneratedColumn<String>(
      'local_rel_path', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _refCountMeta =
      const VerificationMeta('refCount');
  @override
  late final GeneratedColumn<int> refCount = GeneratedColumn<int>(
      'ref_count', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(1));
  static const VerificationMeta _syncedRemoteMeta =
      const VerificationMeta('syncedRemote');
  @override
  late final GeneratedColumn<bool> syncedRemote = GeneratedColumn<bool>(
      'synced_remote', aliasedName, false,
      type: DriftSqlType.bool,
      requiredDuringInsert: false,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'CHECK ("synced_remote" IN (0, 1))'),
      defaultValue: const Constant(false));
  @override
  List<GeneratedColumn> get $columns =>
      [sha256, mimeType, byteSize, localRelPath, refCount, syncedRemote];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'asset_blobs';
  @override
  VerificationContext validateIntegrity(Insertable<AssetBlob> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('sha256')) {
      context.handle(_sha256Meta,
          sha256.isAcceptableOrUnknown(data['sha256']!, _sha256Meta));
    } else if (isInserting) {
      context.missing(_sha256Meta);
    }
    if (data.containsKey('mime_type')) {
      context.handle(_mimeTypeMeta,
          mimeType.isAcceptableOrUnknown(data['mime_type']!, _mimeTypeMeta));
    } else if (isInserting) {
      context.missing(_mimeTypeMeta);
    }
    if (data.containsKey('byte_size')) {
      context.handle(_byteSizeMeta,
          byteSize.isAcceptableOrUnknown(data['byte_size']!, _byteSizeMeta));
    } else if (isInserting) {
      context.missing(_byteSizeMeta);
    }
    if (data.containsKey('local_rel_path')) {
      context.handle(
          _localRelPathMeta,
          localRelPath.isAcceptableOrUnknown(
              data['local_rel_path']!, _localRelPathMeta));
    } else if (isInserting) {
      context.missing(_localRelPathMeta);
    }
    if (data.containsKey('ref_count')) {
      context.handle(_refCountMeta,
          refCount.isAcceptableOrUnknown(data['ref_count']!, _refCountMeta));
    }
    if (data.containsKey('synced_remote')) {
      context.handle(
          _syncedRemoteMeta,
          syncedRemote.isAcceptableOrUnknown(
              data['synced_remote']!, _syncedRemoteMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {sha256};
  @override
  AssetBlob map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AssetBlob(
      sha256: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}sha256'])!,
      mimeType: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}mime_type'])!,
      byteSize: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}byte_size'])!,
      localRelPath: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}local_rel_path'])!,
      refCount: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}ref_count'])!,
      syncedRemote: attachedDatabase.typeMapping
          .read(DriftSqlType.bool, data['${effectivePrefix}synced_remote'])!,
    );
  }

  @override
  $AssetBlobsTable createAlias(String alias) {
    return $AssetBlobsTable(attachedDatabase, alias);
  }
}

class AssetBlob extends DataClass implements Insertable<AssetBlob> {
  final String sha256;
  final String mimeType;
  final int byteSize;
  final String localRelPath;
  final int refCount;
  final bool syncedRemote;
  const AssetBlob(
      {required this.sha256,
      required this.mimeType,
      required this.byteSize,
      required this.localRelPath,
      required this.refCount,
      required this.syncedRemote});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['sha256'] = Variable<String>(sha256);
    map['mime_type'] = Variable<String>(mimeType);
    map['byte_size'] = Variable<int>(byteSize);
    map['local_rel_path'] = Variable<String>(localRelPath);
    map['ref_count'] = Variable<int>(refCount);
    map['synced_remote'] = Variable<bool>(syncedRemote);
    return map;
  }

  AssetBlobsCompanion toCompanion(bool nullToAbsent) {
    return AssetBlobsCompanion(
      sha256: Value(sha256),
      mimeType: Value(mimeType),
      byteSize: Value(byteSize),
      localRelPath: Value(localRelPath),
      refCount: Value(refCount),
      syncedRemote: Value(syncedRemote),
    );
  }

  factory AssetBlob.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AssetBlob(
      sha256: serializer.fromJson<String>(json['sha256']),
      mimeType: serializer.fromJson<String>(json['mimeType']),
      byteSize: serializer.fromJson<int>(json['byteSize']),
      localRelPath: serializer.fromJson<String>(json['localRelPath']),
      refCount: serializer.fromJson<int>(json['refCount']),
      syncedRemote: serializer.fromJson<bool>(json['syncedRemote']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'sha256': serializer.toJson<String>(sha256),
      'mimeType': serializer.toJson<String>(mimeType),
      'byteSize': serializer.toJson<int>(byteSize),
      'localRelPath': serializer.toJson<String>(localRelPath),
      'refCount': serializer.toJson<int>(refCount),
      'syncedRemote': serializer.toJson<bool>(syncedRemote),
    };
  }

  AssetBlob copyWith(
          {String? sha256,
          String? mimeType,
          int? byteSize,
          String? localRelPath,
          int? refCount,
          bool? syncedRemote}) =>
      AssetBlob(
        sha256: sha256 ?? this.sha256,
        mimeType: mimeType ?? this.mimeType,
        byteSize: byteSize ?? this.byteSize,
        localRelPath: localRelPath ?? this.localRelPath,
        refCount: refCount ?? this.refCount,
        syncedRemote: syncedRemote ?? this.syncedRemote,
      );
  AssetBlob copyWithCompanion(AssetBlobsCompanion data) {
    return AssetBlob(
      sha256: data.sha256.present ? data.sha256.value : this.sha256,
      mimeType: data.mimeType.present ? data.mimeType.value : this.mimeType,
      byteSize: data.byteSize.present ? data.byteSize.value : this.byteSize,
      localRelPath: data.localRelPath.present
          ? data.localRelPath.value
          : this.localRelPath,
      refCount: data.refCount.present ? data.refCount.value : this.refCount,
      syncedRemote: data.syncedRemote.present
          ? data.syncedRemote.value
          : this.syncedRemote,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AssetBlob(')
          ..write('sha256: $sha256, ')
          ..write('mimeType: $mimeType, ')
          ..write('byteSize: $byteSize, ')
          ..write('localRelPath: $localRelPath, ')
          ..write('refCount: $refCount, ')
          ..write('syncedRemote: $syncedRemote')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      sha256, mimeType, byteSize, localRelPath, refCount, syncedRemote);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AssetBlob &&
          other.sha256 == this.sha256 &&
          other.mimeType == this.mimeType &&
          other.byteSize == this.byteSize &&
          other.localRelPath == this.localRelPath &&
          other.refCount == this.refCount &&
          other.syncedRemote == this.syncedRemote);
}

class AssetBlobsCompanion extends UpdateCompanion<AssetBlob> {
  final Value<String> sha256;
  final Value<String> mimeType;
  final Value<int> byteSize;
  final Value<String> localRelPath;
  final Value<int> refCount;
  final Value<bool> syncedRemote;
  final Value<int> rowid;
  const AssetBlobsCompanion({
    this.sha256 = const Value.absent(),
    this.mimeType = const Value.absent(),
    this.byteSize = const Value.absent(),
    this.localRelPath = const Value.absent(),
    this.refCount = const Value.absent(),
    this.syncedRemote = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AssetBlobsCompanion.insert({
    required String sha256,
    required String mimeType,
    required int byteSize,
    required String localRelPath,
    this.refCount = const Value.absent(),
    this.syncedRemote = const Value.absent(),
    this.rowid = const Value.absent(),
  })  : sha256 = Value(sha256),
        mimeType = Value(mimeType),
        byteSize = Value(byteSize),
        localRelPath = Value(localRelPath);
  static Insertable<AssetBlob> custom({
    Expression<String>? sha256,
    Expression<String>? mimeType,
    Expression<int>? byteSize,
    Expression<String>? localRelPath,
    Expression<int>? refCount,
    Expression<bool>? syncedRemote,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (sha256 != null) 'sha256': sha256,
      if (mimeType != null) 'mime_type': mimeType,
      if (byteSize != null) 'byte_size': byteSize,
      if (localRelPath != null) 'local_rel_path': localRelPath,
      if (refCount != null) 'ref_count': refCount,
      if (syncedRemote != null) 'synced_remote': syncedRemote,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AssetBlobsCompanion copyWith(
      {Value<String>? sha256,
      Value<String>? mimeType,
      Value<int>? byteSize,
      Value<String>? localRelPath,
      Value<int>? refCount,
      Value<bool>? syncedRemote,
      Value<int>? rowid}) {
    return AssetBlobsCompanion(
      sha256: sha256 ?? this.sha256,
      mimeType: mimeType ?? this.mimeType,
      byteSize: byteSize ?? this.byteSize,
      localRelPath: localRelPath ?? this.localRelPath,
      refCount: refCount ?? this.refCount,
      syncedRemote: syncedRemote ?? this.syncedRemote,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (sha256.present) {
      map['sha256'] = Variable<String>(sha256.value);
    }
    if (mimeType.present) {
      map['mime_type'] = Variable<String>(mimeType.value);
    }
    if (byteSize.present) {
      map['byte_size'] = Variable<int>(byteSize.value);
    }
    if (localRelPath.present) {
      map['local_rel_path'] = Variable<String>(localRelPath.value);
    }
    if (refCount.present) {
      map['ref_count'] = Variable<int>(refCount.value);
    }
    if (syncedRemote.present) {
      map['synced_remote'] = Variable<bool>(syncedRemote.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AssetBlobsCompanion(')
          ..write('sha256: $sha256, ')
          ..write('mimeType: $mimeType, ')
          ..write('byteSize: $byteSize, ')
          ..write('localRelPath: $localRelPath, ')
          ..write('refCount: $refCount, ')
          ..write('syncedRemote: $syncedRemote, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ClipsTable extends Clips with TableInfo<$ClipsTable, Clip> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ClipsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
      'id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _mediaIdMeta =
      const VerificationMeta('mediaId');
  @override
  late final GeneratedColumn<String> mediaId = GeneratedColumn<String>(
      'media_id', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _languageCodeMeta =
      const VerificationMeta('languageCode');
  @override
  late final GeneratedColumn<String> languageCode = GeneratedColumn<String>(
      'language_code', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
      'title', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _startMsMeta =
      const VerificationMeta('startMs');
  @override
  late final GeneratedColumn<int> startMs = GeneratedColumn<int>(
      'start_ms', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _endMsMeta = const VerificationMeta('endMs');
  @override
  late final GeneratedColumn<int> endMs = GeneratedColumn<int>(
      'end_ms', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _transcriptJsonMeta =
      const VerificationMeta('transcriptJson');
  @override
  late final GeneratedColumn<String> transcriptJson = GeneratedColumn<String>(
      'transcript_json', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _audioBlobHashMeta =
      const VerificationMeta('audioBlobHash');
  @override
  late final GeneratedColumn<String> audioBlobHash = GeneratedColumn<String>(
      'audio_blob_hash', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: true,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'REFERENCES asset_blobs (sha256)'));
  static const VerificationMeta _thumbBlobHashMeta =
      const VerificationMeta('thumbBlobHash');
  @override
  late final GeneratedColumn<String> thumbBlobHash = GeneratedColumn<String>(
      'thumb_blob_hash', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _isSourceDetachedMeta =
      const VerificationMeta('isSourceDetached');
  @override
  late final GeneratedColumn<bool> isSourceDetached = GeneratedColumn<bool>(
      'is_source_detached', aliasedName, false,
      type: DriftSqlType.bool,
      requiredDuringInsert: false,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'CHECK ("is_source_detached" IN (0, 1))'),
      defaultValue: const Constant(false));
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
        mediaId,
        languageCode,
        title,
        startMs,
        endMs,
        transcriptJson,
        audioBlobHash,
        thumbBlobHash,
        isSourceDetached,
        createdAt,
        updatedAt
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'clips';
  @override
  VerificationContext validateIntegrity(Insertable<Clip> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('media_id')) {
      context.handle(_mediaIdMeta,
          mediaId.isAcceptableOrUnknown(data['media_id']!, _mediaIdMeta));
    }
    if (data.containsKey('language_code')) {
      context.handle(
          _languageCodeMeta,
          languageCode.isAcceptableOrUnknown(
              data['language_code']!, _languageCodeMeta));
    } else if (isInserting) {
      context.missing(_languageCodeMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
          _titleMeta, title.isAcceptableOrUnknown(data['title']!, _titleMeta));
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('start_ms')) {
      context.handle(_startMsMeta,
          startMs.isAcceptableOrUnknown(data['start_ms']!, _startMsMeta));
    } else if (isInserting) {
      context.missing(_startMsMeta);
    }
    if (data.containsKey('end_ms')) {
      context.handle(
          _endMsMeta, endMs.isAcceptableOrUnknown(data['end_ms']!, _endMsMeta));
    } else if (isInserting) {
      context.missing(_endMsMeta);
    }
    if (data.containsKey('transcript_json')) {
      context.handle(
          _transcriptJsonMeta,
          transcriptJson.isAcceptableOrUnknown(
              data['transcript_json']!, _transcriptJsonMeta));
    } else if (isInserting) {
      context.missing(_transcriptJsonMeta);
    }
    if (data.containsKey('audio_blob_hash')) {
      context.handle(
          _audioBlobHashMeta,
          audioBlobHash.isAcceptableOrUnknown(
              data['audio_blob_hash']!, _audioBlobHashMeta));
    } else if (isInserting) {
      context.missing(_audioBlobHashMeta);
    }
    if (data.containsKey('thumb_blob_hash')) {
      context.handle(
          _thumbBlobHashMeta,
          thumbBlobHash.isAcceptableOrUnknown(
              data['thumb_blob_hash']!, _thumbBlobHashMeta));
    }
    if (data.containsKey('is_source_detached')) {
      context.handle(
          _isSourceDetachedMeta,
          isSourceDetached.isAcceptableOrUnknown(
              data['is_source_detached']!, _isSourceDetachedMeta));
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
  Clip map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Clip(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      mediaId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}media_id']),
      languageCode: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}language_code'])!,
      title: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}title'])!,
      startMs: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}start_ms'])!,
      endMs: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}end_ms'])!,
      transcriptJson: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}transcript_json'])!,
      audioBlobHash: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}audio_blob_hash'])!,
      thumbBlobHash: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}thumb_blob_hash']),
      isSourceDetached: attachedDatabase.typeMapping.read(
          DriftSqlType.bool, data['${effectivePrefix}is_source_detached'])!,
      createdAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}created_at'])!,
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}updated_at'])!,
    );
  }

  @override
  $ClipsTable createAlias(String alias) {
    return $ClipsTable(attachedDatabase, alias);
  }
}

class Clip extends DataClass implements Insertable<Clip> {
  final String id;
  final String? mediaId;
  final String languageCode;
  final String title;
  final int startMs;
  final int endMs;
  final String transcriptJson;
  final String audioBlobHash;
  final String? thumbBlobHash;
  final bool isSourceDetached;
  final int createdAt;
  final int updatedAt;
  const Clip(
      {required this.id,
      this.mediaId,
      required this.languageCode,
      required this.title,
      required this.startMs,
      required this.endMs,
      required this.transcriptJson,
      required this.audioBlobHash,
      this.thumbBlobHash,
      required this.isSourceDetached,
      required this.createdAt,
      required this.updatedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    if (!nullToAbsent || mediaId != null) {
      map['media_id'] = Variable<String>(mediaId);
    }
    map['language_code'] = Variable<String>(languageCode);
    map['title'] = Variable<String>(title);
    map['start_ms'] = Variable<int>(startMs);
    map['end_ms'] = Variable<int>(endMs);
    map['transcript_json'] = Variable<String>(transcriptJson);
    map['audio_blob_hash'] = Variable<String>(audioBlobHash);
    if (!nullToAbsent || thumbBlobHash != null) {
      map['thumb_blob_hash'] = Variable<String>(thumbBlobHash);
    }
    map['is_source_detached'] = Variable<bool>(isSourceDetached);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  ClipsCompanion toCompanion(bool nullToAbsent) {
    return ClipsCompanion(
      id: Value(id),
      mediaId: mediaId == null && nullToAbsent
          ? const Value.absent()
          : Value(mediaId),
      languageCode: Value(languageCode),
      title: Value(title),
      startMs: Value(startMs),
      endMs: Value(endMs),
      transcriptJson: Value(transcriptJson),
      audioBlobHash: Value(audioBlobHash),
      thumbBlobHash: thumbBlobHash == null && nullToAbsent
          ? const Value.absent()
          : Value(thumbBlobHash),
      isSourceDetached: Value(isSourceDetached),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory Clip.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Clip(
      id: serializer.fromJson<String>(json['id']),
      mediaId: serializer.fromJson<String?>(json['mediaId']),
      languageCode: serializer.fromJson<String>(json['languageCode']),
      title: serializer.fromJson<String>(json['title']),
      startMs: serializer.fromJson<int>(json['startMs']),
      endMs: serializer.fromJson<int>(json['endMs']),
      transcriptJson: serializer.fromJson<String>(json['transcriptJson']),
      audioBlobHash: serializer.fromJson<String>(json['audioBlobHash']),
      thumbBlobHash: serializer.fromJson<String?>(json['thumbBlobHash']),
      isSourceDetached: serializer.fromJson<bool>(json['isSourceDetached']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'mediaId': serializer.toJson<String?>(mediaId),
      'languageCode': serializer.toJson<String>(languageCode),
      'title': serializer.toJson<String>(title),
      'startMs': serializer.toJson<int>(startMs),
      'endMs': serializer.toJson<int>(endMs),
      'transcriptJson': serializer.toJson<String>(transcriptJson),
      'audioBlobHash': serializer.toJson<String>(audioBlobHash),
      'thumbBlobHash': serializer.toJson<String?>(thumbBlobHash),
      'isSourceDetached': serializer.toJson<bool>(isSourceDetached),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  Clip copyWith(
          {String? id,
          Value<String?> mediaId = const Value.absent(),
          String? languageCode,
          String? title,
          int? startMs,
          int? endMs,
          String? transcriptJson,
          String? audioBlobHash,
          Value<String?> thumbBlobHash = const Value.absent(),
          bool? isSourceDetached,
          int? createdAt,
          int? updatedAt}) =>
      Clip(
        id: id ?? this.id,
        mediaId: mediaId.present ? mediaId.value : this.mediaId,
        languageCode: languageCode ?? this.languageCode,
        title: title ?? this.title,
        startMs: startMs ?? this.startMs,
        endMs: endMs ?? this.endMs,
        transcriptJson: transcriptJson ?? this.transcriptJson,
        audioBlobHash: audioBlobHash ?? this.audioBlobHash,
        thumbBlobHash:
            thumbBlobHash.present ? thumbBlobHash.value : this.thumbBlobHash,
        isSourceDetached: isSourceDetached ?? this.isSourceDetached,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  Clip copyWithCompanion(ClipsCompanion data) {
    return Clip(
      id: data.id.present ? data.id.value : this.id,
      mediaId: data.mediaId.present ? data.mediaId.value : this.mediaId,
      languageCode: data.languageCode.present
          ? data.languageCode.value
          : this.languageCode,
      title: data.title.present ? data.title.value : this.title,
      startMs: data.startMs.present ? data.startMs.value : this.startMs,
      endMs: data.endMs.present ? data.endMs.value : this.endMs,
      transcriptJson: data.transcriptJson.present
          ? data.transcriptJson.value
          : this.transcriptJson,
      audioBlobHash: data.audioBlobHash.present
          ? data.audioBlobHash.value
          : this.audioBlobHash,
      thumbBlobHash: data.thumbBlobHash.present
          ? data.thumbBlobHash.value
          : this.thumbBlobHash,
      isSourceDetached: data.isSourceDetached.present
          ? data.isSourceDetached.value
          : this.isSourceDetached,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Clip(')
          ..write('id: $id, ')
          ..write('mediaId: $mediaId, ')
          ..write('languageCode: $languageCode, ')
          ..write('title: $title, ')
          ..write('startMs: $startMs, ')
          ..write('endMs: $endMs, ')
          ..write('transcriptJson: $transcriptJson, ')
          ..write('audioBlobHash: $audioBlobHash, ')
          ..write('thumbBlobHash: $thumbBlobHash, ')
          ..write('isSourceDetached: $isSourceDetached, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      id,
      mediaId,
      languageCode,
      title,
      startMs,
      endMs,
      transcriptJson,
      audioBlobHash,
      thumbBlobHash,
      isSourceDetached,
      createdAt,
      updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Clip &&
          other.id == this.id &&
          other.mediaId == this.mediaId &&
          other.languageCode == this.languageCode &&
          other.title == this.title &&
          other.startMs == this.startMs &&
          other.endMs == this.endMs &&
          other.transcriptJson == this.transcriptJson &&
          other.audioBlobHash == this.audioBlobHash &&
          other.thumbBlobHash == this.thumbBlobHash &&
          other.isSourceDetached == this.isSourceDetached &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class ClipsCompanion extends UpdateCompanion<Clip> {
  final Value<String> id;
  final Value<String?> mediaId;
  final Value<String> languageCode;
  final Value<String> title;
  final Value<int> startMs;
  final Value<int> endMs;
  final Value<String> transcriptJson;
  final Value<String> audioBlobHash;
  final Value<String?> thumbBlobHash;
  final Value<bool> isSourceDetached;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const ClipsCompanion({
    this.id = const Value.absent(),
    this.mediaId = const Value.absent(),
    this.languageCode = const Value.absent(),
    this.title = const Value.absent(),
    this.startMs = const Value.absent(),
    this.endMs = const Value.absent(),
    this.transcriptJson = const Value.absent(),
    this.audioBlobHash = const Value.absent(),
    this.thumbBlobHash = const Value.absent(),
    this.isSourceDetached = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ClipsCompanion.insert({
    required String id,
    this.mediaId = const Value.absent(),
    required String languageCode,
    required String title,
    required int startMs,
    required int endMs,
    required String transcriptJson,
    required String audioBlobHash,
    this.thumbBlobHash = const Value.absent(),
    this.isSourceDetached = const Value.absent(),
    required int createdAt,
    required int updatedAt,
    this.rowid = const Value.absent(),
  })  : id = Value(id),
        languageCode = Value(languageCode),
        title = Value(title),
        startMs = Value(startMs),
        endMs = Value(endMs),
        transcriptJson = Value(transcriptJson),
        audioBlobHash = Value(audioBlobHash),
        createdAt = Value(createdAt),
        updatedAt = Value(updatedAt);
  static Insertable<Clip> custom({
    Expression<String>? id,
    Expression<String>? mediaId,
    Expression<String>? languageCode,
    Expression<String>? title,
    Expression<int>? startMs,
    Expression<int>? endMs,
    Expression<String>? transcriptJson,
    Expression<String>? audioBlobHash,
    Expression<String>? thumbBlobHash,
    Expression<bool>? isSourceDetached,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (mediaId != null) 'media_id': mediaId,
      if (languageCode != null) 'language_code': languageCode,
      if (title != null) 'title': title,
      if (startMs != null) 'start_ms': startMs,
      if (endMs != null) 'end_ms': endMs,
      if (transcriptJson != null) 'transcript_json': transcriptJson,
      if (audioBlobHash != null) 'audio_blob_hash': audioBlobHash,
      if (thumbBlobHash != null) 'thumb_blob_hash': thumbBlobHash,
      if (isSourceDetached != null) 'is_source_detached': isSourceDetached,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ClipsCompanion copyWith(
      {Value<String>? id,
      Value<String?>? mediaId,
      Value<String>? languageCode,
      Value<String>? title,
      Value<int>? startMs,
      Value<int>? endMs,
      Value<String>? transcriptJson,
      Value<String>? audioBlobHash,
      Value<String?>? thumbBlobHash,
      Value<bool>? isSourceDetached,
      Value<int>? createdAt,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return ClipsCompanion(
      id: id ?? this.id,
      mediaId: mediaId ?? this.mediaId,
      languageCode: languageCode ?? this.languageCode,
      title: title ?? this.title,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      transcriptJson: transcriptJson ?? this.transcriptJson,
      audioBlobHash: audioBlobHash ?? this.audioBlobHash,
      thumbBlobHash: thumbBlobHash ?? this.thumbBlobHash,
      isSourceDetached: isSourceDetached ?? this.isSourceDetached,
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
    if (mediaId.present) {
      map['media_id'] = Variable<String>(mediaId.value);
    }
    if (languageCode.present) {
      map['language_code'] = Variable<String>(languageCode.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (startMs.present) {
      map['start_ms'] = Variable<int>(startMs.value);
    }
    if (endMs.present) {
      map['end_ms'] = Variable<int>(endMs.value);
    }
    if (transcriptJson.present) {
      map['transcript_json'] = Variable<String>(transcriptJson.value);
    }
    if (audioBlobHash.present) {
      map['audio_blob_hash'] = Variable<String>(audioBlobHash.value);
    }
    if (thumbBlobHash.present) {
      map['thumb_blob_hash'] = Variable<String>(thumbBlobHash.value);
    }
    if (isSourceDetached.present) {
      map['is_source_detached'] = Variable<bool>(isSourceDetached.value);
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
    return (StringBuffer('ClipsCompanion(')
          ..write('id: $id, ')
          ..write('mediaId: $mediaId, ')
          ..write('languageCode: $languageCode, ')
          ..write('title: $title, ')
          ..write('startMs: $startMs, ')
          ..write('endMs: $endMs, ')
          ..write('transcriptJson: $transcriptJson, ')
          ..write('audioBlobHash: $audioBlobHash, ')
          ..write('thumbBlobHash: $thumbBlobHash, ')
          ..write('isSourceDetached: $isSourceDetached, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FlashcardsTable extends Flashcards
    with TableInfo<$FlashcardsTable, Flashcard> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FlashcardsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
      'id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _languageCodeMeta =
      const VerificationMeta('languageCode');
  @override
  late final GeneratedColumn<String> languageCode = GeneratedColumn<String>(
      'language_code', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _cardTypeMeta =
      const VerificationMeta('cardType');
  @override
  late final GeneratedColumn<String> cardType = GeneratedColumn<String>(
      'card_type', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _frontTextMeta =
      const VerificationMeta('frontText');
  @override
  late final GeneratedColumn<String> frontText = GeneratedColumn<String>(
      'front_text', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _backMeaningMeta =
      const VerificationMeta('backMeaning');
  @override
  late final GeneratedColumn<String> backMeaning = GeneratedColumn<String>(
      'back_meaning', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _contextSentenceMeta =
      const VerificationMeta('contextSentence');
  @override
  late final GeneratedColumn<String> contextSentence = GeneratedColumn<String>(
      'context_sentence', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _contextTransMeta =
      const VerificationMeta('contextTrans');
  @override
  late final GeneratedColumn<String> contextTrans = GeneratedColumn<String>(
      'context_trans', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _mediaIdMeta =
      const VerificationMeta('mediaId');
  @override
  late final GeneratedColumn<String> mediaId = GeneratedColumn<String>(
      'media_id', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _clipIdMeta = const VerificationMeta('clipId');
  @override
  late final GeneratedColumn<String> clipId = GeneratedColumn<String>(
      'clip_id', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _timestampMsMeta =
      const VerificationMeta('timestampMs');
  @override
  late final GeneratedColumn<int> timestampMs = GeneratedColumn<int>(
      'timestamp_ms', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _audioBlobHashMeta =
      const VerificationMeta('audioBlobHash');
  @override
  late final GeneratedColumn<String> audioBlobHash = GeneratedColumn<String>(
      'audio_blob_hash', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _thumbBlobHashMeta =
      const VerificationMeta('thumbBlobHash');
  @override
  late final GeneratedColumn<String> thumbBlobHash = GeneratedColumn<String>(
      'thumb_blob_hash', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _cefrLevelMeta =
      const VerificationMeta('cefrLevel');
  @override
  late final GeneratedColumn<String> cefrLevel = GeneratedColumn<String>(
      'cefr_level', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
      'status', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant('active'));
  static const VerificationMeta _fsrsStabilityMeta =
      const VerificationMeta('fsrsStability');
  @override
  late final GeneratedColumn<double> fsrsStability = GeneratedColumn<double>(
      'fsrs_stability', aliasedName, false,
      type: DriftSqlType.double,
      requiredDuringInsert: false,
      defaultValue: const Constant(0.0));
  static const VerificationMeta _fsrsDifficultyMeta =
      const VerificationMeta('fsrsDifficulty');
  @override
  late final GeneratedColumn<double> fsrsDifficulty = GeneratedColumn<double>(
      'fsrs_difficulty', aliasedName, false,
      type: DriftSqlType.double,
      requiredDuringInsert: false,
      defaultValue: const Constant(0.0));
  static const VerificationMeta _dueAtMeta = const VerificationMeta('dueAt');
  @override
  late final GeneratedColumn<int> dueAt = GeneratedColumn<int>(
      'due_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _repsMeta = const VerificationMeta('reps');
  @override
  late final GeneratedColumn<int> reps = GeneratedColumn<int>(
      'reps', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _lapsesMeta = const VerificationMeta('lapses');
  @override
  late final GeneratedColumn<int> lapses = GeneratedColumn<int>(
      'lapses', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _updatedAtMeta =
      const VerificationMeta('updatedAt');
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
      'updated_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [
        id,
        languageCode,
        cardType,
        frontText,
        backMeaning,
        contextSentence,
        contextTrans,
        mediaId,
        clipId,
        timestampMs,
        audioBlobHash,
        thumbBlobHash,
        cefrLevel,
        status,
        fsrsStability,
        fsrsDifficulty,
        dueAt,
        reps,
        lapses,
        updatedAt
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'flashcards';
  @override
  VerificationContext validateIntegrity(Insertable<Flashcard> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('language_code')) {
      context.handle(
          _languageCodeMeta,
          languageCode.isAcceptableOrUnknown(
              data['language_code']!, _languageCodeMeta));
    } else if (isInserting) {
      context.missing(_languageCodeMeta);
    }
    if (data.containsKey('card_type')) {
      context.handle(_cardTypeMeta,
          cardType.isAcceptableOrUnknown(data['card_type']!, _cardTypeMeta));
    } else if (isInserting) {
      context.missing(_cardTypeMeta);
    }
    if (data.containsKey('front_text')) {
      context.handle(_frontTextMeta,
          frontText.isAcceptableOrUnknown(data['front_text']!, _frontTextMeta));
    } else if (isInserting) {
      context.missing(_frontTextMeta);
    }
    if (data.containsKey('back_meaning')) {
      context.handle(
          _backMeaningMeta,
          backMeaning.isAcceptableOrUnknown(
              data['back_meaning']!, _backMeaningMeta));
    }
    if (data.containsKey('context_sentence')) {
      context.handle(
          _contextSentenceMeta,
          contextSentence.isAcceptableOrUnknown(
              data['context_sentence']!, _contextSentenceMeta));
    }
    if (data.containsKey('context_trans')) {
      context.handle(
          _contextTransMeta,
          contextTrans.isAcceptableOrUnknown(
              data['context_trans']!, _contextTransMeta));
    }
    if (data.containsKey('media_id')) {
      context.handle(_mediaIdMeta,
          mediaId.isAcceptableOrUnknown(data['media_id']!, _mediaIdMeta));
    }
    if (data.containsKey('clip_id')) {
      context.handle(_clipIdMeta,
          clipId.isAcceptableOrUnknown(data['clip_id']!, _clipIdMeta));
    }
    if (data.containsKey('timestamp_ms')) {
      context.handle(
          _timestampMsMeta,
          timestampMs.isAcceptableOrUnknown(
              data['timestamp_ms']!, _timestampMsMeta));
    }
    if (data.containsKey('audio_blob_hash')) {
      context.handle(
          _audioBlobHashMeta,
          audioBlobHash.isAcceptableOrUnknown(
              data['audio_blob_hash']!, _audioBlobHashMeta));
    }
    if (data.containsKey('thumb_blob_hash')) {
      context.handle(
          _thumbBlobHashMeta,
          thumbBlobHash.isAcceptableOrUnknown(
              data['thumb_blob_hash']!, _thumbBlobHashMeta));
    }
    if (data.containsKey('cefr_level')) {
      context.handle(_cefrLevelMeta,
          cefrLevel.isAcceptableOrUnknown(data['cefr_level']!, _cefrLevelMeta));
    }
    if (data.containsKey('status')) {
      context.handle(_statusMeta,
          status.isAcceptableOrUnknown(data['status']!, _statusMeta));
    }
    if (data.containsKey('fsrs_stability')) {
      context.handle(
          _fsrsStabilityMeta,
          fsrsStability.isAcceptableOrUnknown(
              data['fsrs_stability']!, _fsrsStabilityMeta));
    }
    if (data.containsKey('fsrs_difficulty')) {
      context.handle(
          _fsrsDifficultyMeta,
          fsrsDifficulty.isAcceptableOrUnknown(
              data['fsrs_difficulty']!, _fsrsDifficultyMeta));
    }
    if (data.containsKey('due_at')) {
      context.handle(
          _dueAtMeta, dueAt.isAcceptableOrUnknown(data['due_at']!, _dueAtMeta));
    } else if (isInserting) {
      context.missing(_dueAtMeta);
    }
    if (data.containsKey('reps')) {
      context.handle(
          _repsMeta, reps.isAcceptableOrUnknown(data['reps']!, _repsMeta));
    }
    if (data.containsKey('lapses')) {
      context.handle(_lapsesMeta,
          lapses.isAcceptableOrUnknown(data['lapses']!, _lapsesMeta));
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
  Flashcard map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Flashcard(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      languageCode: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}language_code'])!,
      cardType: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}card_type'])!,
      frontText: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}front_text'])!,
      backMeaning: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}back_meaning']),
      contextSentence: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}context_sentence']),
      contextTrans: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}context_trans']),
      mediaId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}media_id']),
      clipId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}clip_id']),
      timestampMs: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}timestamp_ms']),
      audioBlobHash: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}audio_blob_hash']),
      thumbBlobHash: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}thumb_blob_hash']),
      cefrLevel: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}cefr_level']),
      status: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}status'])!,
      fsrsStability: attachedDatabase.typeMapping
          .read(DriftSqlType.double, data['${effectivePrefix}fsrs_stability'])!,
      fsrsDifficulty: attachedDatabase.typeMapping.read(
          DriftSqlType.double, data['${effectivePrefix}fsrs_difficulty'])!,
      dueAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}due_at'])!,
      reps: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}reps'])!,
      lapses: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}lapses'])!,
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}updated_at'])!,
    );
  }

  @override
  $FlashcardsTable createAlias(String alias) {
    return $FlashcardsTable(attachedDatabase, alias);
  }
}

class Flashcard extends DataClass implements Insertable<Flashcard> {
  final String id;
  final String languageCode;
  final String cardType;
  final String frontText;
  final String? backMeaning;
  final String? contextSentence;
  final String? contextTrans;
  final String? mediaId;
  final String? clipId;
  final int? timestampMs;
  final String? audioBlobHash;
  final String? thumbBlobHash;
  final String? cefrLevel;
  final String status;
  final double fsrsStability;
  final double fsrsDifficulty;
  final int dueAt;
  final int reps;
  final int lapses;
  final int updatedAt;
  const Flashcard(
      {required this.id,
      required this.languageCode,
      required this.cardType,
      required this.frontText,
      this.backMeaning,
      this.contextSentence,
      this.contextTrans,
      this.mediaId,
      this.clipId,
      this.timestampMs,
      this.audioBlobHash,
      this.thumbBlobHash,
      this.cefrLevel,
      required this.status,
      required this.fsrsStability,
      required this.fsrsDifficulty,
      required this.dueAt,
      required this.reps,
      required this.lapses,
      required this.updatedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['language_code'] = Variable<String>(languageCode);
    map['card_type'] = Variable<String>(cardType);
    map['front_text'] = Variable<String>(frontText);
    if (!nullToAbsent || backMeaning != null) {
      map['back_meaning'] = Variable<String>(backMeaning);
    }
    if (!nullToAbsent || contextSentence != null) {
      map['context_sentence'] = Variable<String>(contextSentence);
    }
    if (!nullToAbsent || contextTrans != null) {
      map['context_trans'] = Variable<String>(contextTrans);
    }
    if (!nullToAbsent || mediaId != null) {
      map['media_id'] = Variable<String>(mediaId);
    }
    if (!nullToAbsent || clipId != null) {
      map['clip_id'] = Variable<String>(clipId);
    }
    if (!nullToAbsent || timestampMs != null) {
      map['timestamp_ms'] = Variable<int>(timestampMs);
    }
    if (!nullToAbsent || audioBlobHash != null) {
      map['audio_blob_hash'] = Variable<String>(audioBlobHash);
    }
    if (!nullToAbsent || thumbBlobHash != null) {
      map['thumb_blob_hash'] = Variable<String>(thumbBlobHash);
    }
    if (!nullToAbsent || cefrLevel != null) {
      map['cefr_level'] = Variable<String>(cefrLevel);
    }
    map['status'] = Variable<String>(status);
    map['fsrs_stability'] = Variable<double>(fsrsStability);
    map['fsrs_difficulty'] = Variable<double>(fsrsDifficulty);
    map['due_at'] = Variable<int>(dueAt);
    map['reps'] = Variable<int>(reps);
    map['lapses'] = Variable<int>(lapses);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  FlashcardsCompanion toCompanion(bool nullToAbsent) {
    return FlashcardsCompanion(
      id: Value(id),
      languageCode: Value(languageCode),
      cardType: Value(cardType),
      frontText: Value(frontText),
      backMeaning: backMeaning == null && nullToAbsent
          ? const Value.absent()
          : Value(backMeaning),
      contextSentence: contextSentence == null && nullToAbsent
          ? const Value.absent()
          : Value(contextSentence),
      contextTrans: contextTrans == null && nullToAbsent
          ? const Value.absent()
          : Value(contextTrans),
      mediaId: mediaId == null && nullToAbsent
          ? const Value.absent()
          : Value(mediaId),
      clipId:
          clipId == null && nullToAbsent ? const Value.absent() : Value(clipId),
      timestampMs: timestampMs == null && nullToAbsent
          ? const Value.absent()
          : Value(timestampMs),
      audioBlobHash: audioBlobHash == null && nullToAbsent
          ? const Value.absent()
          : Value(audioBlobHash),
      thumbBlobHash: thumbBlobHash == null && nullToAbsent
          ? const Value.absent()
          : Value(thumbBlobHash),
      cefrLevel: cefrLevel == null && nullToAbsent
          ? const Value.absent()
          : Value(cefrLevel),
      status: Value(status),
      fsrsStability: Value(fsrsStability),
      fsrsDifficulty: Value(fsrsDifficulty),
      dueAt: Value(dueAt),
      reps: Value(reps),
      lapses: Value(lapses),
      updatedAt: Value(updatedAt),
    );
  }

  factory Flashcard.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Flashcard(
      id: serializer.fromJson<String>(json['id']),
      languageCode: serializer.fromJson<String>(json['languageCode']),
      cardType: serializer.fromJson<String>(json['cardType']),
      frontText: serializer.fromJson<String>(json['frontText']),
      backMeaning: serializer.fromJson<String?>(json['backMeaning']),
      contextSentence: serializer.fromJson<String?>(json['contextSentence']),
      contextTrans: serializer.fromJson<String?>(json['contextTrans']),
      mediaId: serializer.fromJson<String?>(json['mediaId']),
      clipId: serializer.fromJson<String?>(json['clipId']),
      timestampMs: serializer.fromJson<int?>(json['timestampMs']),
      audioBlobHash: serializer.fromJson<String?>(json['audioBlobHash']),
      thumbBlobHash: serializer.fromJson<String?>(json['thumbBlobHash']),
      cefrLevel: serializer.fromJson<String?>(json['cefrLevel']),
      status: serializer.fromJson<String>(json['status']),
      fsrsStability: serializer.fromJson<double>(json['fsrsStability']),
      fsrsDifficulty: serializer.fromJson<double>(json['fsrsDifficulty']),
      dueAt: serializer.fromJson<int>(json['dueAt']),
      reps: serializer.fromJson<int>(json['reps']),
      lapses: serializer.fromJson<int>(json['lapses']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'languageCode': serializer.toJson<String>(languageCode),
      'cardType': serializer.toJson<String>(cardType),
      'frontText': serializer.toJson<String>(frontText),
      'backMeaning': serializer.toJson<String?>(backMeaning),
      'contextSentence': serializer.toJson<String?>(contextSentence),
      'contextTrans': serializer.toJson<String?>(contextTrans),
      'mediaId': serializer.toJson<String?>(mediaId),
      'clipId': serializer.toJson<String?>(clipId),
      'timestampMs': serializer.toJson<int?>(timestampMs),
      'audioBlobHash': serializer.toJson<String?>(audioBlobHash),
      'thumbBlobHash': serializer.toJson<String?>(thumbBlobHash),
      'cefrLevel': serializer.toJson<String?>(cefrLevel),
      'status': serializer.toJson<String>(status),
      'fsrsStability': serializer.toJson<double>(fsrsStability),
      'fsrsDifficulty': serializer.toJson<double>(fsrsDifficulty),
      'dueAt': serializer.toJson<int>(dueAt),
      'reps': serializer.toJson<int>(reps),
      'lapses': serializer.toJson<int>(lapses),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  Flashcard copyWith(
          {String? id,
          String? languageCode,
          String? cardType,
          String? frontText,
          Value<String?> backMeaning = const Value.absent(),
          Value<String?> contextSentence = const Value.absent(),
          Value<String?> contextTrans = const Value.absent(),
          Value<String?> mediaId = const Value.absent(),
          Value<String?> clipId = const Value.absent(),
          Value<int?> timestampMs = const Value.absent(),
          Value<String?> audioBlobHash = const Value.absent(),
          Value<String?> thumbBlobHash = const Value.absent(),
          Value<String?> cefrLevel = const Value.absent(),
          String? status,
          double? fsrsStability,
          double? fsrsDifficulty,
          int? dueAt,
          int? reps,
          int? lapses,
          int? updatedAt}) =>
      Flashcard(
        id: id ?? this.id,
        languageCode: languageCode ?? this.languageCode,
        cardType: cardType ?? this.cardType,
        frontText: frontText ?? this.frontText,
        backMeaning: backMeaning.present ? backMeaning.value : this.backMeaning,
        contextSentence: contextSentence.present
            ? contextSentence.value
            : this.contextSentence,
        contextTrans:
            contextTrans.present ? contextTrans.value : this.contextTrans,
        mediaId: mediaId.present ? mediaId.value : this.mediaId,
        clipId: clipId.present ? clipId.value : this.clipId,
        timestampMs: timestampMs.present ? timestampMs.value : this.timestampMs,
        audioBlobHash:
            audioBlobHash.present ? audioBlobHash.value : this.audioBlobHash,
        thumbBlobHash:
            thumbBlobHash.present ? thumbBlobHash.value : this.thumbBlobHash,
        cefrLevel: cefrLevel.present ? cefrLevel.value : this.cefrLevel,
        status: status ?? this.status,
        fsrsStability: fsrsStability ?? this.fsrsStability,
        fsrsDifficulty: fsrsDifficulty ?? this.fsrsDifficulty,
        dueAt: dueAt ?? this.dueAt,
        reps: reps ?? this.reps,
        lapses: lapses ?? this.lapses,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  Flashcard copyWithCompanion(FlashcardsCompanion data) {
    return Flashcard(
      id: data.id.present ? data.id.value : this.id,
      languageCode: data.languageCode.present
          ? data.languageCode.value
          : this.languageCode,
      cardType: data.cardType.present ? data.cardType.value : this.cardType,
      frontText: data.frontText.present ? data.frontText.value : this.frontText,
      backMeaning:
          data.backMeaning.present ? data.backMeaning.value : this.backMeaning,
      contextSentence: data.contextSentence.present
          ? data.contextSentence.value
          : this.contextSentence,
      contextTrans: data.contextTrans.present
          ? data.contextTrans.value
          : this.contextTrans,
      mediaId: data.mediaId.present ? data.mediaId.value : this.mediaId,
      clipId: data.clipId.present ? data.clipId.value : this.clipId,
      timestampMs:
          data.timestampMs.present ? data.timestampMs.value : this.timestampMs,
      audioBlobHash: data.audioBlobHash.present
          ? data.audioBlobHash.value
          : this.audioBlobHash,
      thumbBlobHash: data.thumbBlobHash.present
          ? data.thumbBlobHash.value
          : this.thumbBlobHash,
      cefrLevel: data.cefrLevel.present ? data.cefrLevel.value : this.cefrLevel,
      status: data.status.present ? data.status.value : this.status,
      fsrsStability: data.fsrsStability.present
          ? data.fsrsStability.value
          : this.fsrsStability,
      fsrsDifficulty: data.fsrsDifficulty.present
          ? data.fsrsDifficulty.value
          : this.fsrsDifficulty,
      dueAt: data.dueAt.present ? data.dueAt.value : this.dueAt,
      reps: data.reps.present ? data.reps.value : this.reps,
      lapses: data.lapses.present ? data.lapses.value : this.lapses,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Flashcard(')
          ..write('id: $id, ')
          ..write('languageCode: $languageCode, ')
          ..write('cardType: $cardType, ')
          ..write('frontText: $frontText, ')
          ..write('backMeaning: $backMeaning, ')
          ..write('contextSentence: $contextSentence, ')
          ..write('contextTrans: $contextTrans, ')
          ..write('mediaId: $mediaId, ')
          ..write('clipId: $clipId, ')
          ..write('timestampMs: $timestampMs, ')
          ..write('audioBlobHash: $audioBlobHash, ')
          ..write('thumbBlobHash: $thumbBlobHash, ')
          ..write('cefrLevel: $cefrLevel, ')
          ..write('status: $status, ')
          ..write('fsrsStability: $fsrsStability, ')
          ..write('fsrsDifficulty: $fsrsDifficulty, ')
          ..write('dueAt: $dueAt, ')
          ..write('reps: $reps, ')
          ..write('lapses: $lapses, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      id,
      languageCode,
      cardType,
      frontText,
      backMeaning,
      contextSentence,
      contextTrans,
      mediaId,
      clipId,
      timestampMs,
      audioBlobHash,
      thumbBlobHash,
      cefrLevel,
      status,
      fsrsStability,
      fsrsDifficulty,
      dueAt,
      reps,
      lapses,
      updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Flashcard &&
          other.id == this.id &&
          other.languageCode == this.languageCode &&
          other.cardType == this.cardType &&
          other.frontText == this.frontText &&
          other.backMeaning == this.backMeaning &&
          other.contextSentence == this.contextSentence &&
          other.contextTrans == this.contextTrans &&
          other.mediaId == this.mediaId &&
          other.clipId == this.clipId &&
          other.timestampMs == this.timestampMs &&
          other.audioBlobHash == this.audioBlobHash &&
          other.thumbBlobHash == this.thumbBlobHash &&
          other.cefrLevel == this.cefrLevel &&
          other.status == this.status &&
          other.fsrsStability == this.fsrsStability &&
          other.fsrsDifficulty == this.fsrsDifficulty &&
          other.dueAt == this.dueAt &&
          other.reps == this.reps &&
          other.lapses == this.lapses &&
          other.updatedAt == this.updatedAt);
}

class FlashcardsCompanion extends UpdateCompanion<Flashcard> {
  final Value<String> id;
  final Value<String> languageCode;
  final Value<String> cardType;
  final Value<String> frontText;
  final Value<String?> backMeaning;
  final Value<String?> contextSentence;
  final Value<String?> contextTrans;
  final Value<String?> mediaId;
  final Value<String?> clipId;
  final Value<int?> timestampMs;
  final Value<String?> audioBlobHash;
  final Value<String?> thumbBlobHash;
  final Value<String?> cefrLevel;
  final Value<String> status;
  final Value<double> fsrsStability;
  final Value<double> fsrsDifficulty;
  final Value<int> dueAt;
  final Value<int> reps;
  final Value<int> lapses;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const FlashcardsCompanion({
    this.id = const Value.absent(),
    this.languageCode = const Value.absent(),
    this.cardType = const Value.absent(),
    this.frontText = const Value.absent(),
    this.backMeaning = const Value.absent(),
    this.contextSentence = const Value.absent(),
    this.contextTrans = const Value.absent(),
    this.mediaId = const Value.absent(),
    this.clipId = const Value.absent(),
    this.timestampMs = const Value.absent(),
    this.audioBlobHash = const Value.absent(),
    this.thumbBlobHash = const Value.absent(),
    this.cefrLevel = const Value.absent(),
    this.status = const Value.absent(),
    this.fsrsStability = const Value.absent(),
    this.fsrsDifficulty = const Value.absent(),
    this.dueAt = const Value.absent(),
    this.reps = const Value.absent(),
    this.lapses = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FlashcardsCompanion.insert({
    required String id,
    required String languageCode,
    required String cardType,
    required String frontText,
    this.backMeaning = const Value.absent(),
    this.contextSentence = const Value.absent(),
    this.contextTrans = const Value.absent(),
    this.mediaId = const Value.absent(),
    this.clipId = const Value.absent(),
    this.timestampMs = const Value.absent(),
    this.audioBlobHash = const Value.absent(),
    this.thumbBlobHash = const Value.absent(),
    this.cefrLevel = const Value.absent(),
    this.status = const Value.absent(),
    this.fsrsStability = const Value.absent(),
    this.fsrsDifficulty = const Value.absent(),
    required int dueAt,
    this.reps = const Value.absent(),
    this.lapses = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  })  : id = Value(id),
        languageCode = Value(languageCode),
        cardType = Value(cardType),
        frontText = Value(frontText),
        dueAt = Value(dueAt),
        updatedAt = Value(updatedAt);
  static Insertable<Flashcard> custom({
    Expression<String>? id,
    Expression<String>? languageCode,
    Expression<String>? cardType,
    Expression<String>? frontText,
    Expression<String>? backMeaning,
    Expression<String>? contextSentence,
    Expression<String>? contextTrans,
    Expression<String>? mediaId,
    Expression<String>? clipId,
    Expression<int>? timestampMs,
    Expression<String>? audioBlobHash,
    Expression<String>? thumbBlobHash,
    Expression<String>? cefrLevel,
    Expression<String>? status,
    Expression<double>? fsrsStability,
    Expression<double>? fsrsDifficulty,
    Expression<int>? dueAt,
    Expression<int>? reps,
    Expression<int>? lapses,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (languageCode != null) 'language_code': languageCode,
      if (cardType != null) 'card_type': cardType,
      if (frontText != null) 'front_text': frontText,
      if (backMeaning != null) 'back_meaning': backMeaning,
      if (contextSentence != null) 'context_sentence': contextSentence,
      if (contextTrans != null) 'context_trans': contextTrans,
      if (mediaId != null) 'media_id': mediaId,
      if (clipId != null) 'clip_id': clipId,
      if (timestampMs != null) 'timestamp_ms': timestampMs,
      if (audioBlobHash != null) 'audio_blob_hash': audioBlobHash,
      if (thumbBlobHash != null) 'thumb_blob_hash': thumbBlobHash,
      if (cefrLevel != null) 'cefr_level': cefrLevel,
      if (status != null) 'status': status,
      if (fsrsStability != null) 'fsrs_stability': fsrsStability,
      if (fsrsDifficulty != null) 'fsrs_difficulty': fsrsDifficulty,
      if (dueAt != null) 'due_at': dueAt,
      if (reps != null) 'reps': reps,
      if (lapses != null) 'lapses': lapses,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FlashcardsCompanion copyWith(
      {Value<String>? id,
      Value<String>? languageCode,
      Value<String>? cardType,
      Value<String>? frontText,
      Value<String?>? backMeaning,
      Value<String?>? contextSentence,
      Value<String?>? contextTrans,
      Value<String?>? mediaId,
      Value<String?>? clipId,
      Value<int?>? timestampMs,
      Value<String?>? audioBlobHash,
      Value<String?>? thumbBlobHash,
      Value<String?>? cefrLevel,
      Value<String>? status,
      Value<double>? fsrsStability,
      Value<double>? fsrsDifficulty,
      Value<int>? dueAt,
      Value<int>? reps,
      Value<int>? lapses,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return FlashcardsCompanion(
      id: id ?? this.id,
      languageCode: languageCode ?? this.languageCode,
      cardType: cardType ?? this.cardType,
      frontText: frontText ?? this.frontText,
      backMeaning: backMeaning ?? this.backMeaning,
      contextSentence: contextSentence ?? this.contextSentence,
      contextTrans: contextTrans ?? this.contextTrans,
      mediaId: mediaId ?? this.mediaId,
      clipId: clipId ?? this.clipId,
      timestampMs: timestampMs ?? this.timestampMs,
      audioBlobHash: audioBlobHash ?? this.audioBlobHash,
      thumbBlobHash: thumbBlobHash ?? this.thumbBlobHash,
      cefrLevel: cefrLevel ?? this.cefrLevel,
      status: status ?? this.status,
      fsrsStability: fsrsStability ?? this.fsrsStability,
      fsrsDifficulty: fsrsDifficulty ?? this.fsrsDifficulty,
      dueAt: dueAt ?? this.dueAt,
      reps: reps ?? this.reps,
      lapses: lapses ?? this.lapses,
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
    if (languageCode.present) {
      map['language_code'] = Variable<String>(languageCode.value);
    }
    if (cardType.present) {
      map['card_type'] = Variable<String>(cardType.value);
    }
    if (frontText.present) {
      map['front_text'] = Variable<String>(frontText.value);
    }
    if (backMeaning.present) {
      map['back_meaning'] = Variable<String>(backMeaning.value);
    }
    if (contextSentence.present) {
      map['context_sentence'] = Variable<String>(contextSentence.value);
    }
    if (contextTrans.present) {
      map['context_trans'] = Variable<String>(contextTrans.value);
    }
    if (mediaId.present) {
      map['media_id'] = Variable<String>(mediaId.value);
    }
    if (clipId.present) {
      map['clip_id'] = Variable<String>(clipId.value);
    }
    if (timestampMs.present) {
      map['timestamp_ms'] = Variable<int>(timestampMs.value);
    }
    if (audioBlobHash.present) {
      map['audio_blob_hash'] = Variable<String>(audioBlobHash.value);
    }
    if (thumbBlobHash.present) {
      map['thumb_blob_hash'] = Variable<String>(thumbBlobHash.value);
    }
    if (cefrLevel.present) {
      map['cefr_level'] = Variable<String>(cefrLevel.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (fsrsStability.present) {
      map['fsrs_stability'] = Variable<double>(fsrsStability.value);
    }
    if (fsrsDifficulty.present) {
      map['fsrs_difficulty'] = Variable<double>(fsrsDifficulty.value);
    }
    if (dueAt.present) {
      map['due_at'] = Variable<int>(dueAt.value);
    }
    if (reps.present) {
      map['reps'] = Variable<int>(reps.value);
    }
    if (lapses.present) {
      map['lapses'] = Variable<int>(lapses.value);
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
    return (StringBuffer('FlashcardsCompanion(')
          ..write('id: $id, ')
          ..write('languageCode: $languageCode, ')
          ..write('cardType: $cardType, ')
          ..write('frontText: $frontText, ')
          ..write('backMeaning: $backMeaning, ')
          ..write('contextSentence: $contextSentence, ')
          ..write('contextTrans: $contextTrans, ')
          ..write('mediaId: $mediaId, ')
          ..write('clipId: $clipId, ')
          ..write('timestampMs: $timestampMs, ')
          ..write('audioBlobHash: $audioBlobHash, ')
          ..write('thumbBlobHash: $thumbBlobHash, ')
          ..write('cefrLevel: $cefrLevel, ')
          ..write('status: $status, ')
          ..write('fsrsStability: $fsrsStability, ')
          ..write('fsrsDifficulty: $fsrsDifficulty, ')
          ..write('dueAt: $dueAt, ')
          ..write('reps: $reps, ')
          ..write('lapses: $lapses, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ReviewLogsTable extends ReviewLogs
    with TableInfo<$ReviewLogsTable, ReviewLog> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ReviewLogsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
      'id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _cardIdMeta = const VerificationMeta('cardId');
  @override
  late final GeneratedColumn<String> cardId = GeneratedColumn<String>(
      'card_id', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: true,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'REFERENCES flashcards (id) ON DELETE CASCADE'));
  static const VerificationMeta _sourceModuleMeta =
      const VerificationMeta('sourceModule');
  @override
  late final GeneratedColumn<String> sourceModule = GeneratedColumn<String>(
      'source_module', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _ratingMeta = const VerificationMeta('rating');
  @override
  late final GeneratedColumn<int> rating = GeneratedColumn<int>(
      'rating', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _elapsedMsMeta =
      const VerificationMeta('elapsedMs');
  @override
  late final GeneratedColumn<int> elapsedMs = GeneratedColumn<int>(
      'elapsed_ms', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _reviewedAtMeta =
      const VerificationMeta('reviewedAt');
  @override
  late final GeneratedColumn<int> reviewedAt = GeneratedColumn<int>(
      'reviewed_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns =>
      [id, cardId, sourceModule, rating, elapsedMs, reviewedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'review_logs';
  @override
  VerificationContext validateIntegrity(Insertable<ReviewLog> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('card_id')) {
      context.handle(_cardIdMeta,
          cardId.isAcceptableOrUnknown(data['card_id']!, _cardIdMeta));
    } else if (isInserting) {
      context.missing(_cardIdMeta);
    }
    if (data.containsKey('source_module')) {
      context.handle(
          _sourceModuleMeta,
          sourceModule.isAcceptableOrUnknown(
              data['source_module']!, _sourceModuleMeta));
    } else if (isInserting) {
      context.missing(_sourceModuleMeta);
    }
    if (data.containsKey('rating')) {
      context.handle(_ratingMeta,
          rating.isAcceptableOrUnknown(data['rating']!, _ratingMeta));
    } else if (isInserting) {
      context.missing(_ratingMeta);
    }
    if (data.containsKey('elapsed_ms')) {
      context.handle(_elapsedMsMeta,
          elapsedMs.isAcceptableOrUnknown(data['elapsed_ms']!, _elapsedMsMeta));
    }
    if (data.containsKey('reviewed_at')) {
      context.handle(
          _reviewedAtMeta,
          reviewedAt.isAcceptableOrUnknown(
              data['reviewed_at']!, _reviewedAtMeta));
    } else if (isInserting) {
      context.missing(_reviewedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ReviewLog map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ReviewLog(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      cardId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}card_id'])!,
      sourceModule: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}source_module'])!,
      rating: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}rating'])!,
      elapsedMs: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}elapsed_ms']),
      reviewedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}reviewed_at'])!,
    );
  }

  @override
  $ReviewLogsTable createAlias(String alias) {
    return $ReviewLogsTable(attachedDatabase, alias);
  }
}

class ReviewLog extends DataClass implements Insertable<ReviewLog> {
  final String id;
  final String cardId;
  final String sourceModule;
  final int rating;
  final int? elapsedMs;
  final int reviewedAt;
  const ReviewLog(
      {required this.id,
      required this.cardId,
      required this.sourceModule,
      required this.rating,
      this.elapsedMs,
      required this.reviewedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['card_id'] = Variable<String>(cardId);
    map['source_module'] = Variable<String>(sourceModule);
    map['rating'] = Variable<int>(rating);
    if (!nullToAbsent || elapsedMs != null) {
      map['elapsed_ms'] = Variable<int>(elapsedMs);
    }
    map['reviewed_at'] = Variable<int>(reviewedAt);
    return map;
  }

  ReviewLogsCompanion toCompanion(bool nullToAbsent) {
    return ReviewLogsCompanion(
      id: Value(id),
      cardId: Value(cardId),
      sourceModule: Value(sourceModule),
      rating: Value(rating),
      elapsedMs: elapsedMs == null && nullToAbsent
          ? const Value.absent()
          : Value(elapsedMs),
      reviewedAt: Value(reviewedAt),
    );
  }

  factory ReviewLog.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ReviewLog(
      id: serializer.fromJson<String>(json['id']),
      cardId: serializer.fromJson<String>(json['cardId']),
      sourceModule: serializer.fromJson<String>(json['sourceModule']),
      rating: serializer.fromJson<int>(json['rating']),
      elapsedMs: serializer.fromJson<int?>(json['elapsedMs']),
      reviewedAt: serializer.fromJson<int>(json['reviewedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'cardId': serializer.toJson<String>(cardId),
      'sourceModule': serializer.toJson<String>(sourceModule),
      'rating': serializer.toJson<int>(rating),
      'elapsedMs': serializer.toJson<int?>(elapsedMs),
      'reviewedAt': serializer.toJson<int>(reviewedAt),
    };
  }

  ReviewLog copyWith(
          {String? id,
          String? cardId,
          String? sourceModule,
          int? rating,
          Value<int?> elapsedMs = const Value.absent(),
          int? reviewedAt}) =>
      ReviewLog(
        id: id ?? this.id,
        cardId: cardId ?? this.cardId,
        sourceModule: sourceModule ?? this.sourceModule,
        rating: rating ?? this.rating,
        elapsedMs: elapsedMs.present ? elapsedMs.value : this.elapsedMs,
        reviewedAt: reviewedAt ?? this.reviewedAt,
      );
  ReviewLog copyWithCompanion(ReviewLogsCompanion data) {
    return ReviewLog(
      id: data.id.present ? data.id.value : this.id,
      cardId: data.cardId.present ? data.cardId.value : this.cardId,
      sourceModule: data.sourceModule.present
          ? data.sourceModule.value
          : this.sourceModule,
      rating: data.rating.present ? data.rating.value : this.rating,
      elapsedMs: data.elapsedMs.present ? data.elapsedMs.value : this.elapsedMs,
      reviewedAt:
          data.reviewedAt.present ? data.reviewedAt.value : this.reviewedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ReviewLog(')
          ..write('id: $id, ')
          ..write('cardId: $cardId, ')
          ..write('sourceModule: $sourceModule, ')
          ..write('rating: $rating, ')
          ..write('elapsedMs: $elapsedMs, ')
          ..write('reviewedAt: $reviewedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, cardId, sourceModule, rating, elapsedMs, reviewedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ReviewLog &&
          other.id == this.id &&
          other.cardId == this.cardId &&
          other.sourceModule == this.sourceModule &&
          other.rating == this.rating &&
          other.elapsedMs == this.elapsedMs &&
          other.reviewedAt == this.reviewedAt);
}

class ReviewLogsCompanion extends UpdateCompanion<ReviewLog> {
  final Value<String> id;
  final Value<String> cardId;
  final Value<String> sourceModule;
  final Value<int> rating;
  final Value<int?> elapsedMs;
  final Value<int> reviewedAt;
  final Value<int> rowid;
  const ReviewLogsCompanion({
    this.id = const Value.absent(),
    this.cardId = const Value.absent(),
    this.sourceModule = const Value.absent(),
    this.rating = const Value.absent(),
    this.elapsedMs = const Value.absent(),
    this.reviewedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ReviewLogsCompanion.insert({
    required String id,
    required String cardId,
    required String sourceModule,
    required int rating,
    this.elapsedMs = const Value.absent(),
    required int reviewedAt,
    this.rowid = const Value.absent(),
  })  : id = Value(id),
        cardId = Value(cardId),
        sourceModule = Value(sourceModule),
        rating = Value(rating),
        reviewedAt = Value(reviewedAt);
  static Insertable<ReviewLog> custom({
    Expression<String>? id,
    Expression<String>? cardId,
    Expression<String>? sourceModule,
    Expression<int>? rating,
    Expression<int>? elapsedMs,
    Expression<int>? reviewedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (cardId != null) 'card_id': cardId,
      if (sourceModule != null) 'source_module': sourceModule,
      if (rating != null) 'rating': rating,
      if (elapsedMs != null) 'elapsed_ms': elapsedMs,
      if (reviewedAt != null) 'reviewed_at': reviewedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ReviewLogsCompanion copyWith(
      {Value<String>? id,
      Value<String>? cardId,
      Value<String>? sourceModule,
      Value<int>? rating,
      Value<int?>? elapsedMs,
      Value<int>? reviewedAt,
      Value<int>? rowid}) {
    return ReviewLogsCompanion(
      id: id ?? this.id,
      cardId: cardId ?? this.cardId,
      sourceModule: sourceModule ?? this.sourceModule,
      rating: rating ?? this.rating,
      elapsedMs: elapsedMs ?? this.elapsedMs,
      reviewedAt: reviewedAt ?? this.reviewedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (cardId.present) {
      map['card_id'] = Variable<String>(cardId.value);
    }
    if (sourceModule.present) {
      map['source_module'] = Variable<String>(sourceModule.value);
    }
    if (rating.present) {
      map['rating'] = Variable<int>(rating.value);
    }
    if (elapsedMs.present) {
      map['elapsed_ms'] = Variable<int>(elapsedMs.value);
    }
    if (reviewedAt.present) {
      map['reviewed_at'] = Variable<int>(reviewedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ReviewLogsCompanion(')
          ..write('id: $id, ')
          ..write('cardId: $cardId, ')
          ..write('sourceModule: $sourceModule, ')
          ..write('rating: $rating, ')
          ..write('elapsedMs: $elapsedMs, ')
          ..write('reviewedAt: $reviewedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LanguageProfilesTable extends LanguageProfiles
    with TableInfo<$LanguageProfilesTable, LanguageProfile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LanguageProfilesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _languageCodeMeta =
      const VerificationMeta('languageCode');
  @override
  late final GeneratedColumn<String> languageCode = GeneratedColumn<String>(
      'language_code', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _cefrLevelMeta =
      const VerificationMeta('cefrLevel');
  @override
  late final GeneratedColumn<String> cefrLevel = GeneratedColumn<String>(
      'cefr_level', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant('B1'));
  static const VerificationMeta _packInstalledMeta =
      const VerificationMeta('packInstalled');
  @override
  late final GeneratedColumn<bool> packInstalled = GeneratedColumn<bool>(
      'pack_installed', aliasedName, false,
      type: DriftSqlType.bool,
      requiredDuringInsert: false,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'CHECK ("pack_installed" IN (0, 1))'),
      defaultValue: const Constant(false));
  static const VerificationMeta _packVersionMeta =
      const VerificationMeta('packVersion');
  @override
  late final GeneratedColumn<String> packVersion = GeneratedColumn<String>(
      'pack_version', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _updatedAtMeta =
      const VerificationMeta('updatedAt');
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
      'updated_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns =>
      [languageCode, cefrLevel, packInstalled, packVersion, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'language_profiles';
  @override
  VerificationContext validateIntegrity(Insertable<LanguageProfile> instance,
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
    if (data.containsKey('cefr_level')) {
      context.handle(_cefrLevelMeta,
          cefrLevel.isAcceptableOrUnknown(data['cefr_level']!, _cefrLevelMeta));
    }
    if (data.containsKey('pack_installed')) {
      context.handle(
          _packInstalledMeta,
          packInstalled.isAcceptableOrUnknown(
              data['pack_installed']!, _packInstalledMeta));
    }
    if (data.containsKey('pack_version')) {
      context.handle(
          _packVersionMeta,
          packVersion.isAcceptableOrUnknown(
              data['pack_version']!, _packVersionMeta));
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
  LanguageProfile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LanguageProfile(
      languageCode: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}language_code'])!,
      cefrLevel: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}cefr_level'])!,
      packInstalled: attachedDatabase.typeMapping
          .read(DriftSqlType.bool, data['${effectivePrefix}pack_installed'])!,
      packVersion: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}pack_version']),
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}updated_at'])!,
    );
  }

  @override
  $LanguageProfilesTable createAlias(String alias) {
    return $LanguageProfilesTable(attachedDatabase, alias);
  }
}

class LanguageProfile extends DataClass implements Insertable<LanguageProfile> {
  final String languageCode;
  final String cefrLevel;
  final bool packInstalled;
  final String? packVersion;
  final int updatedAt;
  const LanguageProfile(
      {required this.languageCode,
      required this.cefrLevel,
      required this.packInstalled,
      this.packVersion,
      required this.updatedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['language_code'] = Variable<String>(languageCode);
    map['cefr_level'] = Variable<String>(cefrLevel);
    map['pack_installed'] = Variable<bool>(packInstalled);
    if (!nullToAbsent || packVersion != null) {
      map['pack_version'] = Variable<String>(packVersion);
    }
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  LanguageProfilesCompanion toCompanion(bool nullToAbsent) {
    return LanguageProfilesCompanion(
      languageCode: Value(languageCode),
      cefrLevel: Value(cefrLevel),
      packInstalled: Value(packInstalled),
      packVersion: packVersion == null && nullToAbsent
          ? const Value.absent()
          : Value(packVersion),
      updatedAt: Value(updatedAt),
    );
  }

  factory LanguageProfile.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LanguageProfile(
      languageCode: serializer.fromJson<String>(json['languageCode']),
      cefrLevel: serializer.fromJson<String>(json['cefrLevel']),
      packInstalled: serializer.fromJson<bool>(json['packInstalled']),
      packVersion: serializer.fromJson<String?>(json['packVersion']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'languageCode': serializer.toJson<String>(languageCode),
      'cefrLevel': serializer.toJson<String>(cefrLevel),
      'packInstalled': serializer.toJson<bool>(packInstalled),
      'packVersion': serializer.toJson<String?>(packVersion),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  LanguageProfile copyWith(
          {String? languageCode,
          String? cefrLevel,
          bool? packInstalled,
          Value<String?> packVersion = const Value.absent(),
          int? updatedAt}) =>
      LanguageProfile(
        languageCode: languageCode ?? this.languageCode,
        cefrLevel: cefrLevel ?? this.cefrLevel,
        packInstalled: packInstalled ?? this.packInstalled,
        packVersion: packVersion.present ? packVersion.value : this.packVersion,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  LanguageProfile copyWithCompanion(LanguageProfilesCompanion data) {
    return LanguageProfile(
      languageCode: data.languageCode.present
          ? data.languageCode.value
          : this.languageCode,
      cefrLevel: data.cefrLevel.present ? data.cefrLevel.value : this.cefrLevel,
      packInstalled: data.packInstalled.present
          ? data.packInstalled.value
          : this.packInstalled,
      packVersion:
          data.packVersion.present ? data.packVersion.value : this.packVersion,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LanguageProfile(')
          ..write('languageCode: $languageCode, ')
          ..write('cefrLevel: $cefrLevel, ')
          ..write('packInstalled: $packInstalled, ')
          ..write('packVersion: $packVersion, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      languageCode, cefrLevel, packInstalled, packVersion, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LanguageProfile &&
          other.languageCode == this.languageCode &&
          other.cefrLevel == this.cefrLevel &&
          other.packInstalled == this.packInstalled &&
          other.packVersion == this.packVersion &&
          other.updatedAt == this.updatedAt);
}

class LanguageProfilesCompanion extends UpdateCompanion<LanguageProfile> {
  final Value<String> languageCode;
  final Value<String> cefrLevel;
  final Value<bool> packInstalled;
  final Value<String?> packVersion;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const LanguageProfilesCompanion({
    this.languageCode = const Value.absent(),
    this.cefrLevel = const Value.absent(),
    this.packInstalled = const Value.absent(),
    this.packVersion = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LanguageProfilesCompanion.insert({
    required String languageCode,
    this.cefrLevel = const Value.absent(),
    this.packInstalled = const Value.absent(),
    this.packVersion = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  })  : languageCode = Value(languageCode),
        updatedAt = Value(updatedAt);
  static Insertable<LanguageProfile> custom({
    Expression<String>? languageCode,
    Expression<String>? cefrLevel,
    Expression<bool>? packInstalled,
    Expression<String>? packVersion,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (languageCode != null) 'language_code': languageCode,
      if (cefrLevel != null) 'cefr_level': cefrLevel,
      if (packInstalled != null) 'pack_installed': packInstalled,
      if (packVersion != null) 'pack_version': packVersion,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LanguageProfilesCompanion copyWith(
      {Value<String>? languageCode,
      Value<String>? cefrLevel,
      Value<bool>? packInstalled,
      Value<String?>? packVersion,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return LanguageProfilesCompanion(
      languageCode: languageCode ?? this.languageCode,
      cefrLevel: cefrLevel ?? this.cefrLevel,
      packInstalled: packInstalled ?? this.packInstalled,
      packVersion: packVersion ?? this.packVersion,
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
    if (cefrLevel.present) {
      map['cefr_level'] = Variable<String>(cefrLevel.value);
    }
    if (packInstalled.present) {
      map['pack_installed'] = Variable<bool>(packInstalled.value);
    }
    if (packVersion.present) {
      map['pack_version'] = Variable<String>(packVersion.value);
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
    return (StringBuffer('LanguageProfilesCompanion(')
          ..write('languageCode: $languageCode, ')
          ..write('cefrLevel: $cefrLevel, ')
          ..write('packInstalled: $packInstalled, ')
          ..write('packVersion: $packVersion, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SyncOpsTable extends SyncOps with TableInfo<$SyncOpsTable, SyncOp> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SyncOpsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _localSeqMeta =
      const VerificationMeta('localSeq');
  @override
  late final GeneratedColumn<int> localSeq = GeneratedColumn<int>(
      'local_seq', aliasedName, false,
      hasAutoIncrement: true,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultConstraints:
          GeneratedColumn.constraintIsAlways('PRIMARY KEY AUTOINCREMENT'));
  static const VerificationMeta _opIdMeta = const VerificationMeta('opId');
  @override
  late final GeneratedColumn<String> opId = GeneratedColumn<String>(
      'op_id', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: true,
      defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'));
  static const VerificationMeta _deviceIdMeta =
      const VerificationMeta('deviceId');
  @override
  late final GeneratedColumn<String> deviceId = GeneratedColumn<String>(
      'device_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _entityTypeMeta =
      const VerificationMeta('entityType');
  @override
  late final GeneratedColumn<String> entityType = GeneratedColumn<String>(
      'entity_type', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _entityIdMeta =
      const VerificationMeta('entityId');
  @override
  late final GeneratedColumn<String> entityId = GeneratedColumn<String>(
      'entity_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _opTypeMeta = const VerificationMeta('opType');
  @override
  late final GeneratedColumn<String> opType = GeneratedColumn<String>(
      'op_type', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _payloadJsonMeta =
      const VerificationMeta('payloadJson');
  @override
  late final GeneratedColumn<String> payloadJson = GeneratedColumn<String>(
      'payload_json', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _pushedCursorMeta =
      const VerificationMeta('pushedCursor');
  @override
  late final GeneratedColumn<int> pushedCursor = GeneratedColumn<int>(
      'pushed_cursor', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _createdAtMeta =
      const VerificationMeta('createdAt');
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
      'created_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [
        localSeq,
        opId,
        deviceId,
        entityType,
        entityId,
        opType,
        payloadJson,
        pushedCursor,
        createdAt
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sync_ops';
  @override
  VerificationContext validateIntegrity(Insertable<SyncOp> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('local_seq')) {
      context.handle(_localSeqMeta,
          localSeq.isAcceptableOrUnknown(data['local_seq']!, _localSeqMeta));
    }
    if (data.containsKey('op_id')) {
      context.handle(
          _opIdMeta, opId.isAcceptableOrUnknown(data['op_id']!, _opIdMeta));
    } else if (isInserting) {
      context.missing(_opIdMeta);
    }
    if (data.containsKey('device_id')) {
      context.handle(_deviceIdMeta,
          deviceId.isAcceptableOrUnknown(data['device_id']!, _deviceIdMeta));
    } else if (isInserting) {
      context.missing(_deviceIdMeta);
    }
    if (data.containsKey('entity_type')) {
      context.handle(
          _entityTypeMeta,
          entityType.isAcceptableOrUnknown(
              data['entity_type']!, _entityTypeMeta));
    } else if (isInserting) {
      context.missing(_entityTypeMeta);
    }
    if (data.containsKey('entity_id')) {
      context.handle(_entityIdMeta,
          entityId.isAcceptableOrUnknown(data['entity_id']!, _entityIdMeta));
    } else if (isInserting) {
      context.missing(_entityIdMeta);
    }
    if (data.containsKey('op_type')) {
      context.handle(_opTypeMeta,
          opType.isAcceptableOrUnknown(data['op_type']!, _opTypeMeta));
    } else if (isInserting) {
      context.missing(_opTypeMeta);
    }
    if (data.containsKey('payload_json')) {
      context.handle(
          _payloadJsonMeta,
          payloadJson.isAcceptableOrUnknown(
              data['payload_json']!, _payloadJsonMeta));
    } else if (isInserting) {
      context.missing(_payloadJsonMeta);
    }
    if (data.containsKey('pushed_cursor')) {
      context.handle(
          _pushedCursorMeta,
          pushedCursor.isAcceptableOrUnknown(
              data['pushed_cursor']!, _pushedCursorMeta));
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
  Set<GeneratedColumn> get $primaryKey => {localSeq};
  @override
  SyncOp map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SyncOp(
      localSeq: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}local_seq'])!,
      opId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}op_id'])!,
      deviceId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}device_id'])!,
      entityType: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}entity_type'])!,
      entityId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}entity_id'])!,
      opType: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}op_type'])!,
      payloadJson: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}payload_json'])!,
      pushedCursor: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}pushed_cursor'])!,
      createdAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}created_at'])!,
    );
  }

  @override
  $SyncOpsTable createAlias(String alias) {
    return $SyncOpsTable(attachedDatabase, alias);
  }
}

class SyncOp extends DataClass implements Insertable<SyncOp> {
  final int localSeq;
  final String opId;
  final String deviceId;
  final String entityType;
  final String entityId;
  final String opType;
  final String payloadJson;
  final int pushedCursor;
  final int createdAt;
  const SyncOp(
      {required this.localSeq,
      required this.opId,
      required this.deviceId,
      required this.entityType,
      required this.entityId,
      required this.opType,
      required this.payloadJson,
      required this.pushedCursor,
      required this.createdAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['local_seq'] = Variable<int>(localSeq);
    map['op_id'] = Variable<String>(opId);
    map['device_id'] = Variable<String>(deviceId);
    map['entity_type'] = Variable<String>(entityType);
    map['entity_id'] = Variable<String>(entityId);
    map['op_type'] = Variable<String>(opType);
    map['payload_json'] = Variable<String>(payloadJson);
    map['pushed_cursor'] = Variable<int>(pushedCursor);
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  SyncOpsCompanion toCompanion(bool nullToAbsent) {
    return SyncOpsCompanion(
      localSeq: Value(localSeq),
      opId: Value(opId),
      deviceId: Value(deviceId),
      entityType: Value(entityType),
      entityId: Value(entityId),
      opType: Value(opType),
      payloadJson: Value(payloadJson),
      pushedCursor: Value(pushedCursor),
      createdAt: Value(createdAt),
    );
  }

  factory SyncOp.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SyncOp(
      localSeq: serializer.fromJson<int>(json['localSeq']),
      opId: serializer.fromJson<String>(json['opId']),
      deviceId: serializer.fromJson<String>(json['deviceId']),
      entityType: serializer.fromJson<String>(json['entityType']),
      entityId: serializer.fromJson<String>(json['entityId']),
      opType: serializer.fromJson<String>(json['opType']),
      payloadJson: serializer.fromJson<String>(json['payloadJson']),
      pushedCursor: serializer.fromJson<int>(json['pushedCursor']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'localSeq': serializer.toJson<int>(localSeq),
      'opId': serializer.toJson<String>(opId),
      'deviceId': serializer.toJson<String>(deviceId),
      'entityType': serializer.toJson<String>(entityType),
      'entityId': serializer.toJson<String>(entityId),
      'opType': serializer.toJson<String>(opType),
      'payloadJson': serializer.toJson<String>(payloadJson),
      'pushedCursor': serializer.toJson<int>(pushedCursor),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  SyncOp copyWith(
          {int? localSeq,
          String? opId,
          String? deviceId,
          String? entityType,
          String? entityId,
          String? opType,
          String? payloadJson,
          int? pushedCursor,
          int? createdAt}) =>
      SyncOp(
        localSeq: localSeq ?? this.localSeq,
        opId: opId ?? this.opId,
        deviceId: deviceId ?? this.deviceId,
        entityType: entityType ?? this.entityType,
        entityId: entityId ?? this.entityId,
        opType: opType ?? this.opType,
        payloadJson: payloadJson ?? this.payloadJson,
        pushedCursor: pushedCursor ?? this.pushedCursor,
        createdAt: createdAt ?? this.createdAt,
      );
  SyncOp copyWithCompanion(SyncOpsCompanion data) {
    return SyncOp(
      localSeq: data.localSeq.present ? data.localSeq.value : this.localSeq,
      opId: data.opId.present ? data.opId.value : this.opId,
      deviceId: data.deviceId.present ? data.deviceId.value : this.deviceId,
      entityType:
          data.entityType.present ? data.entityType.value : this.entityType,
      entityId: data.entityId.present ? data.entityId.value : this.entityId,
      opType: data.opType.present ? data.opType.value : this.opType,
      payloadJson:
          data.payloadJson.present ? data.payloadJson.value : this.payloadJson,
      pushedCursor: data.pushedCursor.present
          ? data.pushedCursor.value
          : this.pushedCursor,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SyncOp(')
          ..write('localSeq: $localSeq, ')
          ..write('opId: $opId, ')
          ..write('deviceId: $deviceId, ')
          ..write('entityType: $entityType, ')
          ..write('entityId: $entityId, ')
          ..write('opType: $opType, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('pushedCursor: $pushedCursor, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(localSeq, opId, deviceId, entityType,
      entityId, opType, payloadJson, pushedCursor, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SyncOp &&
          other.localSeq == this.localSeq &&
          other.opId == this.opId &&
          other.deviceId == this.deviceId &&
          other.entityType == this.entityType &&
          other.entityId == this.entityId &&
          other.opType == this.opType &&
          other.payloadJson == this.payloadJson &&
          other.pushedCursor == this.pushedCursor &&
          other.createdAt == this.createdAt);
}

class SyncOpsCompanion extends UpdateCompanion<SyncOp> {
  final Value<int> localSeq;
  final Value<String> opId;
  final Value<String> deviceId;
  final Value<String> entityType;
  final Value<String> entityId;
  final Value<String> opType;
  final Value<String> payloadJson;
  final Value<int> pushedCursor;
  final Value<int> createdAt;
  const SyncOpsCompanion({
    this.localSeq = const Value.absent(),
    this.opId = const Value.absent(),
    this.deviceId = const Value.absent(),
    this.entityType = const Value.absent(),
    this.entityId = const Value.absent(),
    this.opType = const Value.absent(),
    this.payloadJson = const Value.absent(),
    this.pushedCursor = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  SyncOpsCompanion.insert({
    this.localSeq = const Value.absent(),
    required String opId,
    required String deviceId,
    required String entityType,
    required String entityId,
    required String opType,
    required String payloadJson,
    this.pushedCursor = const Value.absent(),
    required int createdAt,
  })  : opId = Value(opId),
        deviceId = Value(deviceId),
        entityType = Value(entityType),
        entityId = Value(entityId),
        opType = Value(opType),
        payloadJson = Value(payloadJson),
        createdAt = Value(createdAt);
  static Insertable<SyncOp> custom({
    Expression<int>? localSeq,
    Expression<String>? opId,
    Expression<String>? deviceId,
    Expression<String>? entityType,
    Expression<String>? entityId,
    Expression<String>? opType,
    Expression<String>? payloadJson,
    Expression<int>? pushedCursor,
    Expression<int>? createdAt,
  }) {
    return RawValuesInsertable({
      if (localSeq != null) 'local_seq': localSeq,
      if (opId != null) 'op_id': opId,
      if (deviceId != null) 'device_id': deviceId,
      if (entityType != null) 'entity_type': entityType,
      if (entityId != null) 'entity_id': entityId,
      if (opType != null) 'op_type': opType,
      if (payloadJson != null) 'payload_json': payloadJson,
      if (pushedCursor != null) 'pushed_cursor': pushedCursor,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  SyncOpsCompanion copyWith(
      {Value<int>? localSeq,
      Value<String>? opId,
      Value<String>? deviceId,
      Value<String>? entityType,
      Value<String>? entityId,
      Value<String>? opType,
      Value<String>? payloadJson,
      Value<int>? pushedCursor,
      Value<int>? createdAt}) {
    return SyncOpsCompanion(
      localSeq: localSeq ?? this.localSeq,
      opId: opId ?? this.opId,
      deviceId: deviceId ?? this.deviceId,
      entityType: entityType ?? this.entityType,
      entityId: entityId ?? this.entityId,
      opType: opType ?? this.opType,
      payloadJson: payloadJson ?? this.payloadJson,
      pushedCursor: pushedCursor ?? this.pushedCursor,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (localSeq.present) {
      map['local_seq'] = Variable<int>(localSeq.value);
    }
    if (opId.present) {
      map['op_id'] = Variable<String>(opId.value);
    }
    if (deviceId.present) {
      map['device_id'] = Variable<String>(deviceId.value);
    }
    if (entityType.present) {
      map['entity_type'] = Variable<String>(entityType.value);
    }
    if (entityId.present) {
      map['entity_id'] = Variable<String>(entityId.value);
    }
    if (opType.present) {
      map['op_type'] = Variable<String>(opType.value);
    }
    if (payloadJson.present) {
      map['payload_json'] = Variable<String>(payloadJson.value);
    }
    if (pushedCursor.present) {
      map['pushed_cursor'] = Variable<int>(pushedCursor.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SyncOpsCompanion(')
          ..write('localSeq: $localSeq, ')
          ..write('opId: $opId, ')
          ..write('deviceId: $deviceId, ')
          ..write('entityType: $entityType, ')
          ..write('entityId: $entityId, ')
          ..write('opType: $opType, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('pushedCursor: $pushedCursor, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class $CustomGroupsTable extends CustomGroups
    with TableInfo<$CustomGroupsTable, CustomGroup> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CustomGroupsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
      'id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
      'title', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: true,
      defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'));
  static const VerificationMeta _sortOrderMeta =
      const VerificationMeta('sortOrder');
  @override
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
      'sort_order', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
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
  List<GeneratedColumn> get $columns =>
      [id, title, sortOrder, createdAt, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'custom_groups';
  @override
  VerificationContext validateIntegrity(Insertable<CustomGroup> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
          _titleMeta, title.isAcceptableOrUnknown(data['title']!, _titleMeta));
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('sort_order')) {
      context.handle(_sortOrderMeta,
          sortOrder.isAcceptableOrUnknown(data['sort_order']!, _sortOrderMeta));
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
  CustomGroup map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CustomGroup(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      title: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}title'])!,
      sortOrder: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}sort_order'])!,
      createdAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}created_at'])!,
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}updated_at'])!,
    );
  }

  @override
  $CustomGroupsTable createAlias(String alias) {
    return $CustomGroupsTable(attachedDatabase, alias);
  }
}

class CustomGroup extends DataClass implements Insertable<CustomGroup> {
  final String id;
  final String title;
  final int sortOrder;
  final int createdAt;
  final int updatedAt;
  const CustomGroup(
      {required this.id,
      required this.title,
      required this.sortOrder,
      required this.createdAt,
      required this.updatedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['title'] = Variable<String>(title);
    map['sort_order'] = Variable<int>(sortOrder);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  CustomGroupsCompanion toCompanion(bool nullToAbsent) {
    return CustomGroupsCompanion(
      id: Value(id),
      title: Value(title),
      sortOrder: Value(sortOrder),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory CustomGroup.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CustomGroup(
      id: serializer.fromJson<String>(json['id']),
      title: serializer.fromJson<String>(json['title']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'title': serializer.toJson<String>(title),
      'sortOrder': serializer.toJson<int>(sortOrder),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  CustomGroup copyWith(
          {String? id,
          String? title,
          int? sortOrder,
          int? createdAt,
          int? updatedAt}) =>
      CustomGroup(
        id: id ?? this.id,
        title: title ?? this.title,
        sortOrder: sortOrder ?? this.sortOrder,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  CustomGroup copyWithCompanion(CustomGroupsCompanion data) {
    return CustomGroup(
      id: data.id.present ? data.id.value : this.id,
      title: data.title.present ? data.title.value : this.title,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CustomGroup(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, title, sortOrder, createdAt, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CustomGroup &&
          other.id == this.id &&
          other.title == this.title &&
          other.sortOrder == this.sortOrder &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class CustomGroupsCompanion extends UpdateCompanion<CustomGroup> {
  final Value<String> id;
  final Value<String> title;
  final Value<int> sortOrder;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const CustomGroupsCompanion({
    this.id = const Value.absent(),
    this.title = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CustomGroupsCompanion.insert({
    required String id,
    required String title,
    this.sortOrder = const Value.absent(),
    required int createdAt,
    required int updatedAt,
    this.rowid = const Value.absent(),
  })  : id = Value(id),
        title = Value(title),
        createdAt = Value(createdAt),
        updatedAt = Value(updatedAt);
  static Insertable<CustomGroup> custom({
    Expression<String>? id,
    Expression<String>? title,
    Expression<int>? sortOrder,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (title != null) 'title': title,
      if (sortOrder != null) 'sort_order': sortOrder,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CustomGroupsCompanion copyWith(
      {Value<String>? id,
      Value<String>? title,
      Value<int>? sortOrder,
      Value<int>? createdAt,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return CustomGroupsCompanion(
      id: id ?? this.id,
      title: title ?? this.title,
      sortOrder: sortOrder ?? this.sortOrder,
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
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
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
    return (StringBuffer('CustomGroupsCompanion(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $CustomGroupMembersTable extends CustomGroupMembers
    with TableInfo<$CustomGroupMembersTable, CustomGroupMember> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CustomGroupMembersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
      'id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _groupIdMeta =
      const VerificationMeta('groupId');
  @override
  late final GeneratedColumn<String> groupId = GeneratedColumn<String>(
      'group_id', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: true,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'REFERENCES custom_groups (id) ON DELETE CASCADE'));
  static const VerificationMeta _memberKindMeta =
      const VerificationMeta('memberKind');
  @override
  late final GeneratedColumn<String> memberKind = GeneratedColumn<String>(
      'member_kind', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _memberIdMeta =
      const VerificationMeta('memberId');
  @override
  late final GeneratedColumn<String> memberId = GeneratedColumn<String>(
      'member_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _createdAtMeta =
      const VerificationMeta('createdAt');
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
      'created_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns =>
      [id, groupId, memberKind, memberId, createdAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'custom_group_members';
  @override
  VerificationContext validateIntegrity(Insertable<CustomGroupMember> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('group_id')) {
      context.handle(_groupIdMeta,
          groupId.isAcceptableOrUnknown(data['group_id']!, _groupIdMeta));
    } else if (isInserting) {
      context.missing(_groupIdMeta);
    }
    if (data.containsKey('member_kind')) {
      context.handle(
          _memberKindMeta,
          memberKind.isAcceptableOrUnknown(
              data['member_kind']!, _memberKindMeta));
    } else if (isInserting) {
      context.missing(_memberKindMeta);
    }
    if (data.containsKey('member_id')) {
      context.handle(_memberIdMeta,
          memberId.isAcceptableOrUnknown(data['member_id']!, _memberIdMeta));
    } else if (isInserting) {
      context.missing(_memberIdMeta);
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
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  List<Set<GeneratedColumn>> get uniqueKeys => [
        {groupId, memberKind, memberId},
      ];
  @override
  CustomGroupMember map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CustomGroupMember(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      groupId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}group_id'])!,
      memberKind: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}member_kind'])!,
      memberId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}member_id'])!,
      createdAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}created_at'])!,
    );
  }

  @override
  $CustomGroupMembersTable createAlias(String alias) {
    return $CustomGroupMembersTable(attachedDatabase, alias);
  }
}

class CustomGroupMember extends DataClass
    implements Insertable<CustomGroupMember> {
  final String id;
  final String groupId;
  final String memberKind;
  final String memberId;
  final int createdAt;
  const CustomGroupMember(
      {required this.id,
      required this.groupId,
      required this.memberKind,
      required this.memberId,
      required this.createdAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['group_id'] = Variable<String>(groupId);
    map['member_kind'] = Variable<String>(memberKind);
    map['member_id'] = Variable<String>(memberId);
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  CustomGroupMembersCompanion toCompanion(bool nullToAbsent) {
    return CustomGroupMembersCompanion(
      id: Value(id),
      groupId: Value(groupId),
      memberKind: Value(memberKind),
      memberId: Value(memberId),
      createdAt: Value(createdAt),
    );
  }

  factory CustomGroupMember.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CustomGroupMember(
      id: serializer.fromJson<String>(json['id']),
      groupId: serializer.fromJson<String>(json['groupId']),
      memberKind: serializer.fromJson<String>(json['memberKind']),
      memberId: serializer.fromJson<String>(json['memberId']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'groupId': serializer.toJson<String>(groupId),
      'memberKind': serializer.toJson<String>(memberKind),
      'memberId': serializer.toJson<String>(memberId),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  CustomGroupMember copyWith(
          {String? id,
          String? groupId,
          String? memberKind,
          String? memberId,
          int? createdAt}) =>
      CustomGroupMember(
        id: id ?? this.id,
        groupId: groupId ?? this.groupId,
        memberKind: memberKind ?? this.memberKind,
        memberId: memberId ?? this.memberId,
        createdAt: createdAt ?? this.createdAt,
      );
  CustomGroupMember copyWithCompanion(CustomGroupMembersCompanion data) {
    return CustomGroupMember(
      id: data.id.present ? data.id.value : this.id,
      groupId: data.groupId.present ? data.groupId.value : this.groupId,
      memberKind:
          data.memberKind.present ? data.memberKind.value : this.memberKind,
      memberId: data.memberId.present ? data.memberId.value : this.memberId,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CustomGroupMember(')
          ..write('id: $id, ')
          ..write('groupId: $groupId, ')
          ..write('memberKind: $memberKind, ')
          ..write('memberId: $memberId, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, groupId, memberKind, memberId, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CustomGroupMember &&
          other.id == this.id &&
          other.groupId == this.groupId &&
          other.memberKind == this.memberKind &&
          other.memberId == this.memberId &&
          other.createdAt == this.createdAt);
}

class CustomGroupMembersCompanion extends UpdateCompanion<CustomGroupMember> {
  final Value<String> id;
  final Value<String> groupId;
  final Value<String> memberKind;
  final Value<String> memberId;
  final Value<int> createdAt;
  final Value<int> rowid;
  const CustomGroupMembersCompanion({
    this.id = const Value.absent(),
    this.groupId = const Value.absent(),
    this.memberKind = const Value.absent(),
    this.memberId = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CustomGroupMembersCompanion.insert({
    required String id,
    required String groupId,
    required String memberKind,
    required String memberId,
    required int createdAt,
    this.rowid = const Value.absent(),
  })  : id = Value(id),
        groupId = Value(groupId),
        memberKind = Value(memberKind),
        memberId = Value(memberId),
        createdAt = Value(createdAt);
  static Insertable<CustomGroupMember> custom({
    Expression<String>? id,
    Expression<String>? groupId,
    Expression<String>? memberKind,
    Expression<String>? memberId,
    Expression<int>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (groupId != null) 'group_id': groupId,
      if (memberKind != null) 'member_kind': memberKind,
      if (memberId != null) 'member_id': memberId,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CustomGroupMembersCompanion copyWith(
      {Value<String>? id,
      Value<String>? groupId,
      Value<String>? memberKind,
      Value<String>? memberId,
      Value<int>? createdAt,
      Value<int>? rowid}) {
    return CustomGroupMembersCompanion(
      id: id ?? this.id,
      groupId: groupId ?? this.groupId,
      memberKind: memberKind ?? this.memberKind,
      memberId: memberId ?? this.memberId,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (groupId.present) {
      map['group_id'] = Variable<String>(groupId.value);
    }
    if (memberKind.present) {
      map['member_kind'] = Variable<String>(memberKind.value);
    }
    if (memberId.present) {
      map['member_id'] = Variable<String>(memberId.value);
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
    return (StringBuffer('CustomGroupMembersCompanion(')
          ..write('id: $id, ')
          ..write('groupId: $groupId, ')
          ..write('memberKind: $memberKind, ')
          ..write('memberId: $memberId, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DictationItemsTable extends DictationItems
    with TableInfo<$DictationItemsTable, DictationItem> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DictationItemsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
      'id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _languageCodeMeta =
      const VerificationMeta('languageCode');
  @override
  late final GeneratedColumn<String> languageCode = GeneratedColumn<String>(
      'language_code', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _sourceKindMeta =
      const VerificationMeta('sourceKind');
  @override
  late final GeneratedColumn<String> sourceKind = GeneratedColumn<String>(
      'source_kind', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _mediaIdMeta =
      const VerificationMeta('mediaId');
  @override
  late final GeneratedColumn<String> mediaId = GeneratedColumn<String>(
      'media_id', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _clipIdMeta = const VerificationMeta('clipId');
  @override
  late final GeneratedColumn<String> clipId = GeneratedColumn<String>(
      'clip_id', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _cueIndexMeta =
      const VerificationMeta('cueIndex');
  @override
  late final GeneratedColumn<int> cueIndex = GeneratedColumn<int>(
      'cue_index', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _sentenceTextMeta =
      const VerificationMeta('sentenceText');
  @override
  late final GeneratedColumn<String> sentenceText = GeneratedColumn<String>(
      'sentence_text', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _translationTextMeta =
      const VerificationMeta('translationText');
  @override
  late final GeneratedColumn<String> translationText = GeneratedColumn<String>(
      'translation_text', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _audioBlobHashMeta =
      const VerificationMeta('audioBlobHash');
  @override
  late final GeneratedColumn<String> audioBlobHash = GeneratedColumn<String>(
      'audio_blob_hash', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _mistakeCountMeta =
      const VerificationMeta('mistakeCount');
  @override
  late final GeneratedColumn<int> mistakeCount = GeneratedColumn<int>(
      'mistake_count', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _lastPracticedAtMeta =
      const VerificationMeta('lastPracticedAt');
  @override
  late final GeneratedColumn<int> lastPracticedAt = GeneratedColumn<int>(
      'last_practiced_at', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _updatedAtMeta =
      const VerificationMeta('updatedAt');
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
      'updated_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [
        id,
        languageCode,
        sourceKind,
        mediaId,
        clipId,
        cueIndex,
        sentenceText,
        translationText,
        audioBlobHash,
        mistakeCount,
        lastPracticedAt,
        updatedAt
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'dictation_items';
  @override
  VerificationContext validateIntegrity(Insertable<DictationItem> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('language_code')) {
      context.handle(
          _languageCodeMeta,
          languageCode.isAcceptableOrUnknown(
              data['language_code']!, _languageCodeMeta));
    } else if (isInserting) {
      context.missing(_languageCodeMeta);
    }
    if (data.containsKey('source_kind')) {
      context.handle(
          _sourceKindMeta,
          sourceKind.isAcceptableOrUnknown(
              data['source_kind']!, _sourceKindMeta));
    } else if (isInserting) {
      context.missing(_sourceKindMeta);
    }
    if (data.containsKey('media_id')) {
      context.handle(_mediaIdMeta,
          mediaId.isAcceptableOrUnknown(data['media_id']!, _mediaIdMeta));
    }
    if (data.containsKey('clip_id')) {
      context.handle(_clipIdMeta,
          clipId.isAcceptableOrUnknown(data['clip_id']!, _clipIdMeta));
    }
    if (data.containsKey('cue_index')) {
      context.handle(_cueIndexMeta,
          cueIndex.isAcceptableOrUnknown(data['cue_index']!, _cueIndexMeta));
    }
    if (data.containsKey('sentence_text')) {
      context.handle(
          _sentenceTextMeta,
          sentenceText.isAcceptableOrUnknown(
              data['sentence_text']!, _sentenceTextMeta));
    } else if (isInserting) {
      context.missing(_sentenceTextMeta);
    }
    if (data.containsKey('translation_text')) {
      context.handle(
          _translationTextMeta,
          translationText.isAcceptableOrUnknown(
              data['translation_text']!, _translationTextMeta));
    }
    if (data.containsKey('audio_blob_hash')) {
      context.handle(
          _audioBlobHashMeta,
          audioBlobHash.isAcceptableOrUnknown(
              data['audio_blob_hash']!, _audioBlobHashMeta));
    }
    if (data.containsKey('mistake_count')) {
      context.handle(
          _mistakeCountMeta,
          mistakeCount.isAcceptableOrUnknown(
              data['mistake_count']!, _mistakeCountMeta));
    }
    if (data.containsKey('last_practiced_at')) {
      context.handle(
          _lastPracticedAtMeta,
          lastPracticedAt.isAcceptableOrUnknown(
              data['last_practiced_at']!, _lastPracticedAtMeta));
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
  DictationItem map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DictationItem(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      languageCode: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}language_code'])!,
      sourceKind: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}source_kind'])!,
      mediaId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}media_id']),
      clipId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}clip_id']),
      cueIndex: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}cue_index']),
      sentenceText: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}sentence_text'])!,
      translationText: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}translation_text']),
      audioBlobHash: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}audio_blob_hash']),
      mistakeCount: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}mistake_count'])!,
      lastPracticedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}last_practiced_at']),
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}updated_at'])!,
    );
  }

  @override
  $DictationItemsTable createAlias(String alias) {
    return $DictationItemsTable(attachedDatabase, alias);
  }
}

class DictationItem extends DataClass implements Insertable<DictationItem> {
  final String id;
  final String languageCode;
  final String sourceKind;
  final String? mediaId;
  final String? clipId;
  final int? cueIndex;
  final String sentenceText;
  final String? translationText;
  final String? audioBlobHash;
  final int mistakeCount;
  final int? lastPracticedAt;
  final int updatedAt;
  const DictationItem(
      {required this.id,
      required this.languageCode,
      required this.sourceKind,
      this.mediaId,
      this.clipId,
      this.cueIndex,
      required this.sentenceText,
      this.translationText,
      this.audioBlobHash,
      required this.mistakeCount,
      this.lastPracticedAt,
      required this.updatedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['language_code'] = Variable<String>(languageCode);
    map['source_kind'] = Variable<String>(sourceKind);
    if (!nullToAbsent || mediaId != null) {
      map['media_id'] = Variable<String>(mediaId);
    }
    if (!nullToAbsent || clipId != null) {
      map['clip_id'] = Variable<String>(clipId);
    }
    if (!nullToAbsent || cueIndex != null) {
      map['cue_index'] = Variable<int>(cueIndex);
    }
    map['sentence_text'] = Variable<String>(sentenceText);
    if (!nullToAbsent || translationText != null) {
      map['translation_text'] = Variable<String>(translationText);
    }
    if (!nullToAbsent || audioBlobHash != null) {
      map['audio_blob_hash'] = Variable<String>(audioBlobHash);
    }
    map['mistake_count'] = Variable<int>(mistakeCount);
    if (!nullToAbsent || lastPracticedAt != null) {
      map['last_practiced_at'] = Variable<int>(lastPracticedAt);
    }
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  DictationItemsCompanion toCompanion(bool nullToAbsent) {
    return DictationItemsCompanion(
      id: Value(id),
      languageCode: Value(languageCode),
      sourceKind: Value(sourceKind),
      mediaId: mediaId == null && nullToAbsent
          ? const Value.absent()
          : Value(mediaId),
      clipId:
          clipId == null && nullToAbsent ? const Value.absent() : Value(clipId),
      cueIndex: cueIndex == null && nullToAbsent
          ? const Value.absent()
          : Value(cueIndex),
      sentenceText: Value(sentenceText),
      translationText: translationText == null && nullToAbsent
          ? const Value.absent()
          : Value(translationText),
      audioBlobHash: audioBlobHash == null && nullToAbsent
          ? const Value.absent()
          : Value(audioBlobHash),
      mistakeCount: Value(mistakeCount),
      lastPracticedAt: lastPracticedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastPracticedAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory DictationItem.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DictationItem(
      id: serializer.fromJson<String>(json['id']),
      languageCode: serializer.fromJson<String>(json['languageCode']),
      sourceKind: serializer.fromJson<String>(json['sourceKind']),
      mediaId: serializer.fromJson<String?>(json['mediaId']),
      clipId: serializer.fromJson<String?>(json['clipId']),
      cueIndex: serializer.fromJson<int?>(json['cueIndex']),
      sentenceText: serializer.fromJson<String>(json['sentenceText']),
      translationText: serializer.fromJson<String?>(json['translationText']),
      audioBlobHash: serializer.fromJson<String?>(json['audioBlobHash']),
      mistakeCount: serializer.fromJson<int>(json['mistakeCount']),
      lastPracticedAt: serializer.fromJson<int?>(json['lastPracticedAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'languageCode': serializer.toJson<String>(languageCode),
      'sourceKind': serializer.toJson<String>(sourceKind),
      'mediaId': serializer.toJson<String?>(mediaId),
      'clipId': serializer.toJson<String?>(clipId),
      'cueIndex': serializer.toJson<int?>(cueIndex),
      'sentenceText': serializer.toJson<String>(sentenceText),
      'translationText': serializer.toJson<String?>(translationText),
      'audioBlobHash': serializer.toJson<String?>(audioBlobHash),
      'mistakeCount': serializer.toJson<int>(mistakeCount),
      'lastPracticedAt': serializer.toJson<int?>(lastPracticedAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  DictationItem copyWith(
          {String? id,
          String? languageCode,
          String? sourceKind,
          Value<String?> mediaId = const Value.absent(),
          Value<String?> clipId = const Value.absent(),
          Value<int?> cueIndex = const Value.absent(),
          String? sentenceText,
          Value<String?> translationText = const Value.absent(),
          Value<String?> audioBlobHash = const Value.absent(),
          int? mistakeCount,
          Value<int?> lastPracticedAt = const Value.absent(),
          int? updatedAt}) =>
      DictationItem(
        id: id ?? this.id,
        languageCode: languageCode ?? this.languageCode,
        sourceKind: sourceKind ?? this.sourceKind,
        mediaId: mediaId.present ? mediaId.value : this.mediaId,
        clipId: clipId.present ? clipId.value : this.clipId,
        cueIndex: cueIndex.present ? cueIndex.value : this.cueIndex,
        sentenceText: sentenceText ?? this.sentenceText,
        translationText: translationText.present
            ? translationText.value
            : this.translationText,
        audioBlobHash:
            audioBlobHash.present ? audioBlobHash.value : this.audioBlobHash,
        mistakeCount: mistakeCount ?? this.mistakeCount,
        lastPracticedAt: lastPracticedAt.present
            ? lastPracticedAt.value
            : this.lastPracticedAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  DictationItem copyWithCompanion(DictationItemsCompanion data) {
    return DictationItem(
      id: data.id.present ? data.id.value : this.id,
      languageCode: data.languageCode.present
          ? data.languageCode.value
          : this.languageCode,
      sourceKind:
          data.sourceKind.present ? data.sourceKind.value : this.sourceKind,
      mediaId: data.mediaId.present ? data.mediaId.value : this.mediaId,
      clipId: data.clipId.present ? data.clipId.value : this.clipId,
      cueIndex: data.cueIndex.present ? data.cueIndex.value : this.cueIndex,
      sentenceText: data.sentenceText.present
          ? data.sentenceText.value
          : this.sentenceText,
      translationText: data.translationText.present
          ? data.translationText.value
          : this.translationText,
      audioBlobHash: data.audioBlobHash.present
          ? data.audioBlobHash.value
          : this.audioBlobHash,
      mistakeCount: data.mistakeCount.present
          ? data.mistakeCount.value
          : this.mistakeCount,
      lastPracticedAt: data.lastPracticedAt.present
          ? data.lastPracticedAt.value
          : this.lastPracticedAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DictationItem(')
          ..write('id: $id, ')
          ..write('languageCode: $languageCode, ')
          ..write('sourceKind: $sourceKind, ')
          ..write('mediaId: $mediaId, ')
          ..write('clipId: $clipId, ')
          ..write('cueIndex: $cueIndex, ')
          ..write('sentenceText: $sentenceText, ')
          ..write('translationText: $translationText, ')
          ..write('audioBlobHash: $audioBlobHash, ')
          ..write('mistakeCount: $mistakeCount, ')
          ..write('lastPracticedAt: $lastPracticedAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      id,
      languageCode,
      sourceKind,
      mediaId,
      clipId,
      cueIndex,
      sentenceText,
      translationText,
      audioBlobHash,
      mistakeCount,
      lastPracticedAt,
      updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DictationItem &&
          other.id == this.id &&
          other.languageCode == this.languageCode &&
          other.sourceKind == this.sourceKind &&
          other.mediaId == this.mediaId &&
          other.clipId == this.clipId &&
          other.cueIndex == this.cueIndex &&
          other.sentenceText == this.sentenceText &&
          other.translationText == this.translationText &&
          other.audioBlobHash == this.audioBlobHash &&
          other.mistakeCount == this.mistakeCount &&
          other.lastPracticedAt == this.lastPracticedAt &&
          other.updatedAt == this.updatedAt);
}

class DictationItemsCompanion extends UpdateCompanion<DictationItem> {
  final Value<String> id;
  final Value<String> languageCode;
  final Value<String> sourceKind;
  final Value<String?> mediaId;
  final Value<String?> clipId;
  final Value<int?> cueIndex;
  final Value<String> sentenceText;
  final Value<String?> translationText;
  final Value<String?> audioBlobHash;
  final Value<int> mistakeCount;
  final Value<int?> lastPracticedAt;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const DictationItemsCompanion({
    this.id = const Value.absent(),
    this.languageCode = const Value.absent(),
    this.sourceKind = const Value.absent(),
    this.mediaId = const Value.absent(),
    this.clipId = const Value.absent(),
    this.cueIndex = const Value.absent(),
    this.sentenceText = const Value.absent(),
    this.translationText = const Value.absent(),
    this.audioBlobHash = const Value.absent(),
    this.mistakeCount = const Value.absent(),
    this.lastPracticedAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DictationItemsCompanion.insert({
    required String id,
    required String languageCode,
    required String sourceKind,
    this.mediaId = const Value.absent(),
    this.clipId = const Value.absent(),
    this.cueIndex = const Value.absent(),
    required String sentenceText,
    this.translationText = const Value.absent(),
    this.audioBlobHash = const Value.absent(),
    this.mistakeCount = const Value.absent(),
    this.lastPracticedAt = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  })  : id = Value(id),
        languageCode = Value(languageCode),
        sourceKind = Value(sourceKind),
        sentenceText = Value(sentenceText),
        updatedAt = Value(updatedAt);
  static Insertable<DictationItem> custom({
    Expression<String>? id,
    Expression<String>? languageCode,
    Expression<String>? sourceKind,
    Expression<String>? mediaId,
    Expression<String>? clipId,
    Expression<int>? cueIndex,
    Expression<String>? sentenceText,
    Expression<String>? translationText,
    Expression<String>? audioBlobHash,
    Expression<int>? mistakeCount,
    Expression<int>? lastPracticedAt,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (languageCode != null) 'language_code': languageCode,
      if (sourceKind != null) 'source_kind': sourceKind,
      if (mediaId != null) 'media_id': mediaId,
      if (clipId != null) 'clip_id': clipId,
      if (cueIndex != null) 'cue_index': cueIndex,
      if (sentenceText != null) 'sentence_text': sentenceText,
      if (translationText != null) 'translation_text': translationText,
      if (audioBlobHash != null) 'audio_blob_hash': audioBlobHash,
      if (mistakeCount != null) 'mistake_count': mistakeCount,
      if (lastPracticedAt != null) 'last_practiced_at': lastPracticedAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DictationItemsCompanion copyWith(
      {Value<String>? id,
      Value<String>? languageCode,
      Value<String>? sourceKind,
      Value<String?>? mediaId,
      Value<String?>? clipId,
      Value<int?>? cueIndex,
      Value<String>? sentenceText,
      Value<String?>? translationText,
      Value<String?>? audioBlobHash,
      Value<int>? mistakeCount,
      Value<int?>? lastPracticedAt,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return DictationItemsCompanion(
      id: id ?? this.id,
      languageCode: languageCode ?? this.languageCode,
      sourceKind: sourceKind ?? this.sourceKind,
      mediaId: mediaId ?? this.mediaId,
      clipId: clipId ?? this.clipId,
      cueIndex: cueIndex ?? this.cueIndex,
      sentenceText: sentenceText ?? this.sentenceText,
      translationText: translationText ?? this.translationText,
      audioBlobHash: audioBlobHash ?? this.audioBlobHash,
      mistakeCount: mistakeCount ?? this.mistakeCount,
      lastPracticedAt: lastPracticedAt ?? this.lastPracticedAt,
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
    if (languageCode.present) {
      map['language_code'] = Variable<String>(languageCode.value);
    }
    if (sourceKind.present) {
      map['source_kind'] = Variable<String>(sourceKind.value);
    }
    if (mediaId.present) {
      map['media_id'] = Variable<String>(mediaId.value);
    }
    if (clipId.present) {
      map['clip_id'] = Variable<String>(clipId.value);
    }
    if (cueIndex.present) {
      map['cue_index'] = Variable<int>(cueIndex.value);
    }
    if (sentenceText.present) {
      map['sentence_text'] = Variable<String>(sentenceText.value);
    }
    if (translationText.present) {
      map['translation_text'] = Variable<String>(translationText.value);
    }
    if (audioBlobHash.present) {
      map['audio_blob_hash'] = Variable<String>(audioBlobHash.value);
    }
    if (mistakeCount.present) {
      map['mistake_count'] = Variable<int>(mistakeCount.value);
    }
    if (lastPracticedAt.present) {
      map['last_practiced_at'] = Variable<int>(lastPracticedAt.value);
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
    return (StringBuffer('DictationItemsCompanion(')
          ..write('id: $id, ')
          ..write('languageCode: $languageCode, ')
          ..write('sourceKind: $sourceKind, ')
          ..write('mediaId: $mediaId, ')
          ..write('clipId: $clipId, ')
          ..write('cueIndex: $cueIndex, ')
          ..write('sentenceText: $sentenceText, ')
          ..write('translationText: $translationText, ')
          ..write('audioBlobHash: $audioBlobHash, ')
          ..write('mistakeCount: $mistakeCount, ')
          ..write('lastPracticedAt: $lastPracticedAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AppSettingsTable extends AppSettings
    with TableInfo<$AppSettingsTable, AppSetting> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AppSettingsTable(this.attachedDatabase, [this._alias]);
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
  VerificationContext validateIntegrity(Insertable<AppSetting> instance,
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
  AppSetting map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AppSetting(
      key: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}key'])!,
      valueJson: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}value_json'])!,
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}updated_at'])!,
    );
  }

  @override
  $AppSettingsTable createAlias(String alias) {
    return $AppSettingsTable(attachedDatabase, alias);
  }
}

class AppSetting extends DataClass implements Insertable<AppSetting> {
  final String key;
  final String valueJson;
  final int updatedAt;
  const AppSetting(
      {required this.key, required this.valueJson, required this.updatedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value_json'] = Variable<String>(valueJson);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  AppSettingsCompanion toCompanion(bool nullToAbsent) {
    return AppSettingsCompanion(
      key: Value(key),
      valueJson: Value(valueJson),
      updatedAt: Value(updatedAt),
    );
  }

  factory AppSetting.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AppSetting(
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

  AppSetting copyWith({String? key, String? valueJson, int? updatedAt}) =>
      AppSetting(
        key: key ?? this.key,
        valueJson: valueJson ?? this.valueJson,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  AppSetting copyWithCompanion(AppSettingsCompanion data) {
    return AppSetting(
      key: data.key.present ? data.key.value : this.key,
      valueJson: data.valueJson.present ? data.valueJson.value : this.valueJson,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AppSetting(')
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
      (other is AppSetting &&
          other.key == this.key &&
          other.valueJson == this.valueJson &&
          other.updatedAt == this.updatedAt);
}

class AppSettingsCompanion extends UpdateCompanion<AppSetting> {
  final Value<String> key;
  final Value<String> valueJson;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const AppSettingsCompanion({
    this.key = const Value.absent(),
    this.valueJson = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AppSettingsCompanion.insert({
    required String key,
    required String valueJson,
    required int updatedAt,
    this.rowid = const Value.absent(),
  })  : key = Value(key),
        valueJson = Value(valueJson),
        updatedAt = Value(updatedAt);
  static Insertable<AppSetting> custom({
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

  AppSettingsCompanion copyWith(
      {Value<String>? key,
      Value<String>? valueJson,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return AppSettingsCompanion(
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
    return (StringBuffer('AppSettingsCompanion(')
          ..write('key: $key, ')
          ..write('valueJson: $valueJson, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ServiceProviderInstancesTable extends ServiceProviderInstances
    with TableInfo<$ServiceProviderInstancesTable, ServiceProviderInstanceRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ServiceProviderInstancesTable(this.attachedDatabase, [this._alias]);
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
      Insertable<ServiceProviderInstanceRow> instance,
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
  ServiceProviderInstanceRow map(Map<String, dynamic> data,
      {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ServiceProviderInstanceRow(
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
  $ServiceProviderInstancesTable createAlias(String alias) {
    return $ServiceProviderInstancesTable(attachedDatabase, alias);
  }
}

class ServiceProviderInstanceRow extends DataClass
    implements Insertable<ServiceProviderInstanceRow> {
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
  const ServiceProviderInstanceRow(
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

  ServiceProviderInstancesCompanion toCompanion(bool nullToAbsent) {
    return ServiceProviderInstancesCompanion(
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

  factory ServiceProviderInstanceRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ServiceProviderInstanceRow(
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

  ServiceProviderInstanceRow copyWith(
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
      ServiceProviderInstanceRow(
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
  ServiceProviderInstanceRow copyWithCompanion(
      ServiceProviderInstancesCompanion data) {
    return ServiceProviderInstanceRow(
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
    return (StringBuffer('ServiceProviderInstanceRow(')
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
      (other is ServiceProviderInstanceRow &&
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

class ServiceProviderInstancesCompanion
    extends UpdateCompanion<ServiceProviderInstanceRow> {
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
  const ServiceProviderInstancesCompanion({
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
  ServiceProviderInstancesCompanion.insert({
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
  static Insertable<ServiceProviderInstanceRow> custom({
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

  ServiceProviderInstancesCompanion copyWith(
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
    return ServiceProviderInstancesCompanion(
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
    return (StringBuffer('ServiceProviderInstancesCompanion(')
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

class $ServiceSecretsTable extends ServiceSecrets
    with TableInfo<$ServiceSecretsTable, ServiceSecret> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ServiceSecretsTable(this.attachedDatabase, [this._alias]);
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
  VerificationContext validateIntegrity(Insertable<ServiceSecret> instance,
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
  ServiceSecret map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ServiceSecret(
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
  $ServiceSecretsTable createAlias(String alias) {
    return $ServiceSecretsTable(attachedDatabase, alias);
  }
}

class ServiceSecret extends DataClass implements Insertable<ServiceSecret> {
  final String secretRef;
  final int cipherVersion;
  final Uint8List ciphertextBlob;
  final int updatedAt;
  const ServiceSecret(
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

  ServiceSecretsCompanion toCompanion(bool nullToAbsent) {
    return ServiceSecretsCompanion(
      secretRef: Value(secretRef),
      cipherVersion: Value(cipherVersion),
      ciphertextBlob: Value(ciphertextBlob),
      updatedAt: Value(updatedAt),
    );
  }

  factory ServiceSecret.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ServiceSecret(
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

  ServiceSecret copyWith(
          {String? secretRef,
          int? cipherVersion,
          Uint8List? ciphertextBlob,
          int? updatedAt}) =>
      ServiceSecret(
        secretRef: secretRef ?? this.secretRef,
        cipherVersion: cipherVersion ?? this.cipherVersion,
        ciphertextBlob: ciphertextBlob ?? this.ciphertextBlob,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  ServiceSecret copyWithCompanion(ServiceSecretsCompanion data) {
    return ServiceSecret(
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
    return (StringBuffer('ServiceSecret(')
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
      (other is ServiceSecret &&
          other.secretRef == this.secretRef &&
          other.cipherVersion == this.cipherVersion &&
          $driftBlobEquality.equals(
              other.ciphertextBlob, this.ciphertextBlob) &&
          other.updatedAt == this.updatedAt);
}

class ServiceSecretsCompanion extends UpdateCompanion<ServiceSecret> {
  final Value<String> secretRef;
  final Value<int> cipherVersion;
  final Value<Uint8List> ciphertextBlob;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const ServiceSecretsCompanion({
    this.secretRef = const Value.absent(),
    this.cipherVersion = const Value.absent(),
    this.ciphertextBlob = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ServiceSecretsCompanion.insert({
    required String secretRef,
    this.cipherVersion = const Value.absent(),
    required Uint8List ciphertextBlob,
    required int updatedAt,
    this.rowid = const Value.absent(),
  })  : secretRef = Value(secretRef),
        ciphertextBlob = Value(ciphertextBlob),
        updatedAt = Value(updatedAt);
  static Insertable<ServiceSecret> custom({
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

  ServiceSecretsCompanion copyWith(
      {Value<String>? secretRef,
      Value<int>? cipherVersion,
      Value<Uint8List>? ciphertextBlob,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return ServiceSecretsCompanion(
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
    return (StringBuffer('ServiceSecretsCompanion(')
          ..write('secretRef: $secretRef, ')
          ..write('cipherVersion: $cipherVersion, ')
          ..write('ciphertextBlob: $ciphertextBlob, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $RemoteJobsTable extends RemoteJobs
    with TableInfo<$RemoteJobsTable, RemoteJob> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RemoteJobsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _jobIdMeta = const VerificationMeta('jobId');
  @override
  late final GeneratedColumn<String> jobId = GeneratedColumn<String>(
      'job_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _requesterDeviceIdMeta =
      const VerificationMeta('requesterDeviceId');
  @override
  late final GeneratedColumn<String> requesterDeviceId =
      GeneratedColumn<String>('requester_device_id', aliasedName, false,
          type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _serviceTypeIdMeta =
      const VerificationMeta('serviceTypeId');
  @override
  late final GeneratedColumn<String> serviceTypeId = GeneratedColumn<String>(
      'service_type_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _manifestIdMeta =
      const VerificationMeta('manifestId');
  @override
  late final GeneratedColumn<String> manifestId = GeneratedColumn<String>(
      'manifest_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
      'status', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _progressFractionMeta =
      const VerificationMeta('progressFraction');
  @override
  late final GeneratedColumn<double> progressFraction = GeneratedColumn<double>(
      'progress_fraction', aliasedName, false,
      type: DriftSqlType.double,
      requiredDuringInsert: false,
      defaultValue: const Constant(0.0));
  static const VerificationMeta _resultMediaIdMeta =
      const VerificationMeta('resultMediaId');
  @override
  late final GeneratedColumn<String> resultMediaId = GeneratedColumn<String>(
      'result_media_id', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _errorCodeMeta =
      const VerificationMeta('errorCode');
  @override
  late final GeneratedColumn<String> errorCode = GeneratedColumn<String>(
      'error_code', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _createdAtMeta =
      const VerificationMeta('createdAt');
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
      'created_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _expiresAtMeta =
      const VerificationMeta('expiresAt');
  @override
  late final GeneratedColumn<int> expiresAt = GeneratedColumn<int>(
      'expires_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [
        jobId,
        requesterDeviceId,
        serviceTypeId,
        manifestId,
        status,
        progressFraction,
        resultMediaId,
        errorCode,
        createdAt,
        expiresAt
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'remote_jobs';
  @override
  VerificationContext validateIntegrity(Insertable<RemoteJob> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('job_id')) {
      context.handle(
          _jobIdMeta, jobId.isAcceptableOrUnknown(data['job_id']!, _jobIdMeta));
    } else if (isInserting) {
      context.missing(_jobIdMeta);
    }
    if (data.containsKey('requester_device_id')) {
      context.handle(
          _requesterDeviceIdMeta,
          requesterDeviceId.isAcceptableOrUnknown(
              data['requester_device_id']!, _requesterDeviceIdMeta));
    } else if (isInserting) {
      context.missing(_requesterDeviceIdMeta);
    }
    if (data.containsKey('service_type_id')) {
      context.handle(
          _serviceTypeIdMeta,
          serviceTypeId.isAcceptableOrUnknown(
              data['service_type_id']!, _serviceTypeIdMeta));
    } else if (isInserting) {
      context.missing(_serviceTypeIdMeta);
    }
    if (data.containsKey('manifest_id')) {
      context.handle(
          _manifestIdMeta,
          manifestId.isAcceptableOrUnknown(
              data['manifest_id']!, _manifestIdMeta));
    } else if (isInserting) {
      context.missing(_manifestIdMeta);
    }
    if (data.containsKey('status')) {
      context.handle(_statusMeta,
          status.isAcceptableOrUnknown(data['status']!, _statusMeta));
    } else if (isInserting) {
      context.missing(_statusMeta);
    }
    if (data.containsKey('progress_fraction')) {
      context.handle(
          _progressFractionMeta,
          progressFraction.isAcceptableOrUnknown(
              data['progress_fraction']!, _progressFractionMeta));
    }
    if (data.containsKey('result_media_id')) {
      context.handle(
          _resultMediaIdMeta,
          resultMediaId.isAcceptableOrUnknown(
              data['result_media_id']!, _resultMediaIdMeta));
    }
    if (data.containsKey('error_code')) {
      context.handle(_errorCodeMeta,
          errorCode.isAcceptableOrUnknown(data['error_code']!, _errorCodeMeta));
    }
    if (data.containsKey('created_at')) {
      context.handle(_createdAtMeta,
          createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta));
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('expires_at')) {
      context.handle(_expiresAtMeta,
          expiresAt.isAcceptableOrUnknown(data['expires_at']!, _expiresAtMeta));
    } else if (isInserting) {
      context.missing(_expiresAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {jobId};
  @override
  RemoteJob map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return RemoteJob(
      jobId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}job_id'])!,
      requesterDeviceId: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}requester_device_id'])!,
      serviceTypeId: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}service_type_id'])!,
      manifestId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}manifest_id'])!,
      status: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}status'])!,
      progressFraction: attachedDatabase.typeMapping.read(
          DriftSqlType.double, data['${effectivePrefix}progress_fraction'])!,
      resultMediaId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}result_media_id']),
      errorCode: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}error_code']),
      createdAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}created_at'])!,
      expiresAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}expires_at'])!,
    );
  }

  @override
  $RemoteJobsTable createAlias(String alias) {
    return $RemoteJobsTable(attachedDatabase, alias);
  }
}

class RemoteJob extends DataClass implements Insertable<RemoteJob> {
  final String jobId;
  final String requesterDeviceId;
  final String serviceTypeId;
  final String manifestId;
  final String status;
  final double progressFraction;
  final String? resultMediaId;
  final String? errorCode;
  final int createdAt;
  final int expiresAt;
  const RemoteJob(
      {required this.jobId,
      required this.requesterDeviceId,
      required this.serviceTypeId,
      required this.manifestId,
      required this.status,
      required this.progressFraction,
      this.resultMediaId,
      this.errorCode,
      required this.createdAt,
      required this.expiresAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['job_id'] = Variable<String>(jobId);
    map['requester_device_id'] = Variable<String>(requesterDeviceId);
    map['service_type_id'] = Variable<String>(serviceTypeId);
    map['manifest_id'] = Variable<String>(manifestId);
    map['status'] = Variable<String>(status);
    map['progress_fraction'] = Variable<double>(progressFraction);
    if (!nullToAbsent || resultMediaId != null) {
      map['result_media_id'] = Variable<String>(resultMediaId);
    }
    if (!nullToAbsent || errorCode != null) {
      map['error_code'] = Variable<String>(errorCode);
    }
    map['created_at'] = Variable<int>(createdAt);
    map['expires_at'] = Variable<int>(expiresAt);
    return map;
  }

  RemoteJobsCompanion toCompanion(bool nullToAbsent) {
    return RemoteJobsCompanion(
      jobId: Value(jobId),
      requesterDeviceId: Value(requesterDeviceId),
      serviceTypeId: Value(serviceTypeId),
      manifestId: Value(manifestId),
      status: Value(status),
      progressFraction: Value(progressFraction),
      resultMediaId: resultMediaId == null && nullToAbsent
          ? const Value.absent()
          : Value(resultMediaId),
      errorCode: errorCode == null && nullToAbsent
          ? const Value.absent()
          : Value(errorCode),
      createdAt: Value(createdAt),
      expiresAt: Value(expiresAt),
    );
  }

  factory RemoteJob.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return RemoteJob(
      jobId: serializer.fromJson<String>(json['jobId']),
      requesterDeviceId: serializer.fromJson<String>(json['requesterDeviceId']),
      serviceTypeId: serializer.fromJson<String>(json['serviceTypeId']),
      manifestId: serializer.fromJson<String>(json['manifestId']),
      status: serializer.fromJson<String>(json['status']),
      progressFraction: serializer.fromJson<double>(json['progressFraction']),
      resultMediaId: serializer.fromJson<String?>(json['resultMediaId']),
      errorCode: serializer.fromJson<String?>(json['errorCode']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      expiresAt: serializer.fromJson<int>(json['expiresAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'jobId': serializer.toJson<String>(jobId),
      'requesterDeviceId': serializer.toJson<String>(requesterDeviceId),
      'serviceTypeId': serializer.toJson<String>(serviceTypeId),
      'manifestId': serializer.toJson<String>(manifestId),
      'status': serializer.toJson<String>(status),
      'progressFraction': serializer.toJson<double>(progressFraction),
      'resultMediaId': serializer.toJson<String?>(resultMediaId),
      'errorCode': serializer.toJson<String?>(errorCode),
      'createdAt': serializer.toJson<int>(createdAt),
      'expiresAt': serializer.toJson<int>(expiresAt),
    };
  }

  RemoteJob copyWith(
          {String? jobId,
          String? requesterDeviceId,
          String? serviceTypeId,
          String? manifestId,
          String? status,
          double? progressFraction,
          Value<String?> resultMediaId = const Value.absent(),
          Value<String?> errorCode = const Value.absent(),
          int? createdAt,
          int? expiresAt}) =>
      RemoteJob(
        jobId: jobId ?? this.jobId,
        requesterDeviceId: requesterDeviceId ?? this.requesterDeviceId,
        serviceTypeId: serviceTypeId ?? this.serviceTypeId,
        manifestId: manifestId ?? this.manifestId,
        status: status ?? this.status,
        progressFraction: progressFraction ?? this.progressFraction,
        resultMediaId:
            resultMediaId.present ? resultMediaId.value : this.resultMediaId,
        errorCode: errorCode.present ? errorCode.value : this.errorCode,
        createdAt: createdAt ?? this.createdAt,
        expiresAt: expiresAt ?? this.expiresAt,
      );
  RemoteJob copyWithCompanion(RemoteJobsCompanion data) {
    return RemoteJob(
      jobId: data.jobId.present ? data.jobId.value : this.jobId,
      requesterDeviceId: data.requesterDeviceId.present
          ? data.requesterDeviceId.value
          : this.requesterDeviceId,
      serviceTypeId: data.serviceTypeId.present
          ? data.serviceTypeId.value
          : this.serviceTypeId,
      manifestId:
          data.manifestId.present ? data.manifestId.value : this.manifestId,
      status: data.status.present ? data.status.value : this.status,
      progressFraction: data.progressFraction.present
          ? data.progressFraction.value
          : this.progressFraction,
      resultMediaId: data.resultMediaId.present
          ? data.resultMediaId.value
          : this.resultMediaId,
      errorCode: data.errorCode.present ? data.errorCode.value : this.errorCode,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      expiresAt: data.expiresAt.present ? data.expiresAt.value : this.expiresAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('RemoteJob(')
          ..write('jobId: $jobId, ')
          ..write('requesterDeviceId: $requesterDeviceId, ')
          ..write('serviceTypeId: $serviceTypeId, ')
          ..write('manifestId: $manifestId, ')
          ..write('status: $status, ')
          ..write('progressFraction: $progressFraction, ')
          ..write('resultMediaId: $resultMediaId, ')
          ..write('errorCode: $errorCode, ')
          ..write('createdAt: $createdAt, ')
          ..write('expiresAt: $expiresAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      jobId,
      requesterDeviceId,
      serviceTypeId,
      manifestId,
      status,
      progressFraction,
      resultMediaId,
      errorCode,
      createdAt,
      expiresAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is RemoteJob &&
          other.jobId == this.jobId &&
          other.requesterDeviceId == this.requesterDeviceId &&
          other.serviceTypeId == this.serviceTypeId &&
          other.manifestId == this.manifestId &&
          other.status == this.status &&
          other.progressFraction == this.progressFraction &&
          other.resultMediaId == this.resultMediaId &&
          other.errorCode == this.errorCode &&
          other.createdAt == this.createdAt &&
          other.expiresAt == this.expiresAt);
}

class RemoteJobsCompanion extends UpdateCompanion<RemoteJob> {
  final Value<String> jobId;
  final Value<String> requesterDeviceId;
  final Value<String> serviceTypeId;
  final Value<String> manifestId;
  final Value<String> status;
  final Value<double> progressFraction;
  final Value<String?> resultMediaId;
  final Value<String?> errorCode;
  final Value<int> createdAt;
  final Value<int> expiresAt;
  final Value<int> rowid;
  const RemoteJobsCompanion({
    this.jobId = const Value.absent(),
    this.requesterDeviceId = const Value.absent(),
    this.serviceTypeId = const Value.absent(),
    this.manifestId = const Value.absent(),
    this.status = const Value.absent(),
    this.progressFraction = const Value.absent(),
    this.resultMediaId = const Value.absent(),
    this.errorCode = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.expiresAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  RemoteJobsCompanion.insert({
    required String jobId,
    required String requesterDeviceId,
    required String serviceTypeId,
    required String manifestId,
    required String status,
    this.progressFraction = const Value.absent(),
    this.resultMediaId = const Value.absent(),
    this.errorCode = const Value.absent(),
    required int createdAt,
    required int expiresAt,
    this.rowid = const Value.absent(),
  })  : jobId = Value(jobId),
        requesterDeviceId = Value(requesterDeviceId),
        serviceTypeId = Value(serviceTypeId),
        manifestId = Value(manifestId),
        status = Value(status),
        createdAt = Value(createdAt),
        expiresAt = Value(expiresAt);
  static Insertable<RemoteJob> custom({
    Expression<String>? jobId,
    Expression<String>? requesterDeviceId,
    Expression<String>? serviceTypeId,
    Expression<String>? manifestId,
    Expression<String>? status,
    Expression<double>? progressFraction,
    Expression<String>? resultMediaId,
    Expression<String>? errorCode,
    Expression<int>? createdAt,
    Expression<int>? expiresAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (jobId != null) 'job_id': jobId,
      if (requesterDeviceId != null) 'requester_device_id': requesterDeviceId,
      if (serviceTypeId != null) 'service_type_id': serviceTypeId,
      if (manifestId != null) 'manifest_id': manifestId,
      if (status != null) 'status': status,
      if (progressFraction != null) 'progress_fraction': progressFraction,
      if (resultMediaId != null) 'result_media_id': resultMediaId,
      if (errorCode != null) 'error_code': errorCode,
      if (createdAt != null) 'created_at': createdAt,
      if (expiresAt != null) 'expires_at': expiresAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  RemoteJobsCompanion copyWith(
      {Value<String>? jobId,
      Value<String>? requesterDeviceId,
      Value<String>? serviceTypeId,
      Value<String>? manifestId,
      Value<String>? status,
      Value<double>? progressFraction,
      Value<String?>? resultMediaId,
      Value<String?>? errorCode,
      Value<int>? createdAt,
      Value<int>? expiresAt,
      Value<int>? rowid}) {
    return RemoteJobsCompanion(
      jobId: jobId ?? this.jobId,
      requesterDeviceId: requesterDeviceId ?? this.requesterDeviceId,
      serviceTypeId: serviceTypeId ?? this.serviceTypeId,
      manifestId: manifestId ?? this.manifestId,
      status: status ?? this.status,
      progressFraction: progressFraction ?? this.progressFraction,
      resultMediaId: resultMediaId ?? this.resultMediaId,
      errorCode: errorCode ?? this.errorCode,
      createdAt: createdAt ?? this.createdAt,
      expiresAt: expiresAt ?? this.expiresAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (jobId.present) {
      map['job_id'] = Variable<String>(jobId.value);
    }
    if (requesterDeviceId.present) {
      map['requester_device_id'] = Variable<String>(requesterDeviceId.value);
    }
    if (serviceTypeId.present) {
      map['service_type_id'] = Variable<String>(serviceTypeId.value);
    }
    if (manifestId.present) {
      map['manifest_id'] = Variable<String>(manifestId.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (progressFraction.present) {
      map['progress_fraction'] = Variable<double>(progressFraction.value);
    }
    if (resultMediaId.present) {
      map['result_media_id'] = Variable<String>(resultMediaId.value);
    }
    if (errorCode.present) {
      map['error_code'] = Variable<String>(errorCode.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (expiresAt.present) {
      map['expires_at'] = Variable<int>(expiresAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RemoteJobsCompanion(')
          ..write('jobId: $jobId, ')
          ..write('requesterDeviceId: $requesterDeviceId, ')
          ..write('serviceTypeId: $serviceTypeId, ')
          ..write('manifestId: $manifestId, ')
          ..write('status: $status, ')
          ..write('progressFraction: $progressFraction, ')
          ..write('resultMediaId: $resultMediaId, ')
          ..write('errorCode: $errorCode, ')
          ..write('createdAt: $createdAt, ')
          ..write('expiresAt: $expiresAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$EchoDatabase extends GeneratedDatabase {
  _$EchoDatabase(QueryExecutor e) : super(e);
  $EchoDatabaseManager get managers => $EchoDatabaseManager(this);
  late final $RemoteConnectionsTable remoteConnections =
      $RemoteConnectionsTable(this);
  late final $MediaContainersTable mediaContainers =
      $MediaContainersTable(this);
  late final $MediaItemsTable mediaItems = $MediaItemsTable(this);
  late final $SubtitleBindingsTable subtitleBindings =
      $SubtitleBindingsTable(this);
  late final $SubtitlePatchesTable subtitlePatches =
      $SubtitlePatchesTable(this);
  late final $AssetBlobsTable assetBlobs = $AssetBlobsTable(this);
  late final $ClipsTable clips = $ClipsTable(this);
  late final $FlashcardsTable flashcards = $FlashcardsTable(this);
  late final $ReviewLogsTable reviewLogs = $ReviewLogsTable(this);
  late final $LanguageProfilesTable languageProfiles =
      $LanguageProfilesTable(this);
  late final $SyncOpsTable syncOps = $SyncOpsTable(this);
  late final $CustomGroupsTable customGroups = $CustomGroupsTable(this);
  late final $CustomGroupMembersTable customGroupMembers =
      $CustomGroupMembersTable(this);
  late final $DictationItemsTable dictationItems = $DictationItemsTable(this);
  late final $AppSettingsTable appSettings = $AppSettingsTable(this);
  late final $ServiceProviderInstancesTable serviceProviderInstances =
      $ServiceProviderInstancesTable(this);
  late final $ServiceSecretsTable serviceSecrets = $ServiceSecretsTable(this);
  late final $RemoteJobsTable remoteJobs = $RemoteJobsTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
        remoteConnections,
        mediaContainers,
        mediaItems,
        subtitleBindings,
        subtitlePatches,
        assetBlobs,
        clips,
        flashcards,
        reviewLogs,
        languageProfiles,
        syncOps,
        customGroups,
        customGroupMembers,
        dictationItems,
        appSettings,
        serviceProviderInstances,
        serviceSecrets,
        remoteJobs
      ];
  @override
  StreamQueryUpdateRules get streamUpdateRules => const StreamQueryUpdateRules(
        [
          WritePropagation(
            on: TableUpdateQuery.onTableName('media_containers',
                limitUpdateKind: UpdateKind.delete),
            result: [
              TableUpdate('media_items', kind: UpdateKind.update),
            ],
          ),
          WritePropagation(
            on: TableUpdateQuery.onTableName('remote_connections',
                limitUpdateKind: UpdateKind.delete),
            result: [
              TableUpdate('media_items', kind: UpdateKind.update),
            ],
          ),
          WritePropagation(
            on: TableUpdateQuery.onTableName('media_items',
                limitUpdateKind: UpdateKind.delete),
            result: [
              TableUpdate('subtitle_bindings', kind: UpdateKind.delete),
            ],
          ),
          WritePropagation(
            on: TableUpdateQuery.onTableName('subtitle_bindings',
                limitUpdateKind: UpdateKind.delete),
            result: [
              TableUpdate('subtitle_patches', kind: UpdateKind.delete),
            ],
          ),
          WritePropagation(
            on: TableUpdateQuery.onTableName('flashcards',
                limitUpdateKind: UpdateKind.delete),
            result: [
              TableUpdate('review_logs', kind: UpdateKind.delete),
            ],
          ),
          WritePropagation(
            on: TableUpdateQuery.onTableName('custom_groups',
                limitUpdateKind: UpdateKind.delete),
            result: [
              TableUpdate('custom_group_members', kind: UpdateKind.delete),
            ],
          ),
        ],
      );
}

typedef $$RemoteConnectionsTableCreateCompanionBuilder
    = RemoteConnectionsCompanion Function({
  required String id,
  required String protocol,
  required String name,
  required String endpointUrl,
  Value<Uint8List?> authEncrypted,
  Value<String?> lastBrowseDir,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$RemoteConnectionsTableUpdateCompanionBuilder
    = RemoteConnectionsCompanion Function({
  Value<String> id,
  Value<String> protocol,
  Value<String> name,
  Value<String> endpointUrl,
  Value<Uint8List?> authEncrypted,
  Value<String?> lastBrowseDir,
  Value<int> updatedAt,
  Value<int> rowid,
});

final class $$RemoteConnectionsTableReferences extends BaseReferences<
    _$EchoDatabase, $RemoteConnectionsTable, RemoteConnection> {
  $$RemoteConnectionsTableReferences(
      super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$MediaItemsTable, List<MediaItem>>
      _mediaItemsRefsTable(_$EchoDatabase db) =>
          MultiTypedResultKey.fromTable(db.mediaItems,
              aliasName: 'remote_connections__id__media_items__source_conn_id');

  $$MediaItemsTableProcessedTableManager get mediaItemsRefs {
    final manager = $$MediaItemsTableTableManager($_db, $_db.mediaItems).filter(
        (f) => f.sourceConnId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_mediaItemsRefsTable($_db));
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: cache));
  }
}

class $$RemoteConnectionsTableFilterComposer
    extends Composer<_$EchoDatabase, $RemoteConnectionsTable> {
  $$RemoteConnectionsTableFilterComposer({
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

  Expression<bool> mediaItemsRefs(
      Expression<bool> Function($$MediaItemsTableFilterComposer f) f) {
    final $$MediaItemsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.id,
        referencedTable: $db.mediaItems,
        getReferencedColumn: (t) => t.sourceConnId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$MediaItemsTableFilterComposer(
              $db: $db,
              $table: $db.mediaItems,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$RemoteConnectionsTableOrderingComposer
    extends Composer<_$EchoDatabase, $RemoteConnectionsTable> {
  $$RemoteConnectionsTableOrderingComposer({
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

class $$RemoteConnectionsTableAnnotationComposer
    extends Composer<_$EchoDatabase, $RemoteConnectionsTable> {
  $$RemoteConnectionsTableAnnotationComposer({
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

  Expression<T> mediaItemsRefs<T extends Object>(
      Expression<T> Function($$MediaItemsTableAnnotationComposer a) f) {
    final $$MediaItemsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.id,
        referencedTable: $db.mediaItems,
        getReferencedColumn: (t) => t.sourceConnId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$MediaItemsTableAnnotationComposer(
              $db: $db,
              $table: $db.mediaItems,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$RemoteConnectionsTableTableManager extends RootTableManager<
    _$EchoDatabase,
    $RemoteConnectionsTable,
    RemoteConnection,
    $$RemoteConnectionsTableFilterComposer,
    $$RemoteConnectionsTableOrderingComposer,
    $$RemoteConnectionsTableAnnotationComposer,
    $$RemoteConnectionsTableCreateCompanionBuilder,
    $$RemoteConnectionsTableUpdateCompanionBuilder,
    (RemoteConnection, $$RemoteConnectionsTableReferences),
    RemoteConnection,
    PrefetchHooks Function({bool mediaItemsRefs})> {
  $$RemoteConnectionsTableTableManager(
      _$EchoDatabase db, $RemoteConnectionsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$RemoteConnectionsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$RemoteConnectionsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$RemoteConnectionsTableAnnotationComposer(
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
              RemoteConnectionsCompanion(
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
              RemoteConnectionsCompanion.insert(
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
                    e.readTable<$RemoteConnectionsTable, RemoteConnection>(
                        table),
                    $$RemoteConnectionsTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: ({mediaItemsRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [if (mediaItemsRefs) db.mediaItems],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (mediaItemsRefs)
                    await $_getPrefetchedDataByColumns<
                            RemoteConnection,
                            $RemoteConnectionsTable,
                            MediaItem,
                            $MediaItemsTable>(
                        currentTable: table,
                        referencedTable: $$RemoteConnectionsTableReferences
                            ._mediaItemsRefsTable(db),
                        managerFromTypedResult: (p0) =>
                            $$RemoteConnectionsTableReferences(db, table, p0)
                                .mediaItemsRefs,
                        currentColumn: 'id',
                        referencedColumn: 'source_conn_id',
                        typedResults: items)
                ];
              },
            );
          },
        ));
}

typedef $$RemoteConnectionsTableProcessedTableManager = ProcessedTableManager<
    _$EchoDatabase,
    $RemoteConnectionsTable,
    RemoteConnection,
    $$RemoteConnectionsTableFilterComposer,
    $$RemoteConnectionsTableOrderingComposer,
    $$RemoteConnectionsTableAnnotationComposer,
    $$RemoteConnectionsTableCreateCompanionBuilder,
    $$RemoteConnectionsTableUpdateCompanionBuilder,
    (RemoteConnection, $$RemoteConnectionsTableReferences),
    RemoteConnection,
    PrefetchHooks Function({bool mediaItemsRefs})>;
typedef $$MediaContainersTableCreateCompanionBuilder = MediaContainersCompanion
    Function({
  required String id,
  required String kind,
  required String title,
  Value<String?> coverBlobHash,
  Value<String?> rssConnId,
  required int createdAt,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$MediaContainersTableUpdateCompanionBuilder = MediaContainersCompanion
    Function({
  Value<String> id,
  Value<String> kind,
  Value<String> title,
  Value<String?> coverBlobHash,
  Value<String?> rssConnId,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int> rowid,
});

final class $$MediaContainersTableReferences extends BaseReferences<
    _$EchoDatabase, $MediaContainersTable, MediaContainer> {
  $$MediaContainersTableReferences(
      super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$MediaItemsTable, List<MediaItem>>
      _mediaItemsRefsTable(_$EchoDatabase db) =>
          MultiTypedResultKey.fromTable(db.mediaItems,
              aliasName: 'media_containers__id__media_items__container_id');

  $$MediaItemsTableProcessedTableManager get mediaItemsRefs {
    final manager = $$MediaItemsTableTableManager($_db, $_db.mediaItems)
        .filter((f) => f.containerId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_mediaItemsRefsTable($_db));
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: cache));
  }
}

class $$MediaContainersTableFilterComposer
    extends Composer<_$EchoDatabase, $MediaContainersTable> {
  $$MediaContainersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get kind => $composableBuilder(
      column: $table.kind, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get title => $composableBuilder(
      column: $table.title, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get coverBlobHash => $composableBuilder(
      column: $table.coverBlobHash, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get rssConnId => $composableBuilder(
      column: $table.rssConnId, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));

  Expression<bool> mediaItemsRefs(
      Expression<bool> Function($$MediaItemsTableFilterComposer f) f) {
    final $$MediaItemsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.id,
        referencedTable: $db.mediaItems,
        getReferencedColumn: (t) => t.containerId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$MediaItemsTableFilterComposer(
              $db: $db,
              $table: $db.mediaItems,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$MediaContainersTableOrderingComposer
    extends Composer<_$EchoDatabase, $MediaContainersTable> {
  $$MediaContainersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get kind => $composableBuilder(
      column: $table.kind, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get title => $composableBuilder(
      column: $table.title, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get coverBlobHash => $composableBuilder(
      column: $table.coverBlobHash,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get rssConnId => $composableBuilder(
      column: $table.rssConnId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));
}

class $$MediaContainersTableAnnotationComposer
    extends Composer<_$EchoDatabase, $MediaContainersTable> {
  $$MediaContainersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get coverBlobHash => $composableBuilder(
      column: $table.coverBlobHash, builder: (column) => column);

  GeneratedColumn<String> get rssConnId =>
      $composableBuilder(column: $table.rssConnId, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  Expression<T> mediaItemsRefs<T extends Object>(
      Expression<T> Function($$MediaItemsTableAnnotationComposer a) f) {
    final $$MediaItemsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.id,
        referencedTable: $db.mediaItems,
        getReferencedColumn: (t) => t.containerId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$MediaItemsTableAnnotationComposer(
              $db: $db,
              $table: $db.mediaItems,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$MediaContainersTableTableManager extends RootTableManager<
    _$EchoDatabase,
    $MediaContainersTable,
    MediaContainer,
    $$MediaContainersTableFilterComposer,
    $$MediaContainersTableOrderingComposer,
    $$MediaContainersTableAnnotationComposer,
    $$MediaContainersTableCreateCompanionBuilder,
    $$MediaContainersTableUpdateCompanionBuilder,
    (MediaContainer, $$MediaContainersTableReferences),
    MediaContainer,
    PrefetchHooks Function({bool mediaItemsRefs})> {
  $$MediaContainersTableTableManager(
      _$EchoDatabase db, $MediaContainersTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MediaContainersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MediaContainersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$MediaContainersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String> kind = const Value.absent(),
            Value<String> title = const Value.absent(),
            Value<String?> coverBlobHash = const Value.absent(),
            Value<String?> rssConnId = const Value.absent(),
            Value<int> createdAt = const Value.absent(),
            Value<int> updatedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              MediaContainersCompanion(
            id: id,
            kind: kind,
            title: title,
            coverBlobHash: coverBlobHash,
            rssConnId: rssConnId,
            createdAt: createdAt,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String id,
            required String kind,
            required String title,
            Value<String?> coverBlobHash = const Value.absent(),
            Value<String?> rssConnId = const Value.absent(),
            required int createdAt,
            required int updatedAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              MediaContainersCompanion.insert(
            id: id,
            kind: kind,
            title: title,
            coverBlobHash: coverBlobHash,
            rssConnId: rssConnId,
            createdAt: createdAt,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$MediaContainersTable, MediaContainer>(table),
                    $$MediaContainersTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: ({mediaItemsRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [if (mediaItemsRefs) db.mediaItems],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (mediaItemsRefs)
                    await $_getPrefetchedDataByColumns<MediaContainer,
                            $MediaContainersTable, MediaItem, $MediaItemsTable>(
                        currentTable: table,
                        referencedTable: $$MediaContainersTableReferences
                            ._mediaItemsRefsTable(db),
                        managerFromTypedResult: (p0) =>
                            $$MediaContainersTableReferences(db, table, p0)
                                .mediaItemsRefs,
                        currentColumn: 'id',
                        referencedColumn: 'container_id',
                        typedResults: items)
                ];
              },
            );
          },
        ));
}

typedef $$MediaContainersTableProcessedTableManager = ProcessedTableManager<
    _$EchoDatabase,
    $MediaContainersTable,
    MediaContainer,
    $$MediaContainersTableFilterComposer,
    $$MediaContainersTableOrderingComposer,
    $$MediaContainersTableAnnotationComposer,
    $$MediaContainersTableCreateCompanionBuilder,
    $$MediaContainersTableUpdateCompanionBuilder,
    (MediaContainer, $$MediaContainersTableReferences),
    MediaContainer,
    PrefetchHooks Function({bool mediaItemsRefs})>;
typedef $$MediaItemsTableCreateCompanionBuilder = MediaItemsCompanion Function({
  required String id,
  required String mediaType,
  required String title,
  Value<String?> containerId,
  Value<int> episodeOrder,
  required String sourceScheme,
  required String sourceUri,
  Value<String?> sourceConnId,
  Value<String?> hostDeviceId,
  Value<String?> contentFingerprint,
  Value<int> durationMs,
  Value<int> lastPositionMs,
  Value<String?> coverBlobHash,
  Value<bool> isDeleted,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$MediaItemsTableUpdateCompanionBuilder = MediaItemsCompanion Function({
  Value<String> id,
  Value<String> mediaType,
  Value<String> title,
  Value<String?> containerId,
  Value<int> episodeOrder,
  Value<String> sourceScheme,
  Value<String> sourceUri,
  Value<String?> sourceConnId,
  Value<String?> hostDeviceId,
  Value<String?> contentFingerprint,
  Value<int> durationMs,
  Value<int> lastPositionMs,
  Value<String?> coverBlobHash,
  Value<bool> isDeleted,
  Value<int> updatedAt,
  Value<int> rowid,
});

final class $$MediaItemsTableReferences
    extends BaseReferences<_$EchoDatabase, $MediaItemsTable, MediaItem> {
  $$MediaItemsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $MediaContainersTable _containerIdTable(_$EchoDatabase db) =>
      db.mediaContainers
          .createAlias('media_items__container_id__media_containers__id');

  $$MediaContainersTableProcessedTableManager? get containerId {
    final $_column = $_itemColumn<String>('container_id');
    if ($_column == null) return null;
    final manager =
        $$MediaContainersTableTableManager($_db, $_db.mediaContainers)
            .filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_containerIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: [item]));
  }

  static $RemoteConnectionsTable _sourceConnIdTable(_$EchoDatabase db) =>
      db.remoteConnections
          .createAlias('media_items__source_conn_id__remote_connections__id');

  $$RemoteConnectionsTableProcessedTableManager? get sourceConnId {
    final $_column = $_itemColumn<String>('source_conn_id');
    if ($_column == null) return null;
    final manager =
        $$RemoteConnectionsTableTableManager($_db, $_db.remoteConnections)
            .filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_sourceConnIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: [item]));
  }

  static MultiTypedResultKey<$SubtitleBindingsTable, List<SubtitleBinding>>
      _subtitleBindingsRefsTable(_$EchoDatabase db) =>
          MultiTypedResultKey.fromTable(db.subtitleBindings,
              aliasName: 'media_items__id__subtitle_bindings__media_id');

  $$SubtitleBindingsTableProcessedTableManager get subtitleBindingsRefs {
    final manager =
        $$SubtitleBindingsTableTableManager($_db, $_db.subtitleBindings)
            .filter((f) => f.mediaId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache =
        $_typedResult.readTableOrNull(_subtitleBindingsRefsTable($_db));
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: cache));
  }
}

class $$MediaItemsTableFilterComposer
    extends Composer<_$EchoDatabase, $MediaItemsTable> {
  $$MediaItemsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get mediaType => $composableBuilder(
      column: $table.mediaType, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get title => $composableBuilder(
      column: $table.title, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get episodeOrder => $composableBuilder(
      column: $table.episodeOrder, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get sourceScheme => $composableBuilder(
      column: $table.sourceScheme, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get sourceUri => $composableBuilder(
      column: $table.sourceUri, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get hostDeviceId => $composableBuilder(
      column: $table.hostDeviceId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get contentFingerprint => $composableBuilder(
      column: $table.contentFingerprint,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get durationMs => $composableBuilder(
      column: $table.durationMs, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get lastPositionMs => $composableBuilder(
      column: $table.lastPositionMs,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get coverBlobHash => $composableBuilder(
      column: $table.coverBlobHash, builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get isDeleted => $composableBuilder(
      column: $table.isDeleted, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));

  $$MediaContainersTableFilterComposer get containerId {
    final $$MediaContainersTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.containerId,
        referencedTable: $db.mediaContainers,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$MediaContainersTableFilterComposer(
              $db: $db,
              $table: $db.mediaContainers,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }

  $$RemoteConnectionsTableFilterComposer get sourceConnId {
    final $$RemoteConnectionsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.sourceConnId,
        referencedTable: $db.remoteConnections,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$RemoteConnectionsTableFilterComposer(
              $db: $db,
              $table: $db.remoteConnections,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }

  Expression<bool> subtitleBindingsRefs(
      Expression<bool> Function($$SubtitleBindingsTableFilterComposer f) f) {
    final $$SubtitleBindingsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.id,
        referencedTable: $db.subtitleBindings,
        getReferencedColumn: (t) => t.mediaId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$SubtitleBindingsTableFilterComposer(
              $db: $db,
              $table: $db.subtitleBindings,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$MediaItemsTableOrderingComposer
    extends Composer<_$EchoDatabase, $MediaItemsTable> {
  $$MediaItemsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get mediaType => $composableBuilder(
      column: $table.mediaType, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get title => $composableBuilder(
      column: $table.title, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get episodeOrder => $composableBuilder(
      column: $table.episodeOrder,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get sourceScheme => $composableBuilder(
      column: $table.sourceScheme,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get sourceUri => $composableBuilder(
      column: $table.sourceUri, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get hostDeviceId => $composableBuilder(
      column: $table.hostDeviceId,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get contentFingerprint => $composableBuilder(
      column: $table.contentFingerprint,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get durationMs => $composableBuilder(
      column: $table.durationMs, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get lastPositionMs => $composableBuilder(
      column: $table.lastPositionMs,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get coverBlobHash => $composableBuilder(
      column: $table.coverBlobHash,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get isDeleted => $composableBuilder(
      column: $table.isDeleted, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));

  $$MediaContainersTableOrderingComposer get containerId {
    final $$MediaContainersTableOrderingComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.containerId,
        referencedTable: $db.mediaContainers,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$MediaContainersTableOrderingComposer(
              $db: $db,
              $table: $db.mediaContainers,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }

  $$RemoteConnectionsTableOrderingComposer get sourceConnId {
    final $$RemoteConnectionsTableOrderingComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.sourceConnId,
        referencedTable: $db.remoteConnections,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$RemoteConnectionsTableOrderingComposer(
              $db: $db,
              $table: $db.remoteConnections,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$MediaItemsTableAnnotationComposer
    extends Composer<_$EchoDatabase, $MediaItemsTable> {
  $$MediaItemsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get mediaType =>
      $composableBuilder(column: $table.mediaType, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<int> get episodeOrder => $composableBuilder(
      column: $table.episodeOrder, builder: (column) => column);

  GeneratedColumn<String> get sourceScheme => $composableBuilder(
      column: $table.sourceScheme, builder: (column) => column);

  GeneratedColumn<String> get sourceUri =>
      $composableBuilder(column: $table.sourceUri, builder: (column) => column);

  GeneratedColumn<String> get hostDeviceId => $composableBuilder(
      column: $table.hostDeviceId, builder: (column) => column);

  GeneratedColumn<String> get contentFingerprint => $composableBuilder(
      column: $table.contentFingerprint, builder: (column) => column);

  GeneratedColumn<int> get durationMs => $composableBuilder(
      column: $table.durationMs, builder: (column) => column);

  GeneratedColumn<int> get lastPositionMs => $composableBuilder(
      column: $table.lastPositionMs, builder: (column) => column);

  GeneratedColumn<String> get coverBlobHash => $composableBuilder(
      column: $table.coverBlobHash, builder: (column) => column);

  GeneratedColumn<bool> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  $$MediaContainersTableAnnotationComposer get containerId {
    final $$MediaContainersTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.containerId,
        referencedTable: $db.mediaContainers,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$MediaContainersTableAnnotationComposer(
              $db: $db,
              $table: $db.mediaContainers,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }

  $$RemoteConnectionsTableAnnotationComposer get sourceConnId {
    final $$RemoteConnectionsTableAnnotationComposer composer =
        $composerBuilder(
            composer: this,
            getCurrentColumn: (t) => t.sourceConnId,
            referencedTable: $db.remoteConnections,
            getReferencedColumn: (t) => t.id,
            builder: (joinBuilder,
                    {$addJoinBuilderToRootComposer,
                    $removeJoinBuilderFromRootComposer}) =>
                $$RemoteConnectionsTableAnnotationComposer(
                  $db: $db,
                  $table: $db.remoteConnections,
                  $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                  joinBuilder: joinBuilder,
                  $removeJoinBuilderFromRootComposer:
                      $removeJoinBuilderFromRootComposer,
                ));
    return composer;
  }

  Expression<T> subtitleBindingsRefs<T extends Object>(
      Expression<T> Function($$SubtitleBindingsTableAnnotationComposer a) f) {
    final $$SubtitleBindingsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.id,
        referencedTable: $db.subtitleBindings,
        getReferencedColumn: (t) => t.mediaId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$SubtitleBindingsTableAnnotationComposer(
              $db: $db,
              $table: $db.subtitleBindings,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$MediaItemsTableTableManager extends RootTableManager<
    _$EchoDatabase,
    $MediaItemsTable,
    MediaItem,
    $$MediaItemsTableFilterComposer,
    $$MediaItemsTableOrderingComposer,
    $$MediaItemsTableAnnotationComposer,
    $$MediaItemsTableCreateCompanionBuilder,
    $$MediaItemsTableUpdateCompanionBuilder,
    (MediaItem, $$MediaItemsTableReferences),
    MediaItem,
    PrefetchHooks Function(
        {bool containerId, bool sourceConnId, bool subtitleBindingsRefs})> {
  $$MediaItemsTableTableManager(_$EchoDatabase db, $MediaItemsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MediaItemsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MediaItemsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$MediaItemsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String> mediaType = const Value.absent(),
            Value<String> title = const Value.absent(),
            Value<String?> containerId = const Value.absent(),
            Value<int> episodeOrder = const Value.absent(),
            Value<String> sourceScheme = const Value.absent(),
            Value<String> sourceUri = const Value.absent(),
            Value<String?> sourceConnId = const Value.absent(),
            Value<String?> hostDeviceId = const Value.absent(),
            Value<String?> contentFingerprint = const Value.absent(),
            Value<int> durationMs = const Value.absent(),
            Value<int> lastPositionMs = const Value.absent(),
            Value<String?> coverBlobHash = const Value.absent(),
            Value<bool> isDeleted = const Value.absent(),
            Value<int> updatedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              MediaItemsCompanion(
            id: id,
            mediaType: mediaType,
            title: title,
            containerId: containerId,
            episodeOrder: episodeOrder,
            sourceScheme: sourceScheme,
            sourceUri: sourceUri,
            sourceConnId: sourceConnId,
            hostDeviceId: hostDeviceId,
            contentFingerprint: contentFingerprint,
            durationMs: durationMs,
            lastPositionMs: lastPositionMs,
            coverBlobHash: coverBlobHash,
            isDeleted: isDeleted,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String id,
            required String mediaType,
            required String title,
            Value<String?> containerId = const Value.absent(),
            Value<int> episodeOrder = const Value.absent(),
            required String sourceScheme,
            required String sourceUri,
            Value<String?> sourceConnId = const Value.absent(),
            Value<String?> hostDeviceId = const Value.absent(),
            Value<String?> contentFingerprint = const Value.absent(),
            Value<int> durationMs = const Value.absent(),
            Value<int> lastPositionMs = const Value.absent(),
            Value<String?> coverBlobHash = const Value.absent(),
            Value<bool> isDeleted = const Value.absent(),
            required int updatedAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              MediaItemsCompanion.insert(
            id: id,
            mediaType: mediaType,
            title: title,
            containerId: containerId,
            episodeOrder: episodeOrder,
            sourceScheme: sourceScheme,
            sourceUri: sourceUri,
            sourceConnId: sourceConnId,
            hostDeviceId: hostDeviceId,
            contentFingerprint: contentFingerprint,
            durationMs: durationMs,
            lastPositionMs: lastPositionMs,
            coverBlobHash: coverBlobHash,
            isDeleted: isDeleted,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$MediaItemsTable, MediaItem>(table),
                    $$MediaItemsTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: (
              {containerId = false,
              sourceConnId = false,
              subtitleBindingsRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [
                if (subtitleBindingsRefs) db.subtitleBindings
              ],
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
                if (containerId) {
                  state = state.withJoin(
                    currentTable: table,
                    currentColumn: table.containerId,
                    referencedTable:
                        $$MediaItemsTableReferences._containerIdTable(db),
                    referencedColumn:
                        $$MediaItemsTableReferences._containerIdTable(db).id,
                  ) as T;
                }
                if (sourceConnId) {
                  state = state.withJoin(
                    currentTable: table,
                    currentColumn: table.sourceConnId,
                    referencedTable:
                        $$MediaItemsTableReferences._sourceConnIdTable(db),
                    referencedColumn:
                        $$MediaItemsTableReferences._sourceConnIdTable(db).id,
                  ) as T;
                }

                return state;
              },
              getPrefetchedDataCallback: (items) async {
                return [
                  if (subtitleBindingsRefs)
                    await $_getPrefetchedDataByColumns<
                            MediaItem,
                            $MediaItemsTable,
                            SubtitleBinding,
                            $SubtitleBindingsTable>(
                        currentTable: table,
                        referencedTable: $$MediaItemsTableReferences
                            ._subtitleBindingsRefsTable(db),
                        managerFromTypedResult: (p0) =>
                            $$MediaItemsTableReferences(db, table, p0)
                                .subtitleBindingsRefs,
                        currentColumn: 'id',
                        referencedColumn: 'media_id',
                        typedResults: items)
                ];
              },
            );
          },
        ));
}

typedef $$MediaItemsTableProcessedTableManager = ProcessedTableManager<
    _$EchoDatabase,
    $MediaItemsTable,
    MediaItem,
    $$MediaItemsTableFilterComposer,
    $$MediaItemsTableOrderingComposer,
    $$MediaItemsTableAnnotationComposer,
    $$MediaItemsTableCreateCompanionBuilder,
    $$MediaItemsTableUpdateCompanionBuilder,
    (MediaItem, $$MediaItemsTableReferences),
    MediaItem,
    PrefetchHooks Function(
        {bool containerId, bool sourceConnId, bool subtitleBindingsRefs})>;
typedef $$SubtitleBindingsTableCreateCompanionBuilder
    = SubtitleBindingsCompanion Function({
  required String id,
  required String mediaId,
  required String slot,
  required String originType,
  required String languageCode,
  Value<String?> fileBlobHash,
  Value<int> offsetMs,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$SubtitleBindingsTableUpdateCompanionBuilder
    = SubtitleBindingsCompanion Function({
  Value<String> id,
  Value<String> mediaId,
  Value<String> slot,
  Value<String> originType,
  Value<String> languageCode,
  Value<String?> fileBlobHash,
  Value<int> offsetMs,
  Value<int> updatedAt,
  Value<int> rowid,
});

final class $$SubtitleBindingsTableReferences extends BaseReferences<
    _$EchoDatabase, $SubtitleBindingsTable, SubtitleBinding> {
  $$SubtitleBindingsTableReferences(
      super.$_db, super.$_table, super.$_typedResult);

  static $MediaItemsTable _mediaIdTable(_$EchoDatabase db) =>
      db.mediaItems.createAlias('subtitle_bindings__media_id__media_items__id');

  $$MediaItemsTableProcessedTableManager get mediaId {
    final $_column = $_itemColumn<String>('media_id')!;

    final manager = $$MediaItemsTableTableManager($_db, $_db.mediaItems)
        .filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_mediaIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: [item]));
  }

  static MultiTypedResultKey<$SubtitlePatchesTable, List<SubtitlePatche>>
      _subtitlePatchesRefsTable(_$EchoDatabase db) =>
          MultiTypedResultKey.fromTable(db.subtitlePatches,
              aliasName: 'subtitle_bindings__id__subtitle_patches__binding_id');

  $$SubtitlePatchesTableProcessedTableManager get subtitlePatchesRefs {
    final manager = $$SubtitlePatchesTableTableManager(
            $_db, $_db.subtitlePatches)
        .filter((f) => f.bindingId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache =
        $_typedResult.readTableOrNull(_subtitlePatchesRefsTable($_db));
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: cache));
  }
}

class $$SubtitleBindingsTableFilterComposer
    extends Composer<_$EchoDatabase, $SubtitleBindingsTable> {
  $$SubtitleBindingsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get slot => $composableBuilder(
      column: $table.slot, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get originType => $composableBuilder(
      column: $table.originType, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get languageCode => $composableBuilder(
      column: $table.languageCode, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get fileBlobHash => $composableBuilder(
      column: $table.fileBlobHash, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get offsetMs => $composableBuilder(
      column: $table.offsetMs, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));

  $$MediaItemsTableFilterComposer get mediaId {
    final $$MediaItemsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.mediaId,
        referencedTable: $db.mediaItems,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$MediaItemsTableFilterComposer(
              $db: $db,
              $table: $db.mediaItems,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }

  Expression<bool> subtitlePatchesRefs(
      Expression<bool> Function($$SubtitlePatchesTableFilterComposer f) f) {
    final $$SubtitlePatchesTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.id,
        referencedTable: $db.subtitlePatches,
        getReferencedColumn: (t) => t.bindingId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$SubtitlePatchesTableFilterComposer(
              $db: $db,
              $table: $db.subtitlePatches,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$SubtitleBindingsTableOrderingComposer
    extends Composer<_$EchoDatabase, $SubtitleBindingsTable> {
  $$SubtitleBindingsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get slot => $composableBuilder(
      column: $table.slot, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get originType => $composableBuilder(
      column: $table.originType, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get languageCode => $composableBuilder(
      column: $table.languageCode,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get fileBlobHash => $composableBuilder(
      column: $table.fileBlobHash,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get offsetMs => $composableBuilder(
      column: $table.offsetMs, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));

  $$MediaItemsTableOrderingComposer get mediaId {
    final $$MediaItemsTableOrderingComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.mediaId,
        referencedTable: $db.mediaItems,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$MediaItemsTableOrderingComposer(
              $db: $db,
              $table: $db.mediaItems,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$SubtitleBindingsTableAnnotationComposer
    extends Composer<_$EchoDatabase, $SubtitleBindingsTable> {
  $$SubtitleBindingsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get slot =>
      $composableBuilder(column: $table.slot, builder: (column) => column);

  GeneratedColumn<String> get originType => $composableBuilder(
      column: $table.originType, builder: (column) => column);

  GeneratedColumn<String> get languageCode => $composableBuilder(
      column: $table.languageCode, builder: (column) => column);

  GeneratedColumn<String> get fileBlobHash => $composableBuilder(
      column: $table.fileBlobHash, builder: (column) => column);

  GeneratedColumn<int> get offsetMs =>
      $composableBuilder(column: $table.offsetMs, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  $$MediaItemsTableAnnotationComposer get mediaId {
    final $$MediaItemsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.mediaId,
        referencedTable: $db.mediaItems,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$MediaItemsTableAnnotationComposer(
              $db: $db,
              $table: $db.mediaItems,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }

  Expression<T> subtitlePatchesRefs<T extends Object>(
      Expression<T> Function($$SubtitlePatchesTableAnnotationComposer a) f) {
    final $$SubtitlePatchesTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.id,
        referencedTable: $db.subtitlePatches,
        getReferencedColumn: (t) => t.bindingId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$SubtitlePatchesTableAnnotationComposer(
              $db: $db,
              $table: $db.subtitlePatches,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$SubtitleBindingsTableTableManager extends RootTableManager<
    _$EchoDatabase,
    $SubtitleBindingsTable,
    SubtitleBinding,
    $$SubtitleBindingsTableFilterComposer,
    $$SubtitleBindingsTableOrderingComposer,
    $$SubtitleBindingsTableAnnotationComposer,
    $$SubtitleBindingsTableCreateCompanionBuilder,
    $$SubtitleBindingsTableUpdateCompanionBuilder,
    (SubtitleBinding, $$SubtitleBindingsTableReferences),
    SubtitleBinding,
    PrefetchHooks Function({bool mediaId, bool subtitlePatchesRefs})> {
  $$SubtitleBindingsTableTableManager(
      _$EchoDatabase db, $SubtitleBindingsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SubtitleBindingsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SubtitleBindingsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SubtitleBindingsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String> mediaId = const Value.absent(),
            Value<String> slot = const Value.absent(),
            Value<String> originType = const Value.absent(),
            Value<String> languageCode = const Value.absent(),
            Value<String?> fileBlobHash = const Value.absent(),
            Value<int> offsetMs = const Value.absent(),
            Value<int> updatedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              SubtitleBindingsCompanion(
            id: id,
            mediaId: mediaId,
            slot: slot,
            originType: originType,
            languageCode: languageCode,
            fileBlobHash: fileBlobHash,
            offsetMs: offsetMs,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String id,
            required String mediaId,
            required String slot,
            required String originType,
            required String languageCode,
            Value<String?> fileBlobHash = const Value.absent(),
            Value<int> offsetMs = const Value.absent(),
            required int updatedAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              SubtitleBindingsCompanion.insert(
            id: id,
            mediaId: mediaId,
            slot: slot,
            originType: originType,
            languageCode: languageCode,
            fileBlobHash: fileBlobHash,
            offsetMs: offsetMs,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$SubtitleBindingsTable, SubtitleBinding>(table),
                    $$SubtitleBindingsTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: (
              {mediaId = false, subtitlePatchesRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [
                if (subtitlePatchesRefs) db.subtitlePatches
              ],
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
                if (mediaId) {
                  state = state.withJoin(
                    currentTable: table,
                    currentColumn: table.mediaId,
                    referencedTable:
                        $$SubtitleBindingsTableReferences._mediaIdTable(db),
                    referencedColumn:
                        $$SubtitleBindingsTableReferences._mediaIdTable(db).id,
                  ) as T;
                }

                return state;
              },
              getPrefetchedDataCallback: (items) async {
                return [
                  if (subtitlePatchesRefs)
                    await $_getPrefetchedDataByColumns<
                            SubtitleBinding,
                            $SubtitleBindingsTable,
                            SubtitlePatche,
                            $SubtitlePatchesTable>(
                        currentTable: table,
                        referencedTable: $$SubtitleBindingsTableReferences
                            ._subtitlePatchesRefsTable(db),
                        managerFromTypedResult: (p0) =>
                            $$SubtitleBindingsTableReferences(db, table, p0)
                                .subtitlePatchesRefs,
                        currentColumn: 'id',
                        referencedColumn: 'binding_id',
                        typedResults: items)
                ];
              },
            );
          },
        ));
}

typedef $$SubtitleBindingsTableProcessedTableManager = ProcessedTableManager<
    _$EchoDatabase,
    $SubtitleBindingsTable,
    SubtitleBinding,
    $$SubtitleBindingsTableFilterComposer,
    $$SubtitleBindingsTableOrderingComposer,
    $$SubtitleBindingsTableAnnotationComposer,
    $$SubtitleBindingsTableCreateCompanionBuilder,
    $$SubtitleBindingsTableUpdateCompanionBuilder,
    (SubtitleBinding, $$SubtitleBindingsTableReferences),
    SubtitleBinding,
    PrefetchHooks Function({bool mediaId, bool subtitlePatchesRefs})>;
typedef $$SubtitlePatchesTableCreateCompanionBuilder = SubtitlePatchesCompanion
    Function({
  required String id,
  required String bindingId,
  required int cueIndex,
  Value<int?> startMs,
  Value<int?> endMs,
  Value<String?> editedText,
  Value<String?> editedTrans,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$SubtitlePatchesTableUpdateCompanionBuilder = SubtitlePatchesCompanion
    Function({
  Value<String> id,
  Value<String> bindingId,
  Value<int> cueIndex,
  Value<int?> startMs,
  Value<int?> endMs,
  Value<String?> editedText,
  Value<String?> editedTrans,
  Value<int> updatedAt,
  Value<int> rowid,
});

final class $$SubtitlePatchesTableReferences extends BaseReferences<
    _$EchoDatabase, $SubtitlePatchesTable, SubtitlePatche> {
  $$SubtitlePatchesTableReferences(
      super.$_db, super.$_table, super.$_typedResult);

  static $SubtitleBindingsTable _bindingIdTable(_$EchoDatabase db) =>
      db.subtitleBindings
          .createAlias('subtitle_patches__binding_id__subtitle_bindings__id');

  $$SubtitleBindingsTableProcessedTableManager get bindingId {
    final $_column = $_itemColumn<String>('binding_id')!;

    final manager =
        $$SubtitleBindingsTableTableManager($_db, $_db.subtitleBindings)
            .filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_bindingIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: [item]));
  }
}

class $$SubtitlePatchesTableFilterComposer
    extends Composer<_$EchoDatabase, $SubtitlePatchesTable> {
  $$SubtitlePatchesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get cueIndex => $composableBuilder(
      column: $table.cueIndex, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get startMs => $composableBuilder(
      column: $table.startMs, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get endMs => $composableBuilder(
      column: $table.endMs, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get editedText => $composableBuilder(
      column: $table.editedText, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get editedTrans => $composableBuilder(
      column: $table.editedTrans, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));

  $$SubtitleBindingsTableFilterComposer get bindingId {
    final $$SubtitleBindingsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.bindingId,
        referencedTable: $db.subtitleBindings,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$SubtitleBindingsTableFilterComposer(
              $db: $db,
              $table: $db.subtitleBindings,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$SubtitlePatchesTableOrderingComposer
    extends Composer<_$EchoDatabase, $SubtitlePatchesTable> {
  $$SubtitlePatchesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get cueIndex => $composableBuilder(
      column: $table.cueIndex, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get startMs => $composableBuilder(
      column: $table.startMs, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get endMs => $composableBuilder(
      column: $table.endMs, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get editedText => $composableBuilder(
      column: $table.editedText, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get editedTrans => $composableBuilder(
      column: $table.editedTrans, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));

  $$SubtitleBindingsTableOrderingComposer get bindingId {
    final $$SubtitleBindingsTableOrderingComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.bindingId,
        referencedTable: $db.subtitleBindings,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$SubtitleBindingsTableOrderingComposer(
              $db: $db,
              $table: $db.subtitleBindings,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$SubtitlePatchesTableAnnotationComposer
    extends Composer<_$EchoDatabase, $SubtitlePatchesTable> {
  $$SubtitlePatchesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get cueIndex =>
      $composableBuilder(column: $table.cueIndex, builder: (column) => column);

  GeneratedColumn<int> get startMs =>
      $composableBuilder(column: $table.startMs, builder: (column) => column);

  GeneratedColumn<int> get endMs =>
      $composableBuilder(column: $table.endMs, builder: (column) => column);

  GeneratedColumn<String> get editedText => $composableBuilder(
      column: $table.editedText, builder: (column) => column);

  GeneratedColumn<String> get editedTrans => $composableBuilder(
      column: $table.editedTrans, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  $$SubtitleBindingsTableAnnotationComposer get bindingId {
    final $$SubtitleBindingsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.bindingId,
        referencedTable: $db.subtitleBindings,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$SubtitleBindingsTableAnnotationComposer(
              $db: $db,
              $table: $db.subtitleBindings,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$SubtitlePatchesTableTableManager extends RootTableManager<
    _$EchoDatabase,
    $SubtitlePatchesTable,
    SubtitlePatche,
    $$SubtitlePatchesTableFilterComposer,
    $$SubtitlePatchesTableOrderingComposer,
    $$SubtitlePatchesTableAnnotationComposer,
    $$SubtitlePatchesTableCreateCompanionBuilder,
    $$SubtitlePatchesTableUpdateCompanionBuilder,
    (SubtitlePatche, $$SubtitlePatchesTableReferences),
    SubtitlePatche,
    PrefetchHooks Function({bool bindingId})> {
  $$SubtitlePatchesTableTableManager(
      _$EchoDatabase db, $SubtitlePatchesTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SubtitlePatchesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SubtitlePatchesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SubtitlePatchesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String> bindingId = const Value.absent(),
            Value<int> cueIndex = const Value.absent(),
            Value<int?> startMs = const Value.absent(),
            Value<int?> endMs = const Value.absent(),
            Value<String?> editedText = const Value.absent(),
            Value<String?> editedTrans = const Value.absent(),
            Value<int> updatedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              SubtitlePatchesCompanion(
            id: id,
            bindingId: bindingId,
            cueIndex: cueIndex,
            startMs: startMs,
            endMs: endMs,
            editedText: editedText,
            editedTrans: editedTrans,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String id,
            required String bindingId,
            required int cueIndex,
            Value<int?> startMs = const Value.absent(),
            Value<int?> endMs = const Value.absent(),
            Value<String?> editedText = const Value.absent(),
            Value<String?> editedTrans = const Value.absent(),
            required int updatedAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              SubtitlePatchesCompanion.insert(
            id: id,
            bindingId: bindingId,
            cueIndex: cueIndex,
            startMs: startMs,
            endMs: endMs,
            editedText: editedText,
            editedTrans: editedTrans,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$SubtitlePatchesTable, SubtitlePatche>(table),
                    $$SubtitlePatchesTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: ({bindingId = false}) {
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
                if (bindingId) {
                  state = state.withJoin(
                    currentTable: table,
                    currentColumn: table.bindingId,
                    referencedTable:
                        $$SubtitlePatchesTableReferences._bindingIdTable(db),
                    referencedColumn:
                        $$SubtitlePatchesTableReferences._bindingIdTable(db).id,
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

typedef $$SubtitlePatchesTableProcessedTableManager = ProcessedTableManager<
    _$EchoDatabase,
    $SubtitlePatchesTable,
    SubtitlePatche,
    $$SubtitlePatchesTableFilterComposer,
    $$SubtitlePatchesTableOrderingComposer,
    $$SubtitlePatchesTableAnnotationComposer,
    $$SubtitlePatchesTableCreateCompanionBuilder,
    $$SubtitlePatchesTableUpdateCompanionBuilder,
    (SubtitlePatche, $$SubtitlePatchesTableReferences),
    SubtitlePatche,
    PrefetchHooks Function({bool bindingId})>;
typedef $$AssetBlobsTableCreateCompanionBuilder = AssetBlobsCompanion Function({
  required String sha256,
  required String mimeType,
  required int byteSize,
  required String localRelPath,
  Value<int> refCount,
  Value<bool> syncedRemote,
  Value<int> rowid,
});
typedef $$AssetBlobsTableUpdateCompanionBuilder = AssetBlobsCompanion Function({
  Value<String> sha256,
  Value<String> mimeType,
  Value<int> byteSize,
  Value<String> localRelPath,
  Value<int> refCount,
  Value<bool> syncedRemote,
  Value<int> rowid,
});

final class $$AssetBlobsTableReferences
    extends BaseReferences<_$EchoDatabase, $AssetBlobsTable, AssetBlob> {
  $$AssetBlobsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$ClipsTable, List<Clip>> _clipsRefsTable(
          _$EchoDatabase db) =>
      MultiTypedResultKey.fromTable(db.clips,
          aliasName: 'asset_blobs__sha256__clips__audio_blob_hash');

  $$ClipsTableProcessedTableManager get clipsRefs {
    final manager = $$ClipsTableTableManager($_db, $_db.clips).filter((f) =>
        f.audioBlobHash.sha256.sqlEquals($_itemColumn<String>('sha256')!));

    final cache = $_typedResult.readTableOrNull(_clipsRefsTable($_db));
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: cache));
  }
}

class $$AssetBlobsTableFilterComposer
    extends Composer<_$EchoDatabase, $AssetBlobsTable> {
  $$AssetBlobsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get sha256 => $composableBuilder(
      column: $table.sha256, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get mimeType => $composableBuilder(
      column: $table.mimeType, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get byteSize => $composableBuilder(
      column: $table.byteSize, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get localRelPath => $composableBuilder(
      column: $table.localRelPath, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get refCount => $composableBuilder(
      column: $table.refCount, builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get syncedRemote => $composableBuilder(
      column: $table.syncedRemote, builder: (column) => ColumnFilters(column));

  Expression<bool> clipsRefs(
      Expression<bool> Function($$ClipsTableFilterComposer f) f) {
    final $$ClipsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.sha256,
        referencedTable: $db.clips,
        getReferencedColumn: (t) => t.audioBlobHash,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$ClipsTableFilterComposer(
              $db: $db,
              $table: $db.clips,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$AssetBlobsTableOrderingComposer
    extends Composer<_$EchoDatabase, $AssetBlobsTable> {
  $$AssetBlobsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get sha256 => $composableBuilder(
      column: $table.sha256, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get mimeType => $composableBuilder(
      column: $table.mimeType, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get byteSize => $composableBuilder(
      column: $table.byteSize, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get localRelPath => $composableBuilder(
      column: $table.localRelPath,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get refCount => $composableBuilder(
      column: $table.refCount, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get syncedRemote => $composableBuilder(
      column: $table.syncedRemote,
      builder: (column) => ColumnOrderings(column));
}

class $$AssetBlobsTableAnnotationComposer
    extends Composer<_$EchoDatabase, $AssetBlobsTable> {
  $$AssetBlobsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get sha256 =>
      $composableBuilder(column: $table.sha256, builder: (column) => column);

  GeneratedColumn<String> get mimeType =>
      $composableBuilder(column: $table.mimeType, builder: (column) => column);

  GeneratedColumn<int> get byteSize =>
      $composableBuilder(column: $table.byteSize, builder: (column) => column);

  GeneratedColumn<String> get localRelPath => $composableBuilder(
      column: $table.localRelPath, builder: (column) => column);

  GeneratedColumn<int> get refCount =>
      $composableBuilder(column: $table.refCount, builder: (column) => column);

  GeneratedColumn<bool> get syncedRemote => $composableBuilder(
      column: $table.syncedRemote, builder: (column) => column);

  Expression<T> clipsRefs<T extends Object>(
      Expression<T> Function($$ClipsTableAnnotationComposer a) f) {
    final $$ClipsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.sha256,
        referencedTable: $db.clips,
        getReferencedColumn: (t) => t.audioBlobHash,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$ClipsTableAnnotationComposer(
              $db: $db,
              $table: $db.clips,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$AssetBlobsTableTableManager extends RootTableManager<
    _$EchoDatabase,
    $AssetBlobsTable,
    AssetBlob,
    $$AssetBlobsTableFilterComposer,
    $$AssetBlobsTableOrderingComposer,
    $$AssetBlobsTableAnnotationComposer,
    $$AssetBlobsTableCreateCompanionBuilder,
    $$AssetBlobsTableUpdateCompanionBuilder,
    (AssetBlob, $$AssetBlobsTableReferences),
    AssetBlob,
    PrefetchHooks Function({bool clipsRefs})> {
  $$AssetBlobsTableTableManager(_$EchoDatabase db, $AssetBlobsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AssetBlobsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AssetBlobsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AssetBlobsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> sha256 = const Value.absent(),
            Value<String> mimeType = const Value.absent(),
            Value<int> byteSize = const Value.absent(),
            Value<String> localRelPath = const Value.absent(),
            Value<int> refCount = const Value.absent(),
            Value<bool> syncedRemote = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              AssetBlobsCompanion(
            sha256: sha256,
            mimeType: mimeType,
            byteSize: byteSize,
            localRelPath: localRelPath,
            refCount: refCount,
            syncedRemote: syncedRemote,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String sha256,
            required String mimeType,
            required int byteSize,
            required String localRelPath,
            Value<int> refCount = const Value.absent(),
            Value<bool> syncedRemote = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              AssetBlobsCompanion.insert(
            sha256: sha256,
            mimeType: mimeType,
            byteSize: byteSize,
            localRelPath: localRelPath,
            refCount: refCount,
            syncedRemote: syncedRemote,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$AssetBlobsTable, AssetBlob>(table),
                    $$AssetBlobsTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: ({clipsRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [if (clipsRefs) db.clips],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (clipsRefs)
                    await $_getPrefetchedDataByColumns<AssetBlob,
                            $AssetBlobsTable, Clip, $ClipsTable>(
                        currentTable: table,
                        referencedTable:
                            $$AssetBlobsTableReferences._clipsRefsTable(db),
                        managerFromTypedResult: (p0) =>
                            $$AssetBlobsTableReferences(db, table, p0)
                                .clipsRefs,
                        currentColumn: 'sha256',
                        referencedColumn: 'audio_blob_hash',
                        typedResults: items)
                ];
              },
            );
          },
        ));
}

typedef $$AssetBlobsTableProcessedTableManager = ProcessedTableManager<
    _$EchoDatabase,
    $AssetBlobsTable,
    AssetBlob,
    $$AssetBlobsTableFilterComposer,
    $$AssetBlobsTableOrderingComposer,
    $$AssetBlobsTableAnnotationComposer,
    $$AssetBlobsTableCreateCompanionBuilder,
    $$AssetBlobsTableUpdateCompanionBuilder,
    (AssetBlob, $$AssetBlobsTableReferences),
    AssetBlob,
    PrefetchHooks Function({bool clipsRefs})>;
typedef $$ClipsTableCreateCompanionBuilder = ClipsCompanion Function({
  required String id,
  Value<String?> mediaId,
  required String languageCode,
  required String title,
  required int startMs,
  required int endMs,
  required String transcriptJson,
  required String audioBlobHash,
  Value<String?> thumbBlobHash,
  Value<bool> isSourceDetached,
  required int createdAt,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$ClipsTableUpdateCompanionBuilder = ClipsCompanion Function({
  Value<String> id,
  Value<String?> mediaId,
  Value<String> languageCode,
  Value<String> title,
  Value<int> startMs,
  Value<int> endMs,
  Value<String> transcriptJson,
  Value<String> audioBlobHash,
  Value<String?> thumbBlobHash,
  Value<bool> isSourceDetached,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int> rowid,
});

final class $$ClipsTableReferences
    extends BaseReferences<_$EchoDatabase, $ClipsTable, Clip> {
  $$ClipsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $AssetBlobsTable _audioBlobHashTable(_$EchoDatabase db) =>
      db.assetBlobs.createAlias('clips__audio_blob_hash__asset_blobs__sha256');

  $$AssetBlobsTableProcessedTableManager get audioBlobHash {
    final $_column = $_itemColumn<String>('audio_blob_hash')!;

    final manager = $$AssetBlobsTableTableManager($_db, $_db.assetBlobs)
        .filter((f) => f.sha256.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_audioBlobHashTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: [item]));
  }
}

class $$ClipsTableFilterComposer extends Composer<_$EchoDatabase, $ClipsTable> {
  $$ClipsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get mediaId => $composableBuilder(
      column: $table.mediaId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get languageCode => $composableBuilder(
      column: $table.languageCode, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get title => $composableBuilder(
      column: $table.title, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get startMs => $composableBuilder(
      column: $table.startMs, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get endMs => $composableBuilder(
      column: $table.endMs, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get transcriptJson => $composableBuilder(
      column: $table.transcriptJson,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get thumbBlobHash => $composableBuilder(
      column: $table.thumbBlobHash, builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get isSourceDetached => $composableBuilder(
      column: $table.isSourceDetached,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));

  $$AssetBlobsTableFilterComposer get audioBlobHash {
    final $$AssetBlobsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.audioBlobHash,
        referencedTable: $db.assetBlobs,
        getReferencedColumn: (t) => t.sha256,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$AssetBlobsTableFilterComposer(
              $db: $db,
              $table: $db.assetBlobs,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$ClipsTableOrderingComposer
    extends Composer<_$EchoDatabase, $ClipsTable> {
  $$ClipsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get mediaId => $composableBuilder(
      column: $table.mediaId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get languageCode => $composableBuilder(
      column: $table.languageCode,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get title => $composableBuilder(
      column: $table.title, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get startMs => $composableBuilder(
      column: $table.startMs, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get endMs => $composableBuilder(
      column: $table.endMs, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get transcriptJson => $composableBuilder(
      column: $table.transcriptJson,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get thumbBlobHash => $composableBuilder(
      column: $table.thumbBlobHash,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get isSourceDetached => $composableBuilder(
      column: $table.isSourceDetached,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));

  $$AssetBlobsTableOrderingComposer get audioBlobHash {
    final $$AssetBlobsTableOrderingComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.audioBlobHash,
        referencedTable: $db.assetBlobs,
        getReferencedColumn: (t) => t.sha256,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$AssetBlobsTableOrderingComposer(
              $db: $db,
              $table: $db.assetBlobs,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$ClipsTableAnnotationComposer
    extends Composer<_$EchoDatabase, $ClipsTable> {
  $$ClipsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get mediaId =>
      $composableBuilder(column: $table.mediaId, builder: (column) => column);

  GeneratedColumn<String> get languageCode => $composableBuilder(
      column: $table.languageCode, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<int> get startMs =>
      $composableBuilder(column: $table.startMs, builder: (column) => column);

  GeneratedColumn<int> get endMs =>
      $composableBuilder(column: $table.endMs, builder: (column) => column);

  GeneratedColumn<String> get transcriptJson => $composableBuilder(
      column: $table.transcriptJson, builder: (column) => column);

  GeneratedColumn<String> get thumbBlobHash => $composableBuilder(
      column: $table.thumbBlobHash, builder: (column) => column);

  GeneratedColumn<bool> get isSourceDetached => $composableBuilder(
      column: $table.isSourceDetached, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  $$AssetBlobsTableAnnotationComposer get audioBlobHash {
    final $$AssetBlobsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.audioBlobHash,
        referencedTable: $db.assetBlobs,
        getReferencedColumn: (t) => t.sha256,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$AssetBlobsTableAnnotationComposer(
              $db: $db,
              $table: $db.assetBlobs,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$ClipsTableTableManager extends RootTableManager<
    _$EchoDatabase,
    $ClipsTable,
    Clip,
    $$ClipsTableFilterComposer,
    $$ClipsTableOrderingComposer,
    $$ClipsTableAnnotationComposer,
    $$ClipsTableCreateCompanionBuilder,
    $$ClipsTableUpdateCompanionBuilder,
    (Clip, $$ClipsTableReferences),
    Clip,
    PrefetchHooks Function({bool audioBlobHash})> {
  $$ClipsTableTableManager(_$EchoDatabase db, $ClipsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ClipsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ClipsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ClipsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String?> mediaId = const Value.absent(),
            Value<String> languageCode = const Value.absent(),
            Value<String> title = const Value.absent(),
            Value<int> startMs = const Value.absent(),
            Value<int> endMs = const Value.absent(),
            Value<String> transcriptJson = const Value.absent(),
            Value<String> audioBlobHash = const Value.absent(),
            Value<String?> thumbBlobHash = const Value.absent(),
            Value<bool> isSourceDetached = const Value.absent(),
            Value<int> createdAt = const Value.absent(),
            Value<int> updatedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              ClipsCompanion(
            id: id,
            mediaId: mediaId,
            languageCode: languageCode,
            title: title,
            startMs: startMs,
            endMs: endMs,
            transcriptJson: transcriptJson,
            audioBlobHash: audioBlobHash,
            thumbBlobHash: thumbBlobHash,
            isSourceDetached: isSourceDetached,
            createdAt: createdAt,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String id,
            Value<String?> mediaId = const Value.absent(),
            required String languageCode,
            required String title,
            required int startMs,
            required int endMs,
            required String transcriptJson,
            required String audioBlobHash,
            Value<String?> thumbBlobHash = const Value.absent(),
            Value<bool> isSourceDetached = const Value.absent(),
            required int createdAt,
            required int updatedAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              ClipsCompanion.insert(
            id: id,
            mediaId: mediaId,
            languageCode: languageCode,
            title: title,
            startMs: startMs,
            endMs: endMs,
            transcriptJson: transcriptJson,
            audioBlobHash: audioBlobHash,
            thumbBlobHash: thumbBlobHash,
            isSourceDetached: isSourceDetached,
            createdAt: createdAt,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$ClipsTable, Clip>(table),
                    $$ClipsTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: ({audioBlobHash = false}) {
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
                if (audioBlobHash) {
                  state = state.withJoin(
                    currentTable: table,
                    currentColumn: table.audioBlobHash,
                    referencedTable:
                        $$ClipsTableReferences._audioBlobHashTable(db),
                    referencedColumn:
                        $$ClipsTableReferences._audioBlobHashTable(db).sha256,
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

typedef $$ClipsTableProcessedTableManager = ProcessedTableManager<
    _$EchoDatabase,
    $ClipsTable,
    Clip,
    $$ClipsTableFilterComposer,
    $$ClipsTableOrderingComposer,
    $$ClipsTableAnnotationComposer,
    $$ClipsTableCreateCompanionBuilder,
    $$ClipsTableUpdateCompanionBuilder,
    (Clip, $$ClipsTableReferences),
    Clip,
    PrefetchHooks Function({bool audioBlobHash})>;
typedef $$FlashcardsTableCreateCompanionBuilder = FlashcardsCompanion Function({
  required String id,
  required String languageCode,
  required String cardType,
  required String frontText,
  Value<String?> backMeaning,
  Value<String?> contextSentence,
  Value<String?> contextTrans,
  Value<String?> mediaId,
  Value<String?> clipId,
  Value<int?> timestampMs,
  Value<String?> audioBlobHash,
  Value<String?> thumbBlobHash,
  Value<String?> cefrLevel,
  Value<String> status,
  Value<double> fsrsStability,
  Value<double> fsrsDifficulty,
  required int dueAt,
  Value<int> reps,
  Value<int> lapses,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$FlashcardsTableUpdateCompanionBuilder = FlashcardsCompanion Function({
  Value<String> id,
  Value<String> languageCode,
  Value<String> cardType,
  Value<String> frontText,
  Value<String?> backMeaning,
  Value<String?> contextSentence,
  Value<String?> contextTrans,
  Value<String?> mediaId,
  Value<String?> clipId,
  Value<int?> timestampMs,
  Value<String?> audioBlobHash,
  Value<String?> thumbBlobHash,
  Value<String?> cefrLevel,
  Value<String> status,
  Value<double> fsrsStability,
  Value<double> fsrsDifficulty,
  Value<int> dueAt,
  Value<int> reps,
  Value<int> lapses,
  Value<int> updatedAt,
  Value<int> rowid,
});

final class $$FlashcardsTableReferences
    extends BaseReferences<_$EchoDatabase, $FlashcardsTable, Flashcard> {
  $$FlashcardsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$ReviewLogsTable, List<ReviewLog>>
      _reviewLogsRefsTable(_$EchoDatabase db) =>
          MultiTypedResultKey.fromTable(db.reviewLogs,
              aliasName: 'flashcards__id__review_logs__card_id');

  $$ReviewLogsTableProcessedTableManager get reviewLogsRefs {
    final manager = $$ReviewLogsTableTableManager($_db, $_db.reviewLogs)
        .filter((f) => f.cardId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_reviewLogsRefsTable($_db));
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: cache));
  }
}

class $$FlashcardsTableFilterComposer
    extends Composer<_$EchoDatabase, $FlashcardsTable> {
  $$FlashcardsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get languageCode => $composableBuilder(
      column: $table.languageCode, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get cardType => $composableBuilder(
      column: $table.cardType, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get frontText => $composableBuilder(
      column: $table.frontText, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get backMeaning => $composableBuilder(
      column: $table.backMeaning, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get contextSentence => $composableBuilder(
      column: $table.contextSentence,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get contextTrans => $composableBuilder(
      column: $table.contextTrans, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get mediaId => $composableBuilder(
      column: $table.mediaId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get clipId => $composableBuilder(
      column: $table.clipId, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get timestampMs => $composableBuilder(
      column: $table.timestampMs, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get audioBlobHash => $composableBuilder(
      column: $table.audioBlobHash, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get thumbBlobHash => $composableBuilder(
      column: $table.thumbBlobHash, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get cefrLevel => $composableBuilder(
      column: $table.cefrLevel, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get status => $composableBuilder(
      column: $table.status, builder: (column) => ColumnFilters(column));

  ColumnFilters<double> get fsrsStability => $composableBuilder(
      column: $table.fsrsStability, builder: (column) => ColumnFilters(column));

  ColumnFilters<double> get fsrsDifficulty => $composableBuilder(
      column: $table.fsrsDifficulty,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get dueAt => $composableBuilder(
      column: $table.dueAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get reps => $composableBuilder(
      column: $table.reps, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get lapses => $composableBuilder(
      column: $table.lapses, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));

  Expression<bool> reviewLogsRefs(
      Expression<bool> Function($$ReviewLogsTableFilterComposer f) f) {
    final $$ReviewLogsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.id,
        referencedTable: $db.reviewLogs,
        getReferencedColumn: (t) => t.cardId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$ReviewLogsTableFilterComposer(
              $db: $db,
              $table: $db.reviewLogs,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$FlashcardsTableOrderingComposer
    extends Composer<_$EchoDatabase, $FlashcardsTable> {
  $$FlashcardsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get languageCode => $composableBuilder(
      column: $table.languageCode,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get cardType => $composableBuilder(
      column: $table.cardType, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get frontText => $composableBuilder(
      column: $table.frontText, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get backMeaning => $composableBuilder(
      column: $table.backMeaning, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get contextSentence => $composableBuilder(
      column: $table.contextSentence,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get contextTrans => $composableBuilder(
      column: $table.contextTrans,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get mediaId => $composableBuilder(
      column: $table.mediaId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get clipId => $composableBuilder(
      column: $table.clipId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get timestampMs => $composableBuilder(
      column: $table.timestampMs, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get audioBlobHash => $composableBuilder(
      column: $table.audioBlobHash,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get thumbBlobHash => $composableBuilder(
      column: $table.thumbBlobHash,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get cefrLevel => $composableBuilder(
      column: $table.cefrLevel, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get status => $composableBuilder(
      column: $table.status, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<double> get fsrsStability => $composableBuilder(
      column: $table.fsrsStability,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<double> get fsrsDifficulty => $composableBuilder(
      column: $table.fsrsDifficulty,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get dueAt => $composableBuilder(
      column: $table.dueAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get reps => $composableBuilder(
      column: $table.reps, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get lapses => $composableBuilder(
      column: $table.lapses, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));
}

class $$FlashcardsTableAnnotationComposer
    extends Composer<_$EchoDatabase, $FlashcardsTable> {
  $$FlashcardsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get languageCode => $composableBuilder(
      column: $table.languageCode, builder: (column) => column);

  GeneratedColumn<String> get cardType =>
      $composableBuilder(column: $table.cardType, builder: (column) => column);

  GeneratedColumn<String> get frontText =>
      $composableBuilder(column: $table.frontText, builder: (column) => column);

  GeneratedColumn<String> get backMeaning => $composableBuilder(
      column: $table.backMeaning, builder: (column) => column);

  GeneratedColumn<String> get contextSentence => $composableBuilder(
      column: $table.contextSentence, builder: (column) => column);

  GeneratedColumn<String> get contextTrans => $composableBuilder(
      column: $table.contextTrans, builder: (column) => column);

  GeneratedColumn<String> get mediaId =>
      $composableBuilder(column: $table.mediaId, builder: (column) => column);

  GeneratedColumn<String> get clipId =>
      $composableBuilder(column: $table.clipId, builder: (column) => column);

  GeneratedColumn<int> get timestampMs => $composableBuilder(
      column: $table.timestampMs, builder: (column) => column);

  GeneratedColumn<String> get audioBlobHash => $composableBuilder(
      column: $table.audioBlobHash, builder: (column) => column);

  GeneratedColumn<String> get thumbBlobHash => $composableBuilder(
      column: $table.thumbBlobHash, builder: (column) => column);

  GeneratedColumn<String> get cefrLevel =>
      $composableBuilder(column: $table.cefrLevel, builder: (column) => column);

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<double> get fsrsStability => $composableBuilder(
      column: $table.fsrsStability, builder: (column) => column);

  GeneratedColumn<double> get fsrsDifficulty => $composableBuilder(
      column: $table.fsrsDifficulty, builder: (column) => column);

  GeneratedColumn<int> get dueAt =>
      $composableBuilder(column: $table.dueAt, builder: (column) => column);

  GeneratedColumn<int> get reps =>
      $composableBuilder(column: $table.reps, builder: (column) => column);

  GeneratedColumn<int> get lapses =>
      $composableBuilder(column: $table.lapses, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  Expression<T> reviewLogsRefs<T extends Object>(
      Expression<T> Function($$ReviewLogsTableAnnotationComposer a) f) {
    final $$ReviewLogsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.id,
        referencedTable: $db.reviewLogs,
        getReferencedColumn: (t) => t.cardId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$ReviewLogsTableAnnotationComposer(
              $db: $db,
              $table: $db.reviewLogs,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$FlashcardsTableTableManager extends RootTableManager<
    _$EchoDatabase,
    $FlashcardsTable,
    Flashcard,
    $$FlashcardsTableFilterComposer,
    $$FlashcardsTableOrderingComposer,
    $$FlashcardsTableAnnotationComposer,
    $$FlashcardsTableCreateCompanionBuilder,
    $$FlashcardsTableUpdateCompanionBuilder,
    (Flashcard, $$FlashcardsTableReferences),
    Flashcard,
    PrefetchHooks Function({bool reviewLogsRefs})> {
  $$FlashcardsTableTableManager(_$EchoDatabase db, $FlashcardsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FlashcardsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$FlashcardsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$FlashcardsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String> languageCode = const Value.absent(),
            Value<String> cardType = const Value.absent(),
            Value<String> frontText = const Value.absent(),
            Value<String?> backMeaning = const Value.absent(),
            Value<String?> contextSentence = const Value.absent(),
            Value<String?> contextTrans = const Value.absent(),
            Value<String?> mediaId = const Value.absent(),
            Value<String?> clipId = const Value.absent(),
            Value<int?> timestampMs = const Value.absent(),
            Value<String?> audioBlobHash = const Value.absent(),
            Value<String?> thumbBlobHash = const Value.absent(),
            Value<String?> cefrLevel = const Value.absent(),
            Value<String> status = const Value.absent(),
            Value<double> fsrsStability = const Value.absent(),
            Value<double> fsrsDifficulty = const Value.absent(),
            Value<int> dueAt = const Value.absent(),
            Value<int> reps = const Value.absent(),
            Value<int> lapses = const Value.absent(),
            Value<int> updatedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              FlashcardsCompanion(
            id: id,
            languageCode: languageCode,
            cardType: cardType,
            frontText: frontText,
            backMeaning: backMeaning,
            contextSentence: contextSentence,
            contextTrans: contextTrans,
            mediaId: mediaId,
            clipId: clipId,
            timestampMs: timestampMs,
            audioBlobHash: audioBlobHash,
            thumbBlobHash: thumbBlobHash,
            cefrLevel: cefrLevel,
            status: status,
            fsrsStability: fsrsStability,
            fsrsDifficulty: fsrsDifficulty,
            dueAt: dueAt,
            reps: reps,
            lapses: lapses,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String id,
            required String languageCode,
            required String cardType,
            required String frontText,
            Value<String?> backMeaning = const Value.absent(),
            Value<String?> contextSentence = const Value.absent(),
            Value<String?> contextTrans = const Value.absent(),
            Value<String?> mediaId = const Value.absent(),
            Value<String?> clipId = const Value.absent(),
            Value<int?> timestampMs = const Value.absent(),
            Value<String?> audioBlobHash = const Value.absent(),
            Value<String?> thumbBlobHash = const Value.absent(),
            Value<String?> cefrLevel = const Value.absent(),
            Value<String> status = const Value.absent(),
            Value<double> fsrsStability = const Value.absent(),
            Value<double> fsrsDifficulty = const Value.absent(),
            required int dueAt,
            Value<int> reps = const Value.absent(),
            Value<int> lapses = const Value.absent(),
            required int updatedAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              FlashcardsCompanion.insert(
            id: id,
            languageCode: languageCode,
            cardType: cardType,
            frontText: frontText,
            backMeaning: backMeaning,
            contextSentence: contextSentence,
            contextTrans: contextTrans,
            mediaId: mediaId,
            clipId: clipId,
            timestampMs: timestampMs,
            audioBlobHash: audioBlobHash,
            thumbBlobHash: thumbBlobHash,
            cefrLevel: cefrLevel,
            status: status,
            fsrsStability: fsrsStability,
            fsrsDifficulty: fsrsDifficulty,
            dueAt: dueAt,
            reps: reps,
            lapses: lapses,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$FlashcardsTable, Flashcard>(table),
                    $$FlashcardsTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: ({reviewLogsRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [if (reviewLogsRefs) db.reviewLogs],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (reviewLogsRefs)
                    await $_getPrefetchedDataByColumns<Flashcard,
                            $FlashcardsTable, ReviewLog, $ReviewLogsTable>(
                        currentTable: table,
                        referencedTable: $$FlashcardsTableReferences
                            ._reviewLogsRefsTable(db),
                        managerFromTypedResult: (p0) =>
                            $$FlashcardsTableReferences(db, table, p0)
                                .reviewLogsRefs,
                        currentColumn: 'id',
                        referencedColumn: 'card_id',
                        typedResults: items)
                ];
              },
            );
          },
        ));
}

typedef $$FlashcardsTableProcessedTableManager = ProcessedTableManager<
    _$EchoDatabase,
    $FlashcardsTable,
    Flashcard,
    $$FlashcardsTableFilterComposer,
    $$FlashcardsTableOrderingComposer,
    $$FlashcardsTableAnnotationComposer,
    $$FlashcardsTableCreateCompanionBuilder,
    $$FlashcardsTableUpdateCompanionBuilder,
    (Flashcard, $$FlashcardsTableReferences),
    Flashcard,
    PrefetchHooks Function({bool reviewLogsRefs})>;
typedef $$ReviewLogsTableCreateCompanionBuilder = ReviewLogsCompanion Function({
  required String id,
  required String cardId,
  required String sourceModule,
  required int rating,
  Value<int?> elapsedMs,
  required int reviewedAt,
  Value<int> rowid,
});
typedef $$ReviewLogsTableUpdateCompanionBuilder = ReviewLogsCompanion Function({
  Value<String> id,
  Value<String> cardId,
  Value<String> sourceModule,
  Value<int> rating,
  Value<int?> elapsedMs,
  Value<int> reviewedAt,
  Value<int> rowid,
});

final class $$ReviewLogsTableReferences
    extends BaseReferences<_$EchoDatabase, $ReviewLogsTable, ReviewLog> {
  $$ReviewLogsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $FlashcardsTable _cardIdTable(_$EchoDatabase db) =>
      db.flashcards.createAlias('review_logs__card_id__flashcards__id');

  $$FlashcardsTableProcessedTableManager get cardId {
    final $_column = $_itemColumn<String>('card_id')!;

    final manager = $$FlashcardsTableTableManager($_db, $_db.flashcards)
        .filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_cardIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: [item]));
  }
}

class $$ReviewLogsTableFilterComposer
    extends Composer<_$EchoDatabase, $ReviewLogsTable> {
  $$ReviewLogsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get sourceModule => $composableBuilder(
      column: $table.sourceModule, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get rating => $composableBuilder(
      column: $table.rating, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get elapsedMs => $composableBuilder(
      column: $table.elapsedMs, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get reviewedAt => $composableBuilder(
      column: $table.reviewedAt, builder: (column) => ColumnFilters(column));

  $$FlashcardsTableFilterComposer get cardId {
    final $$FlashcardsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.cardId,
        referencedTable: $db.flashcards,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$FlashcardsTableFilterComposer(
              $db: $db,
              $table: $db.flashcards,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$ReviewLogsTableOrderingComposer
    extends Composer<_$EchoDatabase, $ReviewLogsTable> {
  $$ReviewLogsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get sourceModule => $composableBuilder(
      column: $table.sourceModule,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get rating => $composableBuilder(
      column: $table.rating, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get elapsedMs => $composableBuilder(
      column: $table.elapsedMs, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get reviewedAt => $composableBuilder(
      column: $table.reviewedAt, builder: (column) => ColumnOrderings(column));

  $$FlashcardsTableOrderingComposer get cardId {
    final $$FlashcardsTableOrderingComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.cardId,
        referencedTable: $db.flashcards,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$FlashcardsTableOrderingComposer(
              $db: $db,
              $table: $db.flashcards,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$ReviewLogsTableAnnotationComposer
    extends Composer<_$EchoDatabase, $ReviewLogsTable> {
  $$ReviewLogsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get sourceModule => $composableBuilder(
      column: $table.sourceModule, builder: (column) => column);

  GeneratedColumn<int> get rating =>
      $composableBuilder(column: $table.rating, builder: (column) => column);

  GeneratedColumn<int> get elapsedMs =>
      $composableBuilder(column: $table.elapsedMs, builder: (column) => column);

  GeneratedColumn<int> get reviewedAt => $composableBuilder(
      column: $table.reviewedAt, builder: (column) => column);

  $$FlashcardsTableAnnotationComposer get cardId {
    final $$FlashcardsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.cardId,
        referencedTable: $db.flashcards,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$FlashcardsTableAnnotationComposer(
              $db: $db,
              $table: $db.flashcards,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$ReviewLogsTableTableManager extends RootTableManager<
    _$EchoDatabase,
    $ReviewLogsTable,
    ReviewLog,
    $$ReviewLogsTableFilterComposer,
    $$ReviewLogsTableOrderingComposer,
    $$ReviewLogsTableAnnotationComposer,
    $$ReviewLogsTableCreateCompanionBuilder,
    $$ReviewLogsTableUpdateCompanionBuilder,
    (ReviewLog, $$ReviewLogsTableReferences),
    ReviewLog,
    PrefetchHooks Function({bool cardId})> {
  $$ReviewLogsTableTableManager(_$EchoDatabase db, $ReviewLogsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ReviewLogsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ReviewLogsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ReviewLogsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String> cardId = const Value.absent(),
            Value<String> sourceModule = const Value.absent(),
            Value<int> rating = const Value.absent(),
            Value<int?> elapsedMs = const Value.absent(),
            Value<int> reviewedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              ReviewLogsCompanion(
            id: id,
            cardId: cardId,
            sourceModule: sourceModule,
            rating: rating,
            elapsedMs: elapsedMs,
            reviewedAt: reviewedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String id,
            required String cardId,
            required String sourceModule,
            required int rating,
            Value<int?> elapsedMs = const Value.absent(),
            required int reviewedAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              ReviewLogsCompanion.insert(
            id: id,
            cardId: cardId,
            sourceModule: sourceModule,
            rating: rating,
            elapsedMs: elapsedMs,
            reviewedAt: reviewedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$ReviewLogsTable, ReviewLog>(table),
                    $$ReviewLogsTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: ({cardId = false}) {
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
                if (cardId) {
                  state = state.withJoin(
                    currentTable: table,
                    currentColumn: table.cardId,
                    referencedTable:
                        $$ReviewLogsTableReferences._cardIdTable(db),
                    referencedColumn:
                        $$ReviewLogsTableReferences._cardIdTable(db).id,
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

typedef $$ReviewLogsTableProcessedTableManager = ProcessedTableManager<
    _$EchoDatabase,
    $ReviewLogsTable,
    ReviewLog,
    $$ReviewLogsTableFilterComposer,
    $$ReviewLogsTableOrderingComposer,
    $$ReviewLogsTableAnnotationComposer,
    $$ReviewLogsTableCreateCompanionBuilder,
    $$ReviewLogsTableUpdateCompanionBuilder,
    (ReviewLog, $$ReviewLogsTableReferences),
    ReviewLog,
    PrefetchHooks Function({bool cardId})>;
typedef $$LanguageProfilesTableCreateCompanionBuilder
    = LanguageProfilesCompanion Function({
  required String languageCode,
  Value<String> cefrLevel,
  Value<bool> packInstalled,
  Value<String?> packVersion,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$LanguageProfilesTableUpdateCompanionBuilder
    = LanguageProfilesCompanion Function({
  Value<String> languageCode,
  Value<String> cefrLevel,
  Value<bool> packInstalled,
  Value<String?> packVersion,
  Value<int> updatedAt,
  Value<int> rowid,
});

class $$LanguageProfilesTableFilterComposer
    extends Composer<_$EchoDatabase, $LanguageProfilesTable> {
  $$LanguageProfilesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get languageCode => $composableBuilder(
      column: $table.languageCode, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get cefrLevel => $composableBuilder(
      column: $table.cefrLevel, builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get packInstalled => $composableBuilder(
      column: $table.packInstalled, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get packVersion => $composableBuilder(
      column: $table.packVersion, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));
}

class $$LanguageProfilesTableOrderingComposer
    extends Composer<_$EchoDatabase, $LanguageProfilesTable> {
  $$LanguageProfilesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get languageCode => $composableBuilder(
      column: $table.languageCode,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get cefrLevel => $composableBuilder(
      column: $table.cefrLevel, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get packInstalled => $composableBuilder(
      column: $table.packInstalled,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get packVersion => $composableBuilder(
      column: $table.packVersion, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));
}

class $$LanguageProfilesTableAnnotationComposer
    extends Composer<_$EchoDatabase, $LanguageProfilesTable> {
  $$LanguageProfilesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get languageCode => $composableBuilder(
      column: $table.languageCode, builder: (column) => column);

  GeneratedColumn<String> get cefrLevel =>
      $composableBuilder(column: $table.cefrLevel, builder: (column) => column);

  GeneratedColumn<bool> get packInstalled => $composableBuilder(
      column: $table.packInstalled, builder: (column) => column);

  GeneratedColumn<String> get packVersion => $composableBuilder(
      column: $table.packVersion, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$LanguageProfilesTableTableManager extends RootTableManager<
    _$EchoDatabase,
    $LanguageProfilesTable,
    LanguageProfile,
    $$LanguageProfilesTableFilterComposer,
    $$LanguageProfilesTableOrderingComposer,
    $$LanguageProfilesTableAnnotationComposer,
    $$LanguageProfilesTableCreateCompanionBuilder,
    $$LanguageProfilesTableUpdateCompanionBuilder,
    (
      LanguageProfile,
      BaseReferences<_$EchoDatabase, $LanguageProfilesTable, LanguageProfile>
    ),
    LanguageProfile,
    PrefetchHooks Function()> {
  $$LanguageProfilesTableTableManager(
      _$EchoDatabase db, $LanguageProfilesTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LanguageProfilesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LanguageProfilesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LanguageProfilesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> languageCode = const Value.absent(),
            Value<String> cefrLevel = const Value.absent(),
            Value<bool> packInstalled = const Value.absent(),
            Value<String?> packVersion = const Value.absent(),
            Value<int> updatedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              LanguageProfilesCompanion(
            languageCode: languageCode,
            cefrLevel: cefrLevel,
            packInstalled: packInstalled,
            packVersion: packVersion,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String languageCode,
            Value<String> cefrLevel = const Value.absent(),
            Value<bool> packInstalled = const Value.absent(),
            Value<String?> packVersion = const Value.absent(),
            required int updatedAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              LanguageProfilesCompanion.insert(
            languageCode: languageCode,
            cefrLevel: cefrLevel,
            packInstalled: packInstalled,
            packVersion: packVersion,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$LanguageProfilesTable, LanguageProfile>(table),
                    BaseReferences<_$EchoDatabase, $LanguageProfilesTable,
                        LanguageProfile>(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$LanguageProfilesTableProcessedTableManager = ProcessedTableManager<
    _$EchoDatabase,
    $LanguageProfilesTable,
    LanguageProfile,
    $$LanguageProfilesTableFilterComposer,
    $$LanguageProfilesTableOrderingComposer,
    $$LanguageProfilesTableAnnotationComposer,
    $$LanguageProfilesTableCreateCompanionBuilder,
    $$LanguageProfilesTableUpdateCompanionBuilder,
    (
      LanguageProfile,
      BaseReferences<_$EchoDatabase, $LanguageProfilesTable, LanguageProfile>
    ),
    LanguageProfile,
    PrefetchHooks Function()>;
typedef $$SyncOpsTableCreateCompanionBuilder = SyncOpsCompanion Function({
  Value<int> localSeq,
  required String opId,
  required String deviceId,
  required String entityType,
  required String entityId,
  required String opType,
  required String payloadJson,
  Value<int> pushedCursor,
  required int createdAt,
});
typedef $$SyncOpsTableUpdateCompanionBuilder = SyncOpsCompanion Function({
  Value<int> localSeq,
  Value<String> opId,
  Value<String> deviceId,
  Value<String> entityType,
  Value<String> entityId,
  Value<String> opType,
  Value<String> payloadJson,
  Value<int> pushedCursor,
  Value<int> createdAt,
});

class $$SyncOpsTableFilterComposer
    extends Composer<_$EchoDatabase, $SyncOpsTable> {
  $$SyncOpsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get localSeq => $composableBuilder(
      column: $table.localSeq, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get opId => $composableBuilder(
      column: $table.opId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get deviceId => $composableBuilder(
      column: $table.deviceId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get entityType => $composableBuilder(
      column: $table.entityType, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get entityId => $composableBuilder(
      column: $table.entityId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get opType => $composableBuilder(
      column: $table.opType, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get payloadJson => $composableBuilder(
      column: $table.payloadJson, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get pushedCursor => $composableBuilder(
      column: $table.pushedCursor, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnFilters(column));
}

class $$SyncOpsTableOrderingComposer
    extends Composer<_$EchoDatabase, $SyncOpsTable> {
  $$SyncOpsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get localSeq => $composableBuilder(
      column: $table.localSeq, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get opId => $composableBuilder(
      column: $table.opId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get deviceId => $composableBuilder(
      column: $table.deviceId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get entityType => $composableBuilder(
      column: $table.entityType, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get entityId => $composableBuilder(
      column: $table.entityId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get opType => $composableBuilder(
      column: $table.opType, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get payloadJson => $composableBuilder(
      column: $table.payloadJson, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get pushedCursor => $composableBuilder(
      column: $table.pushedCursor,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnOrderings(column));
}

class $$SyncOpsTableAnnotationComposer
    extends Composer<_$EchoDatabase, $SyncOpsTable> {
  $$SyncOpsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get localSeq =>
      $composableBuilder(column: $table.localSeq, builder: (column) => column);

  GeneratedColumn<String> get opId =>
      $composableBuilder(column: $table.opId, builder: (column) => column);

  GeneratedColumn<String> get deviceId =>
      $composableBuilder(column: $table.deviceId, builder: (column) => column);

  GeneratedColumn<String> get entityType => $composableBuilder(
      column: $table.entityType, builder: (column) => column);

  GeneratedColumn<String> get entityId =>
      $composableBuilder(column: $table.entityId, builder: (column) => column);

  GeneratedColumn<String> get opType =>
      $composableBuilder(column: $table.opType, builder: (column) => column);

  GeneratedColumn<String> get payloadJson => $composableBuilder(
      column: $table.payloadJson, builder: (column) => column);

  GeneratedColumn<int> get pushedCursor => $composableBuilder(
      column: $table.pushedCursor, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$SyncOpsTableTableManager extends RootTableManager<
    _$EchoDatabase,
    $SyncOpsTable,
    SyncOp,
    $$SyncOpsTableFilterComposer,
    $$SyncOpsTableOrderingComposer,
    $$SyncOpsTableAnnotationComposer,
    $$SyncOpsTableCreateCompanionBuilder,
    $$SyncOpsTableUpdateCompanionBuilder,
    (SyncOp, BaseReferences<_$EchoDatabase, $SyncOpsTable, SyncOp>),
    SyncOp,
    PrefetchHooks Function()> {
  $$SyncOpsTableTableManager(_$EchoDatabase db, $SyncOpsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SyncOpsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SyncOpsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SyncOpsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<int> localSeq = const Value.absent(),
            Value<String> opId = const Value.absent(),
            Value<String> deviceId = const Value.absent(),
            Value<String> entityType = const Value.absent(),
            Value<String> entityId = const Value.absent(),
            Value<String> opType = const Value.absent(),
            Value<String> payloadJson = const Value.absent(),
            Value<int> pushedCursor = const Value.absent(),
            Value<int> createdAt = const Value.absent(),
          }) =>
              SyncOpsCompanion(
            localSeq: localSeq,
            opId: opId,
            deviceId: deviceId,
            entityType: entityType,
            entityId: entityId,
            opType: opType,
            payloadJson: payloadJson,
            pushedCursor: pushedCursor,
            createdAt: createdAt,
          ),
          createCompanionCallback: ({
            Value<int> localSeq = const Value.absent(),
            required String opId,
            required String deviceId,
            required String entityType,
            required String entityId,
            required String opType,
            required String payloadJson,
            Value<int> pushedCursor = const Value.absent(),
            required int createdAt,
          }) =>
              SyncOpsCompanion.insert(
            localSeq: localSeq,
            opId: opId,
            deviceId: deviceId,
            entityType: entityType,
            entityId: entityId,
            opType: opType,
            payloadJson: payloadJson,
            pushedCursor: pushedCursor,
            createdAt: createdAt,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$SyncOpsTable, SyncOp>(table),
                    BaseReferences<_$EchoDatabase, $SyncOpsTable, SyncOp>(
                        db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$SyncOpsTableProcessedTableManager = ProcessedTableManager<
    _$EchoDatabase,
    $SyncOpsTable,
    SyncOp,
    $$SyncOpsTableFilterComposer,
    $$SyncOpsTableOrderingComposer,
    $$SyncOpsTableAnnotationComposer,
    $$SyncOpsTableCreateCompanionBuilder,
    $$SyncOpsTableUpdateCompanionBuilder,
    (SyncOp, BaseReferences<_$EchoDatabase, $SyncOpsTable, SyncOp>),
    SyncOp,
    PrefetchHooks Function()>;
typedef $$CustomGroupsTableCreateCompanionBuilder = CustomGroupsCompanion
    Function({
  required String id,
  required String title,
  Value<int> sortOrder,
  required int createdAt,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$CustomGroupsTableUpdateCompanionBuilder = CustomGroupsCompanion
    Function({
  Value<String> id,
  Value<String> title,
  Value<int> sortOrder,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int> rowid,
});

final class $$CustomGroupsTableReferences
    extends BaseReferences<_$EchoDatabase, $CustomGroupsTable, CustomGroup> {
  $$CustomGroupsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$CustomGroupMembersTable, List<CustomGroupMember>>
      _customGroupMembersRefsTable(_$EchoDatabase db) =>
          MultiTypedResultKey.fromTable(db.customGroupMembers,
              aliasName: 'custom_groups__id__custom_group_members__group_id');

  $$CustomGroupMembersTableProcessedTableManager get customGroupMembersRefs {
    final manager =
        $$CustomGroupMembersTableTableManager($_db, $_db.customGroupMembers)
            .filter((f) => f.groupId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache =
        $_typedResult.readTableOrNull(_customGroupMembersRefsTable($_db));
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: cache));
  }
}

class $$CustomGroupsTableFilterComposer
    extends Composer<_$EchoDatabase, $CustomGroupsTable> {
  $$CustomGroupsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get title => $composableBuilder(
      column: $table.title, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get sortOrder => $composableBuilder(
      column: $table.sortOrder, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));

  Expression<bool> customGroupMembersRefs(
      Expression<bool> Function($$CustomGroupMembersTableFilterComposer f) f) {
    final $$CustomGroupMembersTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.id,
        referencedTable: $db.customGroupMembers,
        getReferencedColumn: (t) => t.groupId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$CustomGroupMembersTableFilterComposer(
              $db: $db,
              $table: $db.customGroupMembers,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$CustomGroupsTableOrderingComposer
    extends Composer<_$EchoDatabase, $CustomGroupsTable> {
  $$CustomGroupsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get title => $composableBuilder(
      column: $table.title, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get sortOrder => $composableBuilder(
      column: $table.sortOrder, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));
}

class $$CustomGroupsTableAnnotationComposer
    extends Composer<_$EchoDatabase, $CustomGroupsTable> {
  $$CustomGroupsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  Expression<T> customGroupMembersRefs<T extends Object>(
      Expression<T> Function($$CustomGroupMembersTableAnnotationComposer a) f) {
    final $$CustomGroupMembersTableAnnotationComposer composer =
        $composerBuilder(
            composer: this,
            getCurrentColumn: (t) => t.id,
            referencedTable: $db.customGroupMembers,
            getReferencedColumn: (t) => t.groupId,
            builder: (joinBuilder,
                    {$addJoinBuilderToRootComposer,
                    $removeJoinBuilderFromRootComposer}) =>
                $$CustomGroupMembersTableAnnotationComposer(
                  $db: $db,
                  $table: $db.customGroupMembers,
                  $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                  joinBuilder: joinBuilder,
                  $removeJoinBuilderFromRootComposer:
                      $removeJoinBuilderFromRootComposer,
                ));
    return f(composer);
  }
}

class $$CustomGroupsTableTableManager extends RootTableManager<
    _$EchoDatabase,
    $CustomGroupsTable,
    CustomGroup,
    $$CustomGroupsTableFilterComposer,
    $$CustomGroupsTableOrderingComposer,
    $$CustomGroupsTableAnnotationComposer,
    $$CustomGroupsTableCreateCompanionBuilder,
    $$CustomGroupsTableUpdateCompanionBuilder,
    (CustomGroup, $$CustomGroupsTableReferences),
    CustomGroup,
    PrefetchHooks Function({bool customGroupMembersRefs})> {
  $$CustomGroupsTableTableManager(_$EchoDatabase db, $CustomGroupsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CustomGroupsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CustomGroupsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CustomGroupsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String> title = const Value.absent(),
            Value<int> sortOrder = const Value.absent(),
            Value<int> createdAt = const Value.absent(),
            Value<int> updatedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              CustomGroupsCompanion(
            id: id,
            title: title,
            sortOrder: sortOrder,
            createdAt: createdAt,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String id,
            required String title,
            Value<int> sortOrder = const Value.absent(),
            required int createdAt,
            required int updatedAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              CustomGroupsCompanion.insert(
            id: id,
            title: title,
            sortOrder: sortOrder,
            createdAt: createdAt,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$CustomGroupsTable, CustomGroup>(table),
                    $$CustomGroupsTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: ({customGroupMembersRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [
                if (customGroupMembersRefs) db.customGroupMembers
              ],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (customGroupMembersRefs)
                    await $_getPrefetchedDataByColumns<
                            CustomGroup,
                            $CustomGroupsTable,
                            CustomGroupMember,
                            $CustomGroupMembersTable>(
                        currentTable: table,
                        referencedTable: $$CustomGroupsTableReferences
                            ._customGroupMembersRefsTable(db),
                        managerFromTypedResult: (p0) =>
                            $$CustomGroupsTableReferences(db, table, p0)
                                .customGroupMembersRefs,
                        currentColumn: 'id',
                        referencedColumn: 'group_id',
                        typedResults: items)
                ];
              },
            );
          },
        ));
}

typedef $$CustomGroupsTableProcessedTableManager = ProcessedTableManager<
    _$EchoDatabase,
    $CustomGroupsTable,
    CustomGroup,
    $$CustomGroupsTableFilterComposer,
    $$CustomGroupsTableOrderingComposer,
    $$CustomGroupsTableAnnotationComposer,
    $$CustomGroupsTableCreateCompanionBuilder,
    $$CustomGroupsTableUpdateCompanionBuilder,
    (CustomGroup, $$CustomGroupsTableReferences),
    CustomGroup,
    PrefetchHooks Function({bool customGroupMembersRefs})>;
typedef $$CustomGroupMembersTableCreateCompanionBuilder
    = CustomGroupMembersCompanion Function({
  required String id,
  required String groupId,
  required String memberKind,
  required String memberId,
  required int createdAt,
  Value<int> rowid,
});
typedef $$CustomGroupMembersTableUpdateCompanionBuilder
    = CustomGroupMembersCompanion Function({
  Value<String> id,
  Value<String> groupId,
  Value<String> memberKind,
  Value<String> memberId,
  Value<int> createdAt,
  Value<int> rowid,
});

final class $$CustomGroupMembersTableReferences extends BaseReferences<
    _$EchoDatabase, $CustomGroupMembersTable, CustomGroupMember> {
  $$CustomGroupMembersTableReferences(
      super.$_db, super.$_table, super.$_typedResult);

  static $CustomGroupsTable _groupIdTable(_$EchoDatabase db) => db.customGroups
      .createAlias('custom_group_members__group_id__custom_groups__id');

  $$CustomGroupsTableProcessedTableManager get groupId {
    final $_column = $_itemColumn<String>('group_id')!;

    final manager = $$CustomGroupsTableTableManager($_db, $_db.customGroups)
        .filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_groupIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: [item]));
  }
}

class $$CustomGroupMembersTableFilterComposer
    extends Composer<_$EchoDatabase, $CustomGroupMembersTable> {
  $$CustomGroupMembersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get memberKind => $composableBuilder(
      column: $table.memberKind, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get memberId => $composableBuilder(
      column: $table.memberId, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnFilters(column));

  $$CustomGroupsTableFilterComposer get groupId {
    final $$CustomGroupsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.groupId,
        referencedTable: $db.customGroups,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$CustomGroupsTableFilterComposer(
              $db: $db,
              $table: $db.customGroups,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$CustomGroupMembersTableOrderingComposer
    extends Composer<_$EchoDatabase, $CustomGroupMembersTable> {
  $$CustomGroupMembersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get memberKind => $composableBuilder(
      column: $table.memberKind, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get memberId => $composableBuilder(
      column: $table.memberId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnOrderings(column));

  $$CustomGroupsTableOrderingComposer get groupId {
    final $$CustomGroupsTableOrderingComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.groupId,
        referencedTable: $db.customGroups,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$CustomGroupsTableOrderingComposer(
              $db: $db,
              $table: $db.customGroups,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$CustomGroupMembersTableAnnotationComposer
    extends Composer<_$EchoDatabase, $CustomGroupMembersTable> {
  $$CustomGroupMembersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get memberKind => $composableBuilder(
      column: $table.memberKind, builder: (column) => column);

  GeneratedColumn<String> get memberId =>
      $composableBuilder(column: $table.memberId, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$CustomGroupsTableAnnotationComposer get groupId {
    final $$CustomGroupsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.groupId,
        referencedTable: $db.customGroups,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$CustomGroupsTableAnnotationComposer(
              $db: $db,
              $table: $db.customGroups,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$CustomGroupMembersTableTableManager extends RootTableManager<
    _$EchoDatabase,
    $CustomGroupMembersTable,
    CustomGroupMember,
    $$CustomGroupMembersTableFilterComposer,
    $$CustomGroupMembersTableOrderingComposer,
    $$CustomGroupMembersTableAnnotationComposer,
    $$CustomGroupMembersTableCreateCompanionBuilder,
    $$CustomGroupMembersTableUpdateCompanionBuilder,
    (CustomGroupMember, $$CustomGroupMembersTableReferences),
    CustomGroupMember,
    PrefetchHooks Function({bool groupId})> {
  $$CustomGroupMembersTableTableManager(
      _$EchoDatabase db, $CustomGroupMembersTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CustomGroupMembersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CustomGroupMembersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CustomGroupMembersTableAnnotationComposer(
                  $db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String> groupId = const Value.absent(),
            Value<String> memberKind = const Value.absent(),
            Value<String> memberId = const Value.absent(),
            Value<int> createdAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              CustomGroupMembersCompanion(
            id: id,
            groupId: groupId,
            memberKind: memberKind,
            memberId: memberId,
            createdAt: createdAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String id,
            required String groupId,
            required String memberKind,
            required String memberId,
            required int createdAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              CustomGroupMembersCompanion.insert(
            id: id,
            groupId: groupId,
            memberKind: memberKind,
            memberId: memberId,
            createdAt: createdAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$CustomGroupMembersTable, CustomGroupMember>(
                        table),
                    $$CustomGroupMembersTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: ({groupId = false}) {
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
                if (groupId) {
                  state = state.withJoin(
                    currentTable: table,
                    currentColumn: table.groupId,
                    referencedTable:
                        $$CustomGroupMembersTableReferences._groupIdTable(db),
                    referencedColumn: $$CustomGroupMembersTableReferences
                        ._groupIdTable(db)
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

typedef $$CustomGroupMembersTableProcessedTableManager = ProcessedTableManager<
    _$EchoDatabase,
    $CustomGroupMembersTable,
    CustomGroupMember,
    $$CustomGroupMembersTableFilterComposer,
    $$CustomGroupMembersTableOrderingComposer,
    $$CustomGroupMembersTableAnnotationComposer,
    $$CustomGroupMembersTableCreateCompanionBuilder,
    $$CustomGroupMembersTableUpdateCompanionBuilder,
    (CustomGroupMember, $$CustomGroupMembersTableReferences),
    CustomGroupMember,
    PrefetchHooks Function({bool groupId})>;
typedef $$DictationItemsTableCreateCompanionBuilder = DictationItemsCompanion
    Function({
  required String id,
  required String languageCode,
  required String sourceKind,
  Value<String?> mediaId,
  Value<String?> clipId,
  Value<int?> cueIndex,
  required String sentenceText,
  Value<String?> translationText,
  Value<String?> audioBlobHash,
  Value<int> mistakeCount,
  Value<int?> lastPracticedAt,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$DictationItemsTableUpdateCompanionBuilder = DictationItemsCompanion
    Function({
  Value<String> id,
  Value<String> languageCode,
  Value<String> sourceKind,
  Value<String?> mediaId,
  Value<String?> clipId,
  Value<int?> cueIndex,
  Value<String> sentenceText,
  Value<String?> translationText,
  Value<String?> audioBlobHash,
  Value<int> mistakeCount,
  Value<int?> lastPracticedAt,
  Value<int> updatedAt,
  Value<int> rowid,
});

class $$DictationItemsTableFilterComposer
    extends Composer<_$EchoDatabase, $DictationItemsTable> {
  $$DictationItemsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get languageCode => $composableBuilder(
      column: $table.languageCode, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get sourceKind => $composableBuilder(
      column: $table.sourceKind, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get mediaId => $composableBuilder(
      column: $table.mediaId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get clipId => $composableBuilder(
      column: $table.clipId, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get cueIndex => $composableBuilder(
      column: $table.cueIndex, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get sentenceText => $composableBuilder(
      column: $table.sentenceText, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get translationText => $composableBuilder(
      column: $table.translationText,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get audioBlobHash => $composableBuilder(
      column: $table.audioBlobHash, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get mistakeCount => $composableBuilder(
      column: $table.mistakeCount, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get lastPracticedAt => $composableBuilder(
      column: $table.lastPracticedAt,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));
}

class $$DictationItemsTableOrderingComposer
    extends Composer<_$EchoDatabase, $DictationItemsTable> {
  $$DictationItemsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get languageCode => $composableBuilder(
      column: $table.languageCode,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get sourceKind => $composableBuilder(
      column: $table.sourceKind, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get mediaId => $composableBuilder(
      column: $table.mediaId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get clipId => $composableBuilder(
      column: $table.clipId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get cueIndex => $composableBuilder(
      column: $table.cueIndex, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get sentenceText => $composableBuilder(
      column: $table.sentenceText,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get translationText => $composableBuilder(
      column: $table.translationText,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get audioBlobHash => $composableBuilder(
      column: $table.audioBlobHash,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get mistakeCount => $composableBuilder(
      column: $table.mistakeCount,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get lastPracticedAt => $composableBuilder(
      column: $table.lastPracticedAt,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));
}

class $$DictationItemsTableAnnotationComposer
    extends Composer<_$EchoDatabase, $DictationItemsTable> {
  $$DictationItemsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get languageCode => $composableBuilder(
      column: $table.languageCode, builder: (column) => column);

  GeneratedColumn<String> get sourceKind => $composableBuilder(
      column: $table.sourceKind, builder: (column) => column);

  GeneratedColumn<String> get mediaId =>
      $composableBuilder(column: $table.mediaId, builder: (column) => column);

  GeneratedColumn<String> get clipId =>
      $composableBuilder(column: $table.clipId, builder: (column) => column);

  GeneratedColumn<int> get cueIndex =>
      $composableBuilder(column: $table.cueIndex, builder: (column) => column);

  GeneratedColumn<String> get sentenceText => $composableBuilder(
      column: $table.sentenceText, builder: (column) => column);

  GeneratedColumn<String> get translationText => $composableBuilder(
      column: $table.translationText, builder: (column) => column);

  GeneratedColumn<String> get audioBlobHash => $composableBuilder(
      column: $table.audioBlobHash, builder: (column) => column);

  GeneratedColumn<int> get mistakeCount => $composableBuilder(
      column: $table.mistakeCount, builder: (column) => column);

  GeneratedColumn<int> get lastPracticedAt => $composableBuilder(
      column: $table.lastPracticedAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$DictationItemsTableTableManager extends RootTableManager<
    _$EchoDatabase,
    $DictationItemsTable,
    DictationItem,
    $$DictationItemsTableFilterComposer,
    $$DictationItemsTableOrderingComposer,
    $$DictationItemsTableAnnotationComposer,
    $$DictationItemsTableCreateCompanionBuilder,
    $$DictationItemsTableUpdateCompanionBuilder,
    (
      DictationItem,
      BaseReferences<_$EchoDatabase, $DictationItemsTable, DictationItem>
    ),
    DictationItem,
    PrefetchHooks Function()> {
  $$DictationItemsTableTableManager(
      _$EchoDatabase db, $DictationItemsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DictationItemsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DictationItemsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DictationItemsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String> languageCode = const Value.absent(),
            Value<String> sourceKind = const Value.absent(),
            Value<String?> mediaId = const Value.absent(),
            Value<String?> clipId = const Value.absent(),
            Value<int?> cueIndex = const Value.absent(),
            Value<String> sentenceText = const Value.absent(),
            Value<String?> translationText = const Value.absent(),
            Value<String?> audioBlobHash = const Value.absent(),
            Value<int> mistakeCount = const Value.absent(),
            Value<int?> lastPracticedAt = const Value.absent(),
            Value<int> updatedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              DictationItemsCompanion(
            id: id,
            languageCode: languageCode,
            sourceKind: sourceKind,
            mediaId: mediaId,
            clipId: clipId,
            cueIndex: cueIndex,
            sentenceText: sentenceText,
            translationText: translationText,
            audioBlobHash: audioBlobHash,
            mistakeCount: mistakeCount,
            lastPracticedAt: lastPracticedAt,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String id,
            required String languageCode,
            required String sourceKind,
            Value<String?> mediaId = const Value.absent(),
            Value<String?> clipId = const Value.absent(),
            Value<int?> cueIndex = const Value.absent(),
            required String sentenceText,
            Value<String?> translationText = const Value.absent(),
            Value<String?> audioBlobHash = const Value.absent(),
            Value<int> mistakeCount = const Value.absent(),
            Value<int?> lastPracticedAt = const Value.absent(),
            required int updatedAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              DictationItemsCompanion.insert(
            id: id,
            languageCode: languageCode,
            sourceKind: sourceKind,
            mediaId: mediaId,
            clipId: clipId,
            cueIndex: cueIndex,
            sentenceText: sentenceText,
            translationText: translationText,
            audioBlobHash: audioBlobHash,
            mistakeCount: mistakeCount,
            lastPracticedAt: lastPracticedAt,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$DictationItemsTable, DictationItem>(table),
                    BaseReferences<_$EchoDatabase, $DictationItemsTable,
                        DictationItem>(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$DictationItemsTableProcessedTableManager = ProcessedTableManager<
    _$EchoDatabase,
    $DictationItemsTable,
    DictationItem,
    $$DictationItemsTableFilterComposer,
    $$DictationItemsTableOrderingComposer,
    $$DictationItemsTableAnnotationComposer,
    $$DictationItemsTableCreateCompanionBuilder,
    $$DictationItemsTableUpdateCompanionBuilder,
    (
      DictationItem,
      BaseReferences<_$EchoDatabase, $DictationItemsTable, DictationItem>
    ),
    DictationItem,
    PrefetchHooks Function()>;
typedef $$AppSettingsTableCreateCompanionBuilder = AppSettingsCompanion
    Function({
  required String key,
  required String valueJson,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$AppSettingsTableUpdateCompanionBuilder = AppSettingsCompanion
    Function({
  Value<String> key,
  Value<String> valueJson,
  Value<int> updatedAt,
  Value<int> rowid,
});

class $$AppSettingsTableFilterComposer
    extends Composer<_$EchoDatabase, $AppSettingsTable> {
  $$AppSettingsTableFilterComposer({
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

class $$AppSettingsTableOrderingComposer
    extends Composer<_$EchoDatabase, $AppSettingsTable> {
  $$AppSettingsTableOrderingComposer({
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

class $$AppSettingsTableAnnotationComposer
    extends Composer<_$EchoDatabase, $AppSettingsTable> {
  $$AppSettingsTableAnnotationComposer({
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

class $$AppSettingsTableTableManager extends RootTableManager<
    _$EchoDatabase,
    $AppSettingsTable,
    AppSetting,
    $$AppSettingsTableFilterComposer,
    $$AppSettingsTableOrderingComposer,
    $$AppSettingsTableAnnotationComposer,
    $$AppSettingsTableCreateCompanionBuilder,
    $$AppSettingsTableUpdateCompanionBuilder,
    (AppSetting, BaseReferences<_$EchoDatabase, $AppSettingsTable, AppSetting>),
    AppSetting,
    PrefetchHooks Function()> {
  $$AppSettingsTableTableManager(_$EchoDatabase db, $AppSettingsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AppSettingsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AppSettingsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AppSettingsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> key = const Value.absent(),
            Value<String> valueJson = const Value.absent(),
            Value<int> updatedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              AppSettingsCompanion(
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
              AppSettingsCompanion.insert(
            key: key,
            valueJson: valueJson,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$AppSettingsTable, AppSetting>(table),
                    BaseReferences<_$EchoDatabase, $AppSettingsTable,
                        AppSetting>(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$AppSettingsTableProcessedTableManager = ProcessedTableManager<
    _$EchoDatabase,
    $AppSettingsTable,
    AppSetting,
    $$AppSettingsTableFilterComposer,
    $$AppSettingsTableOrderingComposer,
    $$AppSettingsTableAnnotationComposer,
    $$AppSettingsTableCreateCompanionBuilder,
    $$AppSettingsTableUpdateCompanionBuilder,
    (AppSetting, BaseReferences<_$EchoDatabase, $AppSettingsTable, AppSetting>),
    AppSetting,
    PrefetchHooks Function()>;
typedef $$ServiceProviderInstancesTableCreateCompanionBuilder
    = ServiceProviderInstancesCompanion Function({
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
typedef $$ServiceProviderInstancesTableUpdateCompanionBuilder
    = ServiceProviderInstancesCompanion Function({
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

class $$ServiceProviderInstancesTableFilterComposer
    extends Composer<_$EchoDatabase, $ServiceProviderInstancesTable> {
  $$ServiceProviderInstancesTableFilterComposer({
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

class $$ServiceProviderInstancesTableOrderingComposer
    extends Composer<_$EchoDatabase, $ServiceProviderInstancesTable> {
  $$ServiceProviderInstancesTableOrderingComposer({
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

class $$ServiceProviderInstancesTableAnnotationComposer
    extends Composer<_$EchoDatabase, $ServiceProviderInstancesTable> {
  $$ServiceProviderInstancesTableAnnotationComposer({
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

class $$ServiceProviderInstancesTableTableManager extends RootTableManager<
    _$EchoDatabase,
    $ServiceProviderInstancesTable,
    ServiceProviderInstanceRow,
    $$ServiceProviderInstancesTableFilterComposer,
    $$ServiceProviderInstancesTableOrderingComposer,
    $$ServiceProviderInstancesTableAnnotationComposer,
    $$ServiceProviderInstancesTableCreateCompanionBuilder,
    $$ServiceProviderInstancesTableUpdateCompanionBuilder,
    (
      ServiceProviderInstanceRow,
      BaseReferences<_$EchoDatabase, $ServiceProviderInstancesTable,
          ServiceProviderInstanceRow>
    ),
    ServiceProviderInstanceRow,
    PrefetchHooks Function()> {
  $$ServiceProviderInstancesTableTableManager(
      _$EchoDatabase db, $ServiceProviderInstancesTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ServiceProviderInstancesTableFilterComposer(
                  $db: db, $table: table),
          createOrderingComposer: () =>
              $$ServiceProviderInstancesTableOrderingComposer(
                  $db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ServiceProviderInstancesTableAnnotationComposer(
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
              ServiceProviderInstancesCompanion(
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
              ServiceProviderInstancesCompanion.insert(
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
                    e.readTable<$ServiceProviderInstancesTable,
                        ServiceProviderInstanceRow>(table),
                    BaseReferences<
                        _$EchoDatabase,
                        $ServiceProviderInstancesTable,
                        ServiceProviderInstanceRow>(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$ServiceProviderInstancesTableProcessedTableManager
    = ProcessedTableManager<
        _$EchoDatabase,
        $ServiceProviderInstancesTable,
        ServiceProviderInstanceRow,
        $$ServiceProviderInstancesTableFilterComposer,
        $$ServiceProviderInstancesTableOrderingComposer,
        $$ServiceProviderInstancesTableAnnotationComposer,
        $$ServiceProviderInstancesTableCreateCompanionBuilder,
        $$ServiceProviderInstancesTableUpdateCompanionBuilder,
        (
          ServiceProviderInstanceRow,
          BaseReferences<_$EchoDatabase, $ServiceProviderInstancesTable,
              ServiceProviderInstanceRow>
        ),
        ServiceProviderInstanceRow,
        PrefetchHooks Function()>;
typedef $$ServiceSecretsTableCreateCompanionBuilder = ServiceSecretsCompanion
    Function({
  required String secretRef,
  Value<int> cipherVersion,
  required Uint8List ciphertextBlob,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$ServiceSecretsTableUpdateCompanionBuilder = ServiceSecretsCompanion
    Function({
  Value<String> secretRef,
  Value<int> cipherVersion,
  Value<Uint8List> ciphertextBlob,
  Value<int> updatedAt,
  Value<int> rowid,
});

class $$ServiceSecretsTableFilterComposer
    extends Composer<_$EchoDatabase, $ServiceSecretsTable> {
  $$ServiceSecretsTableFilterComposer({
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

class $$ServiceSecretsTableOrderingComposer
    extends Composer<_$EchoDatabase, $ServiceSecretsTable> {
  $$ServiceSecretsTableOrderingComposer({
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

class $$ServiceSecretsTableAnnotationComposer
    extends Composer<_$EchoDatabase, $ServiceSecretsTable> {
  $$ServiceSecretsTableAnnotationComposer({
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

class $$ServiceSecretsTableTableManager extends RootTableManager<
    _$EchoDatabase,
    $ServiceSecretsTable,
    ServiceSecret,
    $$ServiceSecretsTableFilterComposer,
    $$ServiceSecretsTableOrderingComposer,
    $$ServiceSecretsTableAnnotationComposer,
    $$ServiceSecretsTableCreateCompanionBuilder,
    $$ServiceSecretsTableUpdateCompanionBuilder,
    (
      ServiceSecret,
      BaseReferences<_$EchoDatabase, $ServiceSecretsTable, ServiceSecret>
    ),
    ServiceSecret,
    PrefetchHooks Function()> {
  $$ServiceSecretsTableTableManager(
      _$EchoDatabase db, $ServiceSecretsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ServiceSecretsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ServiceSecretsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ServiceSecretsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> secretRef = const Value.absent(),
            Value<int> cipherVersion = const Value.absent(),
            Value<Uint8List> ciphertextBlob = const Value.absent(),
            Value<int> updatedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              ServiceSecretsCompanion(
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
              ServiceSecretsCompanion.insert(
            secretRef: secretRef,
            cipherVersion: cipherVersion,
            ciphertextBlob: ciphertextBlob,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$ServiceSecretsTable, ServiceSecret>(table),
                    BaseReferences<_$EchoDatabase, $ServiceSecretsTable,
                        ServiceSecret>(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$ServiceSecretsTableProcessedTableManager = ProcessedTableManager<
    _$EchoDatabase,
    $ServiceSecretsTable,
    ServiceSecret,
    $$ServiceSecretsTableFilterComposer,
    $$ServiceSecretsTableOrderingComposer,
    $$ServiceSecretsTableAnnotationComposer,
    $$ServiceSecretsTableCreateCompanionBuilder,
    $$ServiceSecretsTableUpdateCompanionBuilder,
    (
      ServiceSecret,
      BaseReferences<_$EchoDatabase, $ServiceSecretsTable, ServiceSecret>
    ),
    ServiceSecret,
    PrefetchHooks Function()>;
typedef $$RemoteJobsTableCreateCompanionBuilder = RemoteJobsCompanion Function({
  required String jobId,
  required String requesterDeviceId,
  required String serviceTypeId,
  required String manifestId,
  required String status,
  Value<double> progressFraction,
  Value<String?> resultMediaId,
  Value<String?> errorCode,
  required int createdAt,
  required int expiresAt,
  Value<int> rowid,
});
typedef $$RemoteJobsTableUpdateCompanionBuilder = RemoteJobsCompanion Function({
  Value<String> jobId,
  Value<String> requesterDeviceId,
  Value<String> serviceTypeId,
  Value<String> manifestId,
  Value<String> status,
  Value<double> progressFraction,
  Value<String?> resultMediaId,
  Value<String?> errorCode,
  Value<int> createdAt,
  Value<int> expiresAt,
  Value<int> rowid,
});

class $$RemoteJobsTableFilterComposer
    extends Composer<_$EchoDatabase, $RemoteJobsTable> {
  $$RemoteJobsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get jobId => $composableBuilder(
      column: $table.jobId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get requesterDeviceId => $composableBuilder(
      column: $table.requesterDeviceId,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get serviceTypeId => $composableBuilder(
      column: $table.serviceTypeId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get manifestId => $composableBuilder(
      column: $table.manifestId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get status => $composableBuilder(
      column: $table.status, builder: (column) => ColumnFilters(column));

  ColumnFilters<double> get progressFraction => $composableBuilder(
      column: $table.progressFraction,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get resultMediaId => $composableBuilder(
      column: $table.resultMediaId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get errorCode => $composableBuilder(
      column: $table.errorCode, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get expiresAt => $composableBuilder(
      column: $table.expiresAt, builder: (column) => ColumnFilters(column));
}

class $$RemoteJobsTableOrderingComposer
    extends Composer<_$EchoDatabase, $RemoteJobsTable> {
  $$RemoteJobsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get jobId => $composableBuilder(
      column: $table.jobId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get requesterDeviceId => $composableBuilder(
      column: $table.requesterDeviceId,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get serviceTypeId => $composableBuilder(
      column: $table.serviceTypeId,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get manifestId => $composableBuilder(
      column: $table.manifestId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get status => $composableBuilder(
      column: $table.status, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<double> get progressFraction => $composableBuilder(
      column: $table.progressFraction,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get resultMediaId => $composableBuilder(
      column: $table.resultMediaId,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get errorCode => $composableBuilder(
      column: $table.errorCode, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get expiresAt => $composableBuilder(
      column: $table.expiresAt, builder: (column) => ColumnOrderings(column));
}

class $$RemoteJobsTableAnnotationComposer
    extends Composer<_$EchoDatabase, $RemoteJobsTable> {
  $$RemoteJobsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get jobId =>
      $composableBuilder(column: $table.jobId, builder: (column) => column);

  GeneratedColumn<String> get requesterDeviceId => $composableBuilder(
      column: $table.requesterDeviceId, builder: (column) => column);

  GeneratedColumn<String> get serviceTypeId => $composableBuilder(
      column: $table.serviceTypeId, builder: (column) => column);

  GeneratedColumn<String> get manifestId => $composableBuilder(
      column: $table.manifestId, builder: (column) => column);

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<double> get progressFraction => $composableBuilder(
      column: $table.progressFraction, builder: (column) => column);

  GeneratedColumn<String> get resultMediaId => $composableBuilder(
      column: $table.resultMediaId, builder: (column) => column);

  GeneratedColumn<String> get errorCode =>
      $composableBuilder(column: $table.errorCode, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get expiresAt =>
      $composableBuilder(column: $table.expiresAt, builder: (column) => column);
}

class $$RemoteJobsTableTableManager extends RootTableManager<
    _$EchoDatabase,
    $RemoteJobsTable,
    RemoteJob,
    $$RemoteJobsTableFilterComposer,
    $$RemoteJobsTableOrderingComposer,
    $$RemoteJobsTableAnnotationComposer,
    $$RemoteJobsTableCreateCompanionBuilder,
    $$RemoteJobsTableUpdateCompanionBuilder,
    (RemoteJob, BaseReferences<_$EchoDatabase, $RemoteJobsTable, RemoteJob>),
    RemoteJob,
    PrefetchHooks Function()> {
  $$RemoteJobsTableTableManager(_$EchoDatabase db, $RemoteJobsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$RemoteJobsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$RemoteJobsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$RemoteJobsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> jobId = const Value.absent(),
            Value<String> requesterDeviceId = const Value.absent(),
            Value<String> serviceTypeId = const Value.absent(),
            Value<String> manifestId = const Value.absent(),
            Value<String> status = const Value.absent(),
            Value<double> progressFraction = const Value.absent(),
            Value<String?> resultMediaId = const Value.absent(),
            Value<String?> errorCode = const Value.absent(),
            Value<int> createdAt = const Value.absent(),
            Value<int> expiresAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              RemoteJobsCompanion(
            jobId: jobId,
            requesterDeviceId: requesterDeviceId,
            serviceTypeId: serviceTypeId,
            manifestId: manifestId,
            status: status,
            progressFraction: progressFraction,
            resultMediaId: resultMediaId,
            errorCode: errorCode,
            createdAt: createdAt,
            expiresAt: expiresAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String jobId,
            required String requesterDeviceId,
            required String serviceTypeId,
            required String manifestId,
            required String status,
            Value<double> progressFraction = const Value.absent(),
            Value<String?> resultMediaId = const Value.absent(),
            Value<String?> errorCode = const Value.absent(),
            required int createdAt,
            required int expiresAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              RemoteJobsCompanion.insert(
            jobId: jobId,
            requesterDeviceId: requesterDeviceId,
            serviceTypeId: serviceTypeId,
            manifestId: manifestId,
            status: status,
            progressFraction: progressFraction,
            resultMediaId: resultMediaId,
            errorCode: errorCode,
            createdAt: createdAt,
            expiresAt: expiresAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$RemoteJobsTable, RemoteJob>(table),
                    BaseReferences<_$EchoDatabase, $RemoteJobsTable, RemoteJob>(
                        db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$RemoteJobsTableProcessedTableManager = ProcessedTableManager<
    _$EchoDatabase,
    $RemoteJobsTable,
    RemoteJob,
    $$RemoteJobsTableFilterComposer,
    $$RemoteJobsTableOrderingComposer,
    $$RemoteJobsTableAnnotationComposer,
    $$RemoteJobsTableCreateCompanionBuilder,
    $$RemoteJobsTableUpdateCompanionBuilder,
    (RemoteJob, BaseReferences<_$EchoDatabase, $RemoteJobsTable, RemoteJob>),
    RemoteJob,
    PrefetchHooks Function()>;

class $EchoDatabaseManager {
  final _$EchoDatabase _db;
  $EchoDatabaseManager(this._db);
  $$RemoteConnectionsTableTableManager get remoteConnections =>
      $$RemoteConnectionsTableTableManager(_db, _db.remoteConnections);
  $$MediaContainersTableTableManager get mediaContainers =>
      $$MediaContainersTableTableManager(_db, _db.mediaContainers);
  $$MediaItemsTableTableManager get mediaItems =>
      $$MediaItemsTableTableManager(_db, _db.mediaItems);
  $$SubtitleBindingsTableTableManager get subtitleBindings =>
      $$SubtitleBindingsTableTableManager(_db, _db.subtitleBindings);
  $$SubtitlePatchesTableTableManager get subtitlePatches =>
      $$SubtitlePatchesTableTableManager(_db, _db.subtitlePatches);
  $$AssetBlobsTableTableManager get assetBlobs =>
      $$AssetBlobsTableTableManager(_db, _db.assetBlobs);
  $$ClipsTableTableManager get clips =>
      $$ClipsTableTableManager(_db, _db.clips);
  $$FlashcardsTableTableManager get flashcards =>
      $$FlashcardsTableTableManager(_db, _db.flashcards);
  $$ReviewLogsTableTableManager get reviewLogs =>
      $$ReviewLogsTableTableManager(_db, _db.reviewLogs);
  $$LanguageProfilesTableTableManager get languageProfiles =>
      $$LanguageProfilesTableTableManager(_db, _db.languageProfiles);
  $$SyncOpsTableTableManager get syncOps =>
      $$SyncOpsTableTableManager(_db, _db.syncOps);
  $$CustomGroupsTableTableManager get customGroups =>
      $$CustomGroupsTableTableManager(_db, _db.customGroups);
  $$CustomGroupMembersTableTableManager get customGroupMembers =>
      $$CustomGroupMembersTableTableManager(_db, _db.customGroupMembers);
  $$DictationItemsTableTableManager get dictationItems =>
      $$DictationItemsTableTableManager(_db, _db.dictationItems);
  $$AppSettingsTableTableManager get appSettings =>
      $$AppSettingsTableTableManager(_db, _db.appSettings);
  $$ServiceProviderInstancesTableTableManager get serviceProviderInstances =>
      $$ServiceProviderInstancesTableTableManager(
          _db, _db.serviceProviderInstances);
  $$ServiceSecretsTableTableManager get serviceSecrets =>
      $$ServiceSecretsTableTableManager(_db, _db.serviceSecrets);
  $$RemoteJobsTableTableManager get remoteJobs =>
      $$RemoteJobsTableTableManager(_db, _db.remoteJobs);
}
