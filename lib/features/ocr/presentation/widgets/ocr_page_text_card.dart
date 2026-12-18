import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/extensions/context_extensions.dart';
import '../../domain/ocr_models.dart';
import '../bloc/ocr_bloc.dart';

class OcrPageTextCard extends StatefulWidget {
  const OcrPageTextCard({
    super.key,
    required this.page,
    required this.enabled,
    required this.showNumber,
  });

  final OcrPage page;
  final bool enabled;
  final bool showNumber;

  @override
  State<OcrPageTextCard> createState() => _PageTextCardState();
}

class _PageTextCardState extends State<OcrPageTextCard> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.page.text,
  );

  @override
  void didUpdateWidget(covariant OcrPageTextCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.page.text != _controller.text) {
      _controller.text = widget.page.text;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.showNumber)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: Text(
              'Page ${widget.page.pageNumber}',
              style: context.textTheme.labelLarge,
            ),
          ),
        TextField(
          controller: _controller,
          enabled: widget.enabled,
          maxLines: null,
          minLines: 3,
          keyboardType: TextInputType.multiline,
          style: const TextStyle(fontFamilyFallback: ['NotoSansTamil']),
          decoration: InputDecoration(
            hintText: 'No text on this page',
            semanticCounterText: 'Page ${widget.page.pageNumber}',
          ),
          onChanged: (text) => context.read<OcrBloc>().add(
            OcrPageEdited(widget.page.pageNumber, text),
          ),
        ),
      ],
    );
  }
}
