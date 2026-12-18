import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../domain/ocr_models.dart';
import '../bloc/ocr_bloc.dart';

class OcrLanguageSelector extends StatelessWidget {
  const OcrLanguageSelector({super.key, required this.language});

  final OcrLanguage language;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<OcrLanguage>(
      showSelectedIcon: false,
      segments: [
        for (final l in OcrLanguage.values)
          ButtonSegment(value: l, label: Text(l.label)),
      ],
      selected: {language},
      onSelectionChanged: (selection) =>
          context.read<OcrBloc>().add(OcrLanguageChanged(selection.first)),
    );
  }
}
