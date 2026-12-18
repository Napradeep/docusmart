import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/extensions/context_extensions.dart';
import '../../domain/vault_models.dart';

class VaultTextPreview extends StatefulWidget {
  const VaultTextPreview(this.opened, {super.key});

  final OpenedVaultItem opened;

  @override
  State<VaultTextPreview> createState() => _TextPreviewState();
}

class _TextPreviewState extends State<VaultTextPreview> {
  /// Very large text is cut so the screen stays responsive.
  static const int _maxBytes = 2 * 1024 * 1024;

  late final String _text;
  late final bool _truncated;

  @override
  void initState() {
    super.initState();
    final bytes = widget.opened.bytes;
    _truncated = bytes.length > _maxBytes;
    _text = utf8.decode(
      _truncated ? bytes.sublist(0, _maxBytes) : bytes,
      allowMalformed: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_truncated)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: Text(
                'Showing the first 2 MB. Share the file to see all of it.',
                style: context.textTheme.bodySmall,
              ),
            ),
          SelectableText(_text, style: context.textTheme.bodyMedium),
        ],
      ),
    );
  }
}
