import 'dart:async';

/// Base marker for cross-feature domain events.
abstract base class DomainEvent {
  DomainEvent({DateTime? occurredAt})
      : occurredAt = occurredAt ?? DateTime.now().toUtc();

  final DateTime occurredAt;
}

/// Emitted after a magnetic clip and its ~80KB CAS audio are persisted.
final class ClipCreatedEvent extends DomainEvent {
  ClipCreatedEvent({
    required this.clipId,
    required this.mediaId,
    required this.languageCode,
    super.occurredAt,
  });

  final String clipId;
  final String mediaId;
  final String languageCode;
}

/// Emitted after Smart Delete removes a media entry or detaches its source.
final class MediaDetachedEvent extends DomainEvent {
  MediaDetachedEvent({
    required this.mediaId,
    required this.keptLearningRecords,
    super.occurredAt,
  });

  final String mediaId;
  final bool keptLearningRecords;
}

/// Emitted when the active learning language or CEFR level changes.
final class LanguageChangedEvent extends DomainEvent {
  LanguageChangedEvent({
    required this.languageCode,
    required this.cefrLevel,
    super.occurredAt,
  });

  final String languageCode;
  final String cefrLevel;
}

/// Emitted when media items or series containers are imported, relinked, or updated.
final class MediaLibraryChangedEvent extends DomainEvent {
  MediaLibraryChangedEvent({
    this.mediaId,
    this.containerId,
    required this.reason,
    super.occurredAt,
  });

  final String? mediaId;
  final String? containerId;
  final String reason;
}

/// Emitted after an FSRS flashcard review is recorded.
final class FlashcardReviewedEvent extends DomainEvent {
  FlashcardReviewedEvent({
    required this.cardId,
    required this.languageCode,
    required this.rating,
    super.occurredAt,
  });

  final String cardId;
  final String languageCode;
  final int rating;
}

/// Typed broadcast bus allowing features to coordinate without direct imports.
final class DomainEventBus {
  final StreamController<DomainEvent> _controller =
      StreamController<DomainEvent>.broadcast();

  /// Publishes [event] to active listeners if the bus is still open.
  void emit(DomainEvent event) {
    if (!_controller.isClosed) {
      _controller.add(event);
    }
  }

  /// Returns a typed stream filtered to events of type [T].
  Stream<T> on<T extends DomainEvent>() =>
      _controller.stream.where((event) => event is T).cast<T>();

  /// Closes the underlying broadcast stream.
  Future<void> dispose() => _controller.close();
}
