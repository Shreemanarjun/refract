import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

class BrowserSubscription {
  BrowserSubscription(this._target, this._event, this._callback);

  final web.EventTarget _target;
  final String _event;
  final JSExportedDartFunction _callback;

  void cancel() => _target.removeEventListener(_event, _callback);
}

BrowserSubscription subscribeHashChange(void Function() callback) {
  final fn = ((web.Event _) => callback()).toJS;
  web.window.addEventListener('hashchange', fn);
  return BrowserSubscription(web.window, 'hashchange', fn);
}

String currentLocationHash() => web.window.location.hash;

void setLocationHash(String hash) {
  if (web.window.location.hash != hash) web.window.location.hash = hash;
}

web.HTMLElement? asHtmlElement(web.Element? element) =>
    element != null && element.isA<web.HTMLElement>() ? element as web.HTMLElement : null;

web.HTMLInputElement? asInputElement(web.Element? element) =>
    element != null && element.isA<web.HTMLInputElement>() ? element as web.HTMLInputElement : null;

web.HTMLTextAreaElement? asTextAreaElement(web.Element? element) =>
    element != null && element.isA<web.HTMLTextAreaElement>() ? element as web.HTMLTextAreaElement : null;

web.HTMLSelectElement? asSelectElement(web.Element? element) =>
    element != null && element.isA<web.HTMLSelectElement>() ? element as web.HTMLSelectElement : null;

web.HTMLInputElement? asInputTarget(web.EventTarget? target) =>
    target != null && target.isA<web.HTMLInputElement>() ? target as web.HTMLInputElement : null;

void applyDocumentTheme(String theme) {
  final root = asHtmlElement(web.document.documentElement);
  if (root != null) {
    root.setAttribute('data-theme', theme);
    root.style.setProperty('color-scheme', theme == 'dark' ? 'dark' : 'light');
  }
}

void downloadBytes(Uint8List bytes, String filename, {String mime = 'application/octet-stream'}) {
  final blob = web.Blob(<web.BlobPart>[bytes.toJS].toJS, web.BlobPropertyBag(type: mime));
  final url = web.URL.createObjectURL(blob);
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = url
    ..download = filename
    ..style.display = 'none';
  web.document.body?.appendChild(anchor);
  anchor.click();
  anchor.remove();
  Timer(const Duration(seconds: 4), () => web.URL.revokeObjectURL(url));
}

void downloadText(String text, String filename, {String mime = 'text/plain;charset=utf-8'}) {
  downloadBytes(Uint8List.fromList(utf8.encode(text)), filename, mime: mime);
}

void downloadUrl(String url, String filename) {
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = url
    ..download = filename
    ..style.display = 'none';
  web.document.body?.appendChild(anchor);
  anchor.click();
  anchor.remove();
}

Future<bool> copyToClipboard(String text) async {
  try {
    await web.window.navigator.clipboard.writeText(text).toDart;
    return true;
  } catch (_) {
    // Fall back to a temporary selected textarea when the async clipboard is blocked.
  }
  try {
    final area = web.document.createElement('textarea') as web.HTMLTextAreaElement
      ..value = text
      ..style.position = 'fixed'
      ..style.opacity = '0'
      ..style.left = '-9999px';
    web.document.body?.appendChild(area);
    area.focus();
    area.select();
    final ok = web.document.execCommand('copy');
    area.remove();
    return ok;
  } catch (_) {
    return false;
  }
}

Future<Uint8List> readBrowserFile(web.File file) async {
  final buffer = await file.arrayBuffer().toDart;
  return Uint8List.view(buffer.toDart);
}

web.HTMLInputElement? inputElementById(String id) => web.document.getElementById(id) as web.HTMLInputElement?;

web.HTMLTextAreaElement? textAreaById(String id) => web.document.getElementById(id) as web.HTMLTextAreaElement?;

void focusElementById(String id) {
  final element = asHtmlElement(web.document.getElementById(id));
  element?.focus();
}

void setInputValue(String id, String value) {
  final element = web.document.getElementById(id);
  final input = asInputElement(element);
  if (input != null) {
    input.value = value;
    return;
  }
  final area = asTextAreaElement(element);
  if (area != null) area.value = value;
}

String? inputValue(String id) {
  final element = web.document.getElementById(id);
  final input = asInputElement(element);
  if (input != null) return input.value;
  final area = asTextAreaElement(element);
  return area?.value;
}

void openExternal(String url) {
  web.window.open(url, '_blank', 'noopener,noreferrer');
}

void scrollElementIntoView(String id) {
  web.document.getElementById(id)?.scrollIntoView(web.ScrollIntoViewOptions(block: 'center'));
}

void scrollToId(String id) {
  web.document.getElementById(id)?.scrollIntoView();
}

void preventEventDefault(web.Event event) => event.preventDefault();

void setElementScrollTop(String id, double top) {
  final element = asHtmlElement(web.document.getElementById(id));
  if (element != null) element.scrollTop = top;
}

void setElementScrollLeft(String id, double left) {
  final element = asHtmlElement(web.document.getElementById(id));
  if (element != null) element.scrollLeft = left;
}
