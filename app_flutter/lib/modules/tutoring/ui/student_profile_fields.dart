import 'package:flutter/material.dart';

import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/session_agenda_display.dart';

export 'package:teacher_time_manager/domain/services/session_agenda_display.dart'
    show customTextbookVersion;

class StudentProfileValues {
  const StudentProfileValues({
    this.textbookVersionPreset = '',
    this.textbookVersionCustom = '',
    this.academicPerformance = '',
    this.schoolProgress = '',
  });

  final String textbookVersionPreset;
  final String textbookVersionCustom;
  final String academicPerformance;
  final String schoolProgress;

  factory StudentProfileValues.fromClass(TutoringClass? student) {
    if (student == null) return const StudentProfileValues();
    return StudentProfileValues(
      textbookVersionPreset: student.textbookVersionPreset,
      textbookVersionCustom: student.textbookVersionCustom,
      academicPerformance: student.academicPerformance,
      schoolProgress: student.schoolProgress,
    );
  }

  /// 展示用教材版本文案（兼容旧预设 + 自定义）。
  String get textbookVersionText {
    final preset = textbookVersionPreset.trim();
    final custom = textbookVersionCustom.trim();
    if (preset == customTextbookVersion ||
        (preset.isEmpty && custom.isNotEmpty)) {
      return custom;
    }
    if (preset.isNotEmpty) return preset;
    return custom;
  }

  StudentProfileValues copyWith({
    String? textbookVersionPreset,
    String? textbookVersionCustom,
    String? academicPerformance,
    String? schoolProgress,
  }) {
    return StudentProfileValues(
      textbookVersionPreset:
          textbookVersionPreset ?? this.textbookVersionPreset,
      textbookVersionCustom:
          textbookVersionCustom ?? this.textbookVersionCustom,
      academicPerformance: academicPerformance ?? this.academicPerformance,
      schoolProgress: schoolProgress ?? this.schoolProgress,
    );
  }
}

/// 教材版本 / 学生情况 / 教学进度，供学生表单、转化、课块弹层共用。
class StudentProfileFields extends StatefulWidget {
  const StudentProfileFields({
    super.key,
    required this.value,
    required this.onChanged,
    this.compact = false,
  });

  final StudentProfileValues value;
  final ValueChanged<StudentProfileValues> onChanged;
  final bool compact;

  @override
  State<StudentProfileFields> createState() => _StudentProfileFieldsState();
}

class _StudentProfileFieldsState extends State<StudentProfileFields> {
  late final TextEditingController _textbook;
  late final TextEditingController _academic;
  late final TextEditingController _progress;

  @override
  void initState() {
    super.initState();
    _syncFromValue(widget.value, resetControllers: true);
  }

  @override
  void didUpdateWidget(covariant StudentProfileFields oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value.textbookVersionPreset !=
            widget.value.textbookVersionPreset ||
        oldWidget.value.textbookVersionCustom !=
            widget.value.textbookVersionCustom ||
        oldWidget.value.academicPerformance !=
            widget.value.academicPerformance ||
        oldWidget.value.schoolProgress != widget.value.schoolProgress) {
      _syncFromValue(widget.value, resetControllers: false);
    }
  }

  void _syncFromValue(
    StudentProfileValues value, {
    required bool resetControllers,
  }) {
    final textbook = value.textbookVersionText;
    if (resetControllers) {
      _textbook = TextEditingController(text: textbook);
      _academic = TextEditingController(text: value.academicPerformance);
      _progress = TextEditingController(text: value.schoolProgress);
    } else {
      if (_textbook.text != textbook) {
        _textbook.text = textbook;
      }
      if (_academic.text != value.academicPerformance) {
        _academic.text = value.academicPerformance;
      }
      if (_progress.text != value.schoolProgress) {
        _progress.text = value.schoolProgress;
      }
    }
  }

  @override
  void dispose() {
    _textbook.dispose();
    _academic.dispose();
    _progress.dispose();
    super.dispose();
  }

  void _emit() {
    final textbook = _textbook.text.trim();
    widget.onChanged(
      StudentProfileValues(
        textbookVersionPreset:
            textbook.isEmpty ? '' : customTextbookVersion,
        textbookVersionCustom: textbook,
        academicPerformance: _academic.text.trim(),
        schoolProgress: _progress.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final gap = widget.compact ? 3.0 : 8.0;
    final style = widget.compact ? const TextStyle(fontSize: 11) : null;
    final decoration = InputDecoration(
      isDense: widget.compact,
      filled: true,
      fillColor: const Color(0xFFFFFFFF),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(widget.compact ? 6 : 4),
        borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(widget.compact ? 6 : 4),
        borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
      ),
      contentPadding: widget.compact
          ? const EdgeInsets.symmetric(horizontal: 8, vertical: 6)
          : null,
      labelStyle: widget.compact ? const TextStyle(fontSize: 10) : null,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _textbook,
          style: style,
          decoration: decoration.copyWith(
            labelText: '教材版本',
            hintText: '手动输入，如人教版',
          ),
          onChanged: (_) => _emit(),
        ),
        SizedBox(height: gap),
        TextField(
          controller: _academic,
          style: style,
          minLines: 1,
          maxLines: widget.compact ? 2 : 6,
          decoration: decoration.copyWith(labelText: '学生情况'),
          onChanged: (_) => _emit(),
        ),
        SizedBox(height: gap),
        TextField(
          controller: _progress,
          style: style,
          minLines: 1,
          maxLines: widget.compact ? 2 : 6,
          decoration: decoration.copyWith(labelText: '教学进度'),
          onChanged: (_) => _emit(),
        ),
      ],
    );
  }
}
