/// The option controls and the "More options" YAML.
library;

import 'dart:async';

import 'package:swagger_dart_code_generator_web_ui/src/generator_api.dart';
import 'package:swagger_dart_code_generator_web_ui/src/options.dart';
import 'package:web/web.dart' as web;

import 'dom.dart';

/// Keeps the form values the user chose, merges them with the YAML and
/// shows options set in the YAML as disabled, marked controls.
class OptionsForm {
  OptionsForm({required this.onChanged});

  /// Called after the effective options changed.
  final void Function() onChanged;

  /// The values the user chose in the form (also for controls that are
  /// currently overridden by the YAML, so they come back when the key is
  /// removed from the YAML).
  final Map<String, Object?> _values = defaultFormValues();

  final web.HTMLTextAreaElement yamlInput = byId('options-yaml');
  final web.HTMLElement _yamlStatus = byId('options-yaml-status');
  final web.HTMLInputElement _chopper = byId('http-client-chopper');
  final web.HTMLInputElement _dio = byId('http-client-dio');
  final web.HTMLDataListElement _multipartTypes = byId('multipart-file-types');

  late EffectiveOptions _effective = mergeOptions(_values, '');
  Timer? _yamlTimer;
  HttpClientType? _shownSuggestionsFor;

  /// The form values and the YAML combined.
  EffectiveOptions get effective => _effective;

  /// The values of the form controls.
  Map<String, Object?> get formValues => Map.of(_values);

  /// The text of the options YAML.
  String get yamlText => yamlInput.value;

  /// Wires the controls and shows the defaults.
  void init() {
    for (final radio in [_chopper, _dio]) {
      radio.onChange.listen((_) {
        if (radio.checked) {
          _values['http_client'] = radio.value;
          refresh();
        }
      });
    }

    for (final entry in formOptions.entries) {
      final key = entry.key;
      switch (entry.value) {
        case FormControlKind.httpClient:
          break;
        case FormControlKind.checkbox:
          final box = _control<web.HTMLInputElement>(key);
          box.onChange.listen((_) {
            _values[key] = box.checked;
            refresh();
          });
        case FormControlKind.triState:
          final select = _control<web.HTMLSelectElement>(key);
          select.onChange.listen((_) {
            _values[key] = switch (select.value) {
              'true' => true,
              'false' => false,
              _ => null,
            };
            refresh();
          });
        case FormControlKind.text:
          final input = _control<web.HTMLInputElement>(key);
          input.placeholder = '${defaultOptionMap[key]}';
          input.onInput.listen((_) {
            final text = input.value.trim();
            // An empty field means the generator default.
            _values[key] = text.isEmpty ? null : text;
            refresh();
          });
      }
    }

    yamlInput.onInput.listen((_) {
      _yamlTimer?.cancel();
      _yamlTimer = Timer(const Duration(milliseconds: 250), refresh);
    });

    refresh();
  }

  /// Applies pending YAML edits now (before a generation).
  void flush() {
    if (_yamlTimer?.isActive ?? false) {
      _yamlTimer!.cancel();
      refresh();
    }
  }

  /// Recomputes the effective options and updates the controls.
  void refresh() {
    _effective = mergeOptions(_values, yamlInput.value);
    _render();
    onChanged();
  }

  T _control<T extends web.HTMLElement>(String key) => byId<T>('opt-$key');

  void _render() {
    final effective = _effective;
    final overridden = effective.overriddenFormKeys;

    for (final entry in formOptions.entries) {
      final key = entry.key;
      final fromYaml = overridden.contains(key);
      final invalid = effective.isInvalidInYaml(key);
      final value = effective.displayValue(key);

      switch (entry.value) {
        case FormControlKind.httpClient:
          _chopper.checked = value == HttpClientType.chopper.name;
          _dio.checked = value == HttpClientType.dio.name;
          _chopper.disabled = fromYaml;
          _dio.disabled = fromYaml;
        case FormControlKind.checkbox:
          final box = _control<web.HTMLInputElement>(key);
          box.checked = value == true;
          box.disabled = fromYaml;
        case FormControlKind.triState:
          final select = _control<web.HTMLSelectElement>(key);
          select.value = value == null ? '' : '$value';
          select.disabled = fromYaml;
        case FormControlKind.text:
          final input = _control<web.HTMLInputElement>(key);
          final text = value == null ? '' : '$value';
          if (input.value.trim() != text || fromYaml) {
            input.value = text;
          }
          input.disabled = fromYaml;
      }

      _renderMark(key, fromYaml, invalid, effective.yaml.values[key]);
    }

    _renderSuggestions(effective.httpClient ?? HttpClientType.chopper);
    _renderYamlStatus();
  }

  void _renderMark(String key, bool fromYaml, bool invalid, Object? value) {
    final mark = byId<web.HTMLElement>('mark-$key');
    mark.toggleAttribute('hidden', !fromYaml);
    mark.classList.toggle('invalid', invalid);
    mark.textContent = invalid
        ? 'set in YAML: invalid value'
        : (value == null && fromYaml ? 'set in YAML: default' : 'set in YAML');
    mark.title = invalid
        ? 'The YAML below sets an invalid value; see the message there.'
        : 'The YAML below sets this option. Remove it there to use this '
              'control.';

    // Describe the control with the mark only while it is shown.
    final control = byId<web.HTMLElement>('opt-$key');
    final hint = 'hint-$key';
    control.setAttribute(
      'aria-describedby',
      fromYaml ? '$hint mark-$key' : hint,
    );
  }

  void _renderSuggestions(HttpClientType client) {
    if (_shownSuggestionsFor == client) {
      return;
    }
    _shownSuggestionsFor = client;
    clear(_multipartTypes);
    for (final suggestion in multipartFileTypeSuggestions(client)) {
      final option = create<web.HTMLOptionElement>(
        'option',
        text: suggestion.description,
      )..value = suggestion.type;
      _multipartTypes.append(option);
    }
    byId<web.HTMLElement>('hint-multipart_file_type').textContent =
        'Type of file parameters in multipart requests: '
        '${multipartFileTypeSuggestions(client).map((s) => '${s.type} (${s.description})').join(', ')}.';
  }

  void _renderYamlStatus() {
    final yaml = _effective.yaml;
    clear(_yamlStatus);
    yamlInput.setAttribute(
      'aria-invalid',
      yaml.errors.isEmpty ? 'false' : 'true',
    );
    for (final error in yaml.errors) {
      _yamlStatus.append(
        create<web.HTMLParagraphElement>(
          'p',
          className: 'error',
          text: error.message,
        ),
      );
    }
    for (final warning in yaml.warnings) {
      _yamlStatus.append(
        create<web.HTMLParagraphElement>(
          'p',
          className: 'warning',
          text: warning.message,
        ),
      );
    }
    if (yaml.ignoredBuilderKeys.isNotEmpty) {
      _yamlStatus.append(
        create<web.HTMLParagraphElement>(
          'p',
          className: 'muted',
          text:
              'Ignored here: ${yaml.ignoredBuilderKeys.join(', ')} (this page '
              'reads no folders and fetches no URLs).',
        ),
      );
    }
    if (yaml.source != null && yaml.errors.isEmpty) {
      _yamlStatus.append(
        create<web.HTMLParagraphElement>(
          'p',
          className: 'muted',
          text: 'Using ${yaml.source}.',
        ),
      );
    }
  }
}
