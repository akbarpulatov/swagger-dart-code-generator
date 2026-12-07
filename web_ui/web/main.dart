/// Entry point of the page: wires the spec input, the name, the options and
/// the output. Everything testable lives in lib/src/.
library;

import 'dart:js_interop';

import 'package:swagger_dart_code_generator_web_ui/src/dependency_note.dart';
import 'package:swagger_dart_code_generator_web_ui/src/generation.dart';
import 'package:swagger_dart_code_generator_web_ui/src/generator_api.dart';
import 'package:swagger_dart_code_generator_web_ui/src/sample_spec.dart';
import 'package:swagger_dart_code_generator_web_ui/src/spec_input.dart';
import 'package:web/web.dart' as web;

import 'src/dom.dart';
import 'src/options_form.dart';
import 'src/output_view.dart';

void main() {
  _App().start();
}

class _App {
  final web.HTMLTextAreaElement _spec = byId('spec-input');
  final web.HTMLInputElement _specFile = byId('spec-file');
  final web.HTMLButtonElement _loadSample = byId('load-sample');
  final web.HTMLInputElement _name = byId('file-name');
  final web.HTMLElement _nameResult = byId('file-name-result');

  late final OptionsForm _options = OptionsForm(onChanged: _onOptionsChanged);
  late final OutputView _output = OutputView(onJumpTo: _jumpTo);
  final DepsNoteView _depsNote = DepsNoteView();

  /// Name of the opened file the spec text came from, until it is edited.
  String? _sourceFileName;
  bool _busy = false;
  bool _hasResult = false;

  void start() {
    _output.init();
    _options.init();

    _spec.onInput.listen((_) {
      _sourceFileName = null;
      _markStale();
    });
    // Ctrl/Cmd+Enter generates from anywhere on the page.
    web.document.addEventListener(
      'keydown',
      ((web.KeyboardEvent event) {
        if (event.key == 'Enter' &&
            (event.ctrlKey || event.metaKey) &&
            !event.isComposing) {
          event.preventDefault();
          _generate();
        }
      }).toJS,
    );

    _name.onInput.listen((_) {
      _updateName();
      _markStale();
    });

    _specFile.onChange.listen((_) {
      final files = _specFile.files;
      if (files != null && files.length > 0) {
        _openFile(files.item(0)!);
      }
    });
    _setUpDrop();

    _loadSample.onClick.listen((_) {
      _setSpec(sampleSpecYaml, sourceFileName: null);
      _name.value = sampleSpecName;
      _updateName();
      _spec.focus();
      _spec.setSelectionRange(0, 0);
      _spec.scrollTop = 0;
    });

    _output.generateButton.onClick.listen((_) => _generate());

    _updateName();
    _onOptionsChanged();
  }

  void _setSpec(String text, {required String? sourceFileName}) {
    _spec.value = text;
    _sourceFileName = sourceFileName;
    _markStale();
  }

  Future<void> _openFile(web.File file) async {
    try {
      final text = (await file.text().toDart).toDart;
      _setSpec(text, sourceFileName: file.name);
      _name.value = nameFromFileName(file.name);
      _updateName();
    } catch (e) {
      _output.showError(
        GenerationError(
          title: 'The file could not be read',
          message: '${file.name}: $e',
        ),
      );
    } finally {
      // Allows opening the same file again.
      _specFile.value = '';
    }
  }

  /// A file dropped anywhere on the page is opened as the spec (and never
  /// opened by the browser instead, which would discard the input).
  void _setUpDrop() {
    bool hasFiles(web.DragEvent event) {
      final types = event.dataTransfer?.types.toDart ?? const [];
      return types.any((type) => type.toDart == 'Files');
    }

    web.document.addEventListener(
      'dragover',
      ((web.DragEvent event) {
        if (hasFiles(event)) {
          event.preventDefault();
          _spec.classList.add('drag-over');
        }
      }).toJS,
    );
    web.document.addEventListener(
      'dragleave',
      ((web.DragEvent event) {
        // relatedTarget is null when the pointer leaves the window.
        if (event.relatedTarget == null) {
          _spec.classList.remove('drag-over');
        }
      }).toJS,
    );
    web.document.addEventListener(
      'drop',
      ((web.DragEvent event) {
        _spec.classList.remove('drag-over');
        if (!hasFiles(event)) {
          return;
        }
        event.preventDefault();
        final files = event.dataTransfer?.files;
        if (files != null && files.length > 0) {
          _openFile(files.item(0)!);
        }
      }).toJS,
    );
  }

  void _updateName() {
    final check = checkSpecName(_name.value);
    final names = check.names;
    _name.setAttribute('aria-invalid', check.isValid ? 'false' : 'true');
    _nameResult.classList.toggle('invalid', !check.isValid);
    _nameResult.textContent = names == null
        ? check.error!
        : 'Gives ${names.mainFileName} with the service class '
              '${names.className}.';
    _renderDepsNote();
  }

  void _onOptionsChanged() {
    _markStale();
    _renderDepsNote();
  }

  void _markStale() {
    if (_hasResult) {
      _output.setStale(true);
    }
  }

  void _renderDepsNote() {
    final effective = _options.effective;
    final baseName = checkSpecName(_name.value).names?.baseName ?? 'api';
    final files = _hasResult ? _output.files : null;
    final generated = _lastOptionsKey == _optionsKey() ? files : null;
    _depsNote.render(
      dependencyNoteFor(
        client: effective.httpClient ?? HttpClientType.chopper,
        buildOnlyModels: effective.flag('build_only_models'),
        separateModels: effective.flag('separate_models'),
        baseName: baseName,
        files: generated,
      ),
    );
  }

  String? _lastOptionsKey;

  /// Identifies the effective options and name, to tell whether the shown
  /// files were generated with them.
  String _optionsKey() =>
      '${_name.value.trim()}|${_options.effective.optionMap}';

  void _jumpTo(InputField field, int offset) {
    switch (field) {
      case InputField.spec:
        _placeCaret(_spec, offset, focus: true);
      case InputField.options:
        _placeCaret(_options.yamlInput, offset, focus: true);
      case InputField.name:
        _name.focus();
        _name.select();
      case InputField.none:
        break;
    }
  }

  /// Moves the caret of [area] to [offset] and scrolls the text area (only
  /// the text area) so that the line is visible.
  void _placeCaret(
    web.HTMLTextAreaElement area,
    int offset, {
    bool focus = false,
  }) {
    final text = area.value;
    final position = positionOf(text, offset);
    if (focus) {
      area.focus(web.FocusOptions(preventScroll: true));
      area.scrollIntoView(
        web.ScrollIntoViewOptions(block: 'nearest', inline: 'nearest'),
      );
    }
    area.setSelectionRange(position.offset, position.offset);
    final lineHeight =
        double.tryParse(
          web.window.getComputedStyle(area).lineHeight.replaceAll('px', ''),
        ) ??
        18;
    final top = (position.line - 3) * lineHeight;
    area.scrollTop = top < 0 ? 0 : top;
  }

  Future<void> _generate() async {
    if (_busy) {
      return;
    }
    _busy = true;
    _options.flush();
    _output.setBusy(true);
    try {
      await afterNextPaint();

      final input = GenerationInput(
        specText: _spec.value,
        name: _name.value,
        formValues: _options.formValues,
        optionsYaml: _options.yamlText,
        sourceFileName: _sourceFileName,
      );
      final key = _optionsKey();
      final stopwatch = Stopwatch()..start();
      final result = generate(input);
      stopwatch.stop();

      _hasResult = result.isSuccess;
      _lastOptionsKey = result.isSuccess ? key : null;
      _output.showResult(result, stopwatch.elapsed);
      _renderDepsNote();

      final error = result.error;
      final offset = error?.offset;
      if (error != null && offset != null) {
        // Move the caret to the problem without moving the focus.
        final area = error.field == InputField.options
            ? _options.yamlInput
            : _spec;
        final focused = web.document.activeElement == area;
        _placeCaret(area, offset, focus: focused);
      }
    } finally {
      _busy = false;
      _output.setBusy(false);
    }
  }
}
