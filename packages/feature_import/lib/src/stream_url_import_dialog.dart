import 'package:core_style/core_style.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'import_providers.dart';

/// Modal dialog validating `.m3u8` / `.mp4` / audio HTTP links via [StreamUrlValidator]
/// and importing them cleanly with `source_scheme = 'stream'`.
class StreamUrlImportDialog extends ConsumerStatefulWidget {
  const StreamUrlImportDialog({
    super.key,
    this.onImported,
  });

  final ValueChanged<String>? onImported;

  @override
  ConsumerState<StreamUrlImportDialog> createState() =>
      _StreamUrlImportDialogState();
}

class _StreamUrlImportDialogState extends ConsumerState<StreamUrlImportDialog> {
  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _titleController = TextEditingController();

  StreamProbeResult? _probe;
  bool _probing = false;
  bool _saving = false;
  String? _errorMessage;

  @override
  void dispose() {
    _urlController.dispose();
    _titleController.dispose();
    super.dispose();
  }

  Future<void> _validateUrl() async {
    if (_probing) return;
    setState(() {
      _probing = true;
      _errorMessage = null;
      _probe = null;
    });

    final validator = ref.read(streamUrlValidatorProvider);
    final res = await validator.validate(_urlController.text);
    if (!mounted) return;
    res.fold(
      onOk: (probe) {
        if (_titleController.text.trim().isEmpty) {
          _titleController.text = probe.title;
        }
        setState(() {
          _probing = false;
          _probe = probe;
        });
      },
      onErr: (err) => setState(() {
        _probing = false;
        _errorMessage = err.message;
      }),
    );
  }

  Future<void> _confirmImport() async {
    final probe = _probe;
    if (probe == null || _saving) return;
    setState(() {
      _saving = true;
      _errorMessage = null;
    });

    final title = _titleController.text.trim().isNotEmpty
        ? _titleController.text.trim()
        : probe.title;

    final repo = ref.read(importRepositoryProvider);
    final res = await repo.importRemoteMedia(
      sourceScheme: 'stream',
      sourceUri: probe.canonicalUri.toString(),
      title: title,
      mediaType: probe.mediaType,
    );
    if (!mounted) return;
    res.fold(
      onOk: (mediaId) {
        widget.onImported?.call(mediaId);
        Navigator.of(context).pop(mediaId);
      },
      onErr: (err) => setState(() {
        _saving = false;
        _errorMessage = err.message;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final probe = _probe;
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(tokens.controlRadius),
      borderSide: tokens.subtleBorderSide,
    );

    return Dialog(
      backgroundColor: tokens.bgSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.sheetRadius),
        side: tokens.subtleBorderSide,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '在线视频链接',
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  EchoNavButton.close(
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey<String>('stream_url_input'),
                controller: _urlController,
                decoration: InputDecoration(
                  labelText: '流媒体地址（.m3u8 / .mp4 / .mp3 / .m4a）',
                  hintText: 'https://cdn.example.com/talk.m3u8',
                  filled: true,
                  fillColor: tokens.bgElevated,
                  border: fieldBorder,
                  enabledBorder: fieldBorder,
                  focusedBorder: fieldBorder.copyWith(
                    borderSide: BorderSide(color: tokens.accentPrimary),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey<String>('stream_title_input'),
                controller: _titleController,
                decoration: InputDecoration(
                  labelText: '标题（可选，检测后自动填充）',
                  filled: true,
                  fillColor: tokens.bgElevated,
                  border: fieldBorder,
                  enabledBorder: fieldBorder,
                  focusedBorder: fieldBorder.copyWith(
                    borderSide: BorderSide(color: tokens.accentPrimary),
                  ),
                ),
              ),
              if (probe != null) ...<Widget>[
                const SizedBox(height: 12),
                Container(
                  key: const ValueKey<String>('stream_probe_card'),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: tokens.accentAcousticSoft,
                    borderRadius:
                        BorderRadius.circular(tokens.controlRadius),
                    border: Border.fromBorderSide(tokens.subtleBorderSide),
                  ),
                  child: Text(
                    () {
                      final typeText =
                          probe.mediaType == 'audio' ? '音频' : '视频';
                      final sizeText = probe.contentLength != null
                          ? ' (${(probe.contentLength! / (1024 * 1024)).toStringAsFixed(1)} MB)'
                          : '';
                      return probe.isHls
                          ? '校验通过 · 在线流媒体 ($typeText)'
                          : '校验通过 · 直链$typeText$sizeText';
                    }(),
                    style: TextStyle(
                      color: tokens.accentAcoustic,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              if (_errorMessage != null) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  _errorMessage!,
                  style: TextStyle(color: tokens.danger, fontSize: 12.5),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    key: const ValueKey<String>('stream_validate_btn'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: tokens.textPrimary,
                      side: tokens.subtleBorderSide,
                      shape: RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.circular(tokens.controlRadius),
                      ),
                    ),
                    onPressed: _probing ? null : _validateUrl,
                    child: Text(_probing ? '检测中...' : '检测并验证'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: const ValueKey<String>('stream_confirm_import_btn'),
                    style: FilledButton.styleFrom(
                      backgroundColor: tokens.accentPrimary,
                      foregroundColor: tokens.onAccentPrimary,
                      shape: RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.circular(tokens.controlRadius),
                      ),
                    ),
                    onPressed: (probe == null || _saving)
                        ? null
                        : _confirmImport,
                    child: Text(_saving ? '导入中...' : '导入资料库'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
