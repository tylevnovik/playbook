import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:collection/collection.dart';
import '../../../../core/localization/app_localizations.dart';
import '../../../../domain/entities/message.dart';
import '../../../../domain/entities/character.dart';
import '../../../common/widgets/adaptive_image.dart';

class ChatBubble extends StatefulWidget {
  final Message message;
  final String characterName;
  final String? characterAvatar;
  final String? characterSprite;
  final int branchCount;
  final int currentBranchIndex;
  final VoidCallback? onPreviousBranch;
  final VoidCallback? onNextBranch;
  final VoidCallback? onToggleCanon;
  final VoidCallback? onDeleteMessage;
  final VoidCallback? onContinueFromHere;
  final VoidCallback? onRegenerateReply;
  final VoidCallback? onCompareBranches;
  final VoidCallback? onSuggestMemory;
  final VoidCallback? onDeleteDescendants;
  final Function(String newContent)? onEditMessage;
  final Function(String selectedText, String instruction, String? senderId)?
  onRewrite;
  final Function(String selectedText)? onExtractToWorldBook;
  final List<Character> availableCharacters;
  final String username;

  const ChatBubble({
    super.key,
    required this.message,
    required this.characterName,
    this.characterAvatar,
    this.characterSprite,
    this.branchCount = 1,
    this.currentBranchIndex = 0,
    this.onPreviousBranch,
    this.onNextBranch,
    this.onToggleCanon,
    this.onDeleteMessage,
    this.onContinueFromHere,
    this.onRegenerateReply,
    this.onCompareBranches,
    this.onSuggestMemory,
    this.onDeleteDescendants,
    this.onEditMessage,
    this.onRewrite,
    this.onExtractToWorldBook,
    this.availableCharacters = const [],
    this.username = 'User',
  });

  @override
  State<ChatBubble> createState() => _ChatBubbleState();
}

class _ChatBubbleState extends State<ChatBubble> {
  bool _isEditing = false;
  late TextEditingController _controller;
  String _selectedText = '';

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.message.content);
  }

  @override
  void didUpdateWidget(covariant ChatBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.message.content != widget.message.content) {
      _controller.text = widget.message.content;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _formatTime(DateTime dt) {
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  void _showRewriteDialog(BuildContext context, String selectedText) {
    if (widget.availableCharacters.isEmpty) return;
    showDialog(
      context: context,
      builder: (context) {
        final loc = AppLocalizations.of(context)!;
        return AlertDialog(
          title: Text(loc.get('rewriteAsCharacterTitle')),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: widget.availableCharacters.map((char) {
                return ListTile(
                  leading: CircleAvatar(
                    backgroundImage: adaptiveImageProvider(char.avatarPath),
                    child: char.avatarPath == null || char.avatarPath!.isEmpty
                        ? Text(
                            char.name.isNotEmpty
                                ? char.name[0].toUpperCase()
                                : '?',
                          )
                        : null,
                  ),
                  title: Text(char.name),
                  onTap: () {
                    Navigator.pop(context);
                    widget.onRewrite?.call(
                      selectedText,
                      '以 ${char.name} 的视角重写这一段故事',
                      char.id,
                    );
                  },
                );
              }).toList(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(loc.get('cancel')),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isUser = widget.message.role == MessageRole.user;
    final isSystem = widget.message.role == MessageRole.system;
    final isDm = widget.message.senderId == 'dm';

    if (isSystem) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              widget.message.content,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    if (isDm) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_isEditing)
              _buildEditField(theme)
            else
              SelectionArea(
                onSelectionChanged: (value) {
                  setState(() {
                    _selectedText = value?.plainText ?? '';
                  });
                },
                contextMenuBuilder: _buildContextMenu,
                child: MarkdownBody(
                  data: widget.message.content,
                  styleSheet: MarkdownStyleSheet(
                    p: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurface.withValues(
                        alpha: 0.85,
                      ),
                      fontStyle: FontStyle.italic,
                      height: 1.6,
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (widget.branchCount > 1) ...[
                    _buildBranchControls(theme, iconSize: 14, fontSize: 10),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    _formatTime(widget.message.createdAt),
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 10,
                      color: theme.colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.5,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    constraints: const BoxConstraints(),
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      widget.message.isCanon
                          ? Icons.push_pin
                          : Icons.push_pin_outlined,
                      size: 12,
                      color: widget.message.isCanon
                          ? Colors.amber[700]
                          : theme.colorScheme.onSurfaceVariant.withValues(
                              alpha: 0.3,
                            ),
                    ),
                    onPressed: widget.onToggleCanon,
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    constraints: const BoxConstraints(),
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      Icons.edit_outlined,
                      size: 12,
                      color: theme.colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.3,
                      ),
                    ),
                    onPressed: () {
                      setState(() {
                        _isEditing = true;
                      });
                    },
                  ),
                  const SizedBox(width: 8),
                  _buildGenerateAlternateButton(theme, size: 12),
                  const SizedBox(width: 8),
                  _buildMoreActions(theme),
                  const SizedBox(width: 8),
                  IconButton(
                    constraints: const BoxConstraints(),
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      Icons.delete_outline,
                      size: 12,
                      color: theme.colorScheme.error.withValues(alpha: 0.5),
                    ),
                    tooltip: AppLocalizations.of(context)!.get('deleteMessage'),
                    onPressed: widget.onDeleteMessage,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final senderChar = widget.availableCharacters.firstWhereOrNull(
      (c) => c.id == widget.message.senderId,
    );
    final importedSpeakerName = _importedSpeakerName(widget.message.senderId);
    final String displayName;
    final String? displayAvatar;
    final bool isUserImpersonating = isUser && widget.message.senderId != null;

    if (senderChar != null) {
      displayName = isUserImpersonating
          ? '${senderChar.name} (扮演)'
          : senderChar.name;
      displayAvatar = senderChar.avatarPath;
    } else if (importedSpeakerName != null) {
      displayName = importedSpeakerName;
      displayAvatar = null;
    } else {
      if (isUser) {
        displayName = widget.username;
        displayAvatar = null;
      } else {
        displayName = widget.characterName;
        displayAvatar = widget.characterAvatar;
      }
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
      child: Row(
        mainAxisAlignment: isUser
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isUser) ...[
            _buildSenderVisual(theme, displayName, displayAvatar),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Column(
              crossAxisAlignment: isUser
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 2, left: 4, right: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        displayName,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: isUser
                              ? (isUserImpersonating
                                    ? theme.colorScheme.secondary
                                    : theme.colorScheme.tertiary)
                              : theme.colorScheme.primary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (_tokenLabel(context) != null) ...[
                        const SizedBox(width: 6),
                        Text(
                          _tokenLabel(context)!,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (_isEditing)
                  _buildEditField(theme)
                else
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isUser
                          ? (isUserImpersonating
                                ? theme.colorScheme.secondaryContainer
                                : theme.colorScheme.primaryContainer)
                          : theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.only(
                        topLeft: const Radius.circular(16),
                        topRight: const Radius.circular(16),
                        bottomLeft: Radius.circular(isUser ? 16 : 4),
                        bottomRight: Radius.circular(isUser ? 4 : 16),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.03),
                          blurRadius: 4,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: SelectionArea(
                      onSelectionChanged: (value) {
                        setState(() {
                          _selectedText = value?.plainText ?? '';
                        });
                      },
                      contextMenuBuilder: _buildContextMenu,
                      child: MarkdownBody(
                        data: widget.message.content,
                        styleSheet: MarkdownStyleSheet(
                          p: theme.textTheme.bodyMedium?.copyWith(
                            color: isUser
                                ? (isUserImpersonating
                                      ? theme.colorScheme.onSecondaryContainer
                                      : theme.colorScheme.onPrimaryContainer)
                                : theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (!_isEditing) _buildAttachments(theme),
                Padding(
                  padding: const EdgeInsets.only(top: 4, left: 4, right: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.branchCount > 1) ...[
                        _buildBranchControls(theme, iconSize: 16, fontSize: 11),
                        const SizedBox(width: 8),
                      ],
                      Text(
                        _formatTime(widget.message.createdAt),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant.withValues(
                            alpha: 0.6,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        constraints: const BoxConstraints(),
                        padding: EdgeInsets.zero,
                        icon: Icon(
                          widget.message.isCanon
                              ? Icons.push_pin
                              : Icons.push_pin_outlined,
                          size: 14,
                          color: widget.message.isCanon
                              ? Colors.amber[700]
                              : theme.colorScheme.onSurfaceVariant.withValues(
                                  alpha: 0.4,
                                ),
                        ),
                        tooltip: AppLocalizations.of(
                          context,
                        )!.get('pinMainline'),
                        onPressed: widget.onToggleCanon,
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        constraints: const BoxConstraints(),
                        padding: EdgeInsets.zero,
                        icon: Icon(
                          Icons.edit_outlined,
                          size: 14,
                          color: theme.colorScheme.onSurfaceVariant.withValues(
                            alpha: 0.4,
                          ),
                        ),
                        tooltip: AppLocalizations.of(
                          context,
                        )!.get('editMessage'),
                        onPressed: () {
                          setState(() {
                            _isEditing = true;
                          });
                        },
                      ),
                      const SizedBox(width: 8),
                      if (!isUser) ...[
                        _buildGenerateAlternateButton(theme, size: 14),
                        const SizedBox(width: 8),
                      ],
                      _buildMoreActions(theme),
                      const SizedBox(width: 8),
                      IconButton(
                        constraints: const BoxConstraints(),
                        padding: EdgeInsets.zero,
                        icon: Icon(
                          Icons.delete_outline,
                          size: 14,
                          color: theme.colorScheme.error.withValues(alpha: 0.5),
                        ),
                        tooltip: AppLocalizations.of(
                          context,
                        )!.get('deleteMessage'),
                        onPressed: widget.onDeleteMessage,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (isUser) ...[
            const SizedBox(width: 8),
            CircleAvatar(
              radius: 16,
              backgroundColor: displayAvatar != null && displayAvatar.isNotEmpty
                  ? null
                  : theme.colorScheme.tertiaryContainer,
              backgroundImage: adaptiveImageProvider(displayAvatar),
              child: displayAvatar == null || displayAvatar.isEmpty
                  ? Text(
                      displayName.isNotEmpty
                          ? displayName[0].toUpperCase()
                          : 'U',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onTertiaryContainer,
                      ),
                    )
                  : null,
            ),
          ],
        ],
      ),
    );
  }

  String? _importedSpeakerName(String? senderId) {
    if (senderId == null || !senderId.startsWith('st:')) return null;
    final name = senderId.substring(3).trim();
    return name.isEmpty ? null : name;
  }

  Widget _buildSenderVisual(
    ThemeData theme,
    String displayName,
    String? displayAvatar,
  ) {
    final spriteProvider = adaptiveImageProvider(widget.characterSprite);
    if (spriteProvider != null) {
      return Tooltip(
        message: displayName,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              border: Border.all(color: theme.colorScheme.outlineVariant),
              borderRadius: BorderRadius.circular(8),
            ),
            child: SizedBox(
              width: 56,
              height: 76,
              child: Image(image: spriteProvider, fit: BoxFit.contain),
            ),
          ),
        ),
      );
    }

    return CircleAvatar(
      radius: 16,
      backgroundColor: theme.colorScheme.primaryContainer,
      backgroundImage: adaptiveImageProvider(displayAvatar),
      child: displayAvatar == null || displayAvatar.isEmpty
          ? Text(
              displayName.isNotEmpty ? displayName[0].toUpperCase() : '?',
              style: theme.textTheme.labelMedium,
            )
          : null,
    );
  }

  String? _tokenLabel(BuildContext context) {
    final tokens = widget.message.tokensUsed;
    if (tokens == null || tokens <= 0) return null;
    return AppLocalizations.of(
      context,
    )!.get('messageTokenCount').replaceAll('{count}', '$tokens');
  }

  Widget _buildBranchControls(
    ThemeData theme, {
    required double iconSize,
    required double fontSize,
  }) {
    final loc = AppLocalizations.of(context)!;
    final counter = '${widget.currentBranchIndex + 1}/${widget.branchCount}';
    final counterText = Text(
      counter,
      style: theme.textTheme.labelSmall?.copyWith(
        fontSize: fontSize,
        color: theme.colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.bold,
      ),
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          constraints: const BoxConstraints(),
          padding: EdgeInsets.zero,
          icon: Icon(Icons.chevron_left, size: iconSize),
          onPressed: widget.currentBranchIndex > 0
              ? widget.onPreviousBranch
              : null,
        ),
        Tooltip(
          message: loc.get('openBranchPicker'),
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: widget.onCompareBranches,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: counterText,
            ),
          ),
        ),
        IconButton(
          constraints: const BoxConstraints(),
          padding: EdgeInsets.zero,
          icon: Icon(Icons.chevron_right, size: iconSize),
          onPressed: widget.currentBranchIndex < widget.branchCount - 1
              ? widget.onNextBranch
              : null,
        ),
      ],
    );
  }

  Widget _buildGenerateAlternateButton(
    ThemeData theme, {
    required double size,
  }) {
    final onRegenerateReply = widget.onRegenerateReply;
    if (widget.message.role != MessageRole.assistant ||
        onRegenerateReply == null) {
      return const SizedBox.shrink();
    }
    return IconButton(
      constraints: const BoxConstraints(),
      padding: EdgeInsets.zero,
      icon: Icon(
        Icons.add_comment_outlined,
        size: size,
        color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
      ),
      tooltip: AppLocalizations.of(context)!.get('generateAlternateReply'),
      onPressed: onRegenerateReply,
    );
  }

  Widget _buildMoreActions(ThemeData theme) {
    final loc = AppLocalizations.of(context)!;
    return PopupMenuButton<String>(
      tooltip: loc.get('moreMessageActions'),
      icon: Icon(
        Icons.more_horiz,
        size: 14,
        color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
      ),
      onSelected: (value) {
        switch (value) {
          case 'continue':
            widget.onContinueFromHere?.call();
            break;
          case 'regenerate':
            widget.onRegenerateReply?.call();
            break;
          case 'compare':
            widget.onCompareBranches?.call();
            break;
          case 'memory':
            widget.onSuggestMemory?.call();
            break;
          case 'delete_descendants':
            widget.onDeleteDescendants?.call();
            break;
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 'continue',
          enabled: widget.onContinueFromHere != null,
          child: Text(loc.get('continueFromHere')),
        ),
        PopupMenuItem(
          value: 'regenerate',
          enabled: widget.onRegenerateReply != null,
          child: Text(loc.get('regenerateReply')),
        ),
        PopupMenuItem(
          value: 'compare',
          enabled: widget.onCompareBranches != null,
          child: Text(loc.get('compareBranches')),
        ),
        PopupMenuItem(
          value: 'memory',
          enabled: widget.onSuggestMemory != null,
          child: Text(loc.get('suggestMemory')),
        ),
        PopupMenuItem(
          value: 'delete_descendants',
          enabled: widget.onDeleteDescendants != null,
          child: Text(loc.get('deleteFollowingBranches')),
        ),
      ],
    );
  }

  Widget _buildEditField(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.primary, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          TextField(
            controller: _controller,
            maxLines: null,
            decoration: InputDecoration(
              border: InputBorder.none,
              hintText: AppLocalizations.of(context)!.get('editMessageHint'),
            ),
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton(
                onPressed: () {
                  setState(() {
                    _isEditing = false;
                    _controller.text = widget.message.content;
                  });
                },
                child: Text(AppLocalizations.of(context)!.get('cancel')),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: () {
                  if (_controller.text.trim().isNotEmpty) {
                    widget.onEditMessage?.call(_controller.text.trim());
                  }
                  setState(() {
                    _isEditing = false;
                  });
                },
                child: Text(AppLocalizations.of(context)!.get('save')),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAttachments(ThemeData theme) {
    final attachments = widget.message.attachments;
    if (attachments == null || attachments.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: attachments.map((attachment) {
          Widget image;
          try {
            image = Image.memory(
              base64Decode(attachment.path),
              width: 160,
              height: 120,
              fit: BoxFit.cover,
            );
          } catch (_) {
            image = adaptiveImage(
              attachment.path,
              width: 160,
              height: 120,
              fit: BoxFit.cover,
              errorBuilder: Icon(
                Icons.broken_image_outlined,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            );
          }

          return ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: theme.colorScheme.outlineVariant),
                borderRadius: BorderRadius.circular(8),
              ),
              child: image,
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildContextMenu(
    BuildContext context,
    SelectableRegionState regionState,
  ) {
    final loc = AppLocalizations.of(context)!;
    final buttonItems = regionState.contextMenuButtonItems;
    if (_selectedText.isEmpty) {
      return AdaptiveTextSelectionToolbar.buttonItems(
        anchors: regionState.contextMenuAnchors,
        buttonItems: buttonItems,
      );
    }
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: regionState.contextMenuAnchors,
      buttonItems: [
        ...buttonItems,
        if (widget.availableCharacters.isNotEmpty)
          ContextMenuButtonItem(
            label: loc.get('rewritePerspective'),
            onPressed: () {
              ContextMenuController.removeAny();
              _showRewriteDialog(context, _selectedText);
            },
          ),
        ContextMenuButtonItem(
          label: loc.get('continueSelectedText'),
          onPressed: () {
            ContextMenuController.removeAny();
            widget.onRewrite?.call(_selectedText, '续写', null);
          },
        ),
        ContextMenuButtonItem(
          label: loc.get('sendToWorldBook'),
          onPressed: () {
            ContextMenuController.removeAny();
            widget.onExtractToWorldBook?.call(_selectedText);
          },
        ),
      ],
    );
  }
}
