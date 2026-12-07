/// Small DOM helpers.
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// The element with [id]; throws if the page lacks it.
T byId<T extends web.Element>(String id) {
  final element = web.document.getElementById(id);
  if (element == null) {
    throw StateError('The page has no element #$id');
  }
  return element as T;
}

/// Creates an element with optional class, text, attributes and children.
T create<T extends web.HTMLElement>(
  String tag, {
  String? className,
  String? text,
  Map<String, String> attributes = const {},
  List<web.Node> children = const [],
}) {
  final element = web.document.createElement(tag) as T;
  if (className != null) {
    element.className = className;
  }
  if (text != null) {
    element.textContent = text;
  }
  attributes.forEach((name, value) => element.setAttribute(name, value));
  for (final child in children) {
    element.append(child);
  }
  return element;
}

/// A text node.
web.Text textNode(String text) => web.document.createTextNode(text);

/// Removes all children of [element].
void clear(web.Element element) {
  element.textContent = '';
}

/// Completes after the browser had a chance to paint, so a busy state set
/// before is visible during the following synchronous work. Falls back to a
/// timer when animation frames do not run (background tab).
Future<void> afterNextPaint() {
  final completer = Completer<void>();
  void done() {
    if (!completer.isCompleted) {
      completer.complete();
    }
  }

  web.window.requestAnimationFrame(
    ((JSNumber _) {
      // The frame is painted after this callback; continue after that.
      Timer.run(done);
    }).toJS,
  );
  Timer(const Duration(milliseconds: 100), done);
  return completer.future;
}

/// Writes [text] to the clipboard with the Clipboard API. Returns false
/// when the API is missing or refuses.
Future<bool> writeClipboard(String text) async {
  final navigator = web.window.navigator;
  if (!navigator.has('clipboard')) {
    return false;
  }
  try {
    await navigator.clipboard.writeText(text).toDart;
    return true;
  } catch (_) {
    return false;
  }
}

/// Selects the contents of [node] and asks the browser to copy the
/// selection (the pre-Clipboard-API way). The selection stays, so the user
/// can press Ctrl+C if the browser refused.
bool copySelectionOf(web.Node node) {
  final selection = web.window.getSelection();
  if (selection == null) {
    return false;
  }
  selection.selectAllChildren(node);
  bool copied;
  try {
    copied = web.document.execCommand('copy');
  } catch (_) {
    copied = false;
  }
  if (copied) {
    selection.removeAllRanges();
  }
  return copied;
}

/// Offers [bytes] as a download named [fileName]. Returns the size of the
/// blob.
int downloadBytes(Uint8List bytes, String fileName, String mimeType) {
  final blob = web.Blob(
    <JSAny>[bytes.toJS].toJS,
    web.BlobPropertyBag(type: mimeType),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = create<web.HTMLAnchorElement>(
    'a',
    attributes: {'href': url, 'download': fileName},
  )..className = 'visually-hidden';
  web.document.body!.append(anchor);
  anchor.click();
  anchor.remove();
  // Revoke later: some browsers start the download asynchronously.
  Timer(const Duration(seconds: 30), () => web.URL.revokeObjectURL(url));
  return blob.size;
}

/// Formats a byte count like "14.1 kB".
String formatSize(int bytes) {
  if (bytes < 1000) {
    return '$bytes B';
  }
  if (bytes < 1000 * 1000) {
    return '${(bytes / 1000).toStringAsFixed(1)} kB';
  }
  return '${(bytes / 1000 / 1000).toStringAsFixed(2)} MB';
}
