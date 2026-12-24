// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'study_library_database.dart';

// ignore_for_file: type=lint
class $StudyMediaContainersTable extends StudyMediaContainers
    with TableInfo<$StudyMediaContainersTable, StudyMediaContainerRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StudyMediaContainersTable(this.attachedDatabase, [this._alias]);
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
      type: DriftSqlType.string, requiredDuringInsert: true);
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
  VerificationContext validateIntegrity(
      Insertable<StudyMediaContainerRow> instance,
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
  List<Set<GeneratedColumn>> get uniqueKeys => [
        {kind, title},
      ];
  @override
  StudyMediaContainerRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StudyMediaContainerRow(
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
  $StudyMediaContainersTable createAlias(String alias) {
    return $StudyMediaContainersTable(attachedDatabase, alias);
  }
}

class StudyMediaContainerRow extends DataClass
    implements Insertable<StudyMediaContainerRow> {
  final String id;
  final String kind;
  final String title;
  final String? coverBlobHash;
  final String? rssConnId;
  final int createdAt;
  final int updatedAt;
  const StudyMediaContainerRow(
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

  StudyMediaContainersCompanion toCompanion(bool nullToAbsent) {
    return StudyMediaContainersCompanion(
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

  factory StudyMediaContainerRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StudyMediaContainerRow(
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

  StudyMediaContainerRow copyWith(
          {String? id,
          String? kind,
          String? title,
          Value<String?> coverBlobHash = const Value.absent(),
          Value<String?> rssConnId = const Value.absent(),
          int? createdAt,
          int? updatedAt}) =>
      StudyMediaContainerRow(
        id: id ?? this.id,
        kind: kind ?? this.kind,
        title: title ?? this.title,
        coverBlobHash:
            coverBlobHash.present ? coverBlobHash.value : this.coverBlobHash,
        rssConnId: rssConnId.present ? rssConnId.value : this.rssConnId,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  StudyMediaContainerRow copyWithCompanion(StudyMediaContainersCompanion data) {
    return StudyMediaContainerRow(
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
    return (StringBuffer('StudyMediaContainerRow(')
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
      (other is StudyMediaContainerRow &&
          other.id == this.id &&
          other.kind == this.kind &&
          other.title == this.title &&
          other.coverBlobHash == this.coverBlobHash &&
          other.rssConnId == this.rssConnId &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class StudyMediaContainersCompanion
    extends UpdateCompanion<StudyMediaContainerRow> {
  final Value<String> id;
  final Value<String> kind;
  final Value<String> title;
  final Value<String?> coverBlobHash;
  final Value<String?> rssConnId;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const StudyMediaContainersCompanion({
    this.id = const Value.absent(),
    this.kind = const Value.absent(),
    this.title = const Value.absent(),
    this.coverBlobHash = const Value.absent(),
    this.rssConnId = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StudyMediaContainersCompanion.insert({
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
  static Insertable<StudyMediaContainerRow> custom({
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

  StudyMediaContainersCompanion copyWith(
      {Value<String>? id,
      Value<String>? kind,
      Value<String>? title,
      Value<String?>? coverBlobHash,
      Value<String?>? rssConnId,
      Value<int>? createdAt,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return StudyMediaContainersCompanion(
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
    return (StringBuffer('StudyMediaContainersCompanion(')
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

class $StudyMediaItemsTable extends StudyMediaItems
    with TableInfo<$StudyMediaItemsTable, StudyMediaItemRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StudyMediaItemsTable(this.attachedDatabase, [this._alias]);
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
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _bookmarkRefMeta =
      const VerificationMeta('bookmarkRef');
  @override
  late final GeneratedColumn<String> bookmarkRef = GeneratedColumn<String>(
      'bookmark_ref', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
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
  static const VerificationMeta _selectedAudioTrackIdMeta =
      const VerificationMeta('selectedAudioTrackId');
  @override
  late final GeneratedColumn<String> selectedAudioTrackId =
      GeneratedColumn<String>('selected_audio_track_id', aliasedName, true,
          type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _skipIntroMsMeta =
      const VerificationMeta('skipIntroMs');
  @override
  late final GeneratedColumn<int> skipIntroMs = GeneratedColumn<int>(
      'skip_intro_ms', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _skipOutroMsMeta =
      const VerificationMeta('skipOutroMs');
  @override
  late final GeneratedColumn<int> skipOutroMs = GeneratedColumn<int>(
      'skip_outro_ms', aliasedName, false,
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
  List<GeneratedColumn> get $columns => [
        id,
        mediaType,
        title,
        containerId,
        episodeOrder,
        sourceScheme,
        sourceUri,
        sourceConnId,
        bookmarkRef,
        hostDeviceId,
        contentFingerprint,
        durationMs,
        lastPositionMs,
        coverBlobHash,
        selectedAudioTrackId,
        skipIntroMs,
        skipOutroMs,
        createdAt,
        updatedAt
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'media_items';
  @override
  VerificationContext validateIntegrity(Insertable<StudyMediaItemRow> instance,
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
    if (data.containsKey('bookmark_ref')) {
      context.handle(
          _bookmarkRefMeta,
          bookmarkRef.isAcceptableOrUnknown(
              data['bookmark_ref']!, _bookmarkRefMeta));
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
    if (data.containsKey('selected_audio_track_id')) {
      context.handle(
          _selectedAudioTrackIdMeta,
          selectedAudioTrackId.isAcceptableOrUnknown(
              data['selected_audio_track_id']!, _selectedAudioTrackIdMeta));
    }
    if (data.containsKey('skip_intro_ms')) {
      context.handle(
          _skipIntroMsMeta,
          skipIntroMs.isAcceptableOrUnknown(
              data['skip_intro_ms']!, _skipIntroMsMeta));
    }
    if (data.containsKey('skip_outro_ms')) {
      context.handle(
          _skipOutroMsMeta,
          skipOutroMs.isAcceptableOrUnknown(
              data['skip_outro_ms']!, _skipOutroMsMeta));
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
  StudyMediaItemRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StudyMediaItemRow(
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
      bookmarkRef: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}bookmark_ref']),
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
      selectedAudioTrackId: attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}selected_audio_track_id']),
      skipIntroMs: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}skip_intro_ms'])!,
      skipOutroMs: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}skip_outro_ms'])!,
      createdAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}created_at'])!,
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}updated_at'])!,
    );
  }

  @override
  $StudyMediaItemsTable createAlias(String alias) {
    return $StudyMediaItemsTable(attachedDatabase, alias);
  }
}

class StudyMediaItemRow extends DataClass
    implements Insertable<StudyMediaItemRow> {
  final String id;
  final String mediaType;
  final String title;
  final String? containerId;
  final int episodeOrder;
  final String sourceScheme;
  final String sourceUri;
  final String? sourceConnId;
  final String? bookmarkRef;
  final String? hostDeviceId;
  final String? contentFingerprint;
  final int durationMs;
  final int lastPositionMs;
  final String? coverBlobHash;
  final String? selectedAudioTrackId;
  final int skipIntroMs;
  final int skipOutroMs;
  final int createdAt;
  final int updatedAt;
  const StudyMediaItemRow(
      {required this.id,
      required this.mediaType,
      required this.title,
      this.containerId,
      required this.episodeOrder,
      required this.sourceScheme,
      required this.sourceUri,
      this.sourceConnId,
      this.bookmarkRef,
      this.hostDeviceId,
      this.contentFingerprint,
      required this.durationMs,
      required this.lastPositionMs,
      this.coverBlobHash,
      this.selectedAudioTrackId,
      required this.skipIntroMs,
      required this.skipOutroMs,
      required this.createdAt,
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
    if (!nullToAbsent || bookmarkRef != null) {
      map['bookmark_ref'] = Variable<String>(bookmarkRef);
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
    if (!nullToAbsent || selectedAudioTrackId != null) {
      map['selected_audio_track_id'] = Variable<String>(selectedAudioTrackId);
    }
    map['skip_intro_ms'] = Variable<int>(skipIntroMs);
    map['skip_outro_ms'] = Variable<int>(skipOutroMs);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  StudyMediaItemsCompanion toCompanion(bool nullToAbsent) {
    return StudyMediaItemsCompanion(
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
      bookmarkRef: bookmarkRef == null && nullToAbsent
          ? const Value.absent()
          : Value(bookmarkRef),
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
      selectedAudioTrackId: selectedAudioTrackId == null && nullToAbsent
          ? const Value.absent()
          : Value(selectedAudioTrackId),
      skipIntroMs: Value(skipIntroMs),
      skipOutroMs: Value(skipOutroMs),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory StudyMediaItemRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StudyMediaItemRow(
      id: serializer.fromJson<String>(json['id']),
      mediaType: serializer.fromJson<String>(json['mediaType']),
      title: serializer.fromJson<String>(json['title']),
      containerId: serializer.fromJson<String?>(json['containerId']),
      episodeOrder: serializer.fromJson<int>(json['episodeOrder']),
      sourceScheme: serializer.fromJson<String>(json['sourceScheme']),
      sourceUri: serializer.fromJson<String>(json['sourceUri']),
      sourceConnId: serializer.fromJson<String?>(json['sourceConnId']),
      bookmarkRef: serializer.fromJson<String?>(json['bookmarkRef']),
      hostDeviceId: serializer.fromJson<String?>(json['hostDeviceId']),
      contentFingerprint:
          serializer.fromJson<String?>(json['contentFingerprint']),
      durationMs: serializer.fromJson<int>(json['durationMs']),
      lastPositionMs: serializer.fromJson<int>(json['lastPositionMs']),
      coverBlobHash: serializer.fromJson<String?>(json['coverBlobHash']),
      selectedAudioTrackId:
          serializer.fromJson<String?>(json['selectedAudioTrackId']),
      skipIntroMs: serializer.fromJson<int>(json['skipIntroMs']),
      skipOutroMs: serializer.fromJson<int>(json['skipOutroMs']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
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
      'bookmarkRef': serializer.toJson<String?>(bookmarkRef),
      'hostDeviceId': serializer.toJson<String?>(hostDeviceId),
      'contentFingerprint': serializer.toJson<String?>(contentFingerprint),
      'durationMs': serializer.toJson<int>(durationMs),
      'lastPositionMs': serializer.toJson<int>(lastPositionMs),
      'coverBlobHash': serializer.toJson<String?>(coverBlobHash),
      'selectedAudioTrackId': serializer.toJson<String?>(selectedAudioTrackId),
      'skipIntroMs': serializer.toJson<int>(skipIntroMs),
      'skipOutroMs': serializer.toJson<int>(skipOutroMs),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  StudyMediaItemRow copyWith(
          {String? id,
          String? mediaType,
          String? title,
          Value<String?> containerId = const Value.absent(),
          int? episodeOrder,
          String? sourceScheme,
          String? sourceUri,
          Value<String?> sourceConnId = const Value.absent(),
          Value<String?> bookmarkRef = const Value.absent(),
          Value<String?> hostDeviceId = const Value.absent(),
          Value<String?> contentFingerprint = const Value.absent(),
          int? durationMs,
          int? lastPositionMs,
          Value<String?> coverBlobHash = const Value.absent(),
          Value<String?> selectedAudioTrackId = const Value.absent(),
          int? skipIntroMs,
          int? skipOutroMs,
          int? createdAt,
          int? updatedAt}) =>
      StudyMediaItemRow(
        id: id ?? this.id,
        mediaType: mediaType ?? this.mediaType,
        title: title ?? this.title,
        containerId: containerId.present ? containerId.value : this.containerId,
        episodeOrder: episodeOrder ?? this.episodeOrder,
        sourceScheme: sourceScheme ?? this.sourceScheme,
        sourceUri: sourceUri ?? this.sourceUri,
        sourceConnId:
            sourceConnId.present ? sourceConnId.value : this.sourceConnId,
        bookmarkRef: bookmarkRef.present ? bookmarkRef.value : this.bookmarkRef,
        hostDeviceId:
            hostDeviceId.present ? hostDeviceId.value : this.hostDeviceId,
        contentFingerprint: contentFingerprint.present
            ? contentFingerprint.value
            : this.contentFingerprint,
        durationMs: durationMs ?? this.durationMs,
        lastPositionMs: lastPositionMs ?? this.lastPositionMs,
        coverBlobHash:
            coverBlobHash.present ? coverBlobHash.value : this.coverBlobHash,
        selectedAudioTrackId: selectedAudioTrackId.present
            ? selectedAudioTrackId.value
            : this.selectedAudioTrackId,
        skipIntroMs: skipIntroMs ?? this.skipIntroMs,
        skipOutroMs: skipOutroMs ?? this.skipOutroMs,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  StudyMediaItemRow copyWithCompanion(StudyMediaItemsCompanion data) {
    return StudyMediaItemRow(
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
      bookmarkRef:
          data.bookmarkRef.present ? data.bookmarkRef.value : this.bookmarkRef,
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
      selectedAudioTrackId: data.selectedAudioTrackId.present
          ? data.selectedAudioTrackId.value
          : this.selectedAudioTrackId,
      skipIntroMs:
          data.skipIntroMs.present ? data.skipIntroMs.value : this.skipIntroMs,
      skipOutroMs:
          data.skipOutroMs.present ? data.skipOutroMs.value : this.skipOutroMs,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StudyMediaItemRow(')
          ..write('id: $id, ')
          ..write('mediaType: $mediaType, ')
          ..write('title: $title, ')
          ..write('containerId: $containerId, ')
          ..write('episodeOrder: $episodeOrder, ')
          ..write('sourceScheme: $sourceScheme, ')
          ..write('sourceUri: $sourceUri, ')
          ..write('sourceConnId: $sourceConnId, ')
          ..write('bookmarkRef: $bookmarkRef, ')
          ..write('hostDeviceId: $hostDeviceId, ')
          ..write('contentFingerprint: $contentFingerprint, ')
          ..write('durationMs: $durationMs, ')
          ..write('lastPositionMs: $lastPositionMs, ')
          ..write('coverBlobHash: $coverBlobHash, ')
          ..write('selectedAudioTrackId: $selectedAudioTrackId, ')
          ..write('skipIntroMs: $skipIntroMs, ')
          ..write('skipOutroMs: $skipOutroMs, ')
          ..write('createdAt: $createdAt, ')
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
      bookmarkRef,
      hostDeviceId,
      contentFingerprint,
      durationMs,
      lastPositionMs,
      coverBlobHash,
      selectedAudioTrackId,
      skipIntroMs,
      skipOutroMs,
      createdAt,
      updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StudyMediaItemRow &&
          other.id == this.id &&
          other.mediaType == this.mediaType &&
          other.title == this.title &&
          other.containerId == this.containerId &&
          other.episodeOrder == this.episodeOrder &&
          other.sourceScheme == this.sourceScheme &&
          other.sourceUri == this.sourceUri &&
          other.sourceConnId == this.sourceConnId &&
          other.bookmarkRef == this.bookmarkRef &&
          other.hostDeviceId == this.hostDeviceId &&
          other.contentFingerprint == this.contentFingerprint &&
          other.durationMs == this.durationMs &&
          other.lastPositionMs == this.lastPositionMs &&
          other.coverBlobHash == this.coverBlobHash &&
          other.selectedAudioTrackId == this.selectedAudioTrackId &&
          other.skipIntroMs == this.skipIntroMs &&
          other.skipOutroMs == this.skipOutroMs &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class StudyMediaItemsCompanion extends UpdateCompanion<StudyMediaItemRow> {
  final Value<String> id;
  final Value<String> mediaType;
  final Value<String> title;
  final Value<String?> containerId;
  final Value<int> episodeOrder;
  final Value<String> sourceScheme;
  final Value<String> sourceUri;
  final Value<String?> sourceConnId;
  final Value<String?> bookmarkRef;
  final Value<String?> hostDeviceId;
  final Value<String?> contentFingerprint;
  final Value<int> durationMs;
  final Value<int> lastPositionMs;
  final Value<String?> coverBlobHash;
  final Value<String?> selectedAudioTrackId;
  final Value<int> skipIntroMs;
  final Value<int> skipOutroMs;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const StudyMediaItemsCompanion({
    this.id = const Value.absent(),
    this.mediaType = const Value.absent(),
    this.title = const Value.absent(),
    this.containerId = const Value.absent(),
    this.episodeOrder = const Value.absent(),
    this.sourceScheme = const Value.absent(),
    this.sourceUri = const Value.absent(),
    this.sourceConnId = const Value.absent(),
    this.bookmarkRef = const Value.absent(),
    this.hostDeviceId = const Value.absent(),
    this.contentFingerprint = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.lastPositionMs = const Value.absent(),
    this.coverBlobHash = const Value.absent(),
    this.selectedAudioTrackId = const Value.absent(),
    this.skipIntroMs = const Value.absent(),
    this.skipOutroMs = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StudyMediaItemsCompanion.insert({
    required String id,
    required String mediaType,
    required String title,
    this.containerId = const Value.absent(),
    this.episodeOrder = const Value.absent(),
    required String sourceScheme,
    required String sourceUri,
    this.sourceConnId = const Value.absent(),
    this.bookmarkRef = const Value.absent(),
    this.hostDeviceId = const Value.absent(),
    this.contentFingerprint = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.lastPositionMs = const Value.absent(),
    this.coverBlobHash = const Value.absent(),
    this.selectedAudioTrackId = const Value.absent(),
    this.skipIntroMs = const Value.absent(),
    this.skipOutroMs = const Value.absent(),
    required int createdAt,
    required int updatedAt,
    this.rowid = const Value.absent(),
  })  : id = Value(id),
        mediaType = Value(mediaType),
        title = Value(title),
        sourceScheme = Value(sourceScheme),
        sourceUri = Value(sourceUri),
        createdAt = Value(createdAt),
        updatedAt = Value(updatedAt);
  static Insertable<StudyMediaItemRow> custom({
    Expression<String>? id,
    Expression<String>? mediaType,
    Expression<String>? title,
    Expression<String>? containerId,
    Expression<int>? episodeOrder,
    Expression<String>? sourceScheme,
    Expression<String>? sourceUri,
    Expression<String>? sourceConnId,
    Expression<String>? bookmarkRef,
    Expression<String>? hostDeviceId,
    Expression<String>? contentFingerprint,
    Expression<int>? durationMs,
    Expression<int>? lastPositionMs,
    Expression<String>? coverBlobHash,
    Expression<String>? selectedAudioTrackId,
    Expression<int>? skipIntroMs,
    Expression<int>? skipOutroMs,
    Expression<int>? createdAt,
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
      if (bookmarkRef != null) 'bookmark_ref': bookmarkRef,
      if (hostDeviceId != null) 'host_device_id': hostDeviceId,
      if (contentFingerprint != null) 'content_fingerprint': contentFingerprint,
      if (durationMs != null) 'duration_ms': durationMs,
      if (lastPositionMs != null) 'last_position_ms': lastPositionMs,
      if (coverBlobHash != null) 'cover_blob_hash': coverBlobHash,
      if (selectedAudioTrackId != null)
        'selected_audio_track_id': selectedAudioTrackId,
      if (skipIntroMs != null) 'skip_intro_ms': skipIntroMs,
      if (skipOutroMs != null) 'skip_outro_ms': skipOutroMs,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  StudyMediaItemsCompanion copyWith(
      {Value<String>? id,
      Value<String>? mediaType,
      Value<String>? title,
      Value<String?>? containerId,
      Value<int>? episodeOrder,
      Value<String>? sourceScheme,
      Value<String>? sourceUri,
      Value<String?>? sourceConnId,
      Value<String?>? bookmarkRef,
      Value<String?>? hostDeviceId,
      Value<String?>? contentFingerprint,
      Value<int>? durationMs,
      Value<int>? lastPositionMs,
      Value<String?>? coverBlobHash,
      Value<String?>? selectedAudioTrackId,
      Value<int>? skipIntroMs,
      Value<int>? skipOutroMs,
      Value<int>? createdAt,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return StudyMediaItemsCompanion(
      id: id ?? this.id,
      mediaType: mediaType ?? this.mediaType,
      title: title ?? this.title,
      containerId: containerId ?? this.containerId,
      episodeOrder: episodeOrder ?? this.episodeOrder,
      sourceScheme: sourceScheme ?? this.sourceScheme,
      sourceUri: sourceUri ?? this.sourceUri,
      sourceConnId: sourceConnId ?? this.sourceConnId,
      bookmarkRef: bookmarkRef ?? this.bookmarkRef,
      hostDeviceId: hostDeviceId ?? this.hostDeviceId,
      contentFingerprint: contentFingerprint ?? this.contentFingerprint,
      durationMs: durationMs ?? this.durationMs,
      lastPositionMs: lastPositionMs ?? this.lastPositionMs,
      coverBlobHash: coverBlobHash ?? this.coverBlobHash,
      selectedAudioTrackId: selectedAudioTrackId ?? this.selectedAudioTrackId,
      skipIntroMs: skipIntroMs ?? this.skipIntroMs,
      skipOutroMs: skipOutroMs ?? this.skipOutroMs,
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
    if (bookmarkRef.present) {
      map['bookmark_ref'] = Variable<String>(bookmarkRef.value);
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
    if (selectedAudioTrackId.present) {
      map['selected_audio_track_id'] =
          Variable<String>(selectedAudioTrackId.value);
    }
    if (skipIntroMs.present) {
      map['skip_intro_ms'] = Variable<int>(skipIntroMs.value);
    }
    if (skipOutroMs.present) {
      map['skip_outro_ms'] = Variable<int>(skipOutroMs.value);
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
    return (StringBuffer('StudyMediaItemsCompanion(')
          ..write('id: $id, ')
          ..write('mediaType: $mediaType, ')
          ..write('title: $title, ')
          ..write('containerId: $containerId, ')
          ..write('episodeOrder: $episodeOrder, ')
          ..write('sourceScheme: $sourceScheme, ')
          ..write('sourceUri: $sourceUri, ')
          ..write('sourceConnId: $sourceConnId, ')
          ..write('bookmarkRef: $bookmarkRef, ')
          ..write('hostDeviceId: $hostDeviceId, ')
          ..write('contentFingerprint: $contentFingerprint, ')
          ..write('durationMs: $durationMs, ')
          ..write('lastPositionMs: $lastPositionMs, ')
          ..write('coverBlobHash: $coverBlobHash, ')
          ..write('selectedAudioTrackId: $selectedAudioTrackId, ')
          ..write('skipIntroMs: $skipIntroMs, ')
          ..write('skipOutroMs: $skipOutroMs, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $StudyMediaAudioTrackSettingsTable extends StudyMediaAudioTrackSettings
    with
        TableInfo<$StudyMediaAudioTrackSettingsTable,
            StudyMediaAudioTrackSettingRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StudyMediaAudioTrackSettingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _mediaIdMeta =
      const VerificationMeta('mediaId');
  @override
  late final GeneratedColumn<String> mediaId = GeneratedColumn<String>(
      'media_id', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: true,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'REFERENCES media_items (id) ON DELETE CASCADE'));
  static const VerificationMeta _trackIdMeta =
      const VerificationMeta('trackId');
  @override
  late final GeneratedColumn<String> trackId = GeneratedColumn<String>(
      'track_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _delayMsMeta =
      const VerificationMeta('delayMs');
  @override
  late final GeneratedColumn<int> delayMs = GeneratedColumn<int>(
      'delay_ms', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _gainDbMeta = const VerificationMeta('gainDb');
  @override
  late final GeneratedColumn<int> gainDb = GeneratedColumn<int>(
      'gain_db', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _languageCodeMeta =
      const VerificationMeta('languageCode');
  @override
  late final GeneratedColumn<String> languageCode = GeneratedColumn<String>(
      'language_code', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
      'title', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _isDefaultMeta =
      const VerificationMeta('isDefault');
  @override
  late final GeneratedColumn<bool> isDefault = GeneratedColumn<bool>(
      'is_default', aliasedName, false,
      type: DriftSqlType.bool,
      requiredDuringInsert: false,
      defaultConstraints:
          GeneratedColumn.constraintIsAlways('CHECK ("is_default" IN (0, 1))'),
      defaultValue: const Constant(false));
  static const VerificationMeta _updatedAtMeta =
      const VerificationMeta('updatedAt');
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
      'updated_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [
        mediaId,
        trackId,
        delayMs,
        gainDb,
        languageCode,
        title,
        isDefault,
        updatedAt
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'media_audio_track_settings';
  @override
  VerificationContext validateIntegrity(
      Insertable<StudyMediaAudioTrackSettingRow> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('media_id')) {
      context.handle(_mediaIdMeta,
          mediaId.isAcceptableOrUnknown(data['media_id']!, _mediaIdMeta));
    } else if (isInserting) {
      context.missing(_mediaIdMeta);
    }
    if (data.containsKey('track_id')) {
      context.handle(_trackIdMeta,
          trackId.isAcceptableOrUnknown(data['track_id']!, _trackIdMeta));
    } else if (isInserting) {
      context.missing(_trackIdMeta);
    }
    if (data.containsKey('delay_ms')) {
      context.handle(_delayMsMeta,
          delayMs.isAcceptableOrUnknown(data['delay_ms']!, _delayMsMeta));
    }
    if (data.containsKey('gain_db')) {
      context.handle(_gainDbMeta,
          gainDb.isAcceptableOrUnknown(data['gain_db']!, _gainDbMeta));
    }
    if (data.containsKey('language_code')) {
      context.handle(
          _languageCodeMeta,
          languageCode.isAcceptableOrUnknown(
              data['language_code']!, _languageCodeMeta));
    }
    if (data.containsKey('title')) {
      context.handle(
          _titleMeta, title.isAcceptableOrUnknown(data['title']!, _titleMeta));
    }
    if (data.containsKey('is_default')) {
      context.handle(_isDefaultMeta,
          isDefault.isAcceptableOrUnknown(data['is_default']!, _isDefaultMeta));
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
  Set<GeneratedColumn> get $primaryKey => {mediaId, trackId};
  @override
  StudyMediaAudioTrackSettingRow map(Map<String, dynamic> data,
      {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StudyMediaAudioTrackSettingRow(
      mediaId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}media_id'])!,
      trackId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}track_id'])!,
      delayMs: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}delay_ms'])!,
      gainDb: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}gain_db'])!,
      languageCode: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}language_code']),
      title: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}title']),
      isDefault: attachedDatabase.typeMapping
          .read(DriftSqlType.bool, data['${effectivePrefix}is_default'])!,
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}updated_at'])!,
    );
  }

  @override
  $StudyMediaAudioTrackSettingsTable createAlias(String alias) {
    return $StudyMediaAudioTrackSettingsTable(attachedDatabase, alias);
  }
}

class StudyMediaAudioTrackSettingRow extends DataClass
    implements Insertable<StudyMediaAudioTrackSettingRow> {
  final String mediaId;
  final String trackId;
  final int delayMs;
  final int gainDb;
  final String? languageCode;
  final String? title;
  final bool isDefault;
  final int updatedAt;
  const StudyMediaAudioTrackSettingRow(
      {required this.mediaId,
      required this.trackId,
      required this.delayMs,
      required this.gainDb,
      this.languageCode,
      this.title,
      required this.isDefault,
      required this.updatedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['media_id'] = Variable<String>(mediaId);
    map['track_id'] = Variable<String>(trackId);
    map['delay_ms'] = Variable<int>(delayMs);
    map['gain_db'] = Variable<int>(gainDb);
    if (!nullToAbsent || languageCode != null) {
      map['language_code'] = Variable<String>(languageCode);
    }
    if (!nullToAbsent || title != null) {
      map['title'] = Variable<String>(title);
    }
    map['is_default'] = Variable<bool>(isDefault);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  StudyMediaAudioTrackSettingsCompanion toCompanion(bool nullToAbsent) {
    return StudyMediaAudioTrackSettingsCompanion(
      mediaId: Value(mediaId),
      trackId: Value(trackId),
      delayMs: Value(delayMs),
      gainDb: Value(gainDb),
      languageCode: languageCode == null && nullToAbsent
          ? const Value.absent()
          : Value(languageCode),
      title:
          title == null && nullToAbsent ? const Value.absent() : Value(title),
      isDefault: Value(isDefault),
      updatedAt: Value(updatedAt),
    );
  }

  factory StudyMediaAudioTrackSettingRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StudyMediaAudioTrackSettingRow(
      mediaId: serializer.fromJson<String>(json['mediaId']),
      trackId: serializer.fromJson<String>(json['trackId']),
      delayMs: serializer.fromJson<int>(json['delayMs']),
      gainDb: serializer.fromJson<int>(json['gainDb']),
      languageCode: serializer.fromJson<String?>(json['languageCode']),
      title: serializer.fromJson<String?>(json['title']),
      isDefault: serializer.fromJson<bool>(json['isDefault']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'mediaId': serializer.toJson<String>(mediaId),
      'trackId': serializer.toJson<String>(trackId),
      'delayMs': serializer.toJson<int>(delayMs),
      'gainDb': serializer.toJson<int>(gainDb),
      'languageCode': serializer.toJson<String?>(languageCode),
      'title': serializer.toJson<String?>(title),
      'isDefault': serializer.toJson<bool>(isDefault),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  StudyMediaAudioTrackSettingRow copyWith(
          {String? mediaId,
          String? trackId,
          int? delayMs,
          int? gainDb,
          Value<String?> languageCode = const Value.absent(),
          Value<String?> title = const Value.absent(),
          bool? isDefault,
          int? updatedAt}) =>
      StudyMediaAudioTrackSettingRow(
        mediaId: mediaId ?? this.mediaId,
        trackId: trackId ?? this.trackId,
        delayMs: delayMs ?? this.delayMs,
        gainDb: gainDb ?? this.gainDb,
        languageCode:
            languageCode.present ? languageCode.value : this.languageCode,
        title: title.present ? title.value : this.title,
        isDefault: isDefault ?? this.isDefault,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  StudyMediaAudioTrackSettingRow copyWithCompanion(
      StudyMediaAudioTrackSettingsCompanion data) {
    return StudyMediaAudioTrackSettingRow(
      mediaId: data.mediaId.present ? data.mediaId.value : this.mediaId,
      trackId: data.trackId.present ? data.trackId.value : this.trackId,
      delayMs: data.delayMs.present ? data.delayMs.value : this.delayMs,
      gainDb: data.gainDb.present ? data.gainDb.value : this.gainDb,
      languageCode: data.languageCode.present
          ? data.languageCode.value
          : this.languageCode,
      title: data.title.present ? data.title.value : this.title,
      isDefault: data.isDefault.present ? data.isDefault.value : this.isDefault,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StudyMediaAudioTrackSettingRow(')
          ..write('mediaId: $mediaId, ')
          ..write('trackId: $trackId, ')
          ..write('delayMs: $delayMs, ')
          ..write('gainDb: $gainDb, ')
          ..write('languageCode: $languageCode, ')
          ..write('title: $title, ')
          ..write('isDefault: $isDefault, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(mediaId, trackId, delayMs, gainDb,
      languageCode, title, isDefault, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StudyMediaAudioTrackSettingRow &&
          other.mediaId == this.mediaId &&
          other.trackId == this.trackId &&
          other.delayMs == this.delayMs &&
          other.gainDb == this.gainDb &&
          other.languageCode == this.languageCode &&
          other.title == this.title &&
          other.isDefault == this.isDefault &&
          other.updatedAt == this.updatedAt);
}

class StudyMediaAudioTrackSettingsCompanion
    extends UpdateCompanion<StudyMediaAudioTrackSettingRow> {
  final Value<String> mediaId;
  final Value<String> trackId;
  final Value<int> delayMs;
  final Value<int> gainDb;
  final Value<String?> languageCode;
  final Value<String?> title;
  final Value<bool> isDefault;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const StudyMediaAudioTrackSettingsCompanion({
    this.mediaId = const Value.absent(),
    this.trackId = const Value.absent(),
    this.delayMs = const Value.absent(),
    this.gainDb = const Value.absent(),
    this.languageCode = const Value.absent(),
    this.title = const Value.absent(),
    this.isDefault = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StudyMediaAudioTrackSettingsCompanion.insert({
    required String mediaId,
    required String trackId,
    this.delayMs = const Value.absent(),
    this.gainDb = const Value.absent(),
    this.languageCode = const Value.absent(),
    this.title = const Value.absent(),
    this.isDefault = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  })  : mediaId = Value(mediaId),
        trackId = Value(trackId),
        updatedAt = Value(updatedAt);
  static Insertable<StudyMediaAudioTrackSettingRow> custom({
    Expression<String>? mediaId,
    Expression<String>? trackId,
    Expression<int>? delayMs,
    Expression<int>? gainDb,
    Expression<String>? languageCode,
    Expression<String>? title,
    Expression<bool>? isDefault,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (mediaId != null) 'media_id': mediaId,
      if (trackId != null) 'track_id': trackId,
      if (delayMs != null) 'delay_ms': delayMs,
      if (gainDb != null) 'gain_db': gainDb,
      if (languageCode != null) 'language_code': languageCode,
      if (title != null) 'title': title,
      if (isDefault != null) 'is_default': isDefault,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  StudyMediaAudioTrackSettingsCompanion copyWith(
      {Value<String>? mediaId,
      Value<String>? trackId,
      Value<int>? delayMs,
      Value<int>? gainDb,
      Value<String?>? languageCode,
      Value<String?>? title,
      Value<bool>? isDefault,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return StudyMediaAudioTrackSettingsCompanion(
      mediaId: mediaId ?? this.mediaId,
      trackId: trackId ?? this.trackId,
      delayMs: delayMs ?? this.delayMs,
      gainDb: gainDb ?? this.gainDb,
      languageCode: languageCode ?? this.languageCode,
      title: title ?? this.title,
      isDefault: isDefault ?? this.isDefault,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (mediaId.present) {
      map['media_id'] = Variable<String>(mediaId.value);
    }
    if (trackId.present) {
      map['track_id'] = Variable<String>(trackId.value);
    }
    if (delayMs.present) {
      map['delay_ms'] = Variable<int>(delayMs.value);
    }
    if (gainDb.present) {
      map['gain_db'] = Variable<int>(gainDb.value);
    }
    if (languageCode.present) {
      map['language_code'] = Variable<String>(languageCode.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (isDefault.present) {
      map['is_default'] = Variable<bool>(isDefault.value);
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
    return (StringBuffer('StudyMediaAudioTrackSettingsCompanion(')
          ..write('mediaId: $mediaId, ')
          ..write('trackId: $trackId, ')
          ..write('delayMs: $delayMs, ')
          ..write('gainDb: $gainDb, ')
          ..write('languageCode: $languageCode, ')
          ..write('title: $title, ')
          ..write('isDefault: $isDefault, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $StudyCustomGroupsTable extends StudyCustomGroups
    with TableInfo<$StudyCustomGroupsTable, StudyCustomGroupRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StudyCustomGroupsTable(this.attachedDatabase, [this._alias]);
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
  VerificationContext validateIntegrity(
      Insertable<StudyCustomGroupRow> instance,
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
  StudyCustomGroupRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StudyCustomGroupRow(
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
  $StudyCustomGroupsTable createAlias(String alias) {
    return $StudyCustomGroupsTable(attachedDatabase, alias);
  }
}

class StudyCustomGroupRow extends DataClass
    implements Insertable<StudyCustomGroupRow> {
  final String id;
  final String title;
  final int sortOrder;
  final int createdAt;
  final int updatedAt;
  const StudyCustomGroupRow(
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

  StudyCustomGroupsCompanion toCompanion(bool nullToAbsent) {
    return StudyCustomGroupsCompanion(
      id: Value(id),
      title: Value(title),
      sortOrder: Value(sortOrder),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory StudyCustomGroupRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StudyCustomGroupRow(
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

  StudyCustomGroupRow copyWith(
          {String? id,
          String? title,
          int? sortOrder,
          int? createdAt,
          int? updatedAt}) =>
      StudyCustomGroupRow(
        id: id ?? this.id,
        title: title ?? this.title,
        sortOrder: sortOrder ?? this.sortOrder,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  StudyCustomGroupRow copyWithCompanion(StudyCustomGroupsCompanion data) {
    return StudyCustomGroupRow(
      id: data.id.present ? data.id.value : this.id,
      title: data.title.present ? data.title.value : this.title,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StudyCustomGroupRow(')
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
      (other is StudyCustomGroupRow &&
          other.id == this.id &&
          other.title == this.title &&
          other.sortOrder == this.sortOrder &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class StudyCustomGroupsCompanion extends UpdateCompanion<StudyCustomGroupRow> {
  final Value<String> id;
  final Value<String> title;
  final Value<int> sortOrder;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const StudyCustomGroupsCompanion({
    this.id = const Value.absent(),
    this.title = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StudyCustomGroupsCompanion.insert({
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
  static Insertable<StudyCustomGroupRow> custom({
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

  StudyCustomGroupsCompanion copyWith(
      {Value<String>? id,
      Value<String>? title,
      Value<int>? sortOrder,
      Value<int>? createdAt,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return StudyCustomGroupsCompanion(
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
    return (StringBuffer('StudyCustomGroupsCompanion(')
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

class $StudyCustomGroupMembersTable extends StudyCustomGroupMembers
    with TableInfo<$StudyCustomGroupMembersTable, StudyCustomGroupMemberRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StudyCustomGroupMembersTable(this.attachedDatabase, [this._alias]);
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
  @override
  List<GeneratedColumn> get $columns =>
      [id, groupId, memberKind, memberId, sortOrder, createdAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'custom_group_members';
  @override
  VerificationContext validateIntegrity(
      Insertable<StudyCustomGroupMemberRow> instance,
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
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  List<Set<GeneratedColumn>> get uniqueKeys => [
        {groupId, memberKind, memberId},
      ];
  @override
  StudyCustomGroupMemberRow map(Map<String, dynamic> data,
      {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StudyCustomGroupMemberRow(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      groupId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}group_id'])!,
      memberKind: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}member_kind'])!,
      memberId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}member_id'])!,
      sortOrder: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}sort_order'])!,
      createdAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}created_at'])!,
    );
  }

  @override
  $StudyCustomGroupMembersTable createAlias(String alias) {
    return $StudyCustomGroupMembersTable(attachedDatabase, alias);
  }
}

class StudyCustomGroupMemberRow extends DataClass
    implements Insertable<StudyCustomGroupMemberRow> {
  final String id;
  final String groupId;
  final String memberKind;
  final String memberId;
  final int sortOrder;
  final int createdAt;
  const StudyCustomGroupMemberRow(
      {required this.id,
      required this.groupId,
      required this.memberKind,
      required this.memberId,
      required this.sortOrder,
      required this.createdAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['group_id'] = Variable<String>(groupId);
    map['member_kind'] = Variable<String>(memberKind);
    map['member_id'] = Variable<String>(memberId);
    map['sort_order'] = Variable<int>(sortOrder);
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  StudyCustomGroupMembersCompanion toCompanion(bool nullToAbsent) {
    return StudyCustomGroupMembersCompanion(
      id: Value(id),
      groupId: Value(groupId),
      memberKind: Value(memberKind),
      memberId: Value(memberId),
      sortOrder: Value(sortOrder),
      createdAt: Value(createdAt),
    );
  }

  factory StudyCustomGroupMemberRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StudyCustomGroupMemberRow(
      id: serializer.fromJson<String>(json['id']),
      groupId: serializer.fromJson<String>(json['groupId']),
      memberKind: serializer.fromJson<String>(json['memberKind']),
      memberId: serializer.fromJson<String>(json['memberId']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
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
      'sortOrder': serializer.toJson<int>(sortOrder),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  StudyCustomGroupMemberRow copyWith(
          {String? id,
          String? groupId,
          String? memberKind,
          String? memberId,
          int? sortOrder,
          int? createdAt}) =>
      StudyCustomGroupMemberRow(
        id: id ?? this.id,
        groupId: groupId ?? this.groupId,
        memberKind: memberKind ?? this.memberKind,
        memberId: memberId ?? this.memberId,
        sortOrder: sortOrder ?? this.sortOrder,
        createdAt: createdAt ?? this.createdAt,
      );
  StudyCustomGroupMemberRow copyWithCompanion(
      StudyCustomGroupMembersCompanion data) {
    return StudyCustomGroupMemberRow(
      id: data.id.present ? data.id.value : this.id,
      groupId: data.groupId.present ? data.groupId.value : this.groupId,
      memberKind:
          data.memberKind.present ? data.memberKind.value : this.memberKind,
      memberId: data.memberId.present ? data.memberId.value : this.memberId,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StudyCustomGroupMemberRow(')
          ..write('id: $id, ')
          ..write('groupId: $groupId, ')
          ..write('memberKind: $memberKind, ')
          ..write('memberId: $memberId, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, groupId, memberKind, memberId, sortOrder, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StudyCustomGroupMemberRow &&
          other.id == this.id &&
          other.groupId == this.groupId &&
          other.memberKind == this.memberKind &&
          other.memberId == this.memberId &&
          other.sortOrder == this.sortOrder &&
          other.createdAt == this.createdAt);
}

class StudyCustomGroupMembersCompanion
    extends UpdateCompanion<StudyCustomGroupMemberRow> {
  final Value<String> id;
  final Value<String> groupId;
  final Value<String> memberKind;
  final Value<String> memberId;
  final Value<int> sortOrder;
  final Value<int> createdAt;
  final Value<int> rowid;
  const StudyCustomGroupMembersCompanion({
    this.id = const Value.absent(),
    this.groupId = const Value.absent(),
    this.memberKind = const Value.absent(),
    this.memberId = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StudyCustomGroupMembersCompanion.insert({
    required String id,
    required String groupId,
    required String memberKind,
    required String memberId,
    this.sortOrder = const Value.absent(),
    required int createdAt,
    this.rowid = const Value.absent(),
  })  : id = Value(id),
        groupId = Value(groupId),
        memberKind = Value(memberKind),
        memberId = Value(memberId),
        createdAt = Value(createdAt);
  static Insertable<StudyCustomGroupMemberRow> custom({
    Expression<String>? id,
    Expression<String>? groupId,
    Expression<String>? memberKind,
    Expression<String>? memberId,
    Expression<int>? sortOrder,
    Expression<int>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (groupId != null) 'group_id': groupId,
      if (memberKind != null) 'member_kind': memberKind,
      if (memberId != null) 'member_id': memberId,
      if (sortOrder != null) 'sort_order': sortOrder,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  StudyCustomGroupMembersCompanion copyWith(
      {Value<String>? id,
      Value<String>? groupId,
      Value<String>? memberKind,
      Value<String>? memberId,
      Value<int>? sortOrder,
      Value<int>? createdAt,
      Value<int>? rowid}) {
    return StudyCustomGroupMembersCompanion(
      id: id ?? this.id,
      groupId: groupId ?? this.groupId,
      memberKind: memberKind ?? this.memberKind,
      memberId: memberId ?? this.memberId,
      sortOrder: sortOrder ?? this.sortOrder,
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
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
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
    return (StringBuffer('StudyCustomGroupMembersCompanion(')
          ..write('id: $id, ')
          ..write('groupId: $groupId, ')
          ..write('memberKind: $memberKind, ')
          ..write('memberId: $memberId, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $StudySubtitleBindingsTable extends StudySubtitleBindings
    with TableInfo<$StudySubtitleBindingsTable, StudySubtitleBindingRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StudySubtitleBindingsTable(this.attachedDatabase, [this._alias]);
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
  static const VerificationMeta _timelineMapJsonMeta =
      const VerificationMeta('timelineMapJson');
  @override
  late final GeneratedColumn<String> timelineMapJson = GeneratedColumn<String>(
      'timeline_map_json', aliasedName, true,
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
        mediaId,
        slot,
        originType,
        languageCode,
        fileBlobHash,
        offsetMs,
        timelineMapJson,
        updatedAt
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'subtitle_bindings';
  @override
  VerificationContext validateIntegrity(
      Insertable<StudySubtitleBindingRow> instance,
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
    if (data.containsKey('timeline_map_json')) {
      context.handle(
          _timelineMapJsonMeta,
          timelineMapJson.isAcceptableOrUnknown(
              data['timeline_map_json']!, _timelineMapJsonMeta));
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
  StudySubtitleBindingRow map(Map<String, dynamic> data,
      {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StudySubtitleBindingRow(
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
      timelineMapJson: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}timeline_map_json']),
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}updated_at'])!,
    );
  }

  @override
  $StudySubtitleBindingsTable createAlias(String alias) {
    return $StudySubtitleBindingsTable(attachedDatabase, alias);
  }
}

class StudySubtitleBindingRow extends DataClass
    implements Insertable<StudySubtitleBindingRow> {
  final String id;
  final String mediaId;
  final String slot;
  final String originType;
  final String languageCode;
  final String? fileBlobHash;
  final int offsetMs;
  final String? timelineMapJson;
  final int updatedAt;
  const StudySubtitleBindingRow(
      {required this.id,
      required this.mediaId,
      required this.slot,
      required this.originType,
      required this.languageCode,
      this.fileBlobHash,
      required this.offsetMs,
      this.timelineMapJson,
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
    if (!nullToAbsent || timelineMapJson != null) {
      map['timeline_map_json'] = Variable<String>(timelineMapJson);
    }
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  StudySubtitleBindingsCompanion toCompanion(bool nullToAbsent) {
    return StudySubtitleBindingsCompanion(
      id: Value(id),
      mediaId: Value(mediaId),
      slot: Value(slot),
      originType: Value(originType),
      languageCode: Value(languageCode),
      fileBlobHash: fileBlobHash == null && nullToAbsent
          ? const Value.absent()
          : Value(fileBlobHash),
      offsetMs: Value(offsetMs),
      timelineMapJson: timelineMapJson == null && nullToAbsent
          ? const Value.absent()
          : Value(timelineMapJson),
      updatedAt: Value(updatedAt),
    );
  }

  factory StudySubtitleBindingRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StudySubtitleBindingRow(
      id: serializer.fromJson<String>(json['id']),
      mediaId: serializer.fromJson<String>(json['mediaId']),
      slot: serializer.fromJson<String>(json['slot']),
      originType: serializer.fromJson<String>(json['originType']),
      languageCode: serializer.fromJson<String>(json['languageCode']),
      fileBlobHash: serializer.fromJson<String?>(json['fileBlobHash']),
      offsetMs: serializer.fromJson<int>(json['offsetMs']),
      timelineMapJson: serializer.fromJson<String?>(json['timelineMapJson']),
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
      'timelineMapJson': serializer.toJson<String?>(timelineMapJson),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  StudySubtitleBindingRow copyWith(
          {String? id,
          String? mediaId,
          String? slot,
          String? originType,
          String? languageCode,
          Value<String?> fileBlobHash = const Value.absent(),
          int? offsetMs,
          Value<String?> timelineMapJson = const Value.absent(),
          int? updatedAt}) =>
      StudySubtitleBindingRow(
        id: id ?? this.id,
        mediaId: mediaId ?? this.mediaId,
        slot: slot ?? this.slot,
        originType: originType ?? this.originType,
        languageCode: languageCode ?? this.languageCode,
        fileBlobHash:
            fileBlobHash.present ? fileBlobHash.value : this.fileBlobHash,
        offsetMs: offsetMs ?? this.offsetMs,
        timelineMapJson: timelineMapJson.present
            ? timelineMapJson.value
            : this.timelineMapJson,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  StudySubtitleBindingRow copyWithCompanion(
      StudySubtitleBindingsCompanion data) {
    return StudySubtitleBindingRow(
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
      timelineMapJson: data.timelineMapJson.present
          ? data.timelineMapJson.value
          : this.timelineMapJson,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StudySubtitleBindingRow(')
          ..write('id: $id, ')
          ..write('mediaId: $mediaId, ')
          ..write('slot: $slot, ')
          ..write('originType: $originType, ')
          ..write('languageCode: $languageCode, ')
          ..write('fileBlobHash: $fileBlobHash, ')
          ..write('offsetMs: $offsetMs, ')
          ..write('timelineMapJson: $timelineMapJson, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, mediaId, slot, originType, languageCode,
      fileBlobHash, offsetMs, timelineMapJson, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StudySubtitleBindingRow &&
          other.id == this.id &&
          other.mediaId == this.mediaId &&
          other.slot == this.slot &&
          other.originType == this.originType &&
          other.languageCode == this.languageCode &&
          other.fileBlobHash == this.fileBlobHash &&
          other.offsetMs == this.offsetMs &&
          other.timelineMapJson == this.timelineMapJson &&
          other.updatedAt == this.updatedAt);
}

class StudySubtitleBindingsCompanion
    extends UpdateCompanion<StudySubtitleBindingRow> {
  final Value<String> id;
  final Value<String> mediaId;
  final Value<String> slot;
  final Value<String> originType;
  final Value<String> languageCode;
  final Value<String?> fileBlobHash;
  final Value<int> offsetMs;
  final Value<String?> timelineMapJson;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const StudySubtitleBindingsCompanion({
    this.id = const Value.absent(),
    this.mediaId = const Value.absent(),
    this.slot = const Value.absent(),
    this.originType = const Value.absent(),
    this.languageCode = const Value.absent(),
    this.fileBlobHash = const Value.absent(),
    this.offsetMs = const Value.absent(),
    this.timelineMapJson = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StudySubtitleBindingsCompanion.insert({
    required String id,
    required String mediaId,
    required String slot,
    required String originType,
    required String languageCode,
    this.fileBlobHash = const Value.absent(),
    this.offsetMs = const Value.absent(),
    this.timelineMapJson = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  })  : id = Value(id),
        mediaId = Value(mediaId),
        slot = Value(slot),
        originType = Value(originType),
        languageCode = Value(languageCode),
        updatedAt = Value(updatedAt);
  static Insertable<StudySubtitleBindingRow> custom({
    Expression<String>? id,
    Expression<String>? mediaId,
    Expression<String>? slot,
    Expression<String>? originType,
    Expression<String>? languageCode,
    Expression<String>? fileBlobHash,
    Expression<int>? offsetMs,
    Expression<String>? timelineMapJson,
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
      if (timelineMapJson != null) 'timeline_map_json': timelineMapJson,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  StudySubtitleBindingsCompanion copyWith(
      {Value<String>? id,
      Value<String>? mediaId,
      Value<String>? slot,
      Value<String>? originType,
      Value<String>? languageCode,
      Value<String?>? fileBlobHash,
      Value<int>? offsetMs,
      Value<String?>? timelineMapJson,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return StudySubtitleBindingsCompanion(
      id: id ?? this.id,
      mediaId: mediaId ?? this.mediaId,
      slot: slot ?? this.slot,
      originType: originType ?? this.originType,
      languageCode: languageCode ?? this.languageCode,
      fileBlobHash: fileBlobHash ?? this.fileBlobHash,
      offsetMs: offsetMs ?? this.offsetMs,
      timelineMapJson: timelineMapJson ?? this.timelineMapJson,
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
    if (timelineMapJson.present) {
      map['timeline_map_json'] = Variable<String>(timelineMapJson.value);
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
    return (StringBuffer('StudySubtitleBindingsCompanion(')
          ..write('id: $id, ')
          ..write('mediaId: $mediaId, ')
          ..write('slot: $slot, ')
          ..write('originType: $originType, ')
          ..write('languageCode: $languageCode, ')
          ..write('fileBlobHash: $fileBlobHash, ')
          ..write('offsetMs: $offsetMs, ')
          ..write('timelineMapJson: $timelineMapJson, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $StudySubtitlePayloadsTable extends StudySubtitlePayloads
    with TableInfo<$StudySubtitlePayloadsTable, StudySubtitlePayloadRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StudySubtitlePayloadsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _sha256Meta = const VerificationMeta('sha256');
  @override
  late final GeneratedColumn<String> sha256 = GeneratedColumn<String>(
      'sha256', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _formatMeta = const VerificationMeta('format');
  @override
  late final GeneratedColumn<String> format = GeneratedColumn<String>(
      'format', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant('json'));
  static const VerificationMeta _payloadJsonMeta =
      const VerificationMeta('payloadJson');
  @override
  late final GeneratedColumn<String> payloadJson = GeneratedColumn<String>(
      'payload_json', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _byteSizeMeta =
      const VerificationMeta('byteSize');
  @override
  late final GeneratedColumn<int> byteSize = GeneratedColumn<int>(
      'byte_size', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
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
      [sha256, format, payloadJson, byteSize, createdAt, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'subtitle_payloads';
  @override
  VerificationContext validateIntegrity(
      Insertable<StudySubtitlePayloadRow> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('sha256')) {
      context.handle(_sha256Meta,
          sha256.isAcceptableOrUnknown(data['sha256']!, _sha256Meta));
    } else if (isInserting) {
      context.missing(_sha256Meta);
    }
    if (data.containsKey('format')) {
      context.handle(_formatMeta,
          format.isAcceptableOrUnknown(data['format']!, _formatMeta));
    }
    if (data.containsKey('payload_json')) {
      context.handle(
          _payloadJsonMeta,
          payloadJson.isAcceptableOrUnknown(
              data['payload_json']!, _payloadJsonMeta));
    } else if (isInserting) {
      context.missing(_payloadJsonMeta);
    }
    if (data.containsKey('byte_size')) {
      context.handle(_byteSizeMeta,
          byteSize.isAcceptableOrUnknown(data['byte_size']!, _byteSizeMeta));
    } else if (isInserting) {
      context.missing(_byteSizeMeta);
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
  Set<GeneratedColumn> get $primaryKey => {sha256};
  @override
  StudySubtitlePayloadRow map(Map<String, dynamic> data,
      {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StudySubtitlePayloadRow(
      sha256: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}sha256'])!,
      format: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}format'])!,
      payloadJson: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}payload_json'])!,
      byteSize: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}byte_size'])!,
      createdAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}created_at'])!,
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}updated_at'])!,
    );
  }

  @override
  $StudySubtitlePayloadsTable createAlias(String alias) {
    return $StudySubtitlePayloadsTable(attachedDatabase, alias);
  }
}

class StudySubtitlePayloadRow extends DataClass
    implements Insertable<StudySubtitlePayloadRow> {
  final String sha256;
  final String format;
  final String payloadJson;
  final int byteSize;
  final int createdAt;
  final int updatedAt;
  const StudySubtitlePayloadRow(
      {required this.sha256,
      required this.format,
      required this.payloadJson,
      required this.byteSize,
      required this.createdAt,
      required this.updatedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['sha256'] = Variable<String>(sha256);
    map['format'] = Variable<String>(format);
    map['payload_json'] = Variable<String>(payloadJson);
    map['byte_size'] = Variable<int>(byteSize);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  StudySubtitlePayloadsCompanion toCompanion(bool nullToAbsent) {
    return StudySubtitlePayloadsCompanion(
      sha256: Value(sha256),
      format: Value(format),
      payloadJson: Value(payloadJson),
      byteSize: Value(byteSize),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory StudySubtitlePayloadRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StudySubtitlePayloadRow(
      sha256: serializer.fromJson<String>(json['sha256']),
      format: serializer.fromJson<String>(json['format']),
      payloadJson: serializer.fromJson<String>(json['payloadJson']),
      byteSize: serializer.fromJson<int>(json['byteSize']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'sha256': serializer.toJson<String>(sha256),
      'format': serializer.toJson<String>(format),
      'payloadJson': serializer.toJson<String>(payloadJson),
      'byteSize': serializer.toJson<int>(byteSize),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  StudySubtitlePayloadRow copyWith(
          {String? sha256,
          String? format,
          String? payloadJson,
          int? byteSize,
          int? createdAt,
          int? updatedAt}) =>
      StudySubtitlePayloadRow(
        sha256: sha256 ?? this.sha256,
        format: format ?? this.format,
        payloadJson: payloadJson ?? this.payloadJson,
        byteSize: byteSize ?? this.byteSize,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  StudySubtitlePayloadRow copyWithCompanion(
      StudySubtitlePayloadsCompanion data) {
    return StudySubtitlePayloadRow(
      sha256: data.sha256.present ? data.sha256.value : this.sha256,
      format: data.format.present ? data.format.value : this.format,
      payloadJson:
          data.payloadJson.present ? data.payloadJson.value : this.payloadJson,
      byteSize: data.byteSize.present ? data.byteSize.value : this.byteSize,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StudySubtitlePayloadRow(')
          ..write('sha256: $sha256, ')
          ..write('format: $format, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('byteSize: $byteSize, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(sha256, format, payloadJson, byteSize, createdAt, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StudySubtitlePayloadRow &&
          other.sha256 == this.sha256 &&
          other.format == this.format &&
          other.payloadJson == this.payloadJson &&
          other.byteSize == this.byteSize &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class StudySubtitlePayloadsCompanion
    extends UpdateCompanion<StudySubtitlePayloadRow> {
  final Value<String> sha256;
  final Value<String> format;
  final Value<String> payloadJson;
  final Value<int> byteSize;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const StudySubtitlePayloadsCompanion({
    this.sha256 = const Value.absent(),
    this.format = const Value.absent(),
    this.payloadJson = const Value.absent(),
    this.byteSize = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StudySubtitlePayloadsCompanion.insert({
    required String sha256,
    this.format = const Value.absent(),
    required String payloadJson,
    required int byteSize,
    required int createdAt,
    required int updatedAt,
    this.rowid = const Value.absent(),
  })  : sha256 = Value(sha256),
        payloadJson = Value(payloadJson),
        byteSize = Value(byteSize),
        createdAt = Value(createdAt),
        updatedAt = Value(updatedAt);
  static Insertable<StudySubtitlePayloadRow> custom({
    Expression<String>? sha256,
    Expression<String>? format,
    Expression<String>? payloadJson,
    Expression<int>? byteSize,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (sha256 != null) 'sha256': sha256,
      if (format != null) 'format': format,
      if (payloadJson != null) 'payload_json': payloadJson,
      if (byteSize != null) 'byte_size': byteSize,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  StudySubtitlePayloadsCompanion copyWith(
      {Value<String>? sha256,
      Value<String>? format,
      Value<String>? payloadJson,
      Value<int>? byteSize,
      Value<int>? createdAt,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return StudySubtitlePayloadsCompanion(
      sha256: sha256 ?? this.sha256,
      format: format ?? this.format,
      payloadJson: payloadJson ?? this.payloadJson,
      byteSize: byteSize ?? this.byteSize,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (sha256.present) {
      map['sha256'] = Variable<String>(sha256.value);
    }
    if (format.present) {
      map['format'] = Variable<String>(format.value);
    }
    if (payloadJson.present) {
      map['payload_json'] = Variable<String>(payloadJson.value);
    }
    if (byteSize.present) {
      map['byte_size'] = Variable<int>(byteSize.value);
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
    return (StringBuffer('StudySubtitlePayloadsCompanion(')
          ..write('sha256: $sha256, ')
          ..write('format: $format, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('byteSize: $byteSize, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $StudySubtitlePatchesTable extends StudySubtitlePatches
    with TableInfo<$StudySubtitlePatchesTable, StudySubtitlePatchRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StudySubtitlePatchesTable(this.attachedDatabase, [this._alias]);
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
  VerificationContext validateIntegrity(
      Insertable<StudySubtitlePatchRow> instance,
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
  StudySubtitlePatchRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StudySubtitlePatchRow(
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
  $StudySubtitlePatchesTable createAlias(String alias) {
    return $StudySubtitlePatchesTable(attachedDatabase, alias);
  }
}

class StudySubtitlePatchRow extends DataClass
    implements Insertable<StudySubtitlePatchRow> {
  final String id;
  final String bindingId;
  final int cueIndex;
  final int? startMs;
  final int? endMs;
  final String? editedText;
  final String? editedTrans;
  final int updatedAt;
  const StudySubtitlePatchRow(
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

  StudySubtitlePatchesCompanion toCompanion(bool nullToAbsent) {
    return StudySubtitlePatchesCompanion(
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

  factory StudySubtitlePatchRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StudySubtitlePatchRow(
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

  StudySubtitlePatchRow copyWith(
          {String? id,
          String? bindingId,
          int? cueIndex,
          Value<int?> startMs = const Value.absent(),
          Value<int?> endMs = const Value.absent(),
          Value<String?> editedText = const Value.absent(),
          Value<String?> editedTrans = const Value.absent(),
          int? updatedAt}) =>
      StudySubtitlePatchRow(
        id: id ?? this.id,
        bindingId: bindingId ?? this.bindingId,
        cueIndex: cueIndex ?? this.cueIndex,
        startMs: startMs.present ? startMs.value : this.startMs,
        endMs: endMs.present ? endMs.value : this.endMs,
        editedText: editedText.present ? editedText.value : this.editedText,
        editedTrans: editedTrans.present ? editedTrans.value : this.editedTrans,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  StudySubtitlePatchRow copyWithCompanion(StudySubtitlePatchesCompanion data) {
    return StudySubtitlePatchRow(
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
    return (StringBuffer('StudySubtitlePatchRow(')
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
      (other is StudySubtitlePatchRow &&
          other.id == this.id &&
          other.bindingId == this.bindingId &&
          other.cueIndex == this.cueIndex &&
          other.startMs == this.startMs &&
          other.endMs == this.endMs &&
          other.editedText == this.editedText &&
          other.editedTrans == this.editedTrans &&
          other.updatedAt == this.updatedAt);
}

class StudySubtitlePatchesCompanion
    extends UpdateCompanion<StudySubtitlePatchRow> {
  final Value<String> id;
  final Value<String> bindingId;
  final Value<int> cueIndex;
  final Value<int?> startMs;
  final Value<int?> endMs;
  final Value<String?> editedText;
  final Value<String?> editedTrans;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const StudySubtitlePatchesCompanion({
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
  StudySubtitlePatchesCompanion.insert({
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
  static Insertable<StudySubtitlePatchRow> custom({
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

  StudySubtitlePatchesCompanion copyWith(
      {Value<String>? id,
      Value<String>? bindingId,
      Value<int>? cueIndex,
      Value<int?>? startMs,
      Value<int?>? endMs,
      Value<String?>? editedText,
      Value<String?>? editedTrans,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return StudySubtitlePatchesCompanion(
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
    return (StringBuffer('StudySubtitlePatchesCompanion(')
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

class $StudyAssetBlobsTable extends StudyAssetBlobs
    with TableInfo<$StudyAssetBlobsTable, StudyAssetBlobRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StudyAssetBlobsTable(this.attachedDatabase, [this._alias]);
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
  static const VerificationMeta _createdAtMeta =
      const VerificationMeta('createdAt');
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
      'created_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns =>
      [sha256, mimeType, byteSize, localRelPath, syncedRemote, createdAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'asset_blobs';
  @override
  VerificationContext validateIntegrity(Insertable<StudyAssetBlobRow> instance,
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
    if (data.containsKey('synced_remote')) {
      context.handle(
          _syncedRemoteMeta,
          syncedRemote.isAcceptableOrUnknown(
              data['synced_remote']!, _syncedRemoteMeta));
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
  Set<GeneratedColumn> get $primaryKey => {sha256};
  @override
  StudyAssetBlobRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StudyAssetBlobRow(
      sha256: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}sha256'])!,
      mimeType: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}mime_type'])!,
      byteSize: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}byte_size'])!,
      localRelPath: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}local_rel_path'])!,
      syncedRemote: attachedDatabase.typeMapping
          .read(DriftSqlType.bool, data['${effectivePrefix}synced_remote'])!,
      createdAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}created_at'])!,
    );
  }

  @override
  $StudyAssetBlobsTable createAlias(String alias) {
    return $StudyAssetBlobsTable(attachedDatabase, alias);
  }
}

class StudyAssetBlobRow extends DataClass
    implements Insertable<StudyAssetBlobRow> {
  final String sha256;
  final String mimeType;
  final int byteSize;
  final String localRelPath;
  final bool syncedRemote;
  final int createdAt;
  const StudyAssetBlobRow(
      {required this.sha256,
      required this.mimeType,
      required this.byteSize,
      required this.localRelPath,
      required this.syncedRemote,
      required this.createdAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['sha256'] = Variable<String>(sha256);
    map['mime_type'] = Variable<String>(mimeType);
    map['byte_size'] = Variable<int>(byteSize);
    map['local_rel_path'] = Variable<String>(localRelPath);
    map['synced_remote'] = Variable<bool>(syncedRemote);
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  StudyAssetBlobsCompanion toCompanion(bool nullToAbsent) {
    return StudyAssetBlobsCompanion(
      sha256: Value(sha256),
      mimeType: Value(mimeType),
      byteSize: Value(byteSize),
      localRelPath: Value(localRelPath),
      syncedRemote: Value(syncedRemote),
      createdAt: Value(createdAt),
    );
  }

  factory StudyAssetBlobRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StudyAssetBlobRow(
      sha256: serializer.fromJson<String>(json['sha256']),
      mimeType: serializer.fromJson<String>(json['mimeType']),
      byteSize: serializer.fromJson<int>(json['byteSize']),
      localRelPath: serializer.fromJson<String>(json['localRelPath']),
      syncedRemote: serializer.fromJson<bool>(json['syncedRemote']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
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
      'syncedRemote': serializer.toJson<bool>(syncedRemote),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  StudyAssetBlobRow copyWith(
          {String? sha256,
          String? mimeType,
          int? byteSize,
          String? localRelPath,
          bool? syncedRemote,
          int? createdAt}) =>
      StudyAssetBlobRow(
        sha256: sha256 ?? this.sha256,
        mimeType: mimeType ?? this.mimeType,
        byteSize: byteSize ?? this.byteSize,
        localRelPath: localRelPath ?? this.localRelPath,
        syncedRemote: syncedRemote ?? this.syncedRemote,
        createdAt: createdAt ?? this.createdAt,
      );
  StudyAssetBlobRow copyWithCompanion(StudyAssetBlobsCompanion data) {
    return StudyAssetBlobRow(
      sha256: data.sha256.present ? data.sha256.value : this.sha256,
      mimeType: data.mimeType.present ? data.mimeType.value : this.mimeType,
      byteSize: data.byteSize.present ? data.byteSize.value : this.byteSize,
      localRelPath: data.localRelPath.present
          ? data.localRelPath.value
          : this.localRelPath,
      syncedRemote: data.syncedRemote.present
          ? data.syncedRemote.value
          : this.syncedRemote,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StudyAssetBlobRow(')
          ..write('sha256: $sha256, ')
          ..write('mimeType: $mimeType, ')
          ..write('byteSize: $byteSize, ')
          ..write('localRelPath: $localRelPath, ')
          ..write('syncedRemote: $syncedRemote, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      sha256, mimeType, byteSize, localRelPath, syncedRemote, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StudyAssetBlobRow &&
          other.sha256 == this.sha256 &&
          other.mimeType == this.mimeType &&
          other.byteSize == this.byteSize &&
          other.localRelPath == this.localRelPath &&
          other.syncedRemote == this.syncedRemote &&
          other.createdAt == this.createdAt);
}

class StudyAssetBlobsCompanion extends UpdateCompanion<StudyAssetBlobRow> {
  final Value<String> sha256;
  final Value<String> mimeType;
  final Value<int> byteSize;
  final Value<String> localRelPath;
  final Value<bool> syncedRemote;
  final Value<int> createdAt;
  final Value<int> rowid;
  const StudyAssetBlobsCompanion({
    this.sha256 = const Value.absent(),
    this.mimeType = const Value.absent(),
    this.byteSize = const Value.absent(),
    this.localRelPath = const Value.absent(),
    this.syncedRemote = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StudyAssetBlobsCompanion.insert({
    required String sha256,
    required String mimeType,
    required int byteSize,
    required String localRelPath,
    this.syncedRemote = const Value.absent(),
    required int createdAt,
    this.rowid = const Value.absent(),
  })  : sha256 = Value(sha256),
        mimeType = Value(mimeType),
        byteSize = Value(byteSize),
        localRelPath = Value(localRelPath),
        createdAt = Value(createdAt);
  static Insertable<StudyAssetBlobRow> custom({
    Expression<String>? sha256,
    Expression<String>? mimeType,
    Expression<int>? byteSize,
    Expression<String>? localRelPath,
    Expression<bool>? syncedRemote,
    Expression<int>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (sha256 != null) 'sha256': sha256,
      if (mimeType != null) 'mime_type': mimeType,
      if (byteSize != null) 'byte_size': byteSize,
      if (localRelPath != null) 'local_rel_path': localRelPath,
      if (syncedRemote != null) 'synced_remote': syncedRemote,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  StudyAssetBlobsCompanion copyWith(
      {Value<String>? sha256,
      Value<String>? mimeType,
      Value<int>? byteSize,
      Value<String>? localRelPath,
      Value<bool>? syncedRemote,
      Value<int>? createdAt,
      Value<int>? rowid}) {
    return StudyAssetBlobsCompanion(
      sha256: sha256 ?? this.sha256,
      mimeType: mimeType ?? this.mimeType,
      byteSize: byteSize ?? this.byteSize,
      localRelPath: localRelPath ?? this.localRelPath,
      syncedRemote: syncedRemote ?? this.syncedRemote,
      createdAt: createdAt ?? this.createdAt,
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
    if (syncedRemote.present) {
      map['synced_remote'] = Variable<bool>(syncedRemote.value);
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
    return (StringBuffer('StudyAssetBlobsCompanion(')
          ..write('sha256: $sha256, ')
          ..write('mimeType: $mimeType, ')
          ..write('byteSize: $byteSize, ')
          ..write('localRelPath: $localRelPath, ')
          ..write('syncedRemote: $syncedRemote, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $StudyAssetBlobRefsTable extends StudyAssetBlobRefs
    with TableInfo<$StudyAssetBlobRefsTable, StudyAssetBlobRefRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StudyAssetBlobRefsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _blobSha256Meta =
      const VerificationMeta('blobSha256');
  @override
  late final GeneratedColumn<String> blobSha256 = GeneratedColumn<String>(
      'blob_sha256', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: true,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'REFERENCES asset_blobs (sha256) ON DELETE RESTRICT'));
  static const VerificationMeta _ownerKindMeta =
      const VerificationMeta('ownerKind');
  @override
  late final GeneratedColumn<String> ownerKind = GeneratedColumn<String>(
      'owner_kind', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _ownerIdMeta =
      const VerificationMeta('ownerId');
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
      'owner_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [blobSha256, ownerKind, ownerId];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'asset_blob_refs';
  @override
  VerificationContext validateIntegrity(
      Insertable<StudyAssetBlobRefRow> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('blob_sha256')) {
      context.handle(
          _blobSha256Meta,
          blobSha256.isAcceptableOrUnknown(
              data['blob_sha256']!, _blobSha256Meta));
    } else if (isInserting) {
      context.missing(_blobSha256Meta);
    }
    if (data.containsKey('owner_kind')) {
      context.handle(_ownerKindMeta,
          ownerKind.isAcceptableOrUnknown(data['owner_kind']!, _ownerKindMeta));
    } else if (isInserting) {
      context.missing(_ownerKindMeta);
    }
    if (data.containsKey('owner_id')) {
      context.handle(_ownerIdMeta,
          ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta));
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {blobSha256, ownerKind, ownerId};
  @override
  StudyAssetBlobRefRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StudyAssetBlobRefRow(
      blobSha256: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}blob_sha256'])!,
      ownerKind: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}owner_kind'])!,
      ownerId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}owner_id'])!,
    );
  }

  @override
  $StudyAssetBlobRefsTable createAlias(String alias) {
    return $StudyAssetBlobRefsTable(attachedDatabase, alias);
  }
}

class StudyAssetBlobRefRow extends DataClass
    implements Insertable<StudyAssetBlobRefRow> {
  final String blobSha256;
  final String ownerKind;
  final String ownerId;
  const StudyAssetBlobRefRow(
      {required this.blobSha256,
      required this.ownerKind,
      required this.ownerId});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['blob_sha256'] = Variable<String>(blobSha256);
    map['owner_kind'] = Variable<String>(ownerKind);
    map['owner_id'] = Variable<String>(ownerId);
    return map;
  }

  StudyAssetBlobRefsCompanion toCompanion(bool nullToAbsent) {
    return StudyAssetBlobRefsCompanion(
      blobSha256: Value(blobSha256),
      ownerKind: Value(ownerKind),
      ownerId: Value(ownerId),
    );
  }

  factory StudyAssetBlobRefRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StudyAssetBlobRefRow(
      blobSha256: serializer.fromJson<String>(json['blobSha256']),
      ownerKind: serializer.fromJson<String>(json['ownerKind']),
      ownerId: serializer.fromJson<String>(json['ownerId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'blobSha256': serializer.toJson<String>(blobSha256),
      'ownerKind': serializer.toJson<String>(ownerKind),
      'ownerId': serializer.toJson<String>(ownerId),
    };
  }

  StudyAssetBlobRefRow copyWith(
          {String? blobSha256, String? ownerKind, String? ownerId}) =>
      StudyAssetBlobRefRow(
        blobSha256: blobSha256 ?? this.blobSha256,
        ownerKind: ownerKind ?? this.ownerKind,
        ownerId: ownerId ?? this.ownerId,
      );
  StudyAssetBlobRefRow copyWithCompanion(StudyAssetBlobRefsCompanion data) {
    return StudyAssetBlobRefRow(
      blobSha256:
          data.blobSha256.present ? data.blobSha256.value : this.blobSha256,
      ownerKind: data.ownerKind.present ? data.ownerKind.value : this.ownerKind,
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StudyAssetBlobRefRow(')
          ..write('blobSha256: $blobSha256, ')
          ..write('ownerKind: $ownerKind, ')
          ..write('ownerId: $ownerId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(blobSha256, ownerKind, ownerId);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StudyAssetBlobRefRow &&
          other.blobSha256 == this.blobSha256 &&
          other.ownerKind == this.ownerKind &&
          other.ownerId == this.ownerId);
}

class StudyAssetBlobRefsCompanion
    extends UpdateCompanion<StudyAssetBlobRefRow> {
  final Value<String> blobSha256;
  final Value<String> ownerKind;
  final Value<String> ownerId;
  final Value<int> rowid;
  const StudyAssetBlobRefsCompanion({
    this.blobSha256 = const Value.absent(),
    this.ownerKind = const Value.absent(),
    this.ownerId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StudyAssetBlobRefsCompanion.insert({
    required String blobSha256,
    required String ownerKind,
    required String ownerId,
    this.rowid = const Value.absent(),
  })  : blobSha256 = Value(blobSha256),
        ownerKind = Value(ownerKind),
        ownerId = Value(ownerId);
  static Insertable<StudyAssetBlobRefRow> custom({
    Expression<String>? blobSha256,
    Expression<String>? ownerKind,
    Expression<String>? ownerId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (blobSha256 != null) 'blob_sha256': blobSha256,
      if (ownerKind != null) 'owner_kind': ownerKind,
      if (ownerId != null) 'owner_id': ownerId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  StudyAssetBlobRefsCompanion copyWith(
      {Value<String>? blobSha256,
      Value<String>? ownerKind,
      Value<String>? ownerId,
      Value<int>? rowid}) {
    return StudyAssetBlobRefsCompanion(
      blobSha256: blobSha256 ?? this.blobSha256,
      ownerKind: ownerKind ?? this.ownerKind,
      ownerId: ownerId ?? this.ownerId,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (blobSha256.present) {
      map['blob_sha256'] = Variable<String>(blobSha256.value);
    }
    if (ownerKind.present) {
      map['owner_kind'] = Variable<String>(ownerKind.value);
    }
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('StudyAssetBlobRefsCompanion(')
          ..write('blobSha256: $blobSha256, ')
          ..write('ownerKind: $ownerKind, ')
          ..write('ownerId: $ownerId, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $StudyClipsTable extends StudyClips
    with TableInfo<$StudyClipsTable, StudyClipRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StudyClipsTable(this.attachedDatabase, [this._alias]);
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
          'REFERENCES asset_blobs (sha256) ON DELETE RESTRICT'));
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
  VerificationContext validateIntegrity(Insertable<StudyClipRow> instance,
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
  StudyClipRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StudyClipRow(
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
  $StudyClipsTable createAlias(String alias) {
    return $StudyClipsTable(attachedDatabase, alias);
  }
}

class StudyClipRow extends DataClass implements Insertable<StudyClipRow> {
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
  const StudyClipRow(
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

  StudyClipsCompanion toCompanion(bool nullToAbsent) {
    return StudyClipsCompanion(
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

  factory StudyClipRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StudyClipRow(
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

  StudyClipRow copyWith(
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
      StudyClipRow(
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
  StudyClipRow copyWithCompanion(StudyClipsCompanion data) {
    return StudyClipRow(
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
    return (StringBuffer('StudyClipRow(')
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
      (other is StudyClipRow &&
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

class StudyClipsCompanion extends UpdateCompanion<StudyClipRow> {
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
  const StudyClipsCompanion({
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
  StudyClipsCompanion.insert({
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
  static Insertable<StudyClipRow> custom({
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

  StudyClipsCompanion copyWith(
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
    return StudyClipsCompanion(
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
    return (StringBuffer('StudyClipsCompanion(')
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

class $StudyFlashcardsTable extends StudyFlashcards
    with TableInfo<$StudyFlashcardsTable, StudyFlashcardRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StudyFlashcardsTable(this.attachedDatabase, [this._alias]);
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
  VerificationContext validateIntegrity(Insertable<StudyFlashcardRow> instance,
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
  StudyFlashcardRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StudyFlashcardRow(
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
  $StudyFlashcardsTable createAlias(String alias) {
    return $StudyFlashcardsTable(attachedDatabase, alias);
  }
}

class StudyFlashcardRow extends DataClass
    implements Insertable<StudyFlashcardRow> {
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
  const StudyFlashcardRow(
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

  StudyFlashcardsCompanion toCompanion(bool nullToAbsent) {
    return StudyFlashcardsCompanion(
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

  factory StudyFlashcardRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StudyFlashcardRow(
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

  StudyFlashcardRow copyWith(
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
      StudyFlashcardRow(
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
  StudyFlashcardRow copyWithCompanion(StudyFlashcardsCompanion data) {
    return StudyFlashcardRow(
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
    return (StringBuffer('StudyFlashcardRow(')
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
      (other is StudyFlashcardRow &&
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

class StudyFlashcardsCompanion extends UpdateCompanion<StudyFlashcardRow> {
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
  const StudyFlashcardsCompanion({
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
  StudyFlashcardsCompanion.insert({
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
  static Insertable<StudyFlashcardRow> custom({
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

  StudyFlashcardsCompanion copyWith(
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
    return StudyFlashcardsCompanion(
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
    return (StringBuffer('StudyFlashcardsCompanion(')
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

class $StudyDictationItemsTable extends StudyDictationItems
    with TableInfo<$StudyDictationItemsTable, StudyDictationItemRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StudyDictationItemsTable(this.attachedDatabase, [this._alias]);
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
  VerificationContext validateIntegrity(
      Insertable<StudyDictationItemRow> instance,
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
  StudyDictationItemRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StudyDictationItemRow(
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
  $StudyDictationItemsTable createAlias(String alias) {
    return $StudyDictationItemsTable(attachedDatabase, alias);
  }
}

class StudyDictationItemRow extends DataClass
    implements Insertable<StudyDictationItemRow> {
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
  const StudyDictationItemRow(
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

  StudyDictationItemsCompanion toCompanion(bool nullToAbsent) {
    return StudyDictationItemsCompanion(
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

  factory StudyDictationItemRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StudyDictationItemRow(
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

  StudyDictationItemRow copyWith(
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
      StudyDictationItemRow(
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
  StudyDictationItemRow copyWithCompanion(StudyDictationItemsCompanion data) {
    return StudyDictationItemRow(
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
    return (StringBuffer('StudyDictationItemRow(')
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
      (other is StudyDictationItemRow &&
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

class StudyDictationItemsCompanion
    extends UpdateCompanion<StudyDictationItemRow> {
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
  const StudyDictationItemsCompanion({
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
  StudyDictationItemsCompanion.insert({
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
  static Insertable<StudyDictationItemRow> custom({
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

  StudyDictationItemsCompanion copyWith(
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
    return StudyDictationItemsCompanion(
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
    return (StringBuffer('StudyDictationItemsCompanion(')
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

class $StudyReviewLogsTable extends StudyReviewLogs
    with TableInfo<$StudyReviewLogsTable, StudyReviewLogRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StudyReviewLogsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
      'id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _targetKindMeta =
      const VerificationMeta('targetKind');
  @override
  late final GeneratedColumn<String> targetKind = GeneratedColumn<String>(
      'target_kind', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _cardIdMeta = const VerificationMeta('cardId');
  @override
  late final GeneratedColumn<String> cardId = GeneratedColumn<String>(
      'card_id', aliasedName, true,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'REFERENCES flashcards (id) ON DELETE CASCADE'));
  static const VerificationMeta _dictationItemIdMeta =
      const VerificationMeta('dictationItemId');
  @override
  late final GeneratedColumn<String> dictationItemId = GeneratedColumn<String>(
      'dictation_item_id', aliasedName, true,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'REFERENCES dictation_items (id) ON DELETE CASCADE'));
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
  List<GeneratedColumn> get $columns => [
        id,
        targetKind,
        cardId,
        dictationItemId,
        sourceModule,
        rating,
        elapsedMs,
        reviewedAt
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'review_logs';
  @override
  VerificationContext validateIntegrity(Insertable<StudyReviewLogRow> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('target_kind')) {
      context.handle(
          _targetKindMeta,
          targetKind.isAcceptableOrUnknown(
              data['target_kind']!, _targetKindMeta));
    } else if (isInserting) {
      context.missing(_targetKindMeta);
    }
    if (data.containsKey('card_id')) {
      context.handle(_cardIdMeta,
          cardId.isAcceptableOrUnknown(data['card_id']!, _cardIdMeta));
    }
    if (data.containsKey('dictation_item_id')) {
      context.handle(
          _dictationItemIdMeta,
          dictationItemId.isAcceptableOrUnknown(
              data['dictation_item_id']!, _dictationItemIdMeta));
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
  StudyReviewLogRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StudyReviewLogRow(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      targetKind: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}target_kind'])!,
      cardId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}card_id']),
      dictationItemId: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}dictation_item_id']),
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
  $StudyReviewLogsTable createAlias(String alias) {
    return $StudyReviewLogsTable(attachedDatabase, alias);
  }
}

class StudyReviewLogRow extends DataClass
    implements Insertable<StudyReviewLogRow> {
  final String id;
  final String targetKind;
  final String? cardId;
  final String? dictationItemId;
  final String sourceModule;
  final int rating;
  final int? elapsedMs;
  final int reviewedAt;
  const StudyReviewLogRow(
      {required this.id,
      required this.targetKind,
      this.cardId,
      this.dictationItemId,
      required this.sourceModule,
      required this.rating,
      this.elapsedMs,
      required this.reviewedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['target_kind'] = Variable<String>(targetKind);
    if (!nullToAbsent || cardId != null) {
      map['card_id'] = Variable<String>(cardId);
    }
    if (!nullToAbsent || dictationItemId != null) {
      map['dictation_item_id'] = Variable<String>(dictationItemId);
    }
    map['source_module'] = Variable<String>(sourceModule);
    map['rating'] = Variable<int>(rating);
    if (!nullToAbsent || elapsedMs != null) {
      map['elapsed_ms'] = Variable<int>(elapsedMs);
    }
    map['reviewed_at'] = Variable<int>(reviewedAt);
    return map;
  }

  StudyReviewLogsCompanion toCompanion(bool nullToAbsent) {
    return StudyReviewLogsCompanion(
      id: Value(id),
      targetKind: Value(targetKind),
      cardId:
          cardId == null && nullToAbsent ? const Value.absent() : Value(cardId),
      dictationItemId: dictationItemId == null && nullToAbsent
          ? const Value.absent()
          : Value(dictationItemId),
      sourceModule: Value(sourceModule),
      rating: Value(rating),
      elapsedMs: elapsedMs == null && nullToAbsent
          ? const Value.absent()
          : Value(elapsedMs),
      reviewedAt: Value(reviewedAt),
    );
  }

  factory StudyReviewLogRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StudyReviewLogRow(
      id: serializer.fromJson<String>(json['id']),
      targetKind: serializer.fromJson<String>(json['targetKind']),
      cardId: serializer.fromJson<String?>(json['cardId']),
      dictationItemId: serializer.fromJson<String?>(json['dictationItemId']),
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
      'targetKind': serializer.toJson<String>(targetKind),
      'cardId': serializer.toJson<String?>(cardId),
      'dictationItemId': serializer.toJson<String?>(dictationItemId),
      'sourceModule': serializer.toJson<String>(sourceModule),
      'rating': serializer.toJson<int>(rating),
      'elapsedMs': serializer.toJson<int?>(elapsedMs),
      'reviewedAt': serializer.toJson<int>(reviewedAt),
    };
  }

  StudyReviewLogRow copyWith(
          {String? id,
          String? targetKind,
          Value<String?> cardId = const Value.absent(),
          Value<String?> dictationItemId = const Value.absent(),
          String? sourceModule,
          int? rating,
          Value<int?> elapsedMs = const Value.absent(),
          int? reviewedAt}) =>
      StudyReviewLogRow(
        id: id ?? this.id,
        targetKind: targetKind ?? this.targetKind,
        cardId: cardId.present ? cardId.value : this.cardId,
        dictationItemId: dictationItemId.present
            ? dictationItemId.value
            : this.dictationItemId,
        sourceModule: sourceModule ?? this.sourceModule,
        rating: rating ?? this.rating,
        elapsedMs: elapsedMs.present ? elapsedMs.value : this.elapsedMs,
        reviewedAt: reviewedAt ?? this.reviewedAt,
      );
  StudyReviewLogRow copyWithCompanion(StudyReviewLogsCompanion data) {
    return StudyReviewLogRow(
      id: data.id.present ? data.id.value : this.id,
      targetKind:
          data.targetKind.present ? data.targetKind.value : this.targetKind,
      cardId: data.cardId.present ? data.cardId.value : this.cardId,
      dictationItemId: data.dictationItemId.present
          ? data.dictationItemId.value
          : this.dictationItemId,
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
    return (StringBuffer('StudyReviewLogRow(')
          ..write('id: $id, ')
          ..write('targetKind: $targetKind, ')
          ..write('cardId: $cardId, ')
          ..write('dictationItemId: $dictationItemId, ')
          ..write('sourceModule: $sourceModule, ')
          ..write('rating: $rating, ')
          ..write('elapsedMs: $elapsedMs, ')
          ..write('reviewedAt: $reviewedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, targetKind, cardId, dictationItemId,
      sourceModule, rating, elapsedMs, reviewedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StudyReviewLogRow &&
          other.id == this.id &&
          other.targetKind == this.targetKind &&
          other.cardId == this.cardId &&
          other.dictationItemId == this.dictationItemId &&
          other.sourceModule == this.sourceModule &&
          other.rating == this.rating &&
          other.elapsedMs == this.elapsedMs &&
          other.reviewedAt == this.reviewedAt);
}

class StudyReviewLogsCompanion extends UpdateCompanion<StudyReviewLogRow> {
  final Value<String> id;
  final Value<String> targetKind;
  final Value<String?> cardId;
  final Value<String?> dictationItemId;
  final Value<String> sourceModule;
  final Value<int> rating;
  final Value<int?> elapsedMs;
  final Value<int> reviewedAt;
  final Value<int> rowid;
  const StudyReviewLogsCompanion({
    this.id = const Value.absent(),
    this.targetKind = const Value.absent(),
    this.cardId = const Value.absent(),
    this.dictationItemId = const Value.absent(),
    this.sourceModule = const Value.absent(),
    this.rating = const Value.absent(),
    this.elapsedMs = const Value.absent(),
    this.reviewedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StudyReviewLogsCompanion.insert({
    required String id,
    required String targetKind,
    this.cardId = const Value.absent(),
    this.dictationItemId = const Value.absent(),
    required String sourceModule,
    required int rating,
    this.elapsedMs = const Value.absent(),
    required int reviewedAt,
    this.rowid = const Value.absent(),
  })  : id = Value(id),
        targetKind = Value(targetKind),
        sourceModule = Value(sourceModule),
        rating = Value(rating),
        reviewedAt = Value(reviewedAt);
  static Insertable<StudyReviewLogRow> custom({
    Expression<String>? id,
    Expression<String>? targetKind,
    Expression<String>? cardId,
    Expression<String>? dictationItemId,
    Expression<String>? sourceModule,
    Expression<int>? rating,
    Expression<int>? elapsedMs,
    Expression<int>? reviewedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (targetKind != null) 'target_kind': targetKind,
      if (cardId != null) 'card_id': cardId,
      if (dictationItemId != null) 'dictation_item_id': dictationItemId,
      if (sourceModule != null) 'source_module': sourceModule,
      if (rating != null) 'rating': rating,
      if (elapsedMs != null) 'elapsed_ms': elapsedMs,
      if (reviewedAt != null) 'reviewed_at': reviewedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  StudyReviewLogsCompanion copyWith(
      {Value<String>? id,
      Value<String>? targetKind,
      Value<String?>? cardId,
      Value<String?>? dictationItemId,
      Value<String>? sourceModule,
      Value<int>? rating,
      Value<int?>? elapsedMs,
      Value<int>? reviewedAt,
      Value<int>? rowid}) {
    return StudyReviewLogsCompanion(
      id: id ?? this.id,
      targetKind: targetKind ?? this.targetKind,
      cardId: cardId ?? this.cardId,
      dictationItemId: dictationItemId ?? this.dictationItemId,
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
    if (targetKind.present) {
      map['target_kind'] = Variable<String>(targetKind.value);
    }
    if (cardId.present) {
      map['card_id'] = Variable<String>(cardId.value);
    }
    if (dictationItemId.present) {
      map['dictation_item_id'] = Variable<String>(dictationItemId.value);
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
    return (StringBuffer('StudyReviewLogsCompanion(')
          ..write('id: $id, ')
          ..write('targetKind: $targetKind, ')
          ..write('cardId: $cardId, ')
          ..write('dictationItemId: $dictationItemId, ')
          ..write('sourceModule: $sourceModule, ')
          ..write('rating: $rating, ')
          ..write('elapsedMs: $elapsedMs, ')
          ..write('reviewedAt: $reviewedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $StudyLanguageProfilesTable extends StudyLanguageProfiles
    with TableInfo<$StudyLanguageProfilesTable, StudyLanguageProfileRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StudyLanguageProfilesTable(this.attachedDatabase, [this._alias]);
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
      [languageCode, levelLabel, packInstalled, packVersion, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'language_profiles';
  @override
  VerificationContext validateIntegrity(
      Insertable<StudyLanguageProfileRow> instance,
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
  StudyLanguageProfileRow map(Map<String, dynamic> data,
      {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StudyLanguageProfileRow(
      languageCode: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}language_code'])!,
      levelLabel: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}level_label'])!,
      packInstalled: attachedDatabase.typeMapping
          .read(DriftSqlType.bool, data['${effectivePrefix}pack_installed'])!,
      packVersion: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}pack_version']),
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}updated_at'])!,
    );
  }

  @override
  $StudyLanguageProfilesTable createAlias(String alias) {
    return $StudyLanguageProfilesTable(attachedDatabase, alias);
  }
}

class StudyLanguageProfileRow extends DataClass
    implements Insertable<StudyLanguageProfileRow> {
  final String languageCode;
  final String levelLabel;
  final bool packInstalled;
  final String? packVersion;
  final int updatedAt;
  const StudyLanguageProfileRow(
      {required this.languageCode,
      required this.levelLabel,
      required this.packInstalled,
      this.packVersion,
      required this.updatedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['language_code'] = Variable<String>(languageCode);
    map['level_label'] = Variable<String>(levelLabel);
    map['pack_installed'] = Variable<bool>(packInstalled);
    if (!nullToAbsent || packVersion != null) {
      map['pack_version'] = Variable<String>(packVersion);
    }
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  StudyLanguageProfilesCompanion toCompanion(bool nullToAbsent) {
    return StudyLanguageProfilesCompanion(
      languageCode: Value(languageCode),
      levelLabel: Value(levelLabel),
      packInstalled: Value(packInstalled),
      packVersion: packVersion == null && nullToAbsent
          ? const Value.absent()
          : Value(packVersion),
      updatedAt: Value(updatedAt),
    );
  }

  factory StudyLanguageProfileRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StudyLanguageProfileRow(
      languageCode: serializer.fromJson<String>(json['languageCode']),
      levelLabel: serializer.fromJson<String>(json['levelLabel']),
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
      'levelLabel': serializer.toJson<String>(levelLabel),
      'packInstalled': serializer.toJson<bool>(packInstalled),
      'packVersion': serializer.toJson<String?>(packVersion),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  StudyLanguageProfileRow copyWith(
          {String? languageCode,
          String? levelLabel,
          bool? packInstalled,
          Value<String?> packVersion = const Value.absent(),
          int? updatedAt}) =>
      StudyLanguageProfileRow(
        languageCode: languageCode ?? this.languageCode,
        levelLabel: levelLabel ?? this.levelLabel,
        packInstalled: packInstalled ?? this.packInstalled,
        packVersion: packVersion.present ? packVersion.value : this.packVersion,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  StudyLanguageProfileRow copyWithCompanion(
      StudyLanguageProfilesCompanion data) {
    return StudyLanguageProfileRow(
      languageCode: data.languageCode.present
          ? data.languageCode.value
          : this.languageCode,
      levelLabel:
          data.levelLabel.present ? data.levelLabel.value : this.levelLabel,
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
    return (StringBuffer('StudyLanguageProfileRow(')
          ..write('languageCode: $languageCode, ')
          ..write('levelLabel: $levelLabel, ')
          ..write('packInstalled: $packInstalled, ')
          ..write('packVersion: $packVersion, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      languageCode, levelLabel, packInstalled, packVersion, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StudyLanguageProfileRow &&
          other.languageCode == this.languageCode &&
          other.levelLabel == this.levelLabel &&
          other.packInstalled == this.packInstalled &&
          other.packVersion == this.packVersion &&
          other.updatedAt == this.updatedAt);
}

class StudyLanguageProfilesCompanion
    extends UpdateCompanion<StudyLanguageProfileRow> {
  final Value<String> languageCode;
  final Value<String> levelLabel;
  final Value<bool> packInstalled;
  final Value<String?> packVersion;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const StudyLanguageProfilesCompanion({
    this.languageCode = const Value.absent(),
    this.levelLabel = const Value.absent(),
    this.packInstalled = const Value.absent(),
    this.packVersion = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StudyLanguageProfilesCompanion.insert({
    required String languageCode,
    required String levelLabel,
    this.packInstalled = const Value.absent(),
    this.packVersion = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  })  : languageCode = Value(languageCode),
        levelLabel = Value(levelLabel),
        updatedAt = Value(updatedAt);
  static Insertable<StudyLanguageProfileRow> custom({
    Expression<String>? languageCode,
    Expression<String>? levelLabel,
    Expression<bool>? packInstalled,
    Expression<String>? packVersion,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (languageCode != null) 'language_code': languageCode,
      if (levelLabel != null) 'level_label': levelLabel,
      if (packInstalled != null) 'pack_installed': packInstalled,
      if (packVersion != null) 'pack_version': packVersion,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  StudyLanguageProfilesCompanion copyWith(
      {Value<String>? languageCode,
      Value<String>? levelLabel,
      Value<bool>? packInstalled,
      Value<String?>? packVersion,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return StudyLanguageProfilesCompanion(
      languageCode: languageCode ?? this.languageCode,
      levelLabel: levelLabel ?? this.levelLabel,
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
    if (levelLabel.present) {
      map['level_label'] = Variable<String>(levelLabel.value);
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
    return (StringBuffer('StudyLanguageProfilesCompanion(')
          ..write('languageCode: $languageCode, ')
          ..write('levelLabel: $levelLabel, ')
          ..write('packInstalled: $packInstalled, ')
          ..write('packVersion: $packVersion, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $StudyLibrarySettingsTable extends StudyLibrarySettings
    with TableInfo<$StudyLibrarySettingsTable, StudyLibrarySettingRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StudyLibrarySettingsTable(this.attachedDatabase, [this._alias]);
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
  static const String $name = 'library_settings';
  @override
  VerificationContext validateIntegrity(
      Insertable<StudyLibrarySettingRow> instance,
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
  StudyLibrarySettingRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StudyLibrarySettingRow(
      key: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}key'])!,
      valueJson: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}value_json'])!,
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}updated_at'])!,
    );
  }

  @override
  $StudyLibrarySettingsTable createAlias(String alias) {
    return $StudyLibrarySettingsTable(attachedDatabase, alias);
  }
}

class StudyLibrarySettingRow extends DataClass
    implements Insertable<StudyLibrarySettingRow> {
  final String key;
  final String valueJson;
  final int updatedAt;
  const StudyLibrarySettingRow(
      {required this.key, required this.valueJson, required this.updatedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value_json'] = Variable<String>(valueJson);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  StudyLibrarySettingsCompanion toCompanion(bool nullToAbsent) {
    return StudyLibrarySettingsCompanion(
      key: Value(key),
      valueJson: Value(valueJson),
      updatedAt: Value(updatedAt),
    );
  }

  factory StudyLibrarySettingRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StudyLibrarySettingRow(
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

  StudyLibrarySettingRow copyWith(
          {String? key, String? valueJson, int? updatedAt}) =>
      StudyLibrarySettingRow(
        key: key ?? this.key,
        valueJson: valueJson ?? this.valueJson,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  StudyLibrarySettingRow copyWithCompanion(StudyLibrarySettingsCompanion data) {
    return StudyLibrarySettingRow(
      key: data.key.present ? data.key.value : this.key,
      valueJson: data.valueJson.present ? data.valueJson.value : this.valueJson,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StudyLibrarySettingRow(')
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
      (other is StudyLibrarySettingRow &&
          other.key == this.key &&
          other.valueJson == this.valueJson &&
          other.updatedAt == this.updatedAt);
}

class StudyLibrarySettingsCompanion
    extends UpdateCompanion<StudyLibrarySettingRow> {
  final Value<String> key;
  final Value<String> valueJson;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const StudyLibrarySettingsCompanion({
    this.key = const Value.absent(),
    this.valueJson = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StudyLibrarySettingsCompanion.insert({
    required String key,
    required String valueJson,
    required int updatedAt,
    this.rowid = const Value.absent(),
  })  : key = Value(key),
        valueJson = Value(valueJson),
        updatedAt = Value(updatedAt);
  static Insertable<StudyLibrarySettingRow> custom({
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

  StudyLibrarySettingsCompanion copyWith(
      {Value<String>? key,
      Value<String>? valueJson,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return StudyLibrarySettingsCompanion(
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
    return (StringBuffer('StudyLibrarySettingsCompanion(')
          ..write('key: $key, ')
          ..write('valueJson: $valueJson, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $StudyPersonalFamiliaritiesTable extends StudyPersonalFamiliarities
    with
        TableInfo<$StudyPersonalFamiliaritiesTable,
            StudyPersonalFamiliarityRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StudyPersonalFamiliaritiesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _languageCodeMeta =
      const VerificationMeta('languageCode');
  @override
  late final GeneratedColumn<String> languageCode = GeneratedColumn<String>(
      'language_code', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _lemmaMeta = const VerificationMeta('lemma');
  @override
  late final GeneratedColumn<String> lemma = GeneratedColumn<String>(
      'lemma', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _stateMeta = const VerificationMeta('state');
  @override
  late final GeneratedColumn<String> state = GeneratedColumn<String>(
      'state', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _sourceMeta = const VerificationMeta('source');
  @override
  late final GeneratedColumn<String> source = GeneratedColumn<String>(
      'source', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _updatedAtMeta =
      const VerificationMeta('updatedAt');
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
      'updated_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns =>
      [languageCode, lemma, state, source, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'personal_familiarity';
  @override
  VerificationContext validateIntegrity(
      Insertable<StudyPersonalFamiliarityRow> instance,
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
    if (data.containsKey('lemma')) {
      context.handle(
          _lemmaMeta, lemma.isAcceptableOrUnknown(data['lemma']!, _lemmaMeta));
    } else if (isInserting) {
      context.missing(_lemmaMeta);
    }
    if (data.containsKey('state')) {
      context.handle(
          _stateMeta, state.isAcceptableOrUnknown(data['state']!, _stateMeta));
    } else if (isInserting) {
      context.missing(_stateMeta);
    }
    if (data.containsKey('source')) {
      context.handle(_sourceMeta,
          source.isAcceptableOrUnknown(data['source']!, _sourceMeta));
    } else if (isInserting) {
      context.missing(_sourceMeta);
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
  Set<GeneratedColumn> get $primaryKey => {languageCode, lemma};
  @override
  StudyPersonalFamiliarityRow map(Map<String, dynamic> data,
      {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StudyPersonalFamiliarityRow(
      languageCode: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}language_code'])!,
      lemma: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}lemma'])!,
      state: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}state'])!,
      source: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}source'])!,
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}updated_at'])!,
    );
  }

  @override
  $StudyPersonalFamiliaritiesTable createAlias(String alias) {
    return $StudyPersonalFamiliaritiesTable(attachedDatabase, alias);
  }
}

class StudyPersonalFamiliarityRow extends DataClass
    implements Insertable<StudyPersonalFamiliarityRow> {
  final String languageCode;
  final String lemma;
  final String state;
  final String source;
  final int updatedAt;
  const StudyPersonalFamiliarityRow(
      {required this.languageCode,
      required this.lemma,
      required this.state,
      required this.source,
      required this.updatedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['language_code'] = Variable<String>(languageCode);
    map['lemma'] = Variable<String>(lemma);
    map['state'] = Variable<String>(state);
    map['source'] = Variable<String>(source);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  StudyPersonalFamiliaritiesCompanion toCompanion(bool nullToAbsent) {
    return StudyPersonalFamiliaritiesCompanion(
      languageCode: Value(languageCode),
      lemma: Value(lemma),
      state: Value(state),
      source: Value(source),
      updatedAt: Value(updatedAt),
    );
  }

  factory StudyPersonalFamiliarityRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StudyPersonalFamiliarityRow(
      languageCode: serializer.fromJson<String>(json['languageCode']),
      lemma: serializer.fromJson<String>(json['lemma']),
      state: serializer.fromJson<String>(json['state']),
      source: serializer.fromJson<String>(json['source']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'languageCode': serializer.toJson<String>(languageCode),
      'lemma': serializer.toJson<String>(lemma),
      'state': serializer.toJson<String>(state),
      'source': serializer.toJson<String>(source),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  StudyPersonalFamiliarityRow copyWith(
          {String? languageCode,
          String? lemma,
          String? state,
          String? source,
          int? updatedAt}) =>
      StudyPersonalFamiliarityRow(
        languageCode: languageCode ?? this.languageCode,
        lemma: lemma ?? this.lemma,
        state: state ?? this.state,
        source: source ?? this.source,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  StudyPersonalFamiliarityRow copyWithCompanion(
      StudyPersonalFamiliaritiesCompanion data) {
    return StudyPersonalFamiliarityRow(
      languageCode: data.languageCode.present
          ? data.languageCode.value
          : this.languageCode,
      lemma: data.lemma.present ? data.lemma.value : this.lemma,
      state: data.state.present ? data.state.value : this.state,
      source: data.source.present ? data.source.value : this.source,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StudyPersonalFamiliarityRow(')
          ..write('languageCode: $languageCode, ')
          ..write('lemma: $lemma, ')
          ..write('state: $state, ')
          ..write('source: $source, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(languageCode, lemma, state, source, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StudyPersonalFamiliarityRow &&
          other.languageCode == this.languageCode &&
          other.lemma == this.lemma &&
          other.state == this.state &&
          other.source == this.source &&
          other.updatedAt == this.updatedAt);
}

class StudyPersonalFamiliaritiesCompanion
    extends UpdateCompanion<StudyPersonalFamiliarityRow> {
  final Value<String> languageCode;
  final Value<String> lemma;
  final Value<String> state;
  final Value<String> source;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const StudyPersonalFamiliaritiesCompanion({
    this.languageCode = const Value.absent(),
    this.lemma = const Value.absent(),
    this.state = const Value.absent(),
    this.source = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StudyPersonalFamiliaritiesCompanion.insert({
    required String languageCode,
    required String lemma,
    required String state,
    required String source,
    required int updatedAt,
    this.rowid = const Value.absent(),
  })  : languageCode = Value(languageCode),
        lemma = Value(lemma),
        state = Value(state),
        source = Value(source),
        updatedAt = Value(updatedAt);
  static Insertable<StudyPersonalFamiliarityRow> custom({
    Expression<String>? languageCode,
    Expression<String>? lemma,
    Expression<String>? state,
    Expression<String>? source,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (languageCode != null) 'language_code': languageCode,
      if (lemma != null) 'lemma': lemma,
      if (state != null) 'state': state,
      if (source != null) 'source': source,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  StudyPersonalFamiliaritiesCompanion copyWith(
      {Value<String>? languageCode,
      Value<String>? lemma,
      Value<String>? state,
      Value<String>? source,
      Value<int>? updatedAt,
      Value<int>? rowid}) {
    return StudyPersonalFamiliaritiesCompanion(
      languageCode: languageCode ?? this.languageCode,
      lemma: lemma ?? this.lemma,
      state: state ?? this.state,
      source: source ?? this.source,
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
    if (lemma.present) {
      map['lemma'] = Variable<String>(lemma.value);
    }
    if (state.present) {
      map['state'] = Variable<String>(state.value);
    }
    if (source.present) {
      map['source'] = Variable<String>(source.value);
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
    return (StringBuffer('StudyPersonalFamiliaritiesCompanion(')
          ..write('languageCode: $languageCode, ')
          ..write('lemma: $lemma, ')
          ..write('state: $state, ')
          ..write('source: $source, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $StudyCueGlossCacheTable extends StudyCueGlossCache
    with TableInfo<$StudyCueGlossCacheTable, StudyCueGlossCacheRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StudyCueGlossCacheTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _revisionKeyMeta =
      const VerificationMeta('revisionKey');
  @override
  late final GeneratedColumn<String> revisionKey = GeneratedColumn<String>(
      'revision_key', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _cueIdMeta = const VerificationMeta('cueId');
  @override
  late final GeneratedColumn<String> cueId = GeneratedColumn<String>(
      'cue_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _studyLanguageMeta =
      const VerificationMeta('studyLanguage');
  @override
  late final GeneratedColumn<String> studyLanguage = GeneratedColumn<String>(
      'study_language', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _mediaIdMeta =
      const VerificationMeta('mediaId');
  @override
  late final GeneratedColumn<String> mediaId = GeneratedColumn<String>(
      'media_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _primaryTrackBindingIdMeta =
      const VerificationMeta('primaryTrackBindingId');
  @override
  late final GeneratedColumn<String> primaryTrackBindingId =
      GeneratedColumn<String>('primary_track_binding_id', aliasedName, false,
          type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _effectiveSubtitleDigestMeta =
      const VerificationMeta('effectiveSubtitleDigest');
  @override
  late final GeneratedColumn<String> effectiveSubtitleDigest =
      GeneratedColumn<String>('effective_subtitle_digest', aliasedName, false,
          type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _glossLanguageMeta =
      const VerificationMeta('glossLanguage');
  @override
  late final GeneratedColumn<String> glossLanguage = GeneratedColumn<String>(
      'gloss_language', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _activeResourcePackVersionMeta =
      const VerificationMeta('activeResourcePackVersion');
  @override
  late final GeneratedColumn<String> activeResourcePackVersion =
      GeneratedColumn<String>('active_resource_pack_version', aliasedName, true,
          type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _snapshotJsonMeta =
      const VerificationMeta('snapshotJson');
  @override
  late final GeneratedColumn<String> snapshotJson = GeneratedColumn<String>(
      'snapshot_json', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _computedAtMeta =
      const VerificationMeta('computedAt');
  @override
  late final GeneratedColumn<int> computedAt = GeneratedColumn<int>(
      'computed_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [
        revisionKey,
        cueId,
        studyLanguage,
        mediaId,
        primaryTrackBindingId,
        effectiveSubtitleDigest,
        glossLanguage,
        activeResourcePackVersion,
        snapshotJson,
        computedAt
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'cue_gloss_cache';
  @override
  VerificationContext validateIntegrity(
      Insertable<StudyCueGlossCacheRow> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('revision_key')) {
      context.handle(
          _revisionKeyMeta,
          revisionKey.isAcceptableOrUnknown(
              data['revision_key']!, _revisionKeyMeta));
    } else if (isInserting) {
      context.missing(_revisionKeyMeta);
    }
    if (data.containsKey('cue_id')) {
      context.handle(
          _cueIdMeta, cueId.isAcceptableOrUnknown(data['cue_id']!, _cueIdMeta));
    } else if (isInserting) {
      context.missing(_cueIdMeta);
    }
    if (data.containsKey('study_language')) {
      context.handle(
          _studyLanguageMeta,
          studyLanguage.isAcceptableOrUnknown(
              data['study_language']!, _studyLanguageMeta));
    } else if (isInserting) {
      context.missing(_studyLanguageMeta);
    }
    if (data.containsKey('media_id')) {
      context.handle(_mediaIdMeta,
          mediaId.isAcceptableOrUnknown(data['media_id']!, _mediaIdMeta));
    } else if (isInserting) {
      context.missing(_mediaIdMeta);
    }
    if (data.containsKey('primary_track_binding_id')) {
      context.handle(
          _primaryTrackBindingIdMeta,
          primaryTrackBindingId.isAcceptableOrUnknown(
              data['primary_track_binding_id']!, _primaryTrackBindingIdMeta));
    } else if (isInserting) {
      context.missing(_primaryTrackBindingIdMeta);
    }
    if (data.containsKey('effective_subtitle_digest')) {
      context.handle(
          _effectiveSubtitleDigestMeta,
          effectiveSubtitleDigest.isAcceptableOrUnknown(
              data['effective_subtitle_digest']!,
              _effectiveSubtitleDigestMeta));
    } else if (isInserting) {
      context.missing(_effectiveSubtitleDigestMeta);
    }
    if (data.containsKey('gloss_language')) {
      context.handle(
          _glossLanguageMeta,
          glossLanguage.isAcceptableOrUnknown(
              data['gloss_language']!, _glossLanguageMeta));
    } else if (isInserting) {
      context.missing(_glossLanguageMeta);
    }
    if (data.containsKey('active_resource_pack_version')) {
      context.handle(
          _activeResourcePackVersionMeta,
          activeResourcePackVersion.isAcceptableOrUnknown(
              data['active_resource_pack_version']!,
              _activeResourcePackVersionMeta));
    }
    if (data.containsKey('snapshot_json')) {
      context.handle(
          _snapshotJsonMeta,
          snapshotJson.isAcceptableOrUnknown(
              data['snapshot_json']!, _snapshotJsonMeta));
    } else if (isInserting) {
      context.missing(_snapshotJsonMeta);
    }
    if (data.containsKey('computed_at')) {
      context.handle(
          _computedAtMeta,
          computedAt.isAcceptableOrUnknown(
              data['computed_at']!, _computedAtMeta));
    } else if (isInserting) {
      context.missing(_computedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {revisionKey, cueId};
  @override
  StudyCueGlossCacheRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StudyCueGlossCacheRow(
      revisionKey: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}revision_key'])!,
      cueId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}cue_id'])!,
      studyLanguage: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}study_language'])!,
      mediaId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}media_id'])!,
      primaryTrackBindingId: attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}primary_track_binding_id'])!,
      effectiveSubtitleDigest: attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}effective_subtitle_digest'])!,
      glossLanguage: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}gloss_language'])!,
      activeResourcePackVersion: attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}active_resource_pack_version']),
      snapshotJson: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}snapshot_json'])!,
      computedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}computed_at'])!,
    );
  }

  @override
  $StudyCueGlossCacheTable createAlias(String alias) {
    return $StudyCueGlossCacheTable(attachedDatabase, alias);
  }
}

class StudyCueGlossCacheRow extends DataClass
    implements Insertable<StudyCueGlossCacheRow> {
  final String revisionKey;
  final String cueId;
  final String studyLanguage;
  final String mediaId;
  final String primaryTrackBindingId;
  final String effectiveSubtitleDigest;
  final String glossLanguage;
  final String? activeResourcePackVersion;
  final String snapshotJson;
  final int computedAt;
  const StudyCueGlossCacheRow(
      {required this.revisionKey,
      required this.cueId,
      required this.studyLanguage,
      required this.mediaId,
      required this.primaryTrackBindingId,
      required this.effectiveSubtitleDigest,
      required this.glossLanguage,
      this.activeResourcePackVersion,
      required this.snapshotJson,
      required this.computedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['revision_key'] = Variable<String>(revisionKey);
    map['cue_id'] = Variable<String>(cueId);
    map['study_language'] = Variable<String>(studyLanguage);
    map['media_id'] = Variable<String>(mediaId);
    map['primary_track_binding_id'] = Variable<String>(primaryTrackBindingId);
    map['effective_subtitle_digest'] =
        Variable<String>(effectiveSubtitleDigest);
    map['gloss_language'] = Variable<String>(glossLanguage);
    if (!nullToAbsent || activeResourcePackVersion != null) {
      map['active_resource_pack_version'] =
          Variable<String>(activeResourcePackVersion);
    }
    map['snapshot_json'] = Variable<String>(snapshotJson);
    map['computed_at'] = Variable<int>(computedAt);
    return map;
  }

  StudyCueGlossCacheCompanion toCompanion(bool nullToAbsent) {
    return StudyCueGlossCacheCompanion(
      revisionKey: Value(revisionKey),
      cueId: Value(cueId),
      studyLanguage: Value(studyLanguage),
      mediaId: Value(mediaId),
      primaryTrackBindingId: Value(primaryTrackBindingId),
      effectiveSubtitleDigest: Value(effectiveSubtitleDigest),
      glossLanguage: Value(glossLanguage),
      activeResourcePackVersion:
          activeResourcePackVersion == null && nullToAbsent
              ? const Value.absent()
              : Value(activeResourcePackVersion),
      snapshotJson: Value(snapshotJson),
      computedAt: Value(computedAt),
    );
  }

  factory StudyCueGlossCacheRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StudyCueGlossCacheRow(
      revisionKey: serializer.fromJson<String>(json['revisionKey']),
      cueId: serializer.fromJson<String>(json['cueId']),
      studyLanguage: serializer.fromJson<String>(json['studyLanguage']),
      mediaId: serializer.fromJson<String>(json['mediaId']),
      primaryTrackBindingId:
          serializer.fromJson<String>(json['primaryTrackBindingId']),
      effectiveSubtitleDigest:
          serializer.fromJson<String>(json['effectiveSubtitleDigest']),
      glossLanguage: serializer.fromJson<String>(json['glossLanguage']),
      activeResourcePackVersion:
          serializer.fromJson<String?>(json['activeResourcePackVersion']),
      snapshotJson: serializer.fromJson<String>(json['snapshotJson']),
      computedAt: serializer.fromJson<int>(json['computedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'revisionKey': serializer.toJson<String>(revisionKey),
      'cueId': serializer.toJson<String>(cueId),
      'studyLanguage': serializer.toJson<String>(studyLanguage),
      'mediaId': serializer.toJson<String>(mediaId),
      'primaryTrackBindingId': serializer.toJson<String>(primaryTrackBindingId),
      'effectiveSubtitleDigest':
          serializer.toJson<String>(effectiveSubtitleDigest),
      'glossLanguage': serializer.toJson<String>(glossLanguage),
      'activeResourcePackVersion':
          serializer.toJson<String?>(activeResourcePackVersion),
      'snapshotJson': serializer.toJson<String>(snapshotJson),
      'computedAt': serializer.toJson<int>(computedAt),
    };
  }

  StudyCueGlossCacheRow copyWith(
          {String? revisionKey,
          String? cueId,
          String? studyLanguage,
          String? mediaId,
          String? primaryTrackBindingId,
          String? effectiveSubtitleDigest,
          String? glossLanguage,
          Value<String?> activeResourcePackVersion = const Value.absent(),
          String? snapshotJson,
          int? computedAt}) =>
      StudyCueGlossCacheRow(
        revisionKey: revisionKey ?? this.revisionKey,
        cueId: cueId ?? this.cueId,
        studyLanguage: studyLanguage ?? this.studyLanguage,
        mediaId: mediaId ?? this.mediaId,
        primaryTrackBindingId:
            primaryTrackBindingId ?? this.primaryTrackBindingId,
        effectiveSubtitleDigest:
            effectiveSubtitleDigest ?? this.effectiveSubtitleDigest,
        glossLanguage: glossLanguage ?? this.glossLanguage,
        activeResourcePackVersion: activeResourcePackVersion.present
            ? activeResourcePackVersion.value
            : this.activeResourcePackVersion,
        snapshotJson: snapshotJson ?? this.snapshotJson,
        computedAt: computedAt ?? this.computedAt,
      );
  StudyCueGlossCacheRow copyWithCompanion(StudyCueGlossCacheCompanion data) {
    return StudyCueGlossCacheRow(
      revisionKey:
          data.revisionKey.present ? data.revisionKey.value : this.revisionKey,
      cueId: data.cueId.present ? data.cueId.value : this.cueId,
      studyLanguage: data.studyLanguage.present
          ? data.studyLanguage.value
          : this.studyLanguage,
      mediaId: data.mediaId.present ? data.mediaId.value : this.mediaId,
      primaryTrackBindingId: data.primaryTrackBindingId.present
          ? data.primaryTrackBindingId.value
          : this.primaryTrackBindingId,
      effectiveSubtitleDigest: data.effectiveSubtitleDigest.present
          ? data.effectiveSubtitleDigest.value
          : this.effectiveSubtitleDigest,
      glossLanguage: data.glossLanguage.present
          ? data.glossLanguage.value
          : this.glossLanguage,
      activeResourcePackVersion: data.activeResourcePackVersion.present
          ? data.activeResourcePackVersion.value
          : this.activeResourcePackVersion,
      snapshotJson: data.snapshotJson.present
          ? data.snapshotJson.value
          : this.snapshotJson,
      computedAt:
          data.computedAt.present ? data.computedAt.value : this.computedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StudyCueGlossCacheRow(')
          ..write('revisionKey: $revisionKey, ')
          ..write('cueId: $cueId, ')
          ..write('studyLanguage: $studyLanguage, ')
          ..write('mediaId: $mediaId, ')
          ..write('primaryTrackBindingId: $primaryTrackBindingId, ')
          ..write('effectiveSubtitleDigest: $effectiveSubtitleDigest, ')
          ..write('glossLanguage: $glossLanguage, ')
          ..write('activeResourcePackVersion: $activeResourcePackVersion, ')
          ..write('snapshotJson: $snapshotJson, ')
          ..write('computedAt: $computedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      revisionKey,
      cueId,
      studyLanguage,
      mediaId,
      primaryTrackBindingId,
      effectiveSubtitleDigest,
      glossLanguage,
      activeResourcePackVersion,
      snapshotJson,
      computedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StudyCueGlossCacheRow &&
          other.revisionKey == this.revisionKey &&
          other.cueId == this.cueId &&
          other.studyLanguage == this.studyLanguage &&
          other.mediaId == this.mediaId &&
          other.primaryTrackBindingId == this.primaryTrackBindingId &&
          other.effectiveSubtitleDigest == this.effectiveSubtitleDigest &&
          other.glossLanguage == this.glossLanguage &&
          other.activeResourcePackVersion == this.activeResourcePackVersion &&
          other.snapshotJson == this.snapshotJson &&
          other.computedAt == this.computedAt);
}

class StudyCueGlossCacheCompanion
    extends UpdateCompanion<StudyCueGlossCacheRow> {
  final Value<String> revisionKey;
  final Value<String> cueId;
  final Value<String> studyLanguage;
  final Value<String> mediaId;
  final Value<String> primaryTrackBindingId;
  final Value<String> effectiveSubtitleDigest;
  final Value<String> glossLanguage;
  final Value<String?> activeResourcePackVersion;
  final Value<String> snapshotJson;
  final Value<int> computedAt;
  final Value<int> rowid;
  const StudyCueGlossCacheCompanion({
    this.revisionKey = const Value.absent(),
    this.cueId = const Value.absent(),
    this.studyLanguage = const Value.absent(),
    this.mediaId = const Value.absent(),
    this.primaryTrackBindingId = const Value.absent(),
    this.effectiveSubtitleDigest = const Value.absent(),
    this.glossLanguage = const Value.absent(),
    this.activeResourcePackVersion = const Value.absent(),
    this.snapshotJson = const Value.absent(),
    this.computedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StudyCueGlossCacheCompanion.insert({
    required String revisionKey,
    required String cueId,
    required String studyLanguage,
    required String mediaId,
    required String primaryTrackBindingId,
    required String effectiveSubtitleDigest,
    required String glossLanguage,
    this.activeResourcePackVersion = const Value.absent(),
    required String snapshotJson,
    required int computedAt,
    this.rowid = const Value.absent(),
  })  : revisionKey = Value(revisionKey),
        cueId = Value(cueId),
        studyLanguage = Value(studyLanguage),
        mediaId = Value(mediaId),
        primaryTrackBindingId = Value(primaryTrackBindingId),
        effectiveSubtitleDigest = Value(effectiveSubtitleDigest),
        glossLanguage = Value(glossLanguage),
        snapshotJson = Value(snapshotJson),
        computedAt = Value(computedAt);
  static Insertable<StudyCueGlossCacheRow> custom({
    Expression<String>? revisionKey,
    Expression<String>? cueId,
    Expression<String>? studyLanguage,
    Expression<String>? mediaId,
    Expression<String>? primaryTrackBindingId,
    Expression<String>? effectiveSubtitleDigest,
    Expression<String>? glossLanguage,
    Expression<String>? activeResourcePackVersion,
    Expression<String>? snapshotJson,
    Expression<int>? computedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (revisionKey != null) 'revision_key': revisionKey,
      if (cueId != null) 'cue_id': cueId,
      if (studyLanguage != null) 'study_language': studyLanguage,
      if (mediaId != null) 'media_id': mediaId,
      if (primaryTrackBindingId != null)
        'primary_track_binding_id': primaryTrackBindingId,
      if (effectiveSubtitleDigest != null)
        'effective_subtitle_digest': effectiveSubtitleDigest,
      if (glossLanguage != null) 'gloss_language': glossLanguage,
      if (activeResourcePackVersion != null)
        'active_resource_pack_version': activeResourcePackVersion,
      if (snapshotJson != null) 'snapshot_json': snapshotJson,
      if (computedAt != null) 'computed_at': computedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  StudyCueGlossCacheCompanion copyWith(
      {Value<String>? revisionKey,
      Value<String>? cueId,
      Value<String>? studyLanguage,
      Value<String>? mediaId,
      Value<String>? primaryTrackBindingId,
      Value<String>? effectiveSubtitleDigest,
      Value<String>? glossLanguage,
      Value<String?>? activeResourcePackVersion,
      Value<String>? snapshotJson,
      Value<int>? computedAt,
      Value<int>? rowid}) {
    return StudyCueGlossCacheCompanion(
      revisionKey: revisionKey ?? this.revisionKey,
      cueId: cueId ?? this.cueId,
      studyLanguage: studyLanguage ?? this.studyLanguage,
      mediaId: mediaId ?? this.mediaId,
      primaryTrackBindingId:
          primaryTrackBindingId ?? this.primaryTrackBindingId,
      effectiveSubtitleDigest:
          effectiveSubtitleDigest ?? this.effectiveSubtitleDigest,
      glossLanguage: glossLanguage ?? this.glossLanguage,
      activeResourcePackVersion:
          activeResourcePackVersion ?? this.activeResourcePackVersion,
      snapshotJson: snapshotJson ?? this.snapshotJson,
      computedAt: computedAt ?? this.computedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (revisionKey.present) {
      map['revision_key'] = Variable<String>(revisionKey.value);
    }
    if (cueId.present) {
      map['cue_id'] = Variable<String>(cueId.value);
    }
    if (studyLanguage.present) {
      map['study_language'] = Variable<String>(studyLanguage.value);
    }
    if (mediaId.present) {
      map['media_id'] = Variable<String>(mediaId.value);
    }
    if (primaryTrackBindingId.present) {
      map['primary_track_binding_id'] =
          Variable<String>(primaryTrackBindingId.value);
    }
    if (effectiveSubtitleDigest.present) {
      map['effective_subtitle_digest'] =
          Variable<String>(effectiveSubtitleDigest.value);
    }
    if (glossLanguage.present) {
      map['gloss_language'] = Variable<String>(glossLanguage.value);
    }
    if (activeResourcePackVersion.present) {
      map['active_resource_pack_version'] =
          Variable<String>(activeResourcePackVersion.value);
    }
    if (snapshotJson.present) {
      map['snapshot_json'] = Variable<String>(snapshotJson.value);
    }
    if (computedAt.present) {
      map['computed_at'] = Variable<int>(computedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('StudyCueGlossCacheCompanion(')
          ..write('revisionKey: $revisionKey, ')
          ..write('cueId: $cueId, ')
          ..write('studyLanguage: $studyLanguage, ')
          ..write('mediaId: $mediaId, ')
          ..write('primaryTrackBindingId: $primaryTrackBindingId, ')
          ..write('effectiveSubtitleDigest: $effectiveSubtitleDigest, ')
          ..write('glossLanguage: $glossLanguage, ')
          ..write('activeResourcePackVersion: $activeResourcePackVersion, ')
          ..write('snapshotJson: $snapshotJson, ')
          ..write('computedAt: $computedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $StudySyncOpsTable extends StudySyncOps
    with TableInfo<$StudySyncOpsTable, StudySyncOpRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StudySyncOpsTable(this.attachedDatabase, [this._alias]);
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
  VerificationContext validateIntegrity(Insertable<StudySyncOpRow> instance,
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
  StudySyncOpRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StudySyncOpRow(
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
  $StudySyncOpsTable createAlias(String alias) {
    return $StudySyncOpsTable(attachedDatabase, alias);
  }
}

class StudySyncOpRow extends DataClass implements Insertable<StudySyncOpRow> {
  final int localSeq;
  final String opId;
  final String deviceId;
  final String entityType;
  final String entityId;
  final String opType;
  final String payloadJson;
  final int pushedCursor;
  final int createdAt;
  const StudySyncOpRow(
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

  StudySyncOpsCompanion toCompanion(bool nullToAbsent) {
    return StudySyncOpsCompanion(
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

  factory StudySyncOpRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StudySyncOpRow(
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

  StudySyncOpRow copyWith(
          {int? localSeq,
          String? opId,
          String? deviceId,
          String? entityType,
          String? entityId,
          String? opType,
          String? payloadJson,
          int? pushedCursor,
          int? createdAt}) =>
      StudySyncOpRow(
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
  StudySyncOpRow copyWithCompanion(StudySyncOpsCompanion data) {
    return StudySyncOpRow(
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
    return (StringBuffer('StudySyncOpRow(')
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
      (other is StudySyncOpRow &&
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

class StudySyncOpsCompanion extends UpdateCompanion<StudySyncOpRow> {
  final Value<int> localSeq;
  final Value<String> opId;
  final Value<String> deviceId;
  final Value<String> entityType;
  final Value<String> entityId;
  final Value<String> opType;
  final Value<String> payloadJson;
  final Value<int> pushedCursor;
  final Value<int> createdAt;
  const StudySyncOpsCompanion({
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
  StudySyncOpsCompanion.insert({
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
  static Insertable<StudySyncOpRow> custom({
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

  StudySyncOpsCompanion copyWith(
      {Value<int>? localSeq,
      Value<String>? opId,
      Value<String>? deviceId,
      Value<String>? entityType,
      Value<String>? entityId,
      Value<String>? opType,
      Value<String>? payloadJson,
      Value<int>? pushedCursor,
      Value<int>? createdAt}) {
    return StudySyncOpsCompanion(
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
    return (StringBuffer('StudySyncOpsCompanion(')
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

abstract class _$StudyLibraryDatabase extends GeneratedDatabase {
  _$StudyLibraryDatabase(QueryExecutor e) : super(e);
  $StudyLibraryDatabaseManager get managers =>
      $StudyLibraryDatabaseManager(this);
  late final $StudyMediaContainersTable studyMediaContainers =
      $StudyMediaContainersTable(this);
  late final $StudyMediaItemsTable studyMediaItems =
      $StudyMediaItemsTable(this);
  late final $StudyMediaAudioTrackSettingsTable studyMediaAudioTrackSettings =
      $StudyMediaAudioTrackSettingsTable(this);
  late final $StudyCustomGroupsTable studyCustomGroups =
      $StudyCustomGroupsTable(this);
  late final $StudyCustomGroupMembersTable studyCustomGroupMembers =
      $StudyCustomGroupMembersTable(this);
  late final $StudySubtitleBindingsTable studySubtitleBindings =
      $StudySubtitleBindingsTable(this);
  late final $StudySubtitlePayloadsTable studySubtitlePayloads =
      $StudySubtitlePayloadsTable(this);
  late final $StudySubtitlePatchesTable studySubtitlePatches =
      $StudySubtitlePatchesTable(this);
  late final $StudyAssetBlobsTable studyAssetBlobs =
      $StudyAssetBlobsTable(this);
  late final $StudyAssetBlobRefsTable studyAssetBlobRefs =
      $StudyAssetBlobRefsTable(this);
  late final $StudyClipsTable studyClips = $StudyClipsTable(this);
  late final $StudyFlashcardsTable studyFlashcards =
      $StudyFlashcardsTable(this);
  late final $StudyDictationItemsTable studyDictationItems =
      $StudyDictationItemsTable(this);
  late final $StudyReviewLogsTable studyReviewLogs =
      $StudyReviewLogsTable(this);
  late final $StudyLanguageProfilesTable studyLanguageProfiles =
      $StudyLanguageProfilesTable(this);
  late final $StudyLibrarySettingsTable studyLibrarySettings =
      $StudyLibrarySettingsTable(this);
  late final $StudyPersonalFamiliaritiesTable studyPersonalFamiliarities =
      $StudyPersonalFamiliaritiesTable(this);
  late final $StudyCueGlossCacheTable studyCueGlossCache =
      $StudyCueGlossCacheTable(this);
  late final $StudySyncOpsTable studySyncOps = $StudySyncOpsTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
        studyMediaContainers,
        studyMediaItems,
        studyMediaAudioTrackSettings,
        studyCustomGroups,
        studyCustomGroupMembers,
        studySubtitleBindings,
        studySubtitlePayloads,
        studySubtitlePatches,
        studyAssetBlobs,
        studyAssetBlobRefs,
        studyClips,
        studyFlashcards,
        studyDictationItems,
        studyReviewLogs,
        studyLanguageProfiles,
        studyLibrarySettings,
        studyPersonalFamiliarities,
        studyCueGlossCache,
        studySyncOps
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
            on: TableUpdateQuery.onTableName('media_items',
                limitUpdateKind: UpdateKind.delete),
            result: [
              TableUpdate('media_audio_track_settings',
                  kind: UpdateKind.delete),
            ],
          ),
          WritePropagation(
            on: TableUpdateQuery.onTableName('custom_groups',
                limitUpdateKind: UpdateKind.delete),
            result: [
              TableUpdate('custom_group_members', kind: UpdateKind.delete),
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
            on: TableUpdateQuery.onTableName('dictation_items',
                limitUpdateKind: UpdateKind.delete),
            result: [
              TableUpdate('review_logs', kind: UpdateKind.delete),
            ],
          ),
        ],
      );
}

typedef $$StudyMediaContainersTableCreateCompanionBuilder
    = StudyMediaContainersCompanion Function({
  required String id,
  required String kind,
  required String title,
  Value<String?> coverBlobHash,
  Value<String?> rssConnId,
  required int createdAt,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$StudyMediaContainersTableUpdateCompanionBuilder
    = StudyMediaContainersCompanion Function({
  Value<String> id,
  Value<String> kind,
  Value<String> title,
  Value<String?> coverBlobHash,
  Value<String?> rssConnId,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int> rowid,
});

final class $$StudyMediaContainersTableReferences extends BaseReferences<
    _$StudyLibraryDatabase,
    $StudyMediaContainersTable,
    StudyMediaContainerRow> {
  $$StudyMediaContainersTableReferences(
      super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$StudyMediaItemsTable, List<StudyMediaItemRow>>
      _studyMediaItemsRefsTable(_$StudyLibraryDatabase db) =>
          MultiTypedResultKey.fromTable(db.studyMediaItems,
              aliasName: 'media_containers__id__media_items__container_id');

  $$StudyMediaItemsTableProcessedTableManager get studyMediaItemsRefs {
    final manager = $$StudyMediaItemsTableTableManager(
            $_db, $_db.studyMediaItems)
        .filter((f) => f.containerId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache =
        $_typedResult.readTableOrNull(_studyMediaItemsRefsTable($_db));
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: cache));
  }
}

class $$StudyMediaContainersTableFilterComposer
    extends Composer<_$StudyLibraryDatabase, $StudyMediaContainersTable> {
  $$StudyMediaContainersTableFilterComposer({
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

  Expression<bool> studyMediaItemsRefs(
      Expression<bool> Function($$StudyMediaItemsTableFilterComposer f) f) {
    final $$StudyMediaItemsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.id,
        referencedTable: $db.studyMediaItems,
        getReferencedColumn: (t) => t.containerId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyMediaItemsTableFilterComposer(
              $db: $db,
              $table: $db.studyMediaItems,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$StudyMediaContainersTableOrderingComposer
    extends Composer<_$StudyLibraryDatabase, $StudyMediaContainersTable> {
  $$StudyMediaContainersTableOrderingComposer({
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

class $$StudyMediaContainersTableAnnotationComposer
    extends Composer<_$StudyLibraryDatabase, $StudyMediaContainersTable> {
  $$StudyMediaContainersTableAnnotationComposer({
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

  Expression<T> studyMediaItemsRefs<T extends Object>(
      Expression<T> Function($$StudyMediaItemsTableAnnotationComposer a) f) {
    final $$StudyMediaItemsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.id,
        referencedTable: $db.studyMediaItems,
        getReferencedColumn: (t) => t.containerId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyMediaItemsTableAnnotationComposer(
              $db: $db,
              $table: $db.studyMediaItems,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$StudyMediaContainersTableTableManager extends RootTableManager<
    _$StudyLibraryDatabase,
    $StudyMediaContainersTable,
    StudyMediaContainerRow,
    $$StudyMediaContainersTableFilterComposer,
    $$StudyMediaContainersTableOrderingComposer,
    $$StudyMediaContainersTableAnnotationComposer,
    $$StudyMediaContainersTableCreateCompanionBuilder,
    $$StudyMediaContainersTableUpdateCompanionBuilder,
    (StudyMediaContainerRow, $$StudyMediaContainersTableReferences),
    StudyMediaContainerRow,
    PrefetchHooks Function({bool studyMediaItemsRefs})> {
  $$StudyMediaContainersTableTableManager(
      _$StudyLibraryDatabase db, $StudyMediaContainersTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StudyMediaContainersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StudyMediaContainersTableOrderingComposer(
                  $db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StudyMediaContainersTableAnnotationComposer(
                  $db: db, $table: table),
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
              StudyMediaContainersCompanion(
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
              StudyMediaContainersCompanion.insert(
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
                    e.readTable<$StudyMediaContainersTable,
                        StudyMediaContainerRow>(table),
                    $$StudyMediaContainersTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: ({studyMediaItemsRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [
                if (studyMediaItemsRefs) db.studyMediaItems
              ],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (studyMediaItemsRefs)
                    await $_getPrefetchedDataByColumns<
                            StudyMediaContainerRow,
                            $StudyMediaContainersTable,
                            StudyMediaItemRow,
                            $StudyMediaItemsTable>(
                        currentTable: table,
                        referencedTable: $$StudyMediaContainersTableReferences
                            ._studyMediaItemsRefsTable(db),
                        managerFromTypedResult: (p0) =>
                            $$StudyMediaContainersTableReferences(db, table, p0)
                                .studyMediaItemsRefs,
                        currentColumn: 'id',
                        referencedColumn: 'container_id',
                        typedResults: items)
                ];
              },
            );
          },
        ));
}

typedef $$StudyMediaContainersTableProcessedTableManager
    = ProcessedTableManager<
        _$StudyLibraryDatabase,
        $StudyMediaContainersTable,
        StudyMediaContainerRow,
        $$StudyMediaContainersTableFilterComposer,
        $$StudyMediaContainersTableOrderingComposer,
        $$StudyMediaContainersTableAnnotationComposer,
        $$StudyMediaContainersTableCreateCompanionBuilder,
        $$StudyMediaContainersTableUpdateCompanionBuilder,
        (StudyMediaContainerRow, $$StudyMediaContainersTableReferences),
        StudyMediaContainerRow,
        PrefetchHooks Function({bool studyMediaItemsRefs})>;
typedef $$StudyMediaItemsTableCreateCompanionBuilder = StudyMediaItemsCompanion
    Function({
  required String id,
  required String mediaType,
  required String title,
  Value<String?> containerId,
  Value<int> episodeOrder,
  required String sourceScheme,
  required String sourceUri,
  Value<String?> sourceConnId,
  Value<String?> bookmarkRef,
  Value<String?> hostDeviceId,
  Value<String?> contentFingerprint,
  Value<int> durationMs,
  Value<int> lastPositionMs,
  Value<String?> coverBlobHash,
  Value<String?> selectedAudioTrackId,
  Value<int> skipIntroMs,
  Value<int> skipOutroMs,
  required int createdAt,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$StudyMediaItemsTableUpdateCompanionBuilder = StudyMediaItemsCompanion
    Function({
  Value<String> id,
  Value<String> mediaType,
  Value<String> title,
  Value<String?> containerId,
  Value<int> episodeOrder,
  Value<String> sourceScheme,
  Value<String> sourceUri,
  Value<String?> sourceConnId,
  Value<String?> bookmarkRef,
  Value<String?> hostDeviceId,
  Value<String?> contentFingerprint,
  Value<int> durationMs,
  Value<int> lastPositionMs,
  Value<String?> coverBlobHash,
  Value<String?> selectedAudioTrackId,
  Value<int> skipIntroMs,
  Value<int> skipOutroMs,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int> rowid,
});

final class $$StudyMediaItemsTableReferences extends BaseReferences<
    _$StudyLibraryDatabase, $StudyMediaItemsTable, StudyMediaItemRow> {
  $$StudyMediaItemsTableReferences(
      super.$_db, super.$_table, super.$_typedResult);

  static $StudyMediaContainersTable _containerIdTable(
          _$StudyLibraryDatabase db) =>
      db.studyMediaContainers
          .createAlias('media_items__container_id__media_containers__id');

  $$StudyMediaContainersTableProcessedTableManager? get containerId {
    final $_column = $_itemColumn<String>('container_id');
    if ($_column == null) return null;
    final manager =
        $$StudyMediaContainersTableTableManager($_db, $_db.studyMediaContainers)
            .filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_containerIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: [item]));
  }

  static MultiTypedResultKey<$StudyMediaAudioTrackSettingsTable,
          List<StudyMediaAudioTrackSettingRow>>
      _studyMediaAudioTrackSettingsRefsTable(_$StudyLibraryDatabase db) =>
          MultiTypedResultKey.fromTable(db.studyMediaAudioTrackSettings,
              aliasName:
                  'media_items__id__media_audio_track_settings__media_id');

  $$StudyMediaAudioTrackSettingsTableProcessedTableManager
      get studyMediaAudioTrackSettingsRefs {
    final manager = $$StudyMediaAudioTrackSettingsTableTableManager(
            $_db, $_db.studyMediaAudioTrackSettings)
        .filter((f) => f.mediaId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult
        .readTableOrNull(_studyMediaAudioTrackSettingsRefsTable($_db));
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: cache));
  }

  static MultiTypedResultKey<$StudySubtitleBindingsTable,
      List<StudySubtitleBindingRow>> _studySubtitleBindingsRefsTable(
          _$StudyLibraryDatabase db) =>
      MultiTypedResultKey.fromTable(db.studySubtitleBindings,
          aliasName: 'media_items__id__subtitle_bindings__media_id');

  $$StudySubtitleBindingsTableProcessedTableManager
      get studySubtitleBindingsRefs {
    final manager = $$StudySubtitleBindingsTableTableManager(
            $_db, $_db.studySubtitleBindings)
        .filter((f) => f.mediaId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache =
        $_typedResult.readTableOrNull(_studySubtitleBindingsRefsTable($_db));
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: cache));
  }
}

class $$StudyMediaItemsTableFilterComposer
    extends Composer<_$StudyLibraryDatabase, $StudyMediaItemsTable> {
  $$StudyMediaItemsTableFilterComposer({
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

  ColumnFilters<String> get sourceConnId => $composableBuilder(
      column: $table.sourceConnId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get bookmarkRef => $composableBuilder(
      column: $table.bookmarkRef, builder: (column) => ColumnFilters(column));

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

  ColumnFilters<String> get selectedAudioTrackId => $composableBuilder(
      column: $table.selectedAudioTrackId,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get skipIntroMs => $composableBuilder(
      column: $table.skipIntroMs, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get skipOutroMs => $composableBuilder(
      column: $table.skipOutroMs, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));

  $$StudyMediaContainersTableFilterComposer get containerId {
    final $$StudyMediaContainersTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.containerId,
        referencedTable: $db.studyMediaContainers,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyMediaContainersTableFilterComposer(
              $db: $db,
              $table: $db.studyMediaContainers,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }

  Expression<bool> studyMediaAudioTrackSettingsRefs(
      Expression<bool> Function(
              $$StudyMediaAudioTrackSettingsTableFilterComposer f)
          f) {
    final $$StudyMediaAudioTrackSettingsTableFilterComposer composer =
        $composerBuilder(
            composer: this,
            getCurrentColumn: (t) => t.id,
            referencedTable: $db.studyMediaAudioTrackSettings,
            getReferencedColumn: (t) => t.mediaId,
            builder: (joinBuilder,
                    {$addJoinBuilderToRootComposer,
                    $removeJoinBuilderFromRootComposer}) =>
                $$StudyMediaAudioTrackSettingsTableFilterComposer(
                  $db: $db,
                  $table: $db.studyMediaAudioTrackSettings,
                  $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                  joinBuilder: joinBuilder,
                  $removeJoinBuilderFromRootComposer:
                      $removeJoinBuilderFromRootComposer,
                ));
    return f(composer);
  }

  Expression<bool> studySubtitleBindingsRefs(
      Expression<bool> Function($$StudySubtitleBindingsTableFilterComposer f)
          f) {
    final $$StudySubtitleBindingsTableFilterComposer composer =
        $composerBuilder(
            composer: this,
            getCurrentColumn: (t) => t.id,
            referencedTable: $db.studySubtitleBindings,
            getReferencedColumn: (t) => t.mediaId,
            builder: (joinBuilder,
                    {$addJoinBuilderToRootComposer,
                    $removeJoinBuilderFromRootComposer}) =>
                $$StudySubtitleBindingsTableFilterComposer(
                  $db: $db,
                  $table: $db.studySubtitleBindings,
                  $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                  joinBuilder: joinBuilder,
                  $removeJoinBuilderFromRootComposer:
                      $removeJoinBuilderFromRootComposer,
                ));
    return f(composer);
  }
}

class $$StudyMediaItemsTableOrderingComposer
    extends Composer<_$StudyLibraryDatabase, $StudyMediaItemsTable> {
  $$StudyMediaItemsTableOrderingComposer({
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

  ColumnOrderings<String> get sourceConnId => $composableBuilder(
      column: $table.sourceConnId,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get bookmarkRef => $composableBuilder(
      column: $table.bookmarkRef, builder: (column) => ColumnOrderings(column));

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

  ColumnOrderings<String> get selectedAudioTrackId => $composableBuilder(
      column: $table.selectedAudioTrackId,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get skipIntroMs => $composableBuilder(
      column: $table.skipIntroMs, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get skipOutroMs => $composableBuilder(
      column: $table.skipOutroMs, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));

  $$StudyMediaContainersTableOrderingComposer get containerId {
    final $$StudyMediaContainersTableOrderingComposer composer =
        $composerBuilder(
            composer: this,
            getCurrentColumn: (t) => t.containerId,
            referencedTable: $db.studyMediaContainers,
            getReferencedColumn: (t) => t.id,
            builder: (joinBuilder,
                    {$addJoinBuilderToRootComposer,
                    $removeJoinBuilderFromRootComposer}) =>
                $$StudyMediaContainersTableOrderingComposer(
                  $db: $db,
                  $table: $db.studyMediaContainers,
                  $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                  joinBuilder: joinBuilder,
                  $removeJoinBuilderFromRootComposer:
                      $removeJoinBuilderFromRootComposer,
                ));
    return composer;
  }
}

class $$StudyMediaItemsTableAnnotationComposer
    extends Composer<_$StudyLibraryDatabase, $StudyMediaItemsTable> {
  $$StudyMediaItemsTableAnnotationComposer({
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

  GeneratedColumn<String> get sourceConnId => $composableBuilder(
      column: $table.sourceConnId, builder: (column) => column);

  GeneratedColumn<String> get bookmarkRef => $composableBuilder(
      column: $table.bookmarkRef, builder: (column) => column);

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

  GeneratedColumn<String> get selectedAudioTrackId => $composableBuilder(
      column: $table.selectedAudioTrackId, builder: (column) => column);

  GeneratedColumn<int> get skipIntroMs => $composableBuilder(
      column: $table.skipIntroMs, builder: (column) => column);

  GeneratedColumn<int> get skipOutroMs => $composableBuilder(
      column: $table.skipOutroMs, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  $$StudyMediaContainersTableAnnotationComposer get containerId {
    final $$StudyMediaContainersTableAnnotationComposer composer =
        $composerBuilder(
            composer: this,
            getCurrentColumn: (t) => t.containerId,
            referencedTable: $db.studyMediaContainers,
            getReferencedColumn: (t) => t.id,
            builder: (joinBuilder,
                    {$addJoinBuilderToRootComposer,
                    $removeJoinBuilderFromRootComposer}) =>
                $$StudyMediaContainersTableAnnotationComposer(
                  $db: $db,
                  $table: $db.studyMediaContainers,
                  $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                  joinBuilder: joinBuilder,
                  $removeJoinBuilderFromRootComposer:
                      $removeJoinBuilderFromRootComposer,
                ));
    return composer;
  }

  Expression<T> studyMediaAudioTrackSettingsRefs<T extends Object>(
      Expression<T> Function(
              $$StudyMediaAudioTrackSettingsTableAnnotationComposer a)
          f) {
    final $$StudyMediaAudioTrackSettingsTableAnnotationComposer composer =
        $composerBuilder(
            composer: this,
            getCurrentColumn: (t) => t.id,
            referencedTable: $db.studyMediaAudioTrackSettings,
            getReferencedColumn: (t) => t.mediaId,
            builder: (joinBuilder,
                    {$addJoinBuilderToRootComposer,
                    $removeJoinBuilderFromRootComposer}) =>
                $$StudyMediaAudioTrackSettingsTableAnnotationComposer(
                  $db: $db,
                  $table: $db.studyMediaAudioTrackSettings,
                  $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                  joinBuilder: joinBuilder,
                  $removeJoinBuilderFromRootComposer:
                      $removeJoinBuilderFromRootComposer,
                ));
    return f(composer);
  }

  Expression<T> studySubtitleBindingsRefs<T extends Object>(
      Expression<T> Function($$StudySubtitleBindingsTableAnnotationComposer a)
          f) {
    final $$StudySubtitleBindingsTableAnnotationComposer composer =
        $composerBuilder(
            composer: this,
            getCurrentColumn: (t) => t.id,
            referencedTable: $db.studySubtitleBindings,
            getReferencedColumn: (t) => t.mediaId,
            builder: (joinBuilder,
                    {$addJoinBuilderToRootComposer,
                    $removeJoinBuilderFromRootComposer}) =>
                $$StudySubtitleBindingsTableAnnotationComposer(
                  $db: $db,
                  $table: $db.studySubtitleBindings,
                  $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                  joinBuilder: joinBuilder,
                  $removeJoinBuilderFromRootComposer:
                      $removeJoinBuilderFromRootComposer,
                ));
    return f(composer);
  }
}

class $$StudyMediaItemsTableTableManager extends RootTableManager<
    _$StudyLibraryDatabase,
    $StudyMediaItemsTable,
    StudyMediaItemRow,
    $$StudyMediaItemsTableFilterComposer,
    $$StudyMediaItemsTableOrderingComposer,
    $$StudyMediaItemsTableAnnotationComposer,
    $$StudyMediaItemsTableCreateCompanionBuilder,
    $$StudyMediaItemsTableUpdateCompanionBuilder,
    (StudyMediaItemRow, $$StudyMediaItemsTableReferences),
    StudyMediaItemRow,
    PrefetchHooks Function(
        {bool containerId,
        bool studyMediaAudioTrackSettingsRefs,
        bool studySubtitleBindingsRefs})> {
  $$StudyMediaItemsTableTableManager(
      _$StudyLibraryDatabase db, $StudyMediaItemsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StudyMediaItemsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StudyMediaItemsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StudyMediaItemsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String> mediaType = const Value.absent(),
            Value<String> title = const Value.absent(),
            Value<String?> containerId = const Value.absent(),
            Value<int> episodeOrder = const Value.absent(),
            Value<String> sourceScheme = const Value.absent(),
            Value<String> sourceUri = const Value.absent(),
            Value<String?> sourceConnId = const Value.absent(),
            Value<String?> bookmarkRef = const Value.absent(),
            Value<String?> hostDeviceId = const Value.absent(),
            Value<String?> contentFingerprint = const Value.absent(),
            Value<int> durationMs = const Value.absent(),
            Value<int> lastPositionMs = const Value.absent(),
            Value<String?> coverBlobHash = const Value.absent(),
            Value<String?> selectedAudioTrackId = const Value.absent(),
            Value<int> skipIntroMs = const Value.absent(),
            Value<int> skipOutroMs = const Value.absent(),
            Value<int> createdAt = const Value.absent(),
            Value<int> updatedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              StudyMediaItemsCompanion(
            id: id,
            mediaType: mediaType,
            title: title,
            containerId: containerId,
            episodeOrder: episodeOrder,
            sourceScheme: sourceScheme,
            sourceUri: sourceUri,
            sourceConnId: sourceConnId,
            bookmarkRef: bookmarkRef,
            hostDeviceId: hostDeviceId,
            contentFingerprint: contentFingerprint,
            durationMs: durationMs,
            lastPositionMs: lastPositionMs,
            coverBlobHash: coverBlobHash,
            selectedAudioTrackId: selectedAudioTrackId,
            skipIntroMs: skipIntroMs,
            skipOutroMs: skipOutroMs,
            createdAt: createdAt,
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
            Value<String?> bookmarkRef = const Value.absent(),
            Value<String?> hostDeviceId = const Value.absent(),
            Value<String?> contentFingerprint = const Value.absent(),
            Value<int> durationMs = const Value.absent(),
            Value<int> lastPositionMs = const Value.absent(),
            Value<String?> coverBlobHash = const Value.absent(),
            Value<String?> selectedAudioTrackId = const Value.absent(),
            Value<int> skipIntroMs = const Value.absent(),
            Value<int> skipOutroMs = const Value.absent(),
            required int createdAt,
            required int updatedAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              StudyMediaItemsCompanion.insert(
            id: id,
            mediaType: mediaType,
            title: title,
            containerId: containerId,
            episodeOrder: episodeOrder,
            sourceScheme: sourceScheme,
            sourceUri: sourceUri,
            sourceConnId: sourceConnId,
            bookmarkRef: bookmarkRef,
            hostDeviceId: hostDeviceId,
            contentFingerprint: contentFingerprint,
            durationMs: durationMs,
            lastPositionMs: lastPositionMs,
            coverBlobHash: coverBlobHash,
            selectedAudioTrackId: selectedAudioTrackId,
            skipIntroMs: skipIntroMs,
            skipOutroMs: skipOutroMs,
            createdAt: createdAt,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$StudyMediaItemsTable, StudyMediaItemRow>(
                        table),
                    $$StudyMediaItemsTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: (
              {containerId = false,
              studyMediaAudioTrackSettingsRefs = false,
              studySubtitleBindingsRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [
                if (studyMediaAudioTrackSettingsRefs)
                  db.studyMediaAudioTrackSettings,
                if (studySubtitleBindingsRefs) db.studySubtitleBindings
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
                        $$StudyMediaItemsTableReferences._containerIdTable(db),
                    referencedColumn: $$StudyMediaItemsTableReferences
                        ._containerIdTable(db)
                        .id,
                  ) as T;
                }

                return state;
              },
              getPrefetchedDataCallback: (items) async {
                return [
                  if (studyMediaAudioTrackSettingsRefs)
                    await $_getPrefetchedDataByColumns<
                            StudyMediaItemRow,
                            $StudyMediaItemsTable,
                            StudyMediaAudioTrackSettingRow,
                            $StudyMediaAudioTrackSettingsTable>(
                        currentTable: table,
                        referencedTable: $$StudyMediaItemsTableReferences
                            ._studyMediaAudioTrackSettingsRefsTable(db),
                        managerFromTypedResult: (p0) =>
                            $$StudyMediaItemsTableReferences(db, table, p0)
                                .studyMediaAudioTrackSettingsRefs,
                        currentColumn: 'id',
                        referencedColumn: 'media_id',
                        typedResults: items),
                  if (studySubtitleBindingsRefs)
                    await $_getPrefetchedDataByColumns<
                            StudyMediaItemRow,
                            $StudyMediaItemsTable,
                            StudySubtitleBindingRow,
                            $StudySubtitleBindingsTable>(
                        currentTable: table,
                        referencedTable: $$StudyMediaItemsTableReferences
                            ._studySubtitleBindingsRefsTable(db),
                        managerFromTypedResult: (p0) =>
                            $$StudyMediaItemsTableReferences(db, table, p0)
                                .studySubtitleBindingsRefs,
                        currentColumn: 'id',
                        referencedColumn: 'media_id',
                        typedResults: items)
                ];
              },
            );
          },
        ));
}

typedef $$StudyMediaItemsTableProcessedTableManager = ProcessedTableManager<
    _$StudyLibraryDatabase,
    $StudyMediaItemsTable,
    StudyMediaItemRow,
    $$StudyMediaItemsTableFilterComposer,
    $$StudyMediaItemsTableOrderingComposer,
    $$StudyMediaItemsTableAnnotationComposer,
    $$StudyMediaItemsTableCreateCompanionBuilder,
    $$StudyMediaItemsTableUpdateCompanionBuilder,
    (StudyMediaItemRow, $$StudyMediaItemsTableReferences),
    StudyMediaItemRow,
    PrefetchHooks Function(
        {bool containerId,
        bool studyMediaAudioTrackSettingsRefs,
        bool studySubtitleBindingsRefs})>;
typedef $$StudyMediaAudioTrackSettingsTableCreateCompanionBuilder
    = StudyMediaAudioTrackSettingsCompanion Function({
  required String mediaId,
  required String trackId,
  Value<int> delayMs,
  Value<int> gainDb,
  Value<String?> languageCode,
  Value<String?> title,
  Value<bool> isDefault,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$StudyMediaAudioTrackSettingsTableUpdateCompanionBuilder
    = StudyMediaAudioTrackSettingsCompanion Function({
  Value<String> mediaId,
  Value<String> trackId,
  Value<int> delayMs,
  Value<int> gainDb,
  Value<String?> languageCode,
  Value<String?> title,
  Value<bool> isDefault,
  Value<int> updatedAt,
  Value<int> rowid,
});

final class $$StudyMediaAudioTrackSettingsTableReferences
    extends BaseReferences<_$StudyLibraryDatabase,
        $StudyMediaAudioTrackSettingsTable, StudyMediaAudioTrackSettingRow> {
  $$StudyMediaAudioTrackSettingsTableReferences(
      super.$_db, super.$_table, super.$_typedResult);

  static $StudyMediaItemsTable _mediaIdTable(_$StudyLibraryDatabase db) =>
      db.studyMediaItems
          .createAlias('media_audio_track_settings__media_id__media_items__id');

  $$StudyMediaItemsTableProcessedTableManager get mediaId {
    final $_column = $_itemColumn<String>('media_id')!;

    final manager =
        $$StudyMediaItemsTableTableManager($_db, $_db.studyMediaItems)
            .filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_mediaIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: [item]));
  }
}

class $$StudyMediaAudioTrackSettingsTableFilterComposer extends Composer<
    _$StudyLibraryDatabase, $StudyMediaAudioTrackSettingsTable> {
  $$StudyMediaAudioTrackSettingsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get trackId => $composableBuilder(
      column: $table.trackId, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get delayMs => $composableBuilder(
      column: $table.delayMs, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get gainDb => $composableBuilder(
      column: $table.gainDb, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get languageCode => $composableBuilder(
      column: $table.languageCode, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get title => $composableBuilder(
      column: $table.title, builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get isDefault => $composableBuilder(
      column: $table.isDefault, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));

  $$StudyMediaItemsTableFilterComposer get mediaId {
    final $$StudyMediaItemsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.mediaId,
        referencedTable: $db.studyMediaItems,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyMediaItemsTableFilterComposer(
              $db: $db,
              $table: $db.studyMediaItems,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$StudyMediaAudioTrackSettingsTableOrderingComposer extends Composer<
    _$StudyLibraryDatabase, $StudyMediaAudioTrackSettingsTable> {
  $$StudyMediaAudioTrackSettingsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get trackId => $composableBuilder(
      column: $table.trackId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get delayMs => $composableBuilder(
      column: $table.delayMs, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get gainDb => $composableBuilder(
      column: $table.gainDb, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get languageCode => $composableBuilder(
      column: $table.languageCode,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get title => $composableBuilder(
      column: $table.title, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get isDefault => $composableBuilder(
      column: $table.isDefault, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));

  $$StudyMediaItemsTableOrderingComposer get mediaId {
    final $$StudyMediaItemsTableOrderingComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.mediaId,
        referencedTable: $db.studyMediaItems,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyMediaItemsTableOrderingComposer(
              $db: $db,
              $table: $db.studyMediaItems,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$StudyMediaAudioTrackSettingsTableAnnotationComposer extends Composer<
    _$StudyLibraryDatabase, $StudyMediaAudioTrackSettingsTable> {
  $$StudyMediaAudioTrackSettingsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get trackId =>
      $composableBuilder(column: $table.trackId, builder: (column) => column);

  GeneratedColumn<int> get delayMs =>
      $composableBuilder(column: $table.delayMs, builder: (column) => column);

  GeneratedColumn<int> get gainDb =>
      $composableBuilder(column: $table.gainDb, builder: (column) => column);

  GeneratedColumn<String> get languageCode => $composableBuilder(
      column: $table.languageCode, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<bool> get isDefault =>
      $composableBuilder(column: $table.isDefault, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  $$StudyMediaItemsTableAnnotationComposer get mediaId {
    final $$StudyMediaItemsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.mediaId,
        referencedTable: $db.studyMediaItems,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyMediaItemsTableAnnotationComposer(
              $db: $db,
              $table: $db.studyMediaItems,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$StudyMediaAudioTrackSettingsTableTableManager extends RootTableManager<
    _$StudyLibraryDatabase,
    $StudyMediaAudioTrackSettingsTable,
    StudyMediaAudioTrackSettingRow,
    $$StudyMediaAudioTrackSettingsTableFilterComposer,
    $$StudyMediaAudioTrackSettingsTableOrderingComposer,
    $$StudyMediaAudioTrackSettingsTableAnnotationComposer,
    $$StudyMediaAudioTrackSettingsTableCreateCompanionBuilder,
    $$StudyMediaAudioTrackSettingsTableUpdateCompanionBuilder,
    (
      StudyMediaAudioTrackSettingRow,
      $$StudyMediaAudioTrackSettingsTableReferences
    ),
    StudyMediaAudioTrackSettingRow,
    PrefetchHooks Function({bool mediaId})> {
  $$StudyMediaAudioTrackSettingsTableTableManager(
      _$StudyLibraryDatabase db, $StudyMediaAudioTrackSettingsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StudyMediaAudioTrackSettingsTableFilterComposer(
                  $db: db, $table: table),
          createOrderingComposer: () =>
              $$StudyMediaAudioTrackSettingsTableOrderingComposer(
                  $db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StudyMediaAudioTrackSettingsTableAnnotationComposer(
                  $db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> mediaId = const Value.absent(),
            Value<String> trackId = const Value.absent(),
            Value<int> delayMs = const Value.absent(),
            Value<int> gainDb = const Value.absent(),
            Value<String?> languageCode = const Value.absent(),
            Value<String?> title = const Value.absent(),
            Value<bool> isDefault = const Value.absent(),
            Value<int> updatedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              StudyMediaAudioTrackSettingsCompanion(
            mediaId: mediaId,
            trackId: trackId,
            delayMs: delayMs,
            gainDb: gainDb,
            languageCode: languageCode,
            title: title,
            isDefault: isDefault,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String mediaId,
            required String trackId,
            Value<int> delayMs = const Value.absent(),
            Value<int> gainDb = const Value.absent(),
            Value<String?> languageCode = const Value.absent(),
            Value<String?> title = const Value.absent(),
            Value<bool> isDefault = const Value.absent(),
            required int updatedAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              StudyMediaAudioTrackSettingsCompanion.insert(
            mediaId: mediaId,
            trackId: trackId,
            delayMs: delayMs,
            gainDb: gainDb,
            languageCode: languageCode,
            title: title,
            isDefault: isDefault,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$StudyMediaAudioTrackSettingsTable,
                        StudyMediaAudioTrackSettingRow>(table),
                    $$StudyMediaAudioTrackSettingsTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: ({mediaId = false}) {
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
                if (mediaId) {
                  state = state.withJoin(
                    currentTable: table,
                    currentColumn: table.mediaId,
                    referencedTable:
                        $$StudyMediaAudioTrackSettingsTableReferences
                            ._mediaIdTable(db),
                    referencedColumn:
                        $$StudyMediaAudioTrackSettingsTableReferences
                            ._mediaIdTable(db)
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

typedef $$StudyMediaAudioTrackSettingsTableProcessedTableManager
    = ProcessedTableManager<
        _$StudyLibraryDatabase,
        $StudyMediaAudioTrackSettingsTable,
        StudyMediaAudioTrackSettingRow,
        $$StudyMediaAudioTrackSettingsTableFilterComposer,
        $$StudyMediaAudioTrackSettingsTableOrderingComposer,
        $$StudyMediaAudioTrackSettingsTableAnnotationComposer,
        $$StudyMediaAudioTrackSettingsTableCreateCompanionBuilder,
        $$StudyMediaAudioTrackSettingsTableUpdateCompanionBuilder,
        (
          StudyMediaAudioTrackSettingRow,
          $$StudyMediaAudioTrackSettingsTableReferences
        ),
        StudyMediaAudioTrackSettingRow,
        PrefetchHooks Function({bool mediaId})>;
typedef $$StudyCustomGroupsTableCreateCompanionBuilder
    = StudyCustomGroupsCompanion Function({
  required String id,
  required String title,
  Value<int> sortOrder,
  required int createdAt,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$StudyCustomGroupsTableUpdateCompanionBuilder
    = StudyCustomGroupsCompanion Function({
  Value<String> id,
  Value<String> title,
  Value<int> sortOrder,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int> rowid,
});

final class $$StudyCustomGroupsTableReferences extends BaseReferences<
    _$StudyLibraryDatabase, $StudyCustomGroupsTable, StudyCustomGroupRow> {
  $$StudyCustomGroupsTableReferences(
      super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$StudyCustomGroupMembersTable,
      List<StudyCustomGroupMemberRow>> _studyCustomGroupMembersRefsTable(
          _$StudyLibraryDatabase db) =>
      MultiTypedResultKey.fromTable(db.studyCustomGroupMembers,
          aliasName: 'custom_groups__id__custom_group_members__group_id');

  $$StudyCustomGroupMembersTableProcessedTableManager
      get studyCustomGroupMembersRefs {
    final manager = $$StudyCustomGroupMembersTableTableManager(
            $_db, $_db.studyCustomGroupMembers)
        .filter((f) => f.groupId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache =
        $_typedResult.readTableOrNull(_studyCustomGroupMembersRefsTable($_db));
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: cache));
  }
}

class $$StudyCustomGroupsTableFilterComposer
    extends Composer<_$StudyLibraryDatabase, $StudyCustomGroupsTable> {
  $$StudyCustomGroupsTableFilterComposer({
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

  Expression<bool> studyCustomGroupMembersRefs(
      Expression<bool> Function($$StudyCustomGroupMembersTableFilterComposer f)
          f) {
    final $$StudyCustomGroupMembersTableFilterComposer composer =
        $composerBuilder(
            composer: this,
            getCurrentColumn: (t) => t.id,
            referencedTable: $db.studyCustomGroupMembers,
            getReferencedColumn: (t) => t.groupId,
            builder: (joinBuilder,
                    {$addJoinBuilderToRootComposer,
                    $removeJoinBuilderFromRootComposer}) =>
                $$StudyCustomGroupMembersTableFilterComposer(
                  $db: $db,
                  $table: $db.studyCustomGroupMembers,
                  $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                  joinBuilder: joinBuilder,
                  $removeJoinBuilderFromRootComposer:
                      $removeJoinBuilderFromRootComposer,
                ));
    return f(composer);
  }
}

class $$StudyCustomGroupsTableOrderingComposer
    extends Composer<_$StudyLibraryDatabase, $StudyCustomGroupsTable> {
  $$StudyCustomGroupsTableOrderingComposer({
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

class $$StudyCustomGroupsTableAnnotationComposer
    extends Composer<_$StudyLibraryDatabase, $StudyCustomGroupsTable> {
  $$StudyCustomGroupsTableAnnotationComposer({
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

  Expression<T> studyCustomGroupMembersRefs<T extends Object>(
      Expression<T> Function($$StudyCustomGroupMembersTableAnnotationComposer a)
          f) {
    final $$StudyCustomGroupMembersTableAnnotationComposer composer =
        $composerBuilder(
            composer: this,
            getCurrentColumn: (t) => t.id,
            referencedTable: $db.studyCustomGroupMembers,
            getReferencedColumn: (t) => t.groupId,
            builder: (joinBuilder,
                    {$addJoinBuilderToRootComposer,
                    $removeJoinBuilderFromRootComposer}) =>
                $$StudyCustomGroupMembersTableAnnotationComposer(
                  $db: $db,
                  $table: $db.studyCustomGroupMembers,
                  $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                  joinBuilder: joinBuilder,
                  $removeJoinBuilderFromRootComposer:
                      $removeJoinBuilderFromRootComposer,
                ));
    return f(composer);
  }
}

class $$StudyCustomGroupsTableTableManager extends RootTableManager<
    _$StudyLibraryDatabase,
    $StudyCustomGroupsTable,
    StudyCustomGroupRow,
    $$StudyCustomGroupsTableFilterComposer,
    $$StudyCustomGroupsTableOrderingComposer,
    $$StudyCustomGroupsTableAnnotationComposer,
    $$StudyCustomGroupsTableCreateCompanionBuilder,
    $$StudyCustomGroupsTableUpdateCompanionBuilder,
    (StudyCustomGroupRow, $$StudyCustomGroupsTableReferences),
    StudyCustomGroupRow,
    PrefetchHooks Function({bool studyCustomGroupMembersRefs})> {
  $$StudyCustomGroupsTableTableManager(
      _$StudyLibraryDatabase db, $StudyCustomGroupsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StudyCustomGroupsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StudyCustomGroupsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StudyCustomGroupsTableAnnotationComposer(
                  $db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String> title = const Value.absent(),
            Value<int> sortOrder = const Value.absent(),
            Value<int> createdAt = const Value.absent(),
            Value<int> updatedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              StudyCustomGroupsCompanion(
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
              StudyCustomGroupsCompanion.insert(
            id: id,
            title: title,
            sortOrder: sortOrder,
            createdAt: createdAt,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$StudyCustomGroupsTable, StudyCustomGroupRow>(
                        table),
                    $$StudyCustomGroupsTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: ({studyCustomGroupMembersRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [
                if (studyCustomGroupMembersRefs) db.studyCustomGroupMembers
              ],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (studyCustomGroupMembersRefs)
                    await $_getPrefetchedDataByColumns<
                            StudyCustomGroupRow,
                            $StudyCustomGroupsTable,
                            StudyCustomGroupMemberRow,
                            $StudyCustomGroupMembersTable>(
                        currentTable: table,
                        referencedTable: $$StudyCustomGroupsTableReferences
                            ._studyCustomGroupMembersRefsTable(db),
                        managerFromTypedResult: (p0) =>
                            $$StudyCustomGroupsTableReferences(db, table, p0)
                                .studyCustomGroupMembersRefs,
                        currentColumn: 'id',
                        referencedColumn: 'group_id',
                        typedResults: items)
                ];
              },
            );
          },
        ));
}

typedef $$StudyCustomGroupsTableProcessedTableManager = ProcessedTableManager<
    _$StudyLibraryDatabase,
    $StudyCustomGroupsTable,
    StudyCustomGroupRow,
    $$StudyCustomGroupsTableFilterComposer,
    $$StudyCustomGroupsTableOrderingComposer,
    $$StudyCustomGroupsTableAnnotationComposer,
    $$StudyCustomGroupsTableCreateCompanionBuilder,
    $$StudyCustomGroupsTableUpdateCompanionBuilder,
    (StudyCustomGroupRow, $$StudyCustomGroupsTableReferences),
    StudyCustomGroupRow,
    PrefetchHooks Function({bool studyCustomGroupMembersRefs})>;
typedef $$StudyCustomGroupMembersTableCreateCompanionBuilder
    = StudyCustomGroupMembersCompanion Function({
  required String id,
  required String groupId,
  required String memberKind,
  required String memberId,
  Value<int> sortOrder,
  required int createdAt,
  Value<int> rowid,
});
typedef $$StudyCustomGroupMembersTableUpdateCompanionBuilder
    = StudyCustomGroupMembersCompanion Function({
  Value<String> id,
  Value<String> groupId,
  Value<String> memberKind,
  Value<String> memberId,
  Value<int> sortOrder,
  Value<int> createdAt,
  Value<int> rowid,
});

final class $$StudyCustomGroupMembersTableReferences extends BaseReferences<
    _$StudyLibraryDatabase,
    $StudyCustomGroupMembersTable,
    StudyCustomGroupMemberRow> {
  $$StudyCustomGroupMembersTableReferences(
      super.$_db, super.$_table, super.$_typedResult);

  static $StudyCustomGroupsTable _groupIdTable(_$StudyLibraryDatabase db) =>
      db.studyCustomGroups
          .createAlias('custom_group_members__group_id__custom_groups__id');

  $$StudyCustomGroupsTableProcessedTableManager get groupId {
    final $_column = $_itemColumn<String>('group_id')!;

    final manager =
        $$StudyCustomGroupsTableTableManager($_db, $_db.studyCustomGroups)
            .filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_groupIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: [item]));
  }
}

class $$StudyCustomGroupMembersTableFilterComposer
    extends Composer<_$StudyLibraryDatabase, $StudyCustomGroupMembersTable> {
  $$StudyCustomGroupMembersTableFilterComposer({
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

  ColumnFilters<int> get sortOrder => $composableBuilder(
      column: $table.sortOrder, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnFilters(column));

  $$StudyCustomGroupsTableFilterComposer get groupId {
    final $$StudyCustomGroupsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.groupId,
        referencedTable: $db.studyCustomGroups,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyCustomGroupsTableFilterComposer(
              $db: $db,
              $table: $db.studyCustomGroups,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$StudyCustomGroupMembersTableOrderingComposer
    extends Composer<_$StudyLibraryDatabase, $StudyCustomGroupMembersTable> {
  $$StudyCustomGroupMembersTableOrderingComposer({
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

  ColumnOrderings<int> get sortOrder => $composableBuilder(
      column: $table.sortOrder, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnOrderings(column));

  $$StudyCustomGroupsTableOrderingComposer get groupId {
    final $$StudyCustomGroupsTableOrderingComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.groupId,
        referencedTable: $db.studyCustomGroups,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyCustomGroupsTableOrderingComposer(
              $db: $db,
              $table: $db.studyCustomGroups,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$StudyCustomGroupMembersTableAnnotationComposer
    extends Composer<_$StudyLibraryDatabase, $StudyCustomGroupMembersTable> {
  $$StudyCustomGroupMembersTableAnnotationComposer({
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

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$StudyCustomGroupsTableAnnotationComposer get groupId {
    final $$StudyCustomGroupsTableAnnotationComposer composer =
        $composerBuilder(
            composer: this,
            getCurrentColumn: (t) => t.groupId,
            referencedTable: $db.studyCustomGroups,
            getReferencedColumn: (t) => t.id,
            builder: (joinBuilder,
                    {$addJoinBuilderToRootComposer,
                    $removeJoinBuilderFromRootComposer}) =>
                $$StudyCustomGroupsTableAnnotationComposer(
                  $db: $db,
                  $table: $db.studyCustomGroups,
                  $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                  joinBuilder: joinBuilder,
                  $removeJoinBuilderFromRootComposer:
                      $removeJoinBuilderFromRootComposer,
                ));
    return composer;
  }
}

class $$StudyCustomGroupMembersTableTableManager extends RootTableManager<
    _$StudyLibraryDatabase,
    $StudyCustomGroupMembersTable,
    StudyCustomGroupMemberRow,
    $$StudyCustomGroupMembersTableFilterComposer,
    $$StudyCustomGroupMembersTableOrderingComposer,
    $$StudyCustomGroupMembersTableAnnotationComposer,
    $$StudyCustomGroupMembersTableCreateCompanionBuilder,
    $$StudyCustomGroupMembersTableUpdateCompanionBuilder,
    (StudyCustomGroupMemberRow, $$StudyCustomGroupMembersTableReferences),
    StudyCustomGroupMemberRow,
    PrefetchHooks Function({bool groupId})> {
  $$StudyCustomGroupMembersTableTableManager(
      _$StudyLibraryDatabase db, $StudyCustomGroupMembersTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StudyCustomGroupMembersTableFilterComposer(
                  $db: db, $table: table),
          createOrderingComposer: () =>
              $$StudyCustomGroupMembersTableOrderingComposer(
                  $db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StudyCustomGroupMembersTableAnnotationComposer(
                  $db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String> groupId = const Value.absent(),
            Value<String> memberKind = const Value.absent(),
            Value<String> memberId = const Value.absent(),
            Value<int> sortOrder = const Value.absent(),
            Value<int> createdAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              StudyCustomGroupMembersCompanion(
            id: id,
            groupId: groupId,
            memberKind: memberKind,
            memberId: memberId,
            sortOrder: sortOrder,
            createdAt: createdAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String id,
            required String groupId,
            required String memberKind,
            required String memberId,
            Value<int> sortOrder = const Value.absent(),
            required int createdAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              StudyCustomGroupMembersCompanion.insert(
            id: id,
            groupId: groupId,
            memberKind: memberKind,
            memberId: memberId,
            sortOrder: sortOrder,
            createdAt: createdAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$StudyCustomGroupMembersTable,
                        StudyCustomGroupMemberRow>(table),
                    $$StudyCustomGroupMembersTableReferences(db, table, e)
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
                    referencedTable: $$StudyCustomGroupMembersTableReferences
                        ._groupIdTable(db),
                    referencedColumn: $$StudyCustomGroupMembersTableReferences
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

typedef $$StudyCustomGroupMembersTableProcessedTableManager
    = ProcessedTableManager<
        _$StudyLibraryDatabase,
        $StudyCustomGroupMembersTable,
        StudyCustomGroupMemberRow,
        $$StudyCustomGroupMembersTableFilterComposer,
        $$StudyCustomGroupMembersTableOrderingComposer,
        $$StudyCustomGroupMembersTableAnnotationComposer,
        $$StudyCustomGroupMembersTableCreateCompanionBuilder,
        $$StudyCustomGroupMembersTableUpdateCompanionBuilder,
        (StudyCustomGroupMemberRow, $$StudyCustomGroupMembersTableReferences),
        StudyCustomGroupMemberRow,
        PrefetchHooks Function({bool groupId})>;
typedef $$StudySubtitleBindingsTableCreateCompanionBuilder
    = StudySubtitleBindingsCompanion Function({
  required String id,
  required String mediaId,
  required String slot,
  required String originType,
  required String languageCode,
  Value<String?> fileBlobHash,
  Value<int> offsetMs,
  Value<String?> timelineMapJson,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$StudySubtitleBindingsTableUpdateCompanionBuilder
    = StudySubtitleBindingsCompanion Function({
  Value<String> id,
  Value<String> mediaId,
  Value<String> slot,
  Value<String> originType,
  Value<String> languageCode,
  Value<String?> fileBlobHash,
  Value<int> offsetMs,
  Value<String?> timelineMapJson,
  Value<int> updatedAt,
  Value<int> rowid,
});

final class $$StudySubtitleBindingsTableReferences extends BaseReferences<
    _$StudyLibraryDatabase,
    $StudySubtitleBindingsTable,
    StudySubtitleBindingRow> {
  $$StudySubtitleBindingsTableReferences(
      super.$_db, super.$_table, super.$_typedResult);

  static $StudyMediaItemsTable _mediaIdTable(_$StudyLibraryDatabase db) =>
      db.studyMediaItems
          .createAlias('subtitle_bindings__media_id__media_items__id');

  $$StudyMediaItemsTableProcessedTableManager get mediaId {
    final $_column = $_itemColumn<String>('media_id')!;

    final manager =
        $$StudyMediaItemsTableTableManager($_db, $_db.studyMediaItems)
            .filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_mediaIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: [item]));
  }

  static MultiTypedResultKey<$StudySubtitlePatchesTable,
      List<StudySubtitlePatchRow>> _studySubtitlePatchesRefsTable(
          _$StudyLibraryDatabase db) =>
      MultiTypedResultKey.fromTable(db.studySubtitlePatches,
          aliasName: 'subtitle_bindings__id__subtitle_patches__binding_id');

  $$StudySubtitlePatchesTableProcessedTableManager
      get studySubtitlePatchesRefs {
    final manager = $$StudySubtitlePatchesTableTableManager(
            $_db, $_db.studySubtitlePatches)
        .filter((f) => f.bindingId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache =
        $_typedResult.readTableOrNull(_studySubtitlePatchesRefsTable($_db));
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: cache));
  }
}

class $$StudySubtitleBindingsTableFilterComposer
    extends Composer<_$StudyLibraryDatabase, $StudySubtitleBindingsTable> {
  $$StudySubtitleBindingsTableFilterComposer({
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

  ColumnFilters<String> get timelineMapJson => $composableBuilder(
      column: $table.timelineMapJson,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));

  $$StudyMediaItemsTableFilterComposer get mediaId {
    final $$StudyMediaItemsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.mediaId,
        referencedTable: $db.studyMediaItems,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyMediaItemsTableFilterComposer(
              $db: $db,
              $table: $db.studyMediaItems,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }

  Expression<bool> studySubtitlePatchesRefs(
      Expression<bool> Function($$StudySubtitlePatchesTableFilterComposer f)
          f) {
    final $$StudySubtitlePatchesTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.id,
        referencedTable: $db.studySubtitlePatches,
        getReferencedColumn: (t) => t.bindingId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudySubtitlePatchesTableFilterComposer(
              $db: $db,
              $table: $db.studySubtitlePatches,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$StudySubtitleBindingsTableOrderingComposer
    extends Composer<_$StudyLibraryDatabase, $StudySubtitleBindingsTable> {
  $$StudySubtitleBindingsTableOrderingComposer({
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

  ColumnOrderings<String> get timelineMapJson => $composableBuilder(
      column: $table.timelineMapJson,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));

  $$StudyMediaItemsTableOrderingComposer get mediaId {
    final $$StudyMediaItemsTableOrderingComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.mediaId,
        referencedTable: $db.studyMediaItems,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyMediaItemsTableOrderingComposer(
              $db: $db,
              $table: $db.studyMediaItems,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$StudySubtitleBindingsTableAnnotationComposer
    extends Composer<_$StudyLibraryDatabase, $StudySubtitleBindingsTable> {
  $$StudySubtitleBindingsTableAnnotationComposer({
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

  GeneratedColumn<String> get timelineMapJson => $composableBuilder(
      column: $table.timelineMapJson, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  $$StudyMediaItemsTableAnnotationComposer get mediaId {
    final $$StudyMediaItemsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.mediaId,
        referencedTable: $db.studyMediaItems,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyMediaItemsTableAnnotationComposer(
              $db: $db,
              $table: $db.studyMediaItems,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }

  Expression<T> studySubtitlePatchesRefs<T extends Object>(
      Expression<T> Function($$StudySubtitlePatchesTableAnnotationComposer a)
          f) {
    final $$StudySubtitlePatchesTableAnnotationComposer composer =
        $composerBuilder(
            composer: this,
            getCurrentColumn: (t) => t.id,
            referencedTable: $db.studySubtitlePatches,
            getReferencedColumn: (t) => t.bindingId,
            builder: (joinBuilder,
                    {$addJoinBuilderToRootComposer,
                    $removeJoinBuilderFromRootComposer}) =>
                $$StudySubtitlePatchesTableAnnotationComposer(
                  $db: $db,
                  $table: $db.studySubtitlePatches,
                  $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                  joinBuilder: joinBuilder,
                  $removeJoinBuilderFromRootComposer:
                      $removeJoinBuilderFromRootComposer,
                ));
    return f(composer);
  }
}

class $$StudySubtitleBindingsTableTableManager extends RootTableManager<
    _$StudyLibraryDatabase,
    $StudySubtitleBindingsTable,
    StudySubtitleBindingRow,
    $$StudySubtitleBindingsTableFilterComposer,
    $$StudySubtitleBindingsTableOrderingComposer,
    $$StudySubtitleBindingsTableAnnotationComposer,
    $$StudySubtitleBindingsTableCreateCompanionBuilder,
    $$StudySubtitleBindingsTableUpdateCompanionBuilder,
    (StudySubtitleBindingRow, $$StudySubtitleBindingsTableReferences),
    StudySubtitleBindingRow,
    PrefetchHooks Function({bool mediaId, bool studySubtitlePatchesRefs})> {
  $$StudySubtitleBindingsTableTableManager(
      _$StudyLibraryDatabase db, $StudySubtitleBindingsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StudySubtitleBindingsTableFilterComposer(
                  $db: db, $table: table),
          createOrderingComposer: () =>
              $$StudySubtitleBindingsTableOrderingComposer(
                  $db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StudySubtitleBindingsTableAnnotationComposer(
                  $db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String> mediaId = const Value.absent(),
            Value<String> slot = const Value.absent(),
            Value<String> originType = const Value.absent(),
            Value<String> languageCode = const Value.absent(),
            Value<String?> fileBlobHash = const Value.absent(),
            Value<int> offsetMs = const Value.absent(),
            Value<String?> timelineMapJson = const Value.absent(),
            Value<int> updatedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              StudySubtitleBindingsCompanion(
            id: id,
            mediaId: mediaId,
            slot: slot,
            originType: originType,
            languageCode: languageCode,
            fileBlobHash: fileBlobHash,
            offsetMs: offsetMs,
            timelineMapJson: timelineMapJson,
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
            Value<String?> timelineMapJson = const Value.absent(),
            required int updatedAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              StudySubtitleBindingsCompanion.insert(
            id: id,
            mediaId: mediaId,
            slot: slot,
            originType: originType,
            languageCode: languageCode,
            fileBlobHash: fileBlobHash,
            offsetMs: offsetMs,
            timelineMapJson: timelineMapJson,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$StudySubtitleBindingsTable,
                        StudySubtitleBindingRow>(table),
                    $$StudySubtitleBindingsTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: (
              {mediaId = false, studySubtitlePatchesRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [
                if (studySubtitlePatchesRefs) db.studySubtitlePatches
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
                    referencedTable: $$StudySubtitleBindingsTableReferences
                        ._mediaIdTable(db),
                    referencedColumn: $$StudySubtitleBindingsTableReferences
                        ._mediaIdTable(db)
                        .id,
                  ) as T;
                }

                return state;
              },
              getPrefetchedDataCallback: (items) async {
                return [
                  if (studySubtitlePatchesRefs)
                    await $_getPrefetchedDataByColumns<
                            StudySubtitleBindingRow,
                            $StudySubtitleBindingsTable,
                            StudySubtitlePatchRow,
                            $StudySubtitlePatchesTable>(
                        currentTable: table,
                        referencedTable: $$StudySubtitleBindingsTableReferences
                            ._studySubtitlePatchesRefsTable(db),
                        managerFromTypedResult: (p0) =>
                            $$StudySubtitleBindingsTableReferences(
                                    db, table, p0)
                                .studySubtitlePatchesRefs,
                        currentColumn: 'id',
                        referencedColumn: 'binding_id',
                        typedResults: items)
                ];
              },
            );
          },
        ));
}

typedef $$StudySubtitleBindingsTableProcessedTableManager
    = ProcessedTableManager<
        _$StudyLibraryDatabase,
        $StudySubtitleBindingsTable,
        StudySubtitleBindingRow,
        $$StudySubtitleBindingsTableFilterComposer,
        $$StudySubtitleBindingsTableOrderingComposer,
        $$StudySubtitleBindingsTableAnnotationComposer,
        $$StudySubtitleBindingsTableCreateCompanionBuilder,
        $$StudySubtitleBindingsTableUpdateCompanionBuilder,
        (StudySubtitleBindingRow, $$StudySubtitleBindingsTableReferences),
        StudySubtitleBindingRow,
        PrefetchHooks Function({bool mediaId, bool studySubtitlePatchesRefs})>;
typedef $$StudySubtitlePayloadsTableCreateCompanionBuilder
    = StudySubtitlePayloadsCompanion Function({
  required String sha256,
  Value<String> format,
  required String payloadJson,
  required int byteSize,
  required int createdAt,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$StudySubtitlePayloadsTableUpdateCompanionBuilder
    = StudySubtitlePayloadsCompanion Function({
  Value<String> sha256,
  Value<String> format,
  Value<String> payloadJson,
  Value<int> byteSize,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int> rowid,
});

class $$StudySubtitlePayloadsTableFilterComposer
    extends Composer<_$StudyLibraryDatabase, $StudySubtitlePayloadsTable> {
  $$StudySubtitlePayloadsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get sha256 => $composableBuilder(
      column: $table.sha256, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get format => $composableBuilder(
      column: $table.format, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get payloadJson => $composableBuilder(
      column: $table.payloadJson, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get byteSize => $composableBuilder(
      column: $table.byteSize, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));
}

class $$StudySubtitlePayloadsTableOrderingComposer
    extends Composer<_$StudyLibraryDatabase, $StudySubtitlePayloadsTable> {
  $$StudySubtitlePayloadsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get sha256 => $composableBuilder(
      column: $table.sha256, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get format => $composableBuilder(
      column: $table.format, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get payloadJson => $composableBuilder(
      column: $table.payloadJson, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get byteSize => $composableBuilder(
      column: $table.byteSize, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));
}

class $$StudySubtitlePayloadsTableAnnotationComposer
    extends Composer<_$StudyLibraryDatabase, $StudySubtitlePayloadsTable> {
  $$StudySubtitlePayloadsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get sha256 =>
      $composableBuilder(column: $table.sha256, builder: (column) => column);

  GeneratedColumn<String> get format =>
      $composableBuilder(column: $table.format, builder: (column) => column);

  GeneratedColumn<String> get payloadJson => $composableBuilder(
      column: $table.payloadJson, builder: (column) => column);

  GeneratedColumn<int> get byteSize =>
      $composableBuilder(column: $table.byteSize, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$StudySubtitlePayloadsTableTableManager extends RootTableManager<
    _$StudyLibraryDatabase,
    $StudySubtitlePayloadsTable,
    StudySubtitlePayloadRow,
    $$StudySubtitlePayloadsTableFilterComposer,
    $$StudySubtitlePayloadsTableOrderingComposer,
    $$StudySubtitlePayloadsTableAnnotationComposer,
    $$StudySubtitlePayloadsTableCreateCompanionBuilder,
    $$StudySubtitlePayloadsTableUpdateCompanionBuilder,
    (
      StudySubtitlePayloadRow,
      BaseReferences<_$StudyLibraryDatabase, $StudySubtitlePayloadsTable,
          StudySubtitlePayloadRow>
    ),
    StudySubtitlePayloadRow,
    PrefetchHooks Function()> {
  $$StudySubtitlePayloadsTableTableManager(
      _$StudyLibraryDatabase db, $StudySubtitlePayloadsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StudySubtitlePayloadsTableFilterComposer(
                  $db: db, $table: table),
          createOrderingComposer: () =>
              $$StudySubtitlePayloadsTableOrderingComposer(
                  $db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StudySubtitlePayloadsTableAnnotationComposer(
                  $db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> sha256 = const Value.absent(),
            Value<String> format = const Value.absent(),
            Value<String> payloadJson = const Value.absent(),
            Value<int> byteSize = const Value.absent(),
            Value<int> createdAt = const Value.absent(),
            Value<int> updatedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              StudySubtitlePayloadsCompanion(
            sha256: sha256,
            format: format,
            payloadJson: payloadJson,
            byteSize: byteSize,
            createdAt: createdAt,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String sha256,
            Value<String> format = const Value.absent(),
            required String payloadJson,
            required int byteSize,
            required int createdAt,
            required int updatedAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              StudySubtitlePayloadsCompanion.insert(
            sha256: sha256,
            format: format,
            payloadJson: payloadJson,
            byteSize: byteSize,
            createdAt: createdAt,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$StudySubtitlePayloadsTable,
                        StudySubtitlePayloadRow>(table),
                    BaseReferences<
                        _$StudyLibraryDatabase,
                        $StudySubtitlePayloadsTable,
                        StudySubtitlePayloadRow>(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$StudySubtitlePayloadsTableProcessedTableManager
    = ProcessedTableManager<
        _$StudyLibraryDatabase,
        $StudySubtitlePayloadsTable,
        StudySubtitlePayloadRow,
        $$StudySubtitlePayloadsTableFilterComposer,
        $$StudySubtitlePayloadsTableOrderingComposer,
        $$StudySubtitlePayloadsTableAnnotationComposer,
        $$StudySubtitlePayloadsTableCreateCompanionBuilder,
        $$StudySubtitlePayloadsTableUpdateCompanionBuilder,
        (
          StudySubtitlePayloadRow,
          BaseReferences<_$StudyLibraryDatabase, $StudySubtitlePayloadsTable,
              StudySubtitlePayloadRow>
        ),
        StudySubtitlePayloadRow,
        PrefetchHooks Function()>;
typedef $$StudySubtitlePatchesTableCreateCompanionBuilder
    = StudySubtitlePatchesCompanion Function({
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
typedef $$StudySubtitlePatchesTableUpdateCompanionBuilder
    = StudySubtitlePatchesCompanion Function({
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

final class $$StudySubtitlePatchesTableReferences extends BaseReferences<
    _$StudyLibraryDatabase, $StudySubtitlePatchesTable, StudySubtitlePatchRow> {
  $$StudySubtitlePatchesTableReferences(
      super.$_db, super.$_table, super.$_typedResult);

  static $StudySubtitleBindingsTable _bindingIdTable(
          _$StudyLibraryDatabase db) =>
      db.studySubtitleBindings
          .createAlias('subtitle_patches__binding_id__subtitle_bindings__id');

  $$StudySubtitleBindingsTableProcessedTableManager get bindingId {
    final $_column = $_itemColumn<String>('binding_id')!;

    final manager = $$StudySubtitleBindingsTableTableManager(
            $_db, $_db.studySubtitleBindings)
        .filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_bindingIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: [item]));
  }
}

class $$StudySubtitlePatchesTableFilterComposer
    extends Composer<_$StudyLibraryDatabase, $StudySubtitlePatchesTable> {
  $$StudySubtitlePatchesTableFilterComposer({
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

  $$StudySubtitleBindingsTableFilterComposer get bindingId {
    final $$StudySubtitleBindingsTableFilterComposer composer =
        $composerBuilder(
            composer: this,
            getCurrentColumn: (t) => t.bindingId,
            referencedTable: $db.studySubtitleBindings,
            getReferencedColumn: (t) => t.id,
            builder: (joinBuilder,
                    {$addJoinBuilderToRootComposer,
                    $removeJoinBuilderFromRootComposer}) =>
                $$StudySubtitleBindingsTableFilterComposer(
                  $db: $db,
                  $table: $db.studySubtitleBindings,
                  $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                  joinBuilder: joinBuilder,
                  $removeJoinBuilderFromRootComposer:
                      $removeJoinBuilderFromRootComposer,
                ));
    return composer;
  }
}

class $$StudySubtitlePatchesTableOrderingComposer
    extends Composer<_$StudyLibraryDatabase, $StudySubtitlePatchesTable> {
  $$StudySubtitlePatchesTableOrderingComposer({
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

  $$StudySubtitleBindingsTableOrderingComposer get bindingId {
    final $$StudySubtitleBindingsTableOrderingComposer composer =
        $composerBuilder(
            composer: this,
            getCurrentColumn: (t) => t.bindingId,
            referencedTable: $db.studySubtitleBindings,
            getReferencedColumn: (t) => t.id,
            builder: (joinBuilder,
                    {$addJoinBuilderToRootComposer,
                    $removeJoinBuilderFromRootComposer}) =>
                $$StudySubtitleBindingsTableOrderingComposer(
                  $db: $db,
                  $table: $db.studySubtitleBindings,
                  $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                  joinBuilder: joinBuilder,
                  $removeJoinBuilderFromRootComposer:
                      $removeJoinBuilderFromRootComposer,
                ));
    return composer;
  }
}

class $$StudySubtitlePatchesTableAnnotationComposer
    extends Composer<_$StudyLibraryDatabase, $StudySubtitlePatchesTable> {
  $$StudySubtitlePatchesTableAnnotationComposer({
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

  $$StudySubtitleBindingsTableAnnotationComposer get bindingId {
    final $$StudySubtitleBindingsTableAnnotationComposer composer =
        $composerBuilder(
            composer: this,
            getCurrentColumn: (t) => t.bindingId,
            referencedTable: $db.studySubtitleBindings,
            getReferencedColumn: (t) => t.id,
            builder: (joinBuilder,
                    {$addJoinBuilderToRootComposer,
                    $removeJoinBuilderFromRootComposer}) =>
                $$StudySubtitleBindingsTableAnnotationComposer(
                  $db: $db,
                  $table: $db.studySubtitleBindings,
                  $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                  joinBuilder: joinBuilder,
                  $removeJoinBuilderFromRootComposer:
                      $removeJoinBuilderFromRootComposer,
                ));
    return composer;
  }
}

class $$StudySubtitlePatchesTableTableManager extends RootTableManager<
    _$StudyLibraryDatabase,
    $StudySubtitlePatchesTable,
    StudySubtitlePatchRow,
    $$StudySubtitlePatchesTableFilterComposer,
    $$StudySubtitlePatchesTableOrderingComposer,
    $$StudySubtitlePatchesTableAnnotationComposer,
    $$StudySubtitlePatchesTableCreateCompanionBuilder,
    $$StudySubtitlePatchesTableUpdateCompanionBuilder,
    (StudySubtitlePatchRow, $$StudySubtitlePatchesTableReferences),
    StudySubtitlePatchRow,
    PrefetchHooks Function({bool bindingId})> {
  $$StudySubtitlePatchesTableTableManager(
      _$StudyLibraryDatabase db, $StudySubtitlePatchesTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StudySubtitlePatchesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StudySubtitlePatchesTableOrderingComposer(
                  $db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StudySubtitlePatchesTableAnnotationComposer(
                  $db: db, $table: table),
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
              StudySubtitlePatchesCompanion(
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
              StudySubtitlePatchesCompanion.insert(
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
                    e.readTable<$StudySubtitlePatchesTable,
                        StudySubtitlePatchRow>(table),
                    $$StudySubtitlePatchesTableReferences(db, table, e)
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
                    referencedTable: $$StudySubtitlePatchesTableReferences
                        ._bindingIdTable(db),
                    referencedColumn: $$StudySubtitlePatchesTableReferences
                        ._bindingIdTable(db)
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

typedef $$StudySubtitlePatchesTableProcessedTableManager
    = ProcessedTableManager<
        _$StudyLibraryDatabase,
        $StudySubtitlePatchesTable,
        StudySubtitlePatchRow,
        $$StudySubtitlePatchesTableFilterComposer,
        $$StudySubtitlePatchesTableOrderingComposer,
        $$StudySubtitlePatchesTableAnnotationComposer,
        $$StudySubtitlePatchesTableCreateCompanionBuilder,
        $$StudySubtitlePatchesTableUpdateCompanionBuilder,
        (StudySubtitlePatchRow, $$StudySubtitlePatchesTableReferences),
        StudySubtitlePatchRow,
        PrefetchHooks Function({bool bindingId})>;
typedef $$StudyAssetBlobsTableCreateCompanionBuilder = StudyAssetBlobsCompanion
    Function({
  required String sha256,
  required String mimeType,
  required int byteSize,
  required String localRelPath,
  Value<bool> syncedRemote,
  required int createdAt,
  Value<int> rowid,
});
typedef $$StudyAssetBlobsTableUpdateCompanionBuilder = StudyAssetBlobsCompanion
    Function({
  Value<String> sha256,
  Value<String> mimeType,
  Value<int> byteSize,
  Value<String> localRelPath,
  Value<bool> syncedRemote,
  Value<int> createdAt,
  Value<int> rowid,
});

final class $$StudyAssetBlobsTableReferences extends BaseReferences<
    _$StudyLibraryDatabase, $StudyAssetBlobsTable, StudyAssetBlobRow> {
  $$StudyAssetBlobsTableReferences(
      super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$StudyAssetBlobRefsTable,
      List<StudyAssetBlobRefRow>> _studyAssetBlobRefsRefsTable(
          _$StudyLibraryDatabase db) =>
      MultiTypedResultKey.fromTable(db.studyAssetBlobRefs,
          aliasName: 'asset_blobs__sha256__asset_blob_refs__blob_sha256');

  $$StudyAssetBlobRefsTableProcessedTableManager get studyAssetBlobRefsRefs {
    final manager =
        $$StudyAssetBlobRefsTableTableManager($_db, $_db.studyAssetBlobRefs)
            .filter((f) =>
                f.blobSha256.sha256.sqlEquals($_itemColumn<String>('sha256')!));

    final cache =
        $_typedResult.readTableOrNull(_studyAssetBlobRefsRefsTable($_db));
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: cache));
  }

  static MultiTypedResultKey<$StudyClipsTable, List<StudyClipRow>>
      _studyClipsRefsTable(_$StudyLibraryDatabase db) =>
          MultiTypedResultKey.fromTable(db.studyClips,
              aliasName: 'asset_blobs__sha256__clips__audio_blob_hash');

  $$StudyClipsTableProcessedTableManager get studyClipsRefs {
    final manager = $$StudyClipsTableTableManager($_db, $_db.studyClips).filter(
        (f) =>
            f.audioBlobHash.sha256.sqlEquals($_itemColumn<String>('sha256')!));

    final cache = $_typedResult.readTableOrNull(_studyClipsRefsTable($_db));
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: cache));
  }
}

class $$StudyAssetBlobsTableFilterComposer
    extends Composer<_$StudyLibraryDatabase, $StudyAssetBlobsTable> {
  $$StudyAssetBlobsTableFilterComposer({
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

  ColumnFilters<bool> get syncedRemote => $composableBuilder(
      column: $table.syncedRemote, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnFilters(column));

  Expression<bool> studyAssetBlobRefsRefs(
      Expression<bool> Function($$StudyAssetBlobRefsTableFilterComposer f) f) {
    final $$StudyAssetBlobRefsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.sha256,
        referencedTable: $db.studyAssetBlobRefs,
        getReferencedColumn: (t) => t.blobSha256,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyAssetBlobRefsTableFilterComposer(
              $db: $db,
              $table: $db.studyAssetBlobRefs,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }

  Expression<bool> studyClipsRefs(
      Expression<bool> Function($$StudyClipsTableFilterComposer f) f) {
    final $$StudyClipsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.sha256,
        referencedTable: $db.studyClips,
        getReferencedColumn: (t) => t.audioBlobHash,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyClipsTableFilterComposer(
              $db: $db,
              $table: $db.studyClips,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$StudyAssetBlobsTableOrderingComposer
    extends Composer<_$StudyLibraryDatabase, $StudyAssetBlobsTable> {
  $$StudyAssetBlobsTableOrderingComposer({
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

  ColumnOrderings<bool> get syncedRemote => $composableBuilder(
      column: $table.syncedRemote,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnOrderings(column));
}

class $$StudyAssetBlobsTableAnnotationComposer
    extends Composer<_$StudyLibraryDatabase, $StudyAssetBlobsTable> {
  $$StudyAssetBlobsTableAnnotationComposer({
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

  GeneratedColumn<bool> get syncedRemote => $composableBuilder(
      column: $table.syncedRemote, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  Expression<T> studyAssetBlobRefsRefs<T extends Object>(
      Expression<T> Function($$StudyAssetBlobRefsTableAnnotationComposer a) f) {
    final $$StudyAssetBlobRefsTableAnnotationComposer composer =
        $composerBuilder(
            composer: this,
            getCurrentColumn: (t) => t.sha256,
            referencedTable: $db.studyAssetBlobRefs,
            getReferencedColumn: (t) => t.blobSha256,
            builder: (joinBuilder,
                    {$addJoinBuilderToRootComposer,
                    $removeJoinBuilderFromRootComposer}) =>
                $$StudyAssetBlobRefsTableAnnotationComposer(
                  $db: $db,
                  $table: $db.studyAssetBlobRefs,
                  $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                  joinBuilder: joinBuilder,
                  $removeJoinBuilderFromRootComposer:
                      $removeJoinBuilderFromRootComposer,
                ));
    return f(composer);
  }

  Expression<T> studyClipsRefs<T extends Object>(
      Expression<T> Function($$StudyClipsTableAnnotationComposer a) f) {
    final $$StudyClipsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.sha256,
        referencedTable: $db.studyClips,
        getReferencedColumn: (t) => t.audioBlobHash,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyClipsTableAnnotationComposer(
              $db: $db,
              $table: $db.studyClips,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$StudyAssetBlobsTableTableManager extends RootTableManager<
    _$StudyLibraryDatabase,
    $StudyAssetBlobsTable,
    StudyAssetBlobRow,
    $$StudyAssetBlobsTableFilterComposer,
    $$StudyAssetBlobsTableOrderingComposer,
    $$StudyAssetBlobsTableAnnotationComposer,
    $$StudyAssetBlobsTableCreateCompanionBuilder,
    $$StudyAssetBlobsTableUpdateCompanionBuilder,
    (StudyAssetBlobRow, $$StudyAssetBlobsTableReferences),
    StudyAssetBlobRow,
    PrefetchHooks Function(
        {bool studyAssetBlobRefsRefs, bool studyClipsRefs})> {
  $$StudyAssetBlobsTableTableManager(
      _$StudyLibraryDatabase db, $StudyAssetBlobsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StudyAssetBlobsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StudyAssetBlobsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StudyAssetBlobsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> sha256 = const Value.absent(),
            Value<String> mimeType = const Value.absent(),
            Value<int> byteSize = const Value.absent(),
            Value<String> localRelPath = const Value.absent(),
            Value<bool> syncedRemote = const Value.absent(),
            Value<int> createdAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              StudyAssetBlobsCompanion(
            sha256: sha256,
            mimeType: mimeType,
            byteSize: byteSize,
            localRelPath: localRelPath,
            syncedRemote: syncedRemote,
            createdAt: createdAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String sha256,
            required String mimeType,
            required int byteSize,
            required String localRelPath,
            Value<bool> syncedRemote = const Value.absent(),
            required int createdAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              StudyAssetBlobsCompanion.insert(
            sha256: sha256,
            mimeType: mimeType,
            byteSize: byteSize,
            localRelPath: localRelPath,
            syncedRemote: syncedRemote,
            createdAt: createdAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$StudyAssetBlobsTable, StudyAssetBlobRow>(
                        table),
                    $$StudyAssetBlobsTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: (
              {studyAssetBlobRefsRefs = false, studyClipsRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [
                if (studyAssetBlobRefsRefs) db.studyAssetBlobRefs,
                if (studyClipsRefs) db.studyClips
              ],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (studyAssetBlobRefsRefs)
                    await $_getPrefetchedDataByColumns<
                            StudyAssetBlobRow,
                            $StudyAssetBlobsTable,
                            StudyAssetBlobRefRow,
                            $StudyAssetBlobRefsTable>(
                        currentTable: table,
                        referencedTable: $$StudyAssetBlobsTableReferences
                            ._studyAssetBlobRefsRefsTable(db),
                        managerFromTypedResult: (p0) =>
                            $$StudyAssetBlobsTableReferences(db, table, p0)
                                .studyAssetBlobRefsRefs,
                        currentColumn: 'sha256',
                        referencedColumn: 'blob_sha256',
                        typedResults: items),
                  if (studyClipsRefs)
                    await $_getPrefetchedDataByColumns<
                            StudyAssetBlobRow,
                            $StudyAssetBlobsTable,
                            StudyClipRow,
                            $StudyClipsTable>(
                        currentTable: table,
                        referencedTable: $$StudyAssetBlobsTableReferences
                            ._studyClipsRefsTable(db),
                        managerFromTypedResult: (p0) =>
                            $$StudyAssetBlobsTableReferences(db, table, p0)
                                .studyClipsRefs,
                        currentColumn: 'sha256',
                        referencedColumn: 'audio_blob_hash',
                        typedResults: items)
                ];
              },
            );
          },
        ));
}

typedef $$StudyAssetBlobsTableProcessedTableManager = ProcessedTableManager<
    _$StudyLibraryDatabase,
    $StudyAssetBlobsTable,
    StudyAssetBlobRow,
    $$StudyAssetBlobsTableFilterComposer,
    $$StudyAssetBlobsTableOrderingComposer,
    $$StudyAssetBlobsTableAnnotationComposer,
    $$StudyAssetBlobsTableCreateCompanionBuilder,
    $$StudyAssetBlobsTableUpdateCompanionBuilder,
    (StudyAssetBlobRow, $$StudyAssetBlobsTableReferences),
    StudyAssetBlobRow,
    PrefetchHooks Function({bool studyAssetBlobRefsRefs, bool studyClipsRefs})>;
typedef $$StudyAssetBlobRefsTableCreateCompanionBuilder
    = StudyAssetBlobRefsCompanion Function({
  required String blobSha256,
  required String ownerKind,
  required String ownerId,
  Value<int> rowid,
});
typedef $$StudyAssetBlobRefsTableUpdateCompanionBuilder
    = StudyAssetBlobRefsCompanion Function({
  Value<String> blobSha256,
  Value<String> ownerKind,
  Value<String> ownerId,
  Value<int> rowid,
});

final class $$StudyAssetBlobRefsTableReferences extends BaseReferences<
    _$StudyLibraryDatabase, $StudyAssetBlobRefsTable, StudyAssetBlobRefRow> {
  $$StudyAssetBlobRefsTableReferences(
      super.$_db, super.$_table, super.$_typedResult);

  static $StudyAssetBlobsTable _blobSha256Table(_$StudyLibraryDatabase db) =>
      db.studyAssetBlobs
          .createAlias('asset_blob_refs__blob_sha256__asset_blobs__sha256');

  $$StudyAssetBlobsTableProcessedTableManager get blobSha256 {
    final $_column = $_itemColumn<String>('blob_sha256')!;

    final manager =
        $$StudyAssetBlobsTableTableManager($_db, $_db.studyAssetBlobs)
            .filter((f) => f.sha256.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_blobSha256Table($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: [item]));
  }
}

class $$StudyAssetBlobRefsTableFilterComposer
    extends Composer<_$StudyLibraryDatabase, $StudyAssetBlobRefsTable> {
  $$StudyAssetBlobRefsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerKind => $composableBuilder(
      column: $table.ownerKind, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get ownerId => $composableBuilder(
      column: $table.ownerId, builder: (column) => ColumnFilters(column));

  $$StudyAssetBlobsTableFilterComposer get blobSha256 {
    final $$StudyAssetBlobsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.blobSha256,
        referencedTable: $db.studyAssetBlobs,
        getReferencedColumn: (t) => t.sha256,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyAssetBlobsTableFilterComposer(
              $db: $db,
              $table: $db.studyAssetBlobs,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$StudyAssetBlobRefsTableOrderingComposer
    extends Composer<_$StudyLibraryDatabase, $StudyAssetBlobRefsTable> {
  $$StudyAssetBlobRefsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerKind => $composableBuilder(
      column: $table.ownerKind, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get ownerId => $composableBuilder(
      column: $table.ownerId, builder: (column) => ColumnOrderings(column));

  $$StudyAssetBlobsTableOrderingComposer get blobSha256 {
    final $$StudyAssetBlobsTableOrderingComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.blobSha256,
        referencedTable: $db.studyAssetBlobs,
        getReferencedColumn: (t) => t.sha256,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyAssetBlobsTableOrderingComposer(
              $db: $db,
              $table: $db.studyAssetBlobs,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$StudyAssetBlobRefsTableAnnotationComposer
    extends Composer<_$StudyLibraryDatabase, $StudyAssetBlobRefsTable> {
  $$StudyAssetBlobRefsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerKind =>
      $composableBuilder(column: $table.ownerKind, builder: (column) => column);

  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  $$StudyAssetBlobsTableAnnotationComposer get blobSha256 {
    final $$StudyAssetBlobsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.blobSha256,
        referencedTable: $db.studyAssetBlobs,
        getReferencedColumn: (t) => t.sha256,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyAssetBlobsTableAnnotationComposer(
              $db: $db,
              $table: $db.studyAssetBlobs,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$StudyAssetBlobRefsTableTableManager extends RootTableManager<
    _$StudyLibraryDatabase,
    $StudyAssetBlobRefsTable,
    StudyAssetBlobRefRow,
    $$StudyAssetBlobRefsTableFilterComposer,
    $$StudyAssetBlobRefsTableOrderingComposer,
    $$StudyAssetBlobRefsTableAnnotationComposer,
    $$StudyAssetBlobRefsTableCreateCompanionBuilder,
    $$StudyAssetBlobRefsTableUpdateCompanionBuilder,
    (StudyAssetBlobRefRow, $$StudyAssetBlobRefsTableReferences),
    StudyAssetBlobRefRow,
    PrefetchHooks Function({bool blobSha256})> {
  $$StudyAssetBlobRefsTableTableManager(
      _$StudyLibraryDatabase db, $StudyAssetBlobRefsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StudyAssetBlobRefsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StudyAssetBlobRefsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StudyAssetBlobRefsTableAnnotationComposer(
                  $db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> blobSha256 = const Value.absent(),
            Value<String> ownerKind = const Value.absent(),
            Value<String> ownerId = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              StudyAssetBlobRefsCompanion(
            blobSha256: blobSha256,
            ownerKind: ownerKind,
            ownerId: ownerId,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String blobSha256,
            required String ownerKind,
            required String ownerId,
            Value<int> rowid = const Value.absent(),
          }) =>
              StudyAssetBlobRefsCompanion.insert(
            blobSha256: blobSha256,
            ownerKind: ownerKind,
            ownerId: ownerId,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$StudyAssetBlobRefsTable, StudyAssetBlobRefRow>(
                        table),
                    $$StudyAssetBlobRefsTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: ({blobSha256 = false}) {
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
                if (blobSha256) {
                  state = state.withJoin(
                    currentTable: table,
                    currentColumn: table.blobSha256,
                    referencedTable: $$StudyAssetBlobRefsTableReferences
                        ._blobSha256Table(db),
                    referencedColumn: $$StudyAssetBlobRefsTableReferences
                        ._blobSha256Table(db)
                        .sha256,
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

typedef $$StudyAssetBlobRefsTableProcessedTableManager = ProcessedTableManager<
    _$StudyLibraryDatabase,
    $StudyAssetBlobRefsTable,
    StudyAssetBlobRefRow,
    $$StudyAssetBlobRefsTableFilterComposer,
    $$StudyAssetBlobRefsTableOrderingComposer,
    $$StudyAssetBlobRefsTableAnnotationComposer,
    $$StudyAssetBlobRefsTableCreateCompanionBuilder,
    $$StudyAssetBlobRefsTableUpdateCompanionBuilder,
    (StudyAssetBlobRefRow, $$StudyAssetBlobRefsTableReferences),
    StudyAssetBlobRefRow,
    PrefetchHooks Function({bool blobSha256})>;
typedef $$StudyClipsTableCreateCompanionBuilder = StudyClipsCompanion Function({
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
typedef $$StudyClipsTableUpdateCompanionBuilder = StudyClipsCompanion Function({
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

final class $$StudyClipsTableReferences extends BaseReferences<
    _$StudyLibraryDatabase, $StudyClipsTable, StudyClipRow> {
  $$StudyClipsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $StudyAssetBlobsTable _audioBlobHashTable(_$StudyLibraryDatabase db) =>
      db.studyAssetBlobs
          .createAlias('clips__audio_blob_hash__asset_blobs__sha256');

  $$StudyAssetBlobsTableProcessedTableManager get audioBlobHash {
    final $_column = $_itemColumn<String>('audio_blob_hash')!;

    final manager =
        $$StudyAssetBlobsTableTableManager($_db, $_db.studyAssetBlobs)
            .filter((f) => f.sha256.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_audioBlobHashTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: [item]));
  }
}

class $$StudyClipsTableFilterComposer
    extends Composer<_$StudyLibraryDatabase, $StudyClipsTable> {
  $$StudyClipsTableFilterComposer({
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

  $$StudyAssetBlobsTableFilterComposer get audioBlobHash {
    final $$StudyAssetBlobsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.audioBlobHash,
        referencedTable: $db.studyAssetBlobs,
        getReferencedColumn: (t) => t.sha256,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyAssetBlobsTableFilterComposer(
              $db: $db,
              $table: $db.studyAssetBlobs,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$StudyClipsTableOrderingComposer
    extends Composer<_$StudyLibraryDatabase, $StudyClipsTable> {
  $$StudyClipsTableOrderingComposer({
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

  $$StudyAssetBlobsTableOrderingComposer get audioBlobHash {
    final $$StudyAssetBlobsTableOrderingComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.audioBlobHash,
        referencedTable: $db.studyAssetBlobs,
        getReferencedColumn: (t) => t.sha256,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyAssetBlobsTableOrderingComposer(
              $db: $db,
              $table: $db.studyAssetBlobs,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$StudyClipsTableAnnotationComposer
    extends Composer<_$StudyLibraryDatabase, $StudyClipsTable> {
  $$StudyClipsTableAnnotationComposer({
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

  $$StudyAssetBlobsTableAnnotationComposer get audioBlobHash {
    final $$StudyAssetBlobsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.audioBlobHash,
        referencedTable: $db.studyAssetBlobs,
        getReferencedColumn: (t) => t.sha256,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyAssetBlobsTableAnnotationComposer(
              $db: $db,
              $table: $db.studyAssetBlobs,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$StudyClipsTableTableManager extends RootTableManager<
    _$StudyLibraryDatabase,
    $StudyClipsTable,
    StudyClipRow,
    $$StudyClipsTableFilterComposer,
    $$StudyClipsTableOrderingComposer,
    $$StudyClipsTableAnnotationComposer,
    $$StudyClipsTableCreateCompanionBuilder,
    $$StudyClipsTableUpdateCompanionBuilder,
    (StudyClipRow, $$StudyClipsTableReferences),
    StudyClipRow,
    PrefetchHooks Function({bool audioBlobHash})> {
  $$StudyClipsTableTableManager(
      _$StudyLibraryDatabase db, $StudyClipsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StudyClipsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StudyClipsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StudyClipsTableAnnotationComposer($db: db, $table: table),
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
              StudyClipsCompanion(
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
              StudyClipsCompanion.insert(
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
                    e.readTable<$StudyClipsTable, StudyClipRow>(table),
                    $$StudyClipsTableReferences(db, table, e)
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
                        $$StudyClipsTableReferences._audioBlobHashTable(db),
                    referencedColumn: $$StudyClipsTableReferences
                        ._audioBlobHashTable(db)
                        .sha256,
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

typedef $$StudyClipsTableProcessedTableManager = ProcessedTableManager<
    _$StudyLibraryDatabase,
    $StudyClipsTable,
    StudyClipRow,
    $$StudyClipsTableFilterComposer,
    $$StudyClipsTableOrderingComposer,
    $$StudyClipsTableAnnotationComposer,
    $$StudyClipsTableCreateCompanionBuilder,
    $$StudyClipsTableUpdateCompanionBuilder,
    (StudyClipRow, $$StudyClipsTableReferences),
    StudyClipRow,
    PrefetchHooks Function({bool audioBlobHash})>;
typedef $$StudyFlashcardsTableCreateCompanionBuilder = StudyFlashcardsCompanion
    Function({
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
typedef $$StudyFlashcardsTableUpdateCompanionBuilder = StudyFlashcardsCompanion
    Function({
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

final class $$StudyFlashcardsTableReferences extends BaseReferences<
    _$StudyLibraryDatabase, $StudyFlashcardsTable, StudyFlashcardRow> {
  $$StudyFlashcardsTableReferences(
      super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$StudyReviewLogsTable, List<StudyReviewLogRow>>
      _studyReviewLogsRefsTable(_$StudyLibraryDatabase db) =>
          MultiTypedResultKey.fromTable(db.studyReviewLogs,
              aliasName: 'flashcards__id__review_logs__card_id');

  $$StudyReviewLogsTableProcessedTableManager get studyReviewLogsRefs {
    final manager =
        $$StudyReviewLogsTableTableManager($_db, $_db.studyReviewLogs)
            .filter((f) => f.cardId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache =
        $_typedResult.readTableOrNull(_studyReviewLogsRefsTable($_db));
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: cache));
  }
}

class $$StudyFlashcardsTableFilterComposer
    extends Composer<_$StudyLibraryDatabase, $StudyFlashcardsTable> {
  $$StudyFlashcardsTableFilterComposer({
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

  Expression<bool> studyReviewLogsRefs(
      Expression<bool> Function($$StudyReviewLogsTableFilterComposer f) f) {
    final $$StudyReviewLogsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.id,
        referencedTable: $db.studyReviewLogs,
        getReferencedColumn: (t) => t.cardId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyReviewLogsTableFilterComposer(
              $db: $db,
              $table: $db.studyReviewLogs,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$StudyFlashcardsTableOrderingComposer
    extends Composer<_$StudyLibraryDatabase, $StudyFlashcardsTable> {
  $$StudyFlashcardsTableOrderingComposer({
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

class $$StudyFlashcardsTableAnnotationComposer
    extends Composer<_$StudyLibraryDatabase, $StudyFlashcardsTable> {
  $$StudyFlashcardsTableAnnotationComposer({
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

  Expression<T> studyReviewLogsRefs<T extends Object>(
      Expression<T> Function($$StudyReviewLogsTableAnnotationComposer a) f) {
    final $$StudyReviewLogsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.id,
        referencedTable: $db.studyReviewLogs,
        getReferencedColumn: (t) => t.cardId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyReviewLogsTableAnnotationComposer(
              $db: $db,
              $table: $db.studyReviewLogs,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$StudyFlashcardsTableTableManager extends RootTableManager<
    _$StudyLibraryDatabase,
    $StudyFlashcardsTable,
    StudyFlashcardRow,
    $$StudyFlashcardsTableFilterComposer,
    $$StudyFlashcardsTableOrderingComposer,
    $$StudyFlashcardsTableAnnotationComposer,
    $$StudyFlashcardsTableCreateCompanionBuilder,
    $$StudyFlashcardsTableUpdateCompanionBuilder,
    (StudyFlashcardRow, $$StudyFlashcardsTableReferences),
    StudyFlashcardRow,
    PrefetchHooks Function({bool studyReviewLogsRefs})> {
  $$StudyFlashcardsTableTableManager(
      _$StudyLibraryDatabase db, $StudyFlashcardsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StudyFlashcardsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StudyFlashcardsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StudyFlashcardsTableAnnotationComposer($db: db, $table: table),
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
              StudyFlashcardsCompanion(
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
              StudyFlashcardsCompanion.insert(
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
                    e.readTable<$StudyFlashcardsTable, StudyFlashcardRow>(
                        table),
                    $$StudyFlashcardsTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: ({studyReviewLogsRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [
                if (studyReviewLogsRefs) db.studyReviewLogs
              ],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (studyReviewLogsRefs)
                    await $_getPrefetchedDataByColumns<
                            StudyFlashcardRow,
                            $StudyFlashcardsTable,
                            StudyReviewLogRow,
                            $StudyReviewLogsTable>(
                        currentTable: table,
                        referencedTable: $$StudyFlashcardsTableReferences
                            ._studyReviewLogsRefsTable(db),
                        managerFromTypedResult: (p0) =>
                            $$StudyFlashcardsTableReferences(db, table, p0)
                                .studyReviewLogsRefs,
                        currentColumn: 'id',
                        referencedColumn: 'card_id',
                        typedResults: items)
                ];
              },
            );
          },
        ));
}

typedef $$StudyFlashcardsTableProcessedTableManager = ProcessedTableManager<
    _$StudyLibraryDatabase,
    $StudyFlashcardsTable,
    StudyFlashcardRow,
    $$StudyFlashcardsTableFilterComposer,
    $$StudyFlashcardsTableOrderingComposer,
    $$StudyFlashcardsTableAnnotationComposer,
    $$StudyFlashcardsTableCreateCompanionBuilder,
    $$StudyFlashcardsTableUpdateCompanionBuilder,
    (StudyFlashcardRow, $$StudyFlashcardsTableReferences),
    StudyFlashcardRow,
    PrefetchHooks Function({bool studyReviewLogsRefs})>;
typedef $$StudyDictationItemsTableCreateCompanionBuilder
    = StudyDictationItemsCompanion Function({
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
typedef $$StudyDictationItemsTableUpdateCompanionBuilder
    = StudyDictationItemsCompanion Function({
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

final class $$StudyDictationItemsTableReferences extends BaseReferences<
    _$StudyLibraryDatabase, $StudyDictationItemsTable, StudyDictationItemRow> {
  $$StudyDictationItemsTableReferences(
      super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$StudyReviewLogsTable, List<StudyReviewLogRow>>
      _studyReviewLogsRefsTable(_$StudyLibraryDatabase db) =>
          MultiTypedResultKey.fromTable(db.studyReviewLogs,
              aliasName: 'dictation_items__id__review_logs__dictation_item_id');

  $$StudyReviewLogsTableProcessedTableManager get studyReviewLogsRefs {
    final manager =
        $$StudyReviewLogsTableTableManager($_db, $_db.studyReviewLogs).filter(
            (f) => f.dictationItemId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache =
        $_typedResult.readTableOrNull(_studyReviewLogsRefsTable($_db));
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: cache));
  }
}

class $$StudyDictationItemsTableFilterComposer
    extends Composer<_$StudyLibraryDatabase, $StudyDictationItemsTable> {
  $$StudyDictationItemsTableFilterComposer({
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

  Expression<bool> studyReviewLogsRefs(
      Expression<bool> Function($$StudyReviewLogsTableFilterComposer f) f) {
    final $$StudyReviewLogsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.id,
        referencedTable: $db.studyReviewLogs,
        getReferencedColumn: (t) => t.dictationItemId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyReviewLogsTableFilterComposer(
              $db: $db,
              $table: $db.studyReviewLogs,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$StudyDictationItemsTableOrderingComposer
    extends Composer<_$StudyLibraryDatabase, $StudyDictationItemsTable> {
  $$StudyDictationItemsTableOrderingComposer({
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

class $$StudyDictationItemsTableAnnotationComposer
    extends Composer<_$StudyLibraryDatabase, $StudyDictationItemsTable> {
  $$StudyDictationItemsTableAnnotationComposer({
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

  Expression<T> studyReviewLogsRefs<T extends Object>(
      Expression<T> Function($$StudyReviewLogsTableAnnotationComposer a) f) {
    final $$StudyReviewLogsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.id,
        referencedTable: $db.studyReviewLogs,
        getReferencedColumn: (t) => t.dictationItemId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyReviewLogsTableAnnotationComposer(
              $db: $db,
              $table: $db.studyReviewLogs,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$StudyDictationItemsTableTableManager extends RootTableManager<
    _$StudyLibraryDatabase,
    $StudyDictationItemsTable,
    StudyDictationItemRow,
    $$StudyDictationItemsTableFilterComposer,
    $$StudyDictationItemsTableOrderingComposer,
    $$StudyDictationItemsTableAnnotationComposer,
    $$StudyDictationItemsTableCreateCompanionBuilder,
    $$StudyDictationItemsTableUpdateCompanionBuilder,
    (StudyDictationItemRow, $$StudyDictationItemsTableReferences),
    StudyDictationItemRow,
    PrefetchHooks Function({bool studyReviewLogsRefs})> {
  $$StudyDictationItemsTableTableManager(
      _$StudyLibraryDatabase db, $StudyDictationItemsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StudyDictationItemsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StudyDictationItemsTableOrderingComposer(
                  $db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StudyDictationItemsTableAnnotationComposer(
                  $db: db, $table: table),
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
              StudyDictationItemsCompanion(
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
              StudyDictationItemsCompanion.insert(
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
                    e.readTable<$StudyDictationItemsTable,
                        StudyDictationItemRow>(table),
                    $$StudyDictationItemsTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: ({studyReviewLogsRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [
                if (studyReviewLogsRefs) db.studyReviewLogs
              ],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (studyReviewLogsRefs)
                    await $_getPrefetchedDataByColumns<
                            StudyDictationItemRow,
                            $StudyDictationItemsTable,
                            StudyReviewLogRow,
                            $StudyReviewLogsTable>(
                        currentTable: table,
                        referencedTable: $$StudyDictationItemsTableReferences
                            ._studyReviewLogsRefsTable(db),
                        managerFromTypedResult: (p0) =>
                            $$StudyDictationItemsTableReferences(db, table, p0)
                                .studyReviewLogsRefs,
                        currentColumn: 'id',
                        referencedColumn: 'dictation_item_id',
                        typedResults: items)
                ];
              },
            );
          },
        ));
}

typedef $$StudyDictationItemsTableProcessedTableManager = ProcessedTableManager<
    _$StudyLibraryDatabase,
    $StudyDictationItemsTable,
    StudyDictationItemRow,
    $$StudyDictationItemsTableFilterComposer,
    $$StudyDictationItemsTableOrderingComposer,
    $$StudyDictationItemsTableAnnotationComposer,
    $$StudyDictationItemsTableCreateCompanionBuilder,
    $$StudyDictationItemsTableUpdateCompanionBuilder,
    (StudyDictationItemRow, $$StudyDictationItemsTableReferences),
    StudyDictationItemRow,
    PrefetchHooks Function({bool studyReviewLogsRefs})>;
typedef $$StudyReviewLogsTableCreateCompanionBuilder = StudyReviewLogsCompanion
    Function({
  required String id,
  required String targetKind,
  Value<String?> cardId,
  Value<String?> dictationItemId,
  required String sourceModule,
  required int rating,
  Value<int?> elapsedMs,
  required int reviewedAt,
  Value<int> rowid,
});
typedef $$StudyReviewLogsTableUpdateCompanionBuilder = StudyReviewLogsCompanion
    Function({
  Value<String> id,
  Value<String> targetKind,
  Value<String?> cardId,
  Value<String?> dictationItemId,
  Value<String> sourceModule,
  Value<int> rating,
  Value<int?> elapsedMs,
  Value<int> reviewedAt,
  Value<int> rowid,
});

final class $$StudyReviewLogsTableReferences extends BaseReferences<
    _$StudyLibraryDatabase, $StudyReviewLogsTable, StudyReviewLogRow> {
  $$StudyReviewLogsTableReferences(
      super.$_db, super.$_table, super.$_typedResult);

  static $StudyFlashcardsTable _cardIdTable(_$StudyLibraryDatabase db) =>
      db.studyFlashcards.createAlias('review_logs__card_id__flashcards__id');

  $$StudyFlashcardsTableProcessedTableManager? get cardId {
    final $_column = $_itemColumn<String>('card_id');
    if ($_column == null) return null;
    final manager =
        $$StudyFlashcardsTableTableManager($_db, $_db.studyFlashcards)
            .filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_cardIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: [item]));
  }

  static $StudyDictationItemsTable _dictationItemIdTable(
          _$StudyLibraryDatabase db) =>
      db.studyDictationItems
          .createAlias('review_logs__dictation_item_id__dictation_items__id');

  $$StudyDictationItemsTableProcessedTableManager? get dictationItemId {
    final $_column = $_itemColumn<String>('dictation_item_id');
    if ($_column == null) return null;
    final manager =
        $$StudyDictationItemsTableTableManager($_db, $_db.studyDictationItems)
            .filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_dictationItemIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: [item]));
  }
}

class $$StudyReviewLogsTableFilterComposer
    extends Composer<_$StudyLibraryDatabase, $StudyReviewLogsTable> {
  $$StudyReviewLogsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get targetKind => $composableBuilder(
      column: $table.targetKind, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get sourceModule => $composableBuilder(
      column: $table.sourceModule, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get rating => $composableBuilder(
      column: $table.rating, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get elapsedMs => $composableBuilder(
      column: $table.elapsedMs, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get reviewedAt => $composableBuilder(
      column: $table.reviewedAt, builder: (column) => ColumnFilters(column));

  $$StudyFlashcardsTableFilterComposer get cardId {
    final $$StudyFlashcardsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.cardId,
        referencedTable: $db.studyFlashcards,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyFlashcardsTableFilterComposer(
              $db: $db,
              $table: $db.studyFlashcards,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }

  $$StudyDictationItemsTableFilterComposer get dictationItemId {
    final $$StudyDictationItemsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.dictationItemId,
        referencedTable: $db.studyDictationItems,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyDictationItemsTableFilterComposer(
              $db: $db,
              $table: $db.studyDictationItems,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$StudyReviewLogsTableOrderingComposer
    extends Composer<_$StudyLibraryDatabase, $StudyReviewLogsTable> {
  $$StudyReviewLogsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get targetKind => $composableBuilder(
      column: $table.targetKind, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get sourceModule => $composableBuilder(
      column: $table.sourceModule,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get rating => $composableBuilder(
      column: $table.rating, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get elapsedMs => $composableBuilder(
      column: $table.elapsedMs, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get reviewedAt => $composableBuilder(
      column: $table.reviewedAt, builder: (column) => ColumnOrderings(column));

  $$StudyFlashcardsTableOrderingComposer get cardId {
    final $$StudyFlashcardsTableOrderingComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.cardId,
        referencedTable: $db.studyFlashcards,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyFlashcardsTableOrderingComposer(
              $db: $db,
              $table: $db.studyFlashcards,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }

  $$StudyDictationItemsTableOrderingComposer get dictationItemId {
    final $$StudyDictationItemsTableOrderingComposer composer =
        $composerBuilder(
            composer: this,
            getCurrentColumn: (t) => t.dictationItemId,
            referencedTable: $db.studyDictationItems,
            getReferencedColumn: (t) => t.id,
            builder: (joinBuilder,
                    {$addJoinBuilderToRootComposer,
                    $removeJoinBuilderFromRootComposer}) =>
                $$StudyDictationItemsTableOrderingComposer(
                  $db: $db,
                  $table: $db.studyDictationItems,
                  $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                  joinBuilder: joinBuilder,
                  $removeJoinBuilderFromRootComposer:
                      $removeJoinBuilderFromRootComposer,
                ));
    return composer;
  }
}

class $$StudyReviewLogsTableAnnotationComposer
    extends Composer<_$StudyLibraryDatabase, $StudyReviewLogsTable> {
  $$StudyReviewLogsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get targetKind => $composableBuilder(
      column: $table.targetKind, builder: (column) => column);

  GeneratedColumn<String> get sourceModule => $composableBuilder(
      column: $table.sourceModule, builder: (column) => column);

  GeneratedColumn<int> get rating =>
      $composableBuilder(column: $table.rating, builder: (column) => column);

  GeneratedColumn<int> get elapsedMs =>
      $composableBuilder(column: $table.elapsedMs, builder: (column) => column);

  GeneratedColumn<int> get reviewedAt => $composableBuilder(
      column: $table.reviewedAt, builder: (column) => column);

  $$StudyFlashcardsTableAnnotationComposer get cardId {
    final $$StudyFlashcardsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.cardId,
        referencedTable: $db.studyFlashcards,
        getReferencedColumn: (t) => t.id,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$StudyFlashcardsTableAnnotationComposer(
              $db: $db,
              $table: $db.studyFlashcards,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }

  $$StudyDictationItemsTableAnnotationComposer get dictationItemId {
    final $$StudyDictationItemsTableAnnotationComposer composer =
        $composerBuilder(
            composer: this,
            getCurrentColumn: (t) => t.dictationItemId,
            referencedTable: $db.studyDictationItems,
            getReferencedColumn: (t) => t.id,
            builder: (joinBuilder,
                    {$addJoinBuilderToRootComposer,
                    $removeJoinBuilderFromRootComposer}) =>
                $$StudyDictationItemsTableAnnotationComposer(
                  $db: $db,
                  $table: $db.studyDictationItems,
                  $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                  joinBuilder: joinBuilder,
                  $removeJoinBuilderFromRootComposer:
                      $removeJoinBuilderFromRootComposer,
                ));
    return composer;
  }
}

class $$StudyReviewLogsTableTableManager extends RootTableManager<
    _$StudyLibraryDatabase,
    $StudyReviewLogsTable,
    StudyReviewLogRow,
    $$StudyReviewLogsTableFilterComposer,
    $$StudyReviewLogsTableOrderingComposer,
    $$StudyReviewLogsTableAnnotationComposer,
    $$StudyReviewLogsTableCreateCompanionBuilder,
    $$StudyReviewLogsTableUpdateCompanionBuilder,
    (StudyReviewLogRow, $$StudyReviewLogsTableReferences),
    StudyReviewLogRow,
    PrefetchHooks Function({bool cardId, bool dictationItemId})> {
  $$StudyReviewLogsTableTableManager(
      _$StudyLibraryDatabase db, $StudyReviewLogsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StudyReviewLogsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StudyReviewLogsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StudyReviewLogsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String> targetKind = const Value.absent(),
            Value<String?> cardId = const Value.absent(),
            Value<String?> dictationItemId = const Value.absent(),
            Value<String> sourceModule = const Value.absent(),
            Value<int> rating = const Value.absent(),
            Value<int?> elapsedMs = const Value.absent(),
            Value<int> reviewedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              StudyReviewLogsCompanion(
            id: id,
            targetKind: targetKind,
            cardId: cardId,
            dictationItemId: dictationItemId,
            sourceModule: sourceModule,
            rating: rating,
            elapsedMs: elapsedMs,
            reviewedAt: reviewedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String id,
            required String targetKind,
            Value<String?> cardId = const Value.absent(),
            Value<String?> dictationItemId = const Value.absent(),
            required String sourceModule,
            required int rating,
            Value<int?> elapsedMs = const Value.absent(),
            required int reviewedAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              StudyReviewLogsCompanion.insert(
            id: id,
            targetKind: targetKind,
            cardId: cardId,
            dictationItemId: dictationItemId,
            sourceModule: sourceModule,
            rating: rating,
            elapsedMs: elapsedMs,
            reviewedAt: reviewedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$StudyReviewLogsTable, StudyReviewLogRow>(
                        table),
                    $$StudyReviewLogsTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: ({cardId = false, dictationItemId = false}) {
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
                        $$StudyReviewLogsTableReferences._cardIdTable(db),
                    referencedColumn:
                        $$StudyReviewLogsTableReferences._cardIdTable(db).id,
                  ) as T;
                }
                if (dictationItemId) {
                  state = state.withJoin(
                    currentTable: table,
                    currentColumn: table.dictationItemId,
                    referencedTable: $$StudyReviewLogsTableReferences
                        ._dictationItemIdTable(db),
                    referencedColumn: $$StudyReviewLogsTableReferences
                        ._dictationItemIdTable(db)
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

typedef $$StudyReviewLogsTableProcessedTableManager = ProcessedTableManager<
    _$StudyLibraryDatabase,
    $StudyReviewLogsTable,
    StudyReviewLogRow,
    $$StudyReviewLogsTableFilterComposer,
    $$StudyReviewLogsTableOrderingComposer,
    $$StudyReviewLogsTableAnnotationComposer,
    $$StudyReviewLogsTableCreateCompanionBuilder,
    $$StudyReviewLogsTableUpdateCompanionBuilder,
    (StudyReviewLogRow, $$StudyReviewLogsTableReferences),
    StudyReviewLogRow,
    PrefetchHooks Function({bool cardId, bool dictationItemId})>;
typedef $$StudyLanguageProfilesTableCreateCompanionBuilder
    = StudyLanguageProfilesCompanion Function({
  required String languageCode,
  required String levelLabel,
  Value<bool> packInstalled,
  Value<String?> packVersion,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$StudyLanguageProfilesTableUpdateCompanionBuilder
    = StudyLanguageProfilesCompanion Function({
  Value<String> languageCode,
  Value<String> levelLabel,
  Value<bool> packInstalled,
  Value<String?> packVersion,
  Value<int> updatedAt,
  Value<int> rowid,
});

class $$StudyLanguageProfilesTableFilterComposer
    extends Composer<_$StudyLibraryDatabase, $StudyLanguageProfilesTable> {
  $$StudyLanguageProfilesTableFilterComposer({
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

  ColumnFilters<bool> get packInstalled => $composableBuilder(
      column: $table.packInstalled, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get packVersion => $composableBuilder(
      column: $table.packVersion, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));
}

class $$StudyLanguageProfilesTableOrderingComposer
    extends Composer<_$StudyLibraryDatabase, $StudyLanguageProfilesTable> {
  $$StudyLanguageProfilesTableOrderingComposer({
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

  ColumnOrderings<bool> get packInstalled => $composableBuilder(
      column: $table.packInstalled,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get packVersion => $composableBuilder(
      column: $table.packVersion, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));
}

class $$StudyLanguageProfilesTableAnnotationComposer
    extends Composer<_$StudyLibraryDatabase, $StudyLanguageProfilesTable> {
  $$StudyLanguageProfilesTableAnnotationComposer({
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

  GeneratedColumn<bool> get packInstalled => $composableBuilder(
      column: $table.packInstalled, builder: (column) => column);

  GeneratedColumn<String> get packVersion => $composableBuilder(
      column: $table.packVersion, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$StudyLanguageProfilesTableTableManager extends RootTableManager<
    _$StudyLibraryDatabase,
    $StudyLanguageProfilesTable,
    StudyLanguageProfileRow,
    $$StudyLanguageProfilesTableFilterComposer,
    $$StudyLanguageProfilesTableOrderingComposer,
    $$StudyLanguageProfilesTableAnnotationComposer,
    $$StudyLanguageProfilesTableCreateCompanionBuilder,
    $$StudyLanguageProfilesTableUpdateCompanionBuilder,
    (
      StudyLanguageProfileRow,
      BaseReferences<_$StudyLibraryDatabase, $StudyLanguageProfilesTable,
          StudyLanguageProfileRow>
    ),
    StudyLanguageProfileRow,
    PrefetchHooks Function()> {
  $$StudyLanguageProfilesTableTableManager(
      _$StudyLibraryDatabase db, $StudyLanguageProfilesTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StudyLanguageProfilesTableFilterComposer(
                  $db: db, $table: table),
          createOrderingComposer: () =>
              $$StudyLanguageProfilesTableOrderingComposer(
                  $db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StudyLanguageProfilesTableAnnotationComposer(
                  $db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> languageCode = const Value.absent(),
            Value<String> levelLabel = const Value.absent(),
            Value<bool> packInstalled = const Value.absent(),
            Value<String?> packVersion = const Value.absent(),
            Value<int> updatedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              StudyLanguageProfilesCompanion(
            languageCode: languageCode,
            levelLabel: levelLabel,
            packInstalled: packInstalled,
            packVersion: packVersion,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String languageCode,
            required String levelLabel,
            Value<bool> packInstalled = const Value.absent(),
            Value<String?> packVersion = const Value.absent(),
            required int updatedAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              StudyLanguageProfilesCompanion.insert(
            languageCode: languageCode,
            levelLabel: levelLabel,
            packInstalled: packInstalled,
            packVersion: packVersion,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$StudyLanguageProfilesTable,
                        StudyLanguageProfileRow>(table),
                    BaseReferences<
                        _$StudyLibraryDatabase,
                        $StudyLanguageProfilesTable,
                        StudyLanguageProfileRow>(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$StudyLanguageProfilesTableProcessedTableManager
    = ProcessedTableManager<
        _$StudyLibraryDatabase,
        $StudyLanguageProfilesTable,
        StudyLanguageProfileRow,
        $$StudyLanguageProfilesTableFilterComposer,
        $$StudyLanguageProfilesTableOrderingComposer,
        $$StudyLanguageProfilesTableAnnotationComposer,
        $$StudyLanguageProfilesTableCreateCompanionBuilder,
        $$StudyLanguageProfilesTableUpdateCompanionBuilder,
        (
          StudyLanguageProfileRow,
          BaseReferences<_$StudyLibraryDatabase, $StudyLanguageProfilesTable,
              StudyLanguageProfileRow>
        ),
        StudyLanguageProfileRow,
        PrefetchHooks Function()>;
typedef $$StudyLibrarySettingsTableCreateCompanionBuilder
    = StudyLibrarySettingsCompanion Function({
  required String key,
  required String valueJson,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$StudyLibrarySettingsTableUpdateCompanionBuilder
    = StudyLibrarySettingsCompanion Function({
  Value<String> key,
  Value<String> valueJson,
  Value<int> updatedAt,
  Value<int> rowid,
});

class $$StudyLibrarySettingsTableFilterComposer
    extends Composer<_$StudyLibraryDatabase, $StudyLibrarySettingsTable> {
  $$StudyLibrarySettingsTableFilterComposer({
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

class $$StudyLibrarySettingsTableOrderingComposer
    extends Composer<_$StudyLibraryDatabase, $StudyLibrarySettingsTable> {
  $$StudyLibrarySettingsTableOrderingComposer({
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

class $$StudyLibrarySettingsTableAnnotationComposer
    extends Composer<_$StudyLibraryDatabase, $StudyLibrarySettingsTable> {
  $$StudyLibrarySettingsTableAnnotationComposer({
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

class $$StudyLibrarySettingsTableTableManager extends RootTableManager<
    _$StudyLibraryDatabase,
    $StudyLibrarySettingsTable,
    StudyLibrarySettingRow,
    $$StudyLibrarySettingsTableFilterComposer,
    $$StudyLibrarySettingsTableOrderingComposer,
    $$StudyLibrarySettingsTableAnnotationComposer,
    $$StudyLibrarySettingsTableCreateCompanionBuilder,
    $$StudyLibrarySettingsTableUpdateCompanionBuilder,
    (
      StudyLibrarySettingRow,
      BaseReferences<_$StudyLibraryDatabase, $StudyLibrarySettingsTable,
          StudyLibrarySettingRow>
    ),
    StudyLibrarySettingRow,
    PrefetchHooks Function()> {
  $$StudyLibrarySettingsTableTableManager(
      _$StudyLibraryDatabase db, $StudyLibrarySettingsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StudyLibrarySettingsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StudyLibrarySettingsTableOrderingComposer(
                  $db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StudyLibrarySettingsTableAnnotationComposer(
                  $db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> key = const Value.absent(),
            Value<String> valueJson = const Value.absent(),
            Value<int> updatedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              StudyLibrarySettingsCompanion(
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
              StudyLibrarySettingsCompanion.insert(
            key: key,
            valueJson: valueJson,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$StudyLibrarySettingsTable,
                        StudyLibrarySettingRow>(table),
                    BaseReferences<
                        _$StudyLibraryDatabase,
                        $StudyLibrarySettingsTable,
                        StudyLibrarySettingRow>(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$StudyLibrarySettingsTableProcessedTableManager
    = ProcessedTableManager<
        _$StudyLibraryDatabase,
        $StudyLibrarySettingsTable,
        StudyLibrarySettingRow,
        $$StudyLibrarySettingsTableFilterComposer,
        $$StudyLibrarySettingsTableOrderingComposer,
        $$StudyLibrarySettingsTableAnnotationComposer,
        $$StudyLibrarySettingsTableCreateCompanionBuilder,
        $$StudyLibrarySettingsTableUpdateCompanionBuilder,
        (
          StudyLibrarySettingRow,
          BaseReferences<_$StudyLibraryDatabase, $StudyLibrarySettingsTable,
              StudyLibrarySettingRow>
        ),
        StudyLibrarySettingRow,
        PrefetchHooks Function()>;
typedef $$StudyPersonalFamiliaritiesTableCreateCompanionBuilder
    = StudyPersonalFamiliaritiesCompanion Function({
  required String languageCode,
  required String lemma,
  required String state,
  required String source,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$StudyPersonalFamiliaritiesTableUpdateCompanionBuilder
    = StudyPersonalFamiliaritiesCompanion Function({
  Value<String> languageCode,
  Value<String> lemma,
  Value<String> state,
  Value<String> source,
  Value<int> updatedAt,
  Value<int> rowid,
});

class $$StudyPersonalFamiliaritiesTableFilterComposer
    extends Composer<_$StudyLibraryDatabase, $StudyPersonalFamiliaritiesTable> {
  $$StudyPersonalFamiliaritiesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get languageCode => $composableBuilder(
      column: $table.languageCode, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get lemma => $composableBuilder(
      column: $table.lemma, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get state => $composableBuilder(
      column: $table.state, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get source => $composableBuilder(
      column: $table.source, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));
}

class $$StudyPersonalFamiliaritiesTableOrderingComposer
    extends Composer<_$StudyLibraryDatabase, $StudyPersonalFamiliaritiesTable> {
  $$StudyPersonalFamiliaritiesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get languageCode => $composableBuilder(
      column: $table.languageCode,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get lemma => $composableBuilder(
      column: $table.lemma, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get state => $composableBuilder(
      column: $table.state, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get source => $composableBuilder(
      column: $table.source, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));
}

class $$StudyPersonalFamiliaritiesTableAnnotationComposer
    extends Composer<_$StudyLibraryDatabase, $StudyPersonalFamiliaritiesTable> {
  $$StudyPersonalFamiliaritiesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get languageCode => $composableBuilder(
      column: $table.languageCode, builder: (column) => column);

  GeneratedColumn<String> get lemma =>
      $composableBuilder(column: $table.lemma, builder: (column) => column);

  GeneratedColumn<String> get state =>
      $composableBuilder(column: $table.state, builder: (column) => column);

  GeneratedColumn<String> get source =>
      $composableBuilder(column: $table.source, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$StudyPersonalFamiliaritiesTableTableManager extends RootTableManager<
    _$StudyLibraryDatabase,
    $StudyPersonalFamiliaritiesTable,
    StudyPersonalFamiliarityRow,
    $$StudyPersonalFamiliaritiesTableFilterComposer,
    $$StudyPersonalFamiliaritiesTableOrderingComposer,
    $$StudyPersonalFamiliaritiesTableAnnotationComposer,
    $$StudyPersonalFamiliaritiesTableCreateCompanionBuilder,
    $$StudyPersonalFamiliaritiesTableUpdateCompanionBuilder,
    (
      StudyPersonalFamiliarityRow,
      BaseReferences<_$StudyLibraryDatabase, $StudyPersonalFamiliaritiesTable,
          StudyPersonalFamiliarityRow>
    ),
    StudyPersonalFamiliarityRow,
    PrefetchHooks Function()> {
  $$StudyPersonalFamiliaritiesTableTableManager(
      _$StudyLibraryDatabase db, $StudyPersonalFamiliaritiesTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StudyPersonalFamiliaritiesTableFilterComposer(
                  $db: db, $table: table),
          createOrderingComposer: () =>
              $$StudyPersonalFamiliaritiesTableOrderingComposer(
                  $db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StudyPersonalFamiliaritiesTableAnnotationComposer(
                  $db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> languageCode = const Value.absent(),
            Value<String> lemma = const Value.absent(),
            Value<String> state = const Value.absent(),
            Value<String> source = const Value.absent(),
            Value<int> updatedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              StudyPersonalFamiliaritiesCompanion(
            languageCode: languageCode,
            lemma: lemma,
            state: state,
            source: source,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String languageCode,
            required String lemma,
            required String state,
            required String source,
            required int updatedAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              StudyPersonalFamiliaritiesCompanion.insert(
            languageCode: languageCode,
            lemma: lemma,
            state: state,
            source: source,
            updatedAt: updatedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$StudyPersonalFamiliaritiesTable,
                        StudyPersonalFamiliarityRow>(table),
                    BaseReferences<
                        _$StudyLibraryDatabase,
                        $StudyPersonalFamiliaritiesTable,
                        StudyPersonalFamiliarityRow>(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$StudyPersonalFamiliaritiesTableProcessedTableManager
    = ProcessedTableManager<
        _$StudyLibraryDatabase,
        $StudyPersonalFamiliaritiesTable,
        StudyPersonalFamiliarityRow,
        $$StudyPersonalFamiliaritiesTableFilterComposer,
        $$StudyPersonalFamiliaritiesTableOrderingComposer,
        $$StudyPersonalFamiliaritiesTableAnnotationComposer,
        $$StudyPersonalFamiliaritiesTableCreateCompanionBuilder,
        $$StudyPersonalFamiliaritiesTableUpdateCompanionBuilder,
        (
          StudyPersonalFamiliarityRow,
          BaseReferences<_$StudyLibraryDatabase,
              $StudyPersonalFamiliaritiesTable, StudyPersonalFamiliarityRow>
        ),
        StudyPersonalFamiliarityRow,
        PrefetchHooks Function()>;
typedef $$StudyCueGlossCacheTableCreateCompanionBuilder
    = StudyCueGlossCacheCompanion Function({
  required String revisionKey,
  required String cueId,
  required String studyLanguage,
  required String mediaId,
  required String primaryTrackBindingId,
  required String effectiveSubtitleDigest,
  required String glossLanguage,
  Value<String?> activeResourcePackVersion,
  required String snapshotJson,
  required int computedAt,
  Value<int> rowid,
});
typedef $$StudyCueGlossCacheTableUpdateCompanionBuilder
    = StudyCueGlossCacheCompanion Function({
  Value<String> revisionKey,
  Value<String> cueId,
  Value<String> studyLanguage,
  Value<String> mediaId,
  Value<String> primaryTrackBindingId,
  Value<String> effectiveSubtitleDigest,
  Value<String> glossLanguage,
  Value<String?> activeResourcePackVersion,
  Value<String> snapshotJson,
  Value<int> computedAt,
  Value<int> rowid,
});

class $$StudyCueGlossCacheTableFilterComposer
    extends Composer<_$StudyLibraryDatabase, $StudyCueGlossCacheTable> {
  $$StudyCueGlossCacheTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get revisionKey => $composableBuilder(
      column: $table.revisionKey, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get cueId => $composableBuilder(
      column: $table.cueId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get studyLanguage => $composableBuilder(
      column: $table.studyLanguage, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get mediaId => $composableBuilder(
      column: $table.mediaId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get primaryTrackBindingId => $composableBuilder(
      column: $table.primaryTrackBindingId,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get effectiveSubtitleDigest => $composableBuilder(
      column: $table.effectiveSubtitleDigest,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get glossLanguage => $composableBuilder(
      column: $table.glossLanguage, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get activeResourcePackVersion => $composableBuilder(
      column: $table.activeResourcePackVersion,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get snapshotJson => $composableBuilder(
      column: $table.snapshotJson, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get computedAt => $composableBuilder(
      column: $table.computedAt, builder: (column) => ColumnFilters(column));
}

class $$StudyCueGlossCacheTableOrderingComposer
    extends Composer<_$StudyLibraryDatabase, $StudyCueGlossCacheTable> {
  $$StudyCueGlossCacheTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get revisionKey => $composableBuilder(
      column: $table.revisionKey, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get cueId => $composableBuilder(
      column: $table.cueId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get studyLanguage => $composableBuilder(
      column: $table.studyLanguage,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get mediaId => $composableBuilder(
      column: $table.mediaId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get primaryTrackBindingId => $composableBuilder(
      column: $table.primaryTrackBindingId,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get effectiveSubtitleDigest => $composableBuilder(
      column: $table.effectiveSubtitleDigest,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get glossLanguage => $composableBuilder(
      column: $table.glossLanguage,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get activeResourcePackVersion => $composableBuilder(
      column: $table.activeResourcePackVersion,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get snapshotJson => $composableBuilder(
      column: $table.snapshotJson,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get computedAt => $composableBuilder(
      column: $table.computedAt, builder: (column) => ColumnOrderings(column));
}

class $$StudyCueGlossCacheTableAnnotationComposer
    extends Composer<_$StudyLibraryDatabase, $StudyCueGlossCacheTable> {
  $$StudyCueGlossCacheTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get revisionKey => $composableBuilder(
      column: $table.revisionKey, builder: (column) => column);

  GeneratedColumn<String> get cueId =>
      $composableBuilder(column: $table.cueId, builder: (column) => column);

  GeneratedColumn<String> get studyLanguage => $composableBuilder(
      column: $table.studyLanguage, builder: (column) => column);

  GeneratedColumn<String> get mediaId =>
      $composableBuilder(column: $table.mediaId, builder: (column) => column);

  GeneratedColumn<String> get primaryTrackBindingId => $composableBuilder(
      column: $table.primaryTrackBindingId, builder: (column) => column);

  GeneratedColumn<String> get effectiveSubtitleDigest => $composableBuilder(
      column: $table.effectiveSubtitleDigest, builder: (column) => column);

  GeneratedColumn<String> get glossLanguage => $composableBuilder(
      column: $table.glossLanguage, builder: (column) => column);

  GeneratedColumn<String> get activeResourcePackVersion => $composableBuilder(
      column: $table.activeResourcePackVersion, builder: (column) => column);

  GeneratedColumn<String> get snapshotJson => $composableBuilder(
      column: $table.snapshotJson, builder: (column) => column);

  GeneratedColumn<int> get computedAt => $composableBuilder(
      column: $table.computedAt, builder: (column) => column);
}

class $$StudyCueGlossCacheTableTableManager extends RootTableManager<
    _$StudyLibraryDatabase,
    $StudyCueGlossCacheTable,
    StudyCueGlossCacheRow,
    $$StudyCueGlossCacheTableFilterComposer,
    $$StudyCueGlossCacheTableOrderingComposer,
    $$StudyCueGlossCacheTableAnnotationComposer,
    $$StudyCueGlossCacheTableCreateCompanionBuilder,
    $$StudyCueGlossCacheTableUpdateCompanionBuilder,
    (
      StudyCueGlossCacheRow,
      BaseReferences<_$StudyLibraryDatabase, $StudyCueGlossCacheTable,
          StudyCueGlossCacheRow>
    ),
    StudyCueGlossCacheRow,
    PrefetchHooks Function()> {
  $$StudyCueGlossCacheTableTableManager(
      _$StudyLibraryDatabase db, $StudyCueGlossCacheTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StudyCueGlossCacheTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StudyCueGlossCacheTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StudyCueGlossCacheTableAnnotationComposer(
                  $db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> revisionKey = const Value.absent(),
            Value<String> cueId = const Value.absent(),
            Value<String> studyLanguage = const Value.absent(),
            Value<String> mediaId = const Value.absent(),
            Value<String> primaryTrackBindingId = const Value.absent(),
            Value<String> effectiveSubtitleDigest = const Value.absent(),
            Value<String> glossLanguage = const Value.absent(),
            Value<String?> activeResourcePackVersion = const Value.absent(),
            Value<String> snapshotJson = const Value.absent(),
            Value<int> computedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              StudyCueGlossCacheCompanion(
            revisionKey: revisionKey,
            cueId: cueId,
            studyLanguage: studyLanguage,
            mediaId: mediaId,
            primaryTrackBindingId: primaryTrackBindingId,
            effectiveSubtitleDigest: effectiveSubtitleDigest,
            glossLanguage: glossLanguage,
            activeResourcePackVersion: activeResourcePackVersion,
            snapshotJson: snapshotJson,
            computedAt: computedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String revisionKey,
            required String cueId,
            required String studyLanguage,
            required String mediaId,
            required String primaryTrackBindingId,
            required String effectiveSubtitleDigest,
            required String glossLanguage,
            Value<String?> activeResourcePackVersion = const Value.absent(),
            required String snapshotJson,
            required int computedAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              StudyCueGlossCacheCompanion.insert(
            revisionKey: revisionKey,
            cueId: cueId,
            studyLanguage: studyLanguage,
            mediaId: mediaId,
            primaryTrackBindingId: primaryTrackBindingId,
            effectiveSubtitleDigest: effectiveSubtitleDigest,
            glossLanguage: glossLanguage,
            activeResourcePackVersion: activeResourcePackVersion,
            snapshotJson: snapshotJson,
            computedAt: computedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$StudyCueGlossCacheTable,
                        StudyCueGlossCacheRow>(table),
                    BaseReferences<
                        _$StudyLibraryDatabase,
                        $StudyCueGlossCacheTable,
                        StudyCueGlossCacheRow>(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$StudyCueGlossCacheTableProcessedTableManager = ProcessedTableManager<
    _$StudyLibraryDatabase,
    $StudyCueGlossCacheTable,
    StudyCueGlossCacheRow,
    $$StudyCueGlossCacheTableFilterComposer,
    $$StudyCueGlossCacheTableOrderingComposer,
    $$StudyCueGlossCacheTableAnnotationComposer,
    $$StudyCueGlossCacheTableCreateCompanionBuilder,
    $$StudyCueGlossCacheTableUpdateCompanionBuilder,
    (
      StudyCueGlossCacheRow,
      BaseReferences<_$StudyLibraryDatabase, $StudyCueGlossCacheTable,
          StudyCueGlossCacheRow>
    ),
    StudyCueGlossCacheRow,
    PrefetchHooks Function()>;
typedef $$StudySyncOpsTableCreateCompanionBuilder = StudySyncOpsCompanion
    Function({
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
typedef $$StudySyncOpsTableUpdateCompanionBuilder = StudySyncOpsCompanion
    Function({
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

class $$StudySyncOpsTableFilterComposer
    extends Composer<_$StudyLibraryDatabase, $StudySyncOpsTable> {
  $$StudySyncOpsTableFilterComposer({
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

class $$StudySyncOpsTableOrderingComposer
    extends Composer<_$StudyLibraryDatabase, $StudySyncOpsTable> {
  $$StudySyncOpsTableOrderingComposer({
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

class $$StudySyncOpsTableAnnotationComposer
    extends Composer<_$StudyLibraryDatabase, $StudySyncOpsTable> {
  $$StudySyncOpsTableAnnotationComposer({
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

class $$StudySyncOpsTableTableManager extends RootTableManager<
    _$StudyLibraryDatabase,
    $StudySyncOpsTable,
    StudySyncOpRow,
    $$StudySyncOpsTableFilterComposer,
    $$StudySyncOpsTableOrderingComposer,
    $$StudySyncOpsTableAnnotationComposer,
    $$StudySyncOpsTableCreateCompanionBuilder,
    $$StudySyncOpsTableUpdateCompanionBuilder,
    (
      StudySyncOpRow,
      BaseReferences<_$StudyLibraryDatabase, $StudySyncOpsTable, StudySyncOpRow>
    ),
    StudySyncOpRow,
    PrefetchHooks Function()> {
  $$StudySyncOpsTableTableManager(
      _$StudyLibraryDatabase db, $StudySyncOpsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StudySyncOpsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StudySyncOpsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StudySyncOpsTableAnnotationComposer($db: db, $table: table),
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
              StudySyncOpsCompanion(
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
              StudySyncOpsCompanion.insert(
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
                    e.readTable<$StudySyncOpsTable, StudySyncOpRow>(table),
                    BaseReferences<_$StudyLibraryDatabase, $StudySyncOpsTable,
                        StudySyncOpRow>(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$StudySyncOpsTableProcessedTableManager = ProcessedTableManager<
    _$StudyLibraryDatabase,
    $StudySyncOpsTable,
    StudySyncOpRow,
    $$StudySyncOpsTableFilterComposer,
    $$StudySyncOpsTableOrderingComposer,
    $$StudySyncOpsTableAnnotationComposer,
    $$StudySyncOpsTableCreateCompanionBuilder,
    $$StudySyncOpsTableUpdateCompanionBuilder,
    (
      StudySyncOpRow,
      BaseReferences<_$StudyLibraryDatabase, $StudySyncOpsTable, StudySyncOpRow>
    ),
    StudySyncOpRow,
    PrefetchHooks Function()>;

class $StudyLibraryDatabaseManager {
  final _$StudyLibraryDatabase _db;
  $StudyLibraryDatabaseManager(this._db);
  $$StudyMediaContainersTableTableManager get studyMediaContainers =>
      $$StudyMediaContainersTableTableManager(_db, _db.studyMediaContainers);
  $$StudyMediaItemsTableTableManager get studyMediaItems =>
      $$StudyMediaItemsTableTableManager(_db, _db.studyMediaItems);
  $$StudyMediaAudioTrackSettingsTableTableManager
      get studyMediaAudioTrackSettings =>
          $$StudyMediaAudioTrackSettingsTableTableManager(
              _db, _db.studyMediaAudioTrackSettings);
  $$StudyCustomGroupsTableTableManager get studyCustomGroups =>
      $$StudyCustomGroupsTableTableManager(_db, _db.studyCustomGroups);
  $$StudyCustomGroupMembersTableTableManager get studyCustomGroupMembers =>
      $$StudyCustomGroupMembersTableTableManager(
          _db, _db.studyCustomGroupMembers);
  $$StudySubtitleBindingsTableTableManager get studySubtitleBindings =>
      $$StudySubtitleBindingsTableTableManager(_db, _db.studySubtitleBindings);
  $$StudySubtitlePayloadsTableTableManager get studySubtitlePayloads =>
      $$StudySubtitlePayloadsTableTableManager(_db, _db.studySubtitlePayloads);
  $$StudySubtitlePatchesTableTableManager get studySubtitlePatches =>
      $$StudySubtitlePatchesTableTableManager(_db, _db.studySubtitlePatches);
  $$StudyAssetBlobsTableTableManager get studyAssetBlobs =>
      $$StudyAssetBlobsTableTableManager(_db, _db.studyAssetBlobs);
  $$StudyAssetBlobRefsTableTableManager get studyAssetBlobRefs =>
      $$StudyAssetBlobRefsTableTableManager(_db, _db.studyAssetBlobRefs);
  $$StudyClipsTableTableManager get studyClips =>
      $$StudyClipsTableTableManager(_db, _db.studyClips);
  $$StudyFlashcardsTableTableManager get studyFlashcards =>
      $$StudyFlashcardsTableTableManager(_db, _db.studyFlashcards);
  $$StudyDictationItemsTableTableManager get studyDictationItems =>
      $$StudyDictationItemsTableTableManager(_db, _db.studyDictationItems);
  $$StudyReviewLogsTableTableManager get studyReviewLogs =>
      $$StudyReviewLogsTableTableManager(_db, _db.studyReviewLogs);
  $$StudyLanguageProfilesTableTableManager get studyLanguageProfiles =>
      $$StudyLanguageProfilesTableTableManager(_db, _db.studyLanguageProfiles);
  $$StudyLibrarySettingsTableTableManager get studyLibrarySettings =>
      $$StudyLibrarySettingsTableTableManager(_db, _db.studyLibrarySettings);
  $$StudyPersonalFamiliaritiesTableTableManager
      get studyPersonalFamiliarities =>
          $$StudyPersonalFamiliaritiesTableTableManager(
              _db, _db.studyPersonalFamiliarities);
  $$StudyCueGlossCacheTableTableManager get studyCueGlossCache =>
      $$StudyCueGlossCacheTableTableManager(_db, _db.studyCueGlossCache);
  $$StudySyncOpsTableTableManager get studySyncOps =>
      $$StudySyncOpsTableTableManager(_db, _db.studySyncOps);
}
