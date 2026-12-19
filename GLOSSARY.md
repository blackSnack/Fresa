# Echo Speak Domain Glossary

Canonical vocabulary for Echo Speak specs, issues, code identifiers, UI copy, and tests. Always prefer these terms over avoided synonyms.

| Canonical Term (UI / Domain) | Code / Schema Identifier | Definition | Avoided Synonyms |
| :--- | :--- | :--- | :--- |
| **统一影音资料库** (Unified Media Library) | `MediaItems` (`feature_library`) | Single language-agnostic media library displaying all imported video and audio items without hiding by language. Learning language is auto-detected from the bound primary subtitle. | Per-language media library, hidden media pools |
| **单资源** (Media Item) | `MediaItems` (`media_type`: `'video' \| 'audio'`) | A single video or audio resource referenced by local path / Security-Scoped Bookmark or remote/stream URI. | File entry, media asset (when referring to library items) |
| **虚拟剧集** (Virtual Series) | `MediaContainers` (`kind`: `'series' \| 'podcast'`) | Logical multi-episode container (`media_containers`) whose episodes (`media_items`) can mix local, SMB, and WebDAV sources with natural episode ordering (`Ep2` before `Ep10`) and unique series title enforcement. | Folder-bound series, directory playlist |
| **自定义合集分组** (Custom Group) | `CustomGroups`, `CustomGroupMembers` | User-created organization bucket (e.g., `美剧精听`, `播客磨耳朵`) that can hold both standalone media items and virtual series. | Tag, smart folder |
| **SMB** | `source_scheme = 'smb'`, `RemoteConnections.protocol = 'smb'` | Windows/Samba file share protocol. UI label MUST be `SMB`. | `NAS` (forbidden on import cards) |
| **WebDAV** | `source_scheme = 'webdav'` | HTTP/HTTPS WebDAV remote storage protocol. | Cloud drive |
| **RSS 播客** (RSS Podcast) | `source_scheme = 'rss'`, `MediaContainers.kind = 'podcast'` | Audio podcast feed imported via RSS URL as a subscribable podcast container or selected episodes. | Audio stream |
| **在线视频链接** (Online Stream URL) | `source_scheme = 'stream'` | Direct `.m3u8` / `.mp4` or supported online media URL validated before adding to library. | Remote link |
| **学习语主轨** (Primary Target Track) | `SubtitleBindings` (`slot = 'primary_target'`) | The target-language subtitle track driving auto language detection, CEFR vocabulary highlighting, tap-to-lookup, dictation pool generation, and clipper magnetic snapping. | Main subtitle |
| **母语副轨** (Secondary Native Track) | `SubtitleBindings` (`slot = 'secondary_native'`) | Optional native-language subtitle track aligned against the primary target track with independent `±0.1s` (`offset_ms`) delay adjustment. | Translation track (as slot name) |
| **盲听模式** (Blind Mode) | `SubtitleDisplayMode.blind` | Playback subtitle mode masking common words with underlines while revealing only vocabulary above the user's CEFR threshold. | Hidden subtitles (separate from independent hide toggle) |
| **AI 生成字幕** (AI-Generated Subtitles) | `origin_type = 'ai_asr'` | User-facing term for on-device ASR subtitle generation (`whisper.cpp` in Stage 3). | `Whisper` (forbidden in user-facing UI copy) |
| **智能翻译** (Smart Translation) | `origin_type = 'ai_translate'` | User-facing term for batch-translating the primary target track into the secondary native track. | Machine translate, LLM translate |
| **非破坏性字幕补丁** (Non-Destructive Subtitle Patch) | `SubtitlePatches` | Per-cue timestamp or text edit stored in SQLite without ever mutating embedded or read-only remote subtitle files. | In-place subtitle edit |
| **内容寻址资产池** (CAS Asset Pool) | `AssetBlobs` (`PersistentAssets/`) | SHA-256 deduplicated, ref-counted storage holding ~80KB stripped M4A/AAC 64kbps audio clips and thumbnail frames. | Temp cache, media copy |
| **磁吸切片剪辑器** (Magnetic Clipper) | `Clips` (`feature_player`) | Zoomable (`1x–8x`) dual-track (frames/waveform + subtitle cues) in-place clipper whose In/Out handles snap magnetically (`±150ms`) to subtitle boundaries. | Video trimmer, cutter |
| **脱离原片资产** (Detached Asset) | `Clips.is_source_detached = 1` | A clip/flashcard/dictation item whose original media item was removed via Smart Delete while preserving its stripped ~80KB CAS audio playable offline. | Orphan clip |
| **智能删除** (Smart Delete) | Smart Delete state machine (`feature_library`) | Deletion workflow that NEVER deletes user's original local files on disk and, when learning records exist, defaults to `仅移除原资源，保留学习记录` (`is_source_detached = 1`). | File delete, hard delete |
| **全屏专注听写** (Zen Mode) | `feature_dictation` | Full-screen distraction-free dictation workspace hiding all outer navigation, offering word-by-word instant feedback (default) and full-sentence blind diff. | Quiz mode, test mode |
| **宽松判分** (Loose Grading) | `DictationGrader` | Dictation grading ignoring case, punctuation, and missing apostrophes (`dont == don't`). | Strict string match |
| **FSRS 闪卡** (FSRS Flashcard) | `Flashcards`, `ReviewLogs` (`feature_flashcards`) | Spaced-repetition flashcards scheduled via FSRS (`fsrs_stability`, `fsrs_difficulty`, `due_at`) across `word`, `subtitle`, and `clip` categories (plus future `phrase`), isolated by `language_code`. | SRS cards, Anki cards |
| **冻结 5 键操作栏** (Frozen 5-Control Bar) | Flashcard bottom action bar | Mandatory immutable 5-control flashcard footer: `...`, `简单` (Easy), `翻转` (Flip), `忘记` (Forgot), and original media circular thumbnail. | Custom card toolbar |
| **语言等级配置** (Language Profile) | `LanguageProfiles` | Per-language isolated CEFR level (`A1`–`C2`) and installed offline resource pack metadata. | Global proficiency |
| **Relay 跨端配对** (Relay Pairing) | `SyncOps` (`engine_sync`, Stage 3) | Minimalist Orca-style device pairing (QR + 180s 6-digit code) using E2EE encrypted op logs and ~80KB CAS blobs without exposing database/sync jargon. | Sync table setup, CRDT mesh |
| **结果契约** (Result Contract) | `Result<T, EchoError>` (`core_foundation`) | Mandatory return type for all cross-package service/engine calls; uncaught exceptions MUST NOT cross package boundaries. | Raw throws |
