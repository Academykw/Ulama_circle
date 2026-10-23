import 'package:flutter/material.dart';

import '../../admin_theme.dart';

/// Standard content-area layout for an admin section: a title/subtitle header
/// with an optional action on the right, then the section body.
///
/// The body is capped at [AdminTheme.maxContentWidth] and centred, so forms and
/// tables stay readable on a wide monitor instead of stretching edge to edge.
class AdminPage extends StatelessWidget {
  const AdminPage({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.action,
  });

  final String title;
  final String? subtitle;
  final Widget? action;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return Center(
      child: ConstrainedBox(
        constraints:
            const BoxConstraints(maxWidth: AdminTheme.maxContentWidth),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AdminTheme.space8,
            AdminTheme.space8,
            AdminTheme.space8,
            AdminTheme.space6,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: text.headlineMedium),
                        if (subtitle != null) ...[
                          const SizedBox(height: AdminTheme.space1 + 2),
                          Text(subtitle!,
                              style: text.bodyLarge
                                  ?.copyWith(color: AdminTheme.subtle)),
                        ],
                      ],
                    ),
                  ),
                  if (action != null) ...[
                    const SizedBox(width: AdminTheme.space4),
                    // Keeps a tall action (e.g. a button with a subtitle) from
                    // dragging the header's baseline around.
                    Padding(
                      padding: const EdgeInsets.only(top: AdminTheme.space1),
                      child: action!,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: AdminTheme.space5),
              const Divider(height: 1),
              const SizedBox(height: AdminTheme.space6),
              Expanded(child: child),
            ],
          ),
        ),
      ),
    );
  }
}
