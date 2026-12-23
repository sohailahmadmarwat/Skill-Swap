import 'package:flutter/material.dart';

import '../theme/colors.dart';

/// Shared search input used across the main student screens.
class AppSearchField extends StatelessWidget {
  const AppSearchField({
    super.key,
    this.fieldKey,
    required this.controller,
    required this.hintText,
    required this.onChanged,
    this.focusNode,
    this.onSubmitted,
    this.suffixIcon,
  });

  final Key? fieldKey;
  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String> onChanged;
  final FocusNode? focusNode;
  final ValueChanged<String>? onSubmitted;
  final Widget? suffixIcon;

  @override
  // The search box with a magnifier in front
  Widget build(BuildContext context) => TextField(
    key: fieldKey,
    controller: controller,
    focusNode: focusNode,
    textInputAction: TextInputAction.search,
    style: TextStyle(color: AppColors.textPrimary),
    onChanged: onChanged,
    onSubmitted: onSubmitted,
    decoration: InputDecoration(
      hintText: hintText,
      prefixIcon: Icon(Icons.search, color: AppColors.primary),
      suffixIcon: suffixIcon,
    ),
  );
}
