import 'package:flutter/material.dart';

Color themeWash(BuildContext context, [double alpha = .08]) => Color.alphaBlend(
    Theme.of(context).colorScheme.primary.withValues(alpha: alpha),
    Theme.of(context).colorScheme.surface);
