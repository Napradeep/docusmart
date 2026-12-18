import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Lets the reader navigate directly to a valid PDF page.
class PdfPageJumpDialog extends StatefulWidget {
  const PdfPageJumpDialog({
    super.key,
    required this.pageCount,
    required this.currentPage,
  });

  final int pageCount;
  final int currentPage;

  @override
  State<PdfPageJumpDialog> createState() => _PdfPageJumpDialogState();
}

class _PdfPageJumpDialogState extends State<PdfPageJumpDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _pageController = TextEditingController(
    text: '${widget.currentPage}',
  );

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState?.validate() ?? false) {
      Navigator.of(context).pop(int.parse(_pageController.text.trim()));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Go to page'),
      content: Form(
        key: _formKey,
        child: TextFormField(
          controller: _pageController,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          textInputAction: TextInputAction.go,
          onFieldSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            labelText: 'Page (1–${widget.pageCount})',
          ),
          validator: (value) {
            final page = int.tryParse(value?.trim() ?? '');
            if (page == null || page < 1 || page > widget.pageCount) {
              return 'Enter a number from 1 to ${widget.pageCount}';
            }
            return null;
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Go')),
      ],
    );
  }
}
