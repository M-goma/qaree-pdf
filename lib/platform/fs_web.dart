import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// ملفات النسخة المتصفحية تُحفظ داخل المتصفح نفسه (IndexedDB) ولا تُرفع لأي خادم
class Fs {
  static web.IDBDatabase? _db;
  static final Map<String, (int, int)> _meta = {}; // المسار ← (الحجم، وقت التعديل)
  static final Map<String, Uint8List> _cache = {};

  static Future<JSAny?> _wait(web.IDBRequest r) {
    final c = Completer<JSAny?>();
    r.onsuccess = ((web.Event _) => c.complete(r.result)).toJS;
    r.onerror = ((web.Event _) => c.completeError(StateError('IndexedDB'))).toJS;
    return c.future;
  }

  static Future<void> init() async {
    try {
      final req = web.window.indexedDB.open('qaree_files', 1);
      req.onupgradeneeded = ((web.Event _) {
        final db = req.result as web.IDBDatabase;
        db.createObjectStore('data');
        db.createObjectStore('meta');
      }).toJS;
      _db = await _wait(req) as web.IDBDatabase;
      final st = _db!.transaction('meta'.toJS, 'readonly').objectStore('meta');
      final keys = (await _wait(st.getAllKeys()) as JSArray<JSAny?>).toDart;
      final vals = (await _wait(st.getAll()) as JSArray<JSAny?>).toDart;
      for (var i = 0; i < keys.length; i++) {
        final m = jsonDecode((vals[i] as JSString).toDart) as Map<String, dynamic>;
        _meta[(keys[i] as JSString).toDart] = ((m['s'] as num).toInt(), (m['m'] as num).toInt());
      }
      // نطلب من المتصفح ألا يمسح الملفات تلقائيًا
      web.window.navigator.storage.persist();
    } catch (_) {
      _db = null; // وضع التصفح الخاص: نعمل في الذاكرة فقط
    }
  }

  static Future<String> appDir() async => '/app';
  static Future<String> tempDir() async => '/tmp';
  static Future<void> ensureDir(String dir) async {}

  static Future<Uint8List> read(String path) async {
    final c = _cache[path];
    if (c != null) return c;
    if (_db == null) throw StateError('not found: $path');
    final st = _db!.transaction('data'.toJS, 'readonly').objectStore('data');
    final v = await _wait(st.get(path.toJS));
    if (v == null) throw StateError('not found: $path');
    final bytes = (v as JSUint8Array).toDart;
    return bytes;
  }

  static Future<void> write(String path, List<int> bytes) async {
    final b = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    final now = DateTime.now().millisecondsSinceEpoch;
    _meta[path] = (b.length, now);
    if (path.startsWith('/tmp/') || _db == null) {
      _cache[path] = b; // الملفات المؤقتة تبقى في الذاكرة فقط
      return;
    }
    final tx = _db!.transaction(['data'.toJS, 'meta'.toJS].toJS, 'readwrite');
    tx.objectStore('data').put(b.toJS, path.toJS);
    tx.objectStore('meta').put(jsonEncode({'s': b.length, 'm': now}).toJS, path.toJS);
    final c = Completer<void>();
    tx.oncomplete = ((web.Event _) => c.complete()).toJS;
    tx.onerror = ((web.Event _) => c.completeError(StateError('IndexedDB write'))).toJS;
    tx.onabort = ((web.Event _) {
      if (!c.isCompleted) c.completeError(StateError('مساحة المتصفح ممتلئة'));
    }).toJS;
    await c.future;
  }

  static bool exists(String path) => _meta.containsKey(path);
  static int size(String path) => _meta[path]?.$1 ?? 0;
  static DateTime? modified(String path) {
    final m = _meta[path]?.$2;
    return m == null ? null : DateTime.fromMillisecondsSinceEpoch(m);
  }

  static Future<void> delete(String path) async {
    _meta.remove(path);
    _cache.remove(path);
    if (_db == null) return;
    final tx = _db!.transaction(['data'.toJS, 'meta'.toJS].toJS, 'readwrite');
    tx.objectStore('data').delete(path.toJS);
    tx.objectStore('meta').delete(path.toJS);
  }

  static Future<void> rename(String from, String to) async {
    final b = await read(from);
    await write(to, b);
    await delete(from);
  }

  static Future<void> copy(String from, String to) async => write(to, await read(from));

  static List<String> list(String dir) {
    final p = dir.endsWith('/') ? dir : '$dir/';
    return _meta.keys.where((k) => k.startsWith(p) && !k.substring(p.length).contains('/')).toList();
  }
}
