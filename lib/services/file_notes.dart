import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../main.dart';

/// ملاحظة لاصقة على مكان في صفحة (الإحداثيات نسبية من 0 إلى 1)
class FileNote {
  FileNote({
    required this.id,
    required this.page,
    required this.x,
    required this.y,
    required this.text,
    this.color = 0xFFFFEB3B,
    DateTime? at,
  }) : at = at ?? DateTime.now();

  final String id;
  final int page; // يبدأ من 1
  double x, y;
  String text;
  int color;
  final DateTime at;

  Color get colorValue => Color(color);

  Map<String, dynamic> toJson() =>
      {'id': id, 'p': page, 'x': x, 'y': y, 't': text, 'c': color, 'at': at.toIso8601String()};

  factory FileNote.fromJson(Map<String, dynamic> j) => FileNote(
        id: j['id'] as String,
        page: (j['p'] as num).toInt(),
        x: (j['x'] as num).toDouble(),
        y: (j['y'] as num).toDouble(),
        text: j['t'] as String,
        color: (j['c'] as num?)?.toInt() ?? 0xFFFFEB3B,
        at: DateTime.tryParse(j['at'] as String? ?? ''),
      );
}

/// ملاحظات كل ملف تُحفظ على الجهاز فقط
class FileNotes {
  static const colors = [0xFFFFEB3B, 0xFFFFB74D, 0xFF81C784, 0xFF64B5F6, 0xFFF48FB1];

  static List<FileNote> of(String path) {
    final list = prefs
        .rawList('notes_$path')
        .map((s) => FileNote.fromJson(jsonDecode(s) as Map<String, dynamic>))
        .toList()
      ..sort((a, b) => a.page != b.page ? a.page.compareTo(b.page) : a.y.compareTo(b.y));
    return list;
  }

  static Future<void> _save(String path, List<FileNote> list) =>
      prefs.setRawList('notes_$path', [for (final n in list) jsonEncode(n.toJson())]);

  static Future<void> put(String path, FileNote note) async {
    final list = of(path)..removeWhere((n) => n.id == note.id);
    list.add(note);
    await _save(path, list);
  }

  static Future<void> remove(String path, String id) async {
    await _save(path, of(path)..removeWhere((n) => n.id == id));
  }

  static Future<void> clear(String path) => prefs.setRawList('notes_$path', const []);
}
