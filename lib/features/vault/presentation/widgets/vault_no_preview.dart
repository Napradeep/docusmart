import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/routing/app_routes.dart';
import '../../../../shared/widgets/file_type_visuals.dart';
import '../../../../shared/widgets/state_views.dart';
import '../../domain/vault_models.dart';

class VaultNoPreview extends StatelessWidget {
  const VaultNoPreview({super.key, required this.item, required this.message});

  final VaultItem item;
  final String message;

  @override
  Widget build(BuildContext context) {
    return EmptyStateView(
      icon: item.fileType.icon,
      title: 'No preview',
      message: message,
      action: FilledButton.tonalIcon(
        onPressed: () => context.canPop()
            ? context.pop(VaultItemAction.share)
            : context.go(AppRoutes.vault),
        icon: const Icon(Icons.share_outlined),
        label: const Text('Share'),
      ),
    );
  }
}
