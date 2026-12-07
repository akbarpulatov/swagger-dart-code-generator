# Swagger Dart Code Generator — web

A static web page that runs `swagger_dart_code_generator` in the browser.
Paste or open a Swagger 2 / OpenAPI 3 spec (JSON or YAML), set the options,
generate, look through the files and download them as a ZIP.

The generator is compiled to JavaScript together with the page, so everything
runs in the page: the spec is not uploaded or stored anywhere, and the page
makes no network requests after it has loaded (its Content-Security-Policy
forbids them). This package is not published and the page is not hosted
anywhere; you build it and open it on your own machine.

## Build

You need the Dart SDK (3.8 or newer). From this folder:

```shell
dart pub get
dart run tool/build.dart
```

This writes the page to `build/`: `index.html`, `styles.css` and
`main.dart.js` (minified, without source maps). Those three files are the
whole page; they use relative URLs, so they can be served from any folder of
any static web server.

`dart run tool/build.dart --dev` makes an unminified build with source maps,
for debugging.

## Run

```shell
dart run tool/serve.dart        # http://localhost:8765/
dart run tool/serve.dart 9000   # another port
```

The server serves `build/` on the loopback interface only (127.0.0.1), with
the right content types. Stop it with Ctrl+C.

## Test

```shell
dart analyze
dart test
```

The tests run on the Dart VM and cover the code in `lib/src/`: reading the
spec and its name, the JSON syntax check, the options (form and YAML), the
error messages, the dependency note and the ZIP writer. The DOM code in
`web/` is kept thin and is not covered by these tests.

## Layout

- `lib/src/` — plain Dart without DOM access, tested on the VM.
  `generator_api.dart` is the only file that imports the generator's
  internals.
- `web/` — `index.html`, `styles.css` and the DOM code (`main.dart`,
  `src/`).
- `tool/` — the build and serve scripts.

## Options

The form covers the most used options. Any other option of the builder can be
written in "More options (build.yaml syntax)", either as a plain map of
options or as a whole `build.yaml`. A value written there wins over the form:
the matching control is disabled and marked "set in YAML". `input_folder`,
`output_folder` and `input_urls` only mean something to the builder and are
ignored.

### When the generator gets a new option

Nothing has to change here for the option to work in "More options": the
known keys are read from `GeneratorOptions.toJson()`, and a value is checked
against the type of the option's default (`bool`, `String`, list or map).
Edit this package only in these cases:

- The default is `null` or a number, or the items of a list / the fields of
  a map should be checked too: add the key to the tables in
  `lib/src/options.dart` (`_booleanOptions`, `_stringOptions`,
  `_stringListOptions`, `_mapListOptions`).
- The option should get a control in the form: add the markup to
  `web/index.html` (ids `opt-<key>`, `mark-<key>`, `hint-<key>`, like the
  existing ones) and one entry to `formOptions` in `lib/src/options.dart`.
- The option changes which packages the generated code imports: update
  `lib/src/dependency_note.dart`.

## Limits

- One spec at a time. `input_urls` is not supported (the page does not
  download anything).
- Generation runs on the main thread, so the page does not respond while a
  large spec is being generated.
- Numbers run as JavaScript numbers: `1.0` reads as `1`, and integers beyond
  2^53 lose precision. The page warns when the spec contains such numbers.
- The output is what `swagger_dart_code_generator` writes. The project that
  uses it still needs `build_runner` to generate the `.g.dart` (and, for
  Chopper, `.chopper.dart`) parts; the page shows the `dart pub add` and
  `dart run build_runner build` commands for the chosen options.
