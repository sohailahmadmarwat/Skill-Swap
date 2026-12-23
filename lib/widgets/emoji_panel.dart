import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/material.dart';

import '../theme/colors.dart';

/// Emoji to put into [controller]. Large, so the chat loads it when needed.
class EmojiPanel extends StatelessWidget {
  const EmojiPanel({
    super.key,
    required this.controller,
    required this.onChanged,
  });

  final TextEditingController controller;
  final VoidCallback onChanged;

  @override
  // The emoji list below the chat; its colours follow the theme
  Widget build(BuildContext context) => EmojiPicker(
    textEditingController: controller,
    onEmojiSelected: (_, _) => onChanged(),
    onBackspacePressed: onChanged,
    config: Config(
      height: 270,
      emojiViewConfig: EmojiViewConfig(
        columns: 8,
        backgroundColor: AppColors.surface,
        noRecents: Text(
          'Emoji you use appear here',
          style: TextStyle(color: AppColors.textSecondary),
        ),
        loadingIndicator: const Center(child: CircularProgressIndicator()),
      ),
      categoryViewConfig: CategoryViewConfig(
        initCategory: Category.SMILEYS,
        backgroundColor: AppColors.surface,
        indicatorColor: AppColors.accent,
        iconColor: AppColors.textSecondary,
        iconColorSelected: AppColors.accent,
        backspaceColor: AppColors.accent,
        dividerColor: AppColors.border,
      ),
      skinToneConfig: SkinToneConfig(
        dialogBackgroundColor: AppColors.border,
        indicatorColor: AppColors.textSecondary,
      ),
      bottomActionBarConfig: const BottomActionBarConfig(enabled: false),
    ),
  );
}
