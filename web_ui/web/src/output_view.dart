/// Messages, the list of generated files, the preview, Copy, Download ZIP
/// and the note about the dependencies.
library;

import 'dart:async';
import 'dart:convert';

import 'package:swagger_dart_code_generator_web_ui/src/dependency_note.dart';
import 'package:swagger_dart_code_generator_web_ui/src/generation.dart';
import 'package:swagger_dart_code_generator_web_ui/src/generator_api.dart';
import 'package:swagger_dart_code_generator_web_ui/src/zip_writer.dart';
import 'package:web/web.dart' as web;

import 'dom.dart';

/// Name of the downloaded archive.
const zipFileName = 'swagger_generated_code.zip';

/// The output column.
class OutputView {
  OutputView({required this.onJumpTo});

  /// Called by "Show in …" buttons of error messages.
  final void Function(InputField field, int offset) onJumpTo;

  final web.HTMLButtonElement generateButton = byId('generate');
  final web.HTMLButtonElement _downloadButton = byId('download-zip');
  final web.HTMLElement _summary = byId('result-summary');
  final web.HTMLElement _messages = byId('messages');
  final web.HTMLElement _result = byId('result');
  final web.HTMLElement _fileList = byId('file-list');
  final web.HTMLElement _preview = byId('preview');
  final web.HTMLElement _previewTitle = byId('preview-title');
  final web.HTMLElement _previewCode = byId('preview-code');
  final web.HTMLButtonElement _copyButton = byId('copy-file');
  final web.HTMLElement _copyStatus = byId('copy-status');

  Map<String, String> _files = const {};
  final List<web.HTMLButtonElement> _tabs = [];
  String? _selected;
  String _summaryText = '';
  bool _stale = false;
  bool _refocusGenerate = false;
  Timer? _copyStatusTimer;

  static const _staleText =
      'The input changed since this result was generated.';

  /// The files shown, empty before the first successful generation.
  Map<String, String> get files => _files;

  /// Wires the buttons.
  void init() {
    _copyButton.onClick.listen((_) => _copySelected());
    _downloadButton.onClick.listen((_) => _download());
    _fileList.onKeyDown.listen(_onFileListKey);
    _summary.setAttribute('role', 'status');
  }

  /// Shows or ends the busy state of the Generate button.
  void setBusy(bool busy) {
    if (busy) {
      // A disabled button loses the focus; it gets it back afterwards.
      _refocusGenerate = web.document.activeElement == generateButton;
    }
    generateButton.disabled = busy;
    generateButton.textContent = busy ? 'Generating…' : 'Generate';
    _messages.setAttribute('aria-busy', busy ? 'true' : 'false');
    if (busy) {
      _stale = false;
      _summary.classList.remove('stale');
      _summary.textContent = 'Generating…';
    } else if (_refocusGenerate) {
      _refocusGenerate = false;
      final active = web.document.activeElement;
      if (active == null || active == web.document.body) {
        generateButton.focus();
      }
    }
  }

  /// Marks the shown result as outdated (the input changed) or current.
  void setStale(bool stale) {
    if (_files.isEmpty || stale == _stale) {
      return;
    }
    _stale = stale;
    _summary.classList.toggle('stale', stale);
    _summary.textContent = stale ? _staleText : _summaryText;
  }

  /// Shows the outcome of a generation.
  void showResult(GenerationResult result, Duration elapsed) {
    _renderMessages(result);

    if (!result.isSuccess) {
      _showFiles(const {});
      _summaryText = '';
      _summary.textContent = 'Nothing generated.';
      return;
    }

    _showFiles(result.files);
    final totalBytes = result.files.values.fold<int>(
      0,
      (sum, content) => sum + utf8.encode(content).length,
    );
    final count = result.files.length;
    _summaryText =
        'Generated $count ${count == 1 ? 'file' : 'files'} '
        '(${formatSize(totalBytes)}) in ${elapsed.inMilliseconds} ms.';
    _summary.classList.remove('stale');
    _summary.textContent = _summaryText;
  }

  /// Shows [error] alone in the messages, keeping the shown files.
  void showError(GenerationError error) {
    clear(_messages);
    _messages.append(_errorBlock(error));
  }

  void _renderMessages(GenerationResult result) {
    clear(_messages);
    final error = result.error;
    if (error != null) {
      _messages.append(_errorBlock(error));
    }
    for (final notice in result.notices) {
      _messages.append(_noticeBlock(notice));
    }
  }

  web.HTMLElement _errorBlock(GenerationError error) {
    final block = create<web.HTMLDivElement>(
      'div',
      className: 'message error',
      children: [
        create<web.HTMLHeadingElement>('h3', text: error.title),
        create<web.HTMLParagraphElement>('p', text: error.message),
      ],
    );

    final offset = error.offset;
    if (offset != null && error.field != InputField.none) {
      final where = switch (error.field) {
        InputField.spec => 'Show in the spec',
        InputField.options => 'Show in the options',
        InputField.name || InputField.none => 'Show',
      };
      final jump = create<web.HTMLButtonElement>(
        'button',
        className: 'link-button',
        text: error.position == null
            ? where
            : '$where (line ${error.position!.line})',
        attributes: {'type': 'button'},
      );
      jump.onClick.listen((_) => onJumpTo(error.field, offset));
      block.append(create<web.HTMLParagraphElement>('p', children: [jump]));
    } else if (error.field == InputField.name) {
      final jump = create<web.HTMLButtonElement>(
        'button',
        className: 'link-button',
        text: 'Go to the name',
        attributes: {'type': 'button'},
      );
      jump.onClick.listen((_) => onJumpTo(error.field, 0));
      block.append(create<web.HTMLParagraphElement>('p', children: [jump]));
    }

    final details = error.details;
    if (details != null && details.trim().isNotEmpty) {
      block.append(_details('Stack trace', details));
    }

    if (error.reportIssue) {
      block.append(
        create<web.HTMLParagraphElement>(
          'p',
          children: [
            textNode(
              'If the spec is valid, this is a bug in the generator. Please '
              'report it on the ',
            ),
            create<web.HTMLAnchorElement>(
              'a',
              text: 'issue tracker',
              attributes: {
                'href': issueTrackerUrl,
                'target': '_blank',
                'rel': 'noopener noreferrer',
              },
            ),
            textNode(
              ' with the message above and a spec that shows the problem '
              '(remove anything confidential first).',
            ),
          ],
        ),
      );
    }
    return block;
  }

  web.HTMLElement _noticeBlock(Notice notice) {
    final block = create<web.HTMLDivElement>(
      'div',
      className: 'message ${notice.kind.name}',
    );
    if (notice.title != null) {
      block.append(create<web.HTMLHeadingElement>('h3', text: notice.title));
    }
    block.append(create<web.HTMLParagraphElement>('p', text: notice.message));
    if (notice.details != null) {
      block.append(_details('Details', notice.details!));
    }
    return block;
  }

  web.HTMLElement _details(String summary, String text) =>
      create<web.HTMLDetailsElement>(
        'details',
        children: [
          create<web.HTMLElement>('summary', text: summary),
          // Stack traces from JavaScript start with an empty line.
          create<web.HTMLPreElement>(
            'pre',
            text: text.replaceFirst(RegExp(r'^\s*\n'), '').trimRight(),
          ),
        ],
      );

  void _showFiles(Map<String, String> files) {
    _files = files;
    _tabs.clear();
    clear(_fileList);
    _downloadButton.disabled = files.isEmpty;
    _result.toggleAttribute('hidden', files.isEmpty);
    if (files.isEmpty) {
      _selected = null;
      _previewCode.textContent = '';
      return;
    }

    var index = 0;
    for (final entry in files.entries) {
      final tab = create<web.HTMLButtonElement>(
        'button',
        className: 'file-tab',
        attributes: {
          'type': 'button',
          'role': 'tab',
          'id': 'file-tab-$index',
          'data-file': entry.key,
          'aria-controls': 'preview',
          'aria-selected': 'false',
          'tabindex': '-1',
        },
        children: [
          create<web.HTMLSpanElement>(
            'span',
            className: 'file-name',
            text: entry.key,
          ),
          create<web.HTMLSpanElement>(
            'span',
            className: 'file-size',
            text: formatSize(utf8.encode(entry.value).length),
          ),
        ],
      );
      final name = entry.key;
      tab.onClick.listen((_) => select(name));
      _tabs.add(tab);
      _fileList.append(tab);
      index++;
    }
    select(files.keys.first);
  }

  /// Shows the file [name] in the preview.
  void select(String name, {bool focus = false}) {
    final content = _files[name];
    if (content == null) {
      return;
    }
    _selected = name;
    for (final tab in _tabs) {
      final selected = tab.getAttribute('data-file') == name;
      tab.setAttribute('aria-selected', selected ? 'true' : 'false');
      tab.tabIndex = selected ? 0 : -1;
      if (selected) {
        _preview.setAttribute('aria-labelledby', tab.id);
        if (focus) {
          tab.focus();
        }
      }
    }
    final lines = content.isEmpty
        ? 0
        : '\n'.allMatches(content).length + (content.endsWith('\n') ? 0 : 1);
    _previewTitle.textContent =
        '$name · ${formatSize(utf8.encode(content).length)} · '
        '$lines ${lines == 1 ? 'line' : 'lines'}';
    // Exactly the file: no line numbers, nothing trimmed or converted.
    _previewCode.textContent = content;
    _copyStatus.textContent = '';
  }

  void _onFileListKey(web.KeyboardEvent event) {
    if (_tabs.isEmpty) {
      return;
    }
    final names = _files.keys.toList();
    final current = _selected == null ? 0 : names.indexOf(_selected!);
    int? next;
    switch (event.key) {
      case 'ArrowRight' || 'ArrowDown':
        next = (current + 1) % names.length;
      case 'ArrowLeft' || 'ArrowUp':
        next = (current - 1 + names.length) % names.length;
      case 'Home':
        next = 0;
      case 'End':
        next = names.length - 1;
    }
    if (next != null) {
      event.preventDefault();
      select(names[next], focus: true);
    }
  }

  Future<void> _copySelected() async {
    final name = _selected;
    if (name == null) {
      return;
    }
    final content = _files[name]!;
    if (await writeClipboard(content)) {
      _setCopyStatus('Copied $name to the clipboard.');
    } else if (copySelectionOf(_previewCode)) {
      _setCopyStatus('Copied $name to the clipboard.');
    } else {
      _setCopyStatus(
        'This browser does not allow copying here. The code is selected: '
        'press Ctrl+C (⌘C on a Mac).',
        problem: true,
      );
    }
  }

  void _setCopyStatus(String text, {bool problem = false}) {
    _copyStatusTimer?.cancel();
    _copyStatus.classList.toggle('problem', problem);
    _copyStatus.textContent = text;
    if (!problem) {
      _copyStatusTimer = Timer(
        const Duration(seconds: 4),
        () => _copyStatus.textContent = '',
      );
    }
  }

  void _download() {
    if (_files.isEmpty) {
      return;
    }
    final zip = createZip(
      _files.entries.map((file) => ZipEntry.text(file.key, file.value)),
      modified: DateTime.now(),
    );
    final size = downloadBytes(zip, zipFileName, 'application/zip');
    _summary.textContent =
        'Downloading $zipFileName (${formatSize(size)}, '
        '${_files.length} files).${_stale ? ' $_staleText' : ''}';
  }
}

/// The note about what the generated files need.
class DepsNoteView {
  final web.HTMLElement _intro = byId('deps-intro');
  final web.HTMLElement _steps = byId('deps-steps');
  final web.HTMLElement _unions = byId('deps-unions');
  final web.HTMLElement _note = byId('deps-note');
  late final web.HTMLElement _copyStatus = create<web.HTMLSpanElement>(
    'span',
    className: 'visually-hidden',
    attributes: {'aria-live': 'polite'},
  );

  String? _rendered;

  /// Shows [note].
  void render(DependencyNote note) {
    final key = [
      note.client.name,
      note.buildOnlyModels,
      note.hasUnions,
      ...note.commands,
      ...note.buildRunnerOutputs.map((o) => '${o.fileName}/${o.generator}'),
    ].join('|');
    if (key == _rendered) {
      return;
    }
    _rendered = key;

    if (!_note.contains(_copyStatus)) {
      _note.append(_copyStatus);
    }

    final client = note.buildOnlyModels
        ? 'models only, no HTTP client'
        : note.client == HttpClientType.dio
        ? 'Dio client'
        : 'Chopper client';
    _intro.textContent =
        'The generated files ($client) are Dart source that still needs '
        'code generation in your project. Put them together in one folder '
        'under lib/, for example lib/generated/, then run:';

    clear(_steps);
    _steps
      ..append(
        _step('Add the packages the generated code imports:', note.addCommand),
      )
      ..append(_step('Add the code generators:', note.addDevCommand))
      ..append(
        _step(
          _outputsText(note.buildRunnerOutputs),
          DependencyNote.buildCommand,
        ),
      );

    _unions.textContent =
        '${note.hasUnions ? 'This spec has union types (oneOf / anyOf). ' : ''}'
        'Unions with a discriminator are generated as sealed classes, which '
        "need Dart 3.0 or newer (environment: sdk: '>=3.0.0 <4.0.0').";
  }

  String _outputsText(List<BuildRunnerOutput> outputs) {
    if (outputs.isEmpty) {
      return 'Generate the remaining parts (nothing to generate for this '
          'spec):';
    }
    final parts = outputs
        .map((o) => '${o.fileName} (${o.generator})')
        .join(outputs.length == 2 ? ' and ' : ', ');
    return 'Generate $parts:';
  }

  web.HTMLElement _step(String text, String command) {
    final copy = create<web.HTMLButtonElement>(
      'button',
      className: 'button small',
      text: 'Copy',
      attributes: {'type': 'button', 'aria-label': 'Copy: $command'},
    );
    final code = create<web.HTMLElement>('code', text: command);
    copy.onClick.listen((_) async {
      final ok = await writeClipboard(command) || copySelectionOf(code);
      _copyStatus.textContent = ok
          ? 'Copied: $command'
          : 'Copying is not allowed here; the command is selected.';
      copy.textContent = ok ? 'Copied' : 'Select';
      Timer(const Duration(seconds: 2), () => copy.textContent = 'Copy');
    });
    return create<web.HTMLLIElement>(
      'li',
      children: [
        textNode(text),
        create<web.HTMLDivElement>(
          'div',
          className: 'command',
          children: [code, copy],
        ),
      ],
    );
  }
}
