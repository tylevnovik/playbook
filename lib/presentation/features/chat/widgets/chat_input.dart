import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:collection/collection.dart';
import '../../../../core/localization/app_localizations.dart';
import '../../../../core/utils/media_asset_attachment.dart';
import '../../../../core/utils/quick_reply_variable_expander.dart';
import '../../../../core/utils/slash_command_parser.dart';
import '../../../../domain/entities/character.dart';
import '../../../../domain/entities/media_asset.dart';
import '../../../../domain/entities/message.dart';
import '../../../../domain/entities/persona.dart';
import '../../../../domain/entities/quick_reply.dart';
import '../../../common/widgets/adaptive_image.dart';

class ChatInput extends StatefulWidget {
  final Function(String, List<MessageAttachment>, String?) onSend;
  final bool isSending;
  final List<Character> chatCharacters;
  final List<Character> allAvailableCharacters;
  final List<UserPersona> personas;
  final List<QuickReply> quickReplies;
  final List<MediaAsset> mediaAssets;
  final String defaultPersonaId;
  final String username;

  const ChatInput({
    super.key,
    required this.onSend,
    this.isSending = false,
    this.chatCharacters = const [],
    this.allAvailableCharacters = const [],
    this.personas = const [],
    this.quickReplies = const [],
    this.mediaAssets = const [],
    this.defaultPersonaId = UserPersona.defaultPersonaId,
    this.username = 'User',
  });

  @override
  State<ChatInput> createState() => _ChatInputState();
}

class _ChatInputState extends State<ChatInput> {
  final _controller = TextEditingController();
  final List<_PendingAttachment> _selectedAttachments = [];
  late final FocusNode _focusNode;

  // Speaking identity state: null = User, 'dm' = DM, or character.id
  String? _selectedSenderId;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode(
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.enter) {
          if (HardwareKeyboard.instance.isShiftPressed) {
            return KeyEventResult.ignored;
          } else {
            _handleSend();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final image = await picker.pickImage(source: ImageSource.gallery);
    if (image != null) {
      final bytes = await image.readAsBytes();
      setState(() {
        _selectedAttachments.add(
          _PendingAttachment(
            bytes: bytes,
            mimeType: image.mimeType ?? _mimeTypeFromPath(image.path),
          ),
        );
      });
    }
  }

  void _addGalleryAsset(BuildContext context, MediaAsset asset) {
    try {
      final attachment = mediaAssetToMessageAttachment(asset);
      final bytes = base64Decode(attachment.path);
      setState(() {
        _selectedAttachments.add(
          _PendingAttachment(bytes: bytes, mimeType: attachment.mimeType),
        );
      });
    } catch (_) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context)!.get('addGalleryAssetFailed'),
          ),
        ),
      );
    }
  }

  void _removeAttachment(int index) {
    setState(() {
      _selectedAttachments.removeAt(index);
    });
  }

  void _handleSend() {
    if (widget.isSending) return;
    final text = _controller.text.trim();
    if (text.isNotEmpty || _selectedAttachments.isNotEmpty) {
      final command = SlashCommandParser.parse(
        text,
        characters: widget.allAvailableCharacters,
        personas: widget.personas,
        defaultPersonaId: widget.defaultPersonaId,
      );
      final content = command?.content ?? text;
      if (content.isEmpty && _selectedAttachments.isEmpty) return;
      widget.onSend(
        content,
        _selectedAttachments
            .map((attachment) => attachment.toMessageAttachment())
            .toList(),
        command == null ? _selectedSenderId : command.senderId,
      );
      _controller.clear();
      setState(() {
        _selectedAttachments.clear();
      });
    }
  }

  void _showIdentityPicker(BuildContext context) {
    final theme = Theme.of(context);
    _searchQuery = '';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.5),
      builder: (context) {
        final loc = AppLocalizations.of(context)!;
        return StatefulBuilder(
          builder: (context, setModalState) {
            final List<Character> filteredCharacters = widget
                .allAvailableCharacters
                .where(
                  (c) =>
                      c.name.toLowerCase().contains(
                        _searchQuery.toLowerCase(),
                      ) ||
                      c.description.toLowerCase().contains(
                        _searchQuery.toLowerCase(),
                      ),
                )
                .toList();
            final filteredPersonas = widget.personas
                .where((persona) => persona.id != widget.defaultPersonaId)
                .where(
                  (persona) =>
                      persona.name.toLowerCase().contains(
                        _searchQuery.toLowerCase(),
                      ) ||
                      persona.description.toLowerCase().contains(
                        _searchQuery.toLowerCase(),
                      ),
                )
                .toList();

            return DraggableScrollableSheet(
              initialChildSize: 0.65,
              minChildSize: 0.4,
              maxChildSize: 0.9,
              builder: (context, scrollController) {
                return Container(
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(28),
                    ),
                  ),
                  child: Column(
                    children: [
                      // Handle bar
                      Container(
                        width: 36,
                        height: 4,
                        margin: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.onSurfaceVariant.withValues(
                            alpha: 0.4,
                          ),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      // Title
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            Text(
                              loc.get('chooseSpeakerIdentity'),
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Search bar
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: TextField(
                          decoration: InputDecoration(
                            hintText: loc.get('searchCharacterLibrary'),
                            prefixIcon: const Icon(Icons.search),
                            filled: true,
                            fillColor: theme.colorScheme.surfaceContainerHighest
                                .withValues(alpha: 0.5),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide: BorderSide.none,
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                          ),
                          onChanged: (val) {
                            setModalState(() {
                              _searchQuery = val;
                            });
                          },
                        ),
                      ),
                      const Divider(height: 1),
                      // Options list
                      Expanded(
                        child: ListView(
                          controller: scrollController,
                          children: [
                            // 1. User Option
                            _buildIdentityTile(
                              title: loc
                                  .get('defaultUserSpeaker')
                                  .replaceAll('{name}', widget.username),
                              subtitle: loc.get('defaultUserSpeakerSubtitle'),
                              isSelected: _selectedSenderId == null,
                              icon: Icons.person_outline,
                              color: theme.colorScheme.primary,
                              onTap: () {
                                setState(() {
                                  _selectedSenderId = null;
                                });
                                Navigator.pop(context);
                              },
                              theme: theme,
                            ),
                            // 2. DM Option
                            _buildIdentityTile(
                              title: loc.get('dmSpeaker'),
                              subtitle: loc.get('dmSpeakerSubtitle'),
                              isSelected: _selectedSenderId == 'dm',
                              icon: Icons.auto_stories_outlined,
                              color: Colors.amber[800]!,
                              onTap: () {
                                setState(() {
                                  _selectedSenderId = 'dm';
                                });
                                Navigator.pop(context);
                              },
                              theme: theme,
                            ),
                            if (filteredPersonas.isNotEmpty) ...[
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 24,
                                  vertical: 8,
                                ),
                                child: Text(
                                  loc.get('personaLibrary'),
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant
                                        .withValues(alpha: 0.6),
                                  ),
                                ),
                              ),
                              ...filteredPersonas.map((persona) {
                                final senderId = 'persona:${persona.id}';
                                return _buildIdentityTile(
                                  title: persona.name,
                                  subtitle: persona.description,
                                  avatarUrl: persona.avatarPath,
                                  isSelected: _selectedSenderId == senderId,
                                  icon: Icons.account_circle_outlined,
                                  color: theme.colorScheme.tertiary,
                                  onTap: () {
                                    setState(() {
                                      _selectedSenderId = senderId;
                                    });
                                    Navigator.pop(context);
                                  },
                                  theme: theme,
                                );
                              }),
                            ],
                            // Divider
                            if (filteredCharacters.isNotEmpty) ...[
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 24,
                                  vertical: 8,
                                ),
                                child: Text(
                                  loc.get('characterLibrarySkins'),
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant
                                        .withValues(alpha: 0.6),
                                  ),
                                ),
                              ),
                              ...filteredCharacters.map((char) {
                                final isSelected = _selectedSenderId == char.id;
                                return _buildIdentityTile(
                                  title: char.name,
                                  subtitle: char.description,
                                  avatarUrl: char.avatarPath,
                                  isSelected: isSelected,
                                  onTap: () {
                                    setState(() {
                                      _selectedSenderId = char.id;
                                    });
                                    Navigator.pop(context);
                                  },
                                  theme: theme,
                                );
                              }),
                            ],
                            if (filteredCharacters.isEmpty &&
                                filteredPersonas.isEmpty &&
                                _searchQuery.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.all(32.0),
                                child: Center(
                                  child: Text(
                                    loc.get('noSpeakerMatches'),
                                    style: const TextStyle(color: Colors.grey),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  void _showQuickReplyPicker(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.5),
      builder: (context) {
        return DraggableScrollableSheet(
          initialChildSize: 0.5,
          minChildSize: 0.35,
          maxChildSize: 0.85,
          builder: (context, scrollController) {
            return Container(
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(28),
                ),
              ),
              child: Column(
                children: [
                  Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.4,
                      ),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        loc.get('quickReplies'),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView.builder(
                      controller: scrollController,
                      itemCount: widget.quickReplies.length,
                      itemBuilder: (context, index) {
                        final reply = widget.quickReplies[index];
                        final preview = QuickReplyVariableExpander.expand(
                          reply.content,
                          username: widget.username,
                          characters: widget.chatCharacters,
                        );
                        return ListTile(
                          leading: Icon(
                            reply.isBuiltIn
                                ? Icons.bolt_outlined
                                : Icons.forum_outlined,
                          ),
                          title: Text(reply.title),
                          subtitle: Text(
                            preview,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () {
                            Navigator.pop(context);
                            _insertQuickReply(reply);
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showGalleryAssetPicker(
    BuildContext context,
    List<MediaAsset> galleryAssets,
  ) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;
    final parentContext = context;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.5),
      builder: (sheetContext) {
        return DraggableScrollableSheet(
          initialChildSize: 0.55,
          minChildSize: 0.35,
          maxChildSize: 0.9,
          builder: (context, scrollController) {
            return Container(
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(28),
                ),
              ),
              child: Column(
                children: [
                  Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.4,
                      ),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        loc.get('galleryAssets'),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: GridView.builder(
                      controller: scrollController,
                      padding: const EdgeInsets.all(16),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 150,
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                            childAspectRatio: 0.9,
                          ),
                      itemCount: galleryAssets.length,
                      itemBuilder: (context, index) {
                        final asset = galleryAssets[index];
                        ImageProvider<Object>? provider;
                        try {
                          provider = adaptiveImageProvider(asset.dataUri);
                        } catch (_) {
                          provider = null;
                        }
                        return InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () {
                            Navigator.pop(sheetContext);
                            _addGalleryAsset(parentContext, asset);
                          },
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (provider != null)
                                  Image(image: provider, fit: BoxFit.cover)
                                else
                                  ColoredBox(
                                    color: theme
                                        .colorScheme
                                        .surfaceContainerHighest,
                                    child: Icon(
                                      Icons.image_not_supported_outlined,
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  bottom: 0,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(
                                        alpha: 0.55,
                                      ),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.all(8),
                                      child: Text(
                                        asset.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(color: Colors.white),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _insertQuickReply(QuickReply reply) {
    final expanded = QuickReplyVariableExpander.expand(
      reply.content,
      username: widget.username,
      characters: widget.chatCharacters,
    );
    final current = _controller.text;
    final selection = _controller.selection;
    final start = selection.isValid ? selection.start : current.length;
    final end = selection.isValid ? selection.end : current.length;
    final prefix = current.substring(0, start);
    final suffix = current.substring(end);
    final spacer = prefix.isEmpty || prefix.endsWith('\n') ? '' : '\n';
    final inserted = '$prefix$spacer$expanded$suffix';
    final cursor = (prefix + spacer + expanded).length;
    _controller.value = TextEditingValue(
      text: inserted,
      selection: TextSelection.collapsed(offset: cursor),
    );
    _focusNode.requestFocus();
  }

  Widget _buildIdentityTile({
    required String title,
    required String subtitle,
    IconData? icon,
    String? avatarUrl,
    Color? color,
    required bool isSelected,
    required VoidCallback onTap,
    required ThemeData theme,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
      leading: CircleAvatar(
        radius: 20,
        backgroundColor: color != null
            ? color.withValues(alpha: 0.15)
            : theme.colorScheme.surfaceContainerHighest,
        backgroundImage: adaptiveImageProvider(avatarUrl),
        child: avatarUrl == null || avatarUrl.isEmpty
            ? Icon(
                icon ?? Icons.person,
                color: color ?? theme.colorScheme.onSurfaceVariant,
              )
            : null,
      ),
      title: Text(
        title,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      subtitle: Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
        ),
      ),
      trailing: isSelected
          ? Icon(Icons.check_circle, color: theme.colorScheme.primary)
          : null,
      onTap: onTap,
    );
  }

  Widget _buildCurrentIdentityAvatar(ThemeData theme) {
    // Resolve avatar and visual design based on current selected sender
    if (_selectedSenderId == null) {
      return CircleAvatar(
        radius: 18,
        backgroundColor: theme.colorScheme.tertiaryContainer,
        child: Icon(
          Icons.person,
          size: 20,
          color: theme.colorScheme.onTertiaryContainer,
        ),
      );
    } else if (_selectedSenderId == 'dm') {
      return CircleAvatar(
        radius: 18,
        backgroundColor: Colors.amber[100],
        child: Icon(Icons.auto_stories, size: 20, color: Colors.amber[900]),
      );
    } else if (_selectedSenderId?.startsWith('persona:') == true) {
      final personaId = _selectedSenderId!.substring('persona:'.length);
      final persona = widget.personas.firstWhereOrNull(
        (item) => item.id == personaId,
      );
      final avatarUrl = persona?.avatarPath;
      final initials = persona != null && persona.name.isNotEmpty
          ? persona.name[0].toUpperCase()
          : '?';
      return CircleAvatar(
        radius: 18,
        backgroundColor: theme.colorScheme.tertiaryContainer,
        backgroundImage: adaptiveImageProvider(avatarUrl),
        child: avatarUrl == null || avatarUrl.isEmpty
            ? Text(
                initials,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onTertiaryContainer,
                  fontWeight: FontWeight.bold,
                ),
              )
            : null,
      );
    } else {
      final char = widget.allAvailableCharacters.firstWhereOrNull(
        (c) => c.id == _selectedSenderId,
      );
      final avatarUrl = char?.avatarPath;
      final initials = char != null && char.name.isNotEmpty
          ? char.name[0].toUpperCase()
          : '?';
      return CircleAvatar(
        radius: 18,
        backgroundColor: theme.colorScheme.primaryContainer,
        backgroundImage: adaptiveImageProvider(avatarUrl),
        child: avatarUrl == null || avatarUrl.isEmpty
            ? Text(
                initials,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.bold,
                ),
              )
            : null,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;
    final galleryAssets = widget.mediaAssets
        .where((asset) => asset.type == MediaAssetType.gallery)
        .toList();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Attachment list
        if (_selectedAttachments.isNotEmpty)
          Container(
            height: 80,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: theme.colorScheme.surfaceContainerHighest.withValues(
              alpha: 0.3,
            ),
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: _selectedAttachments.length,
              itemBuilder: (context, index) {
                final attachment = _selectedAttachments[index];
                return Padding(
                  padding: const EdgeInsets.only(right: 8.0),
                  child: Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.memory(
                          attachment.bytes,
                          width: 64,
                          height: 64,
                          fit: BoxFit.cover,
                        ),
                      ),
                      Positioned(
                        top: 0,
                        right: 0,
                        child: GestureDetector(
                          onTap: () => _removeAttachment(index),
                          child: Container(
                            decoration: const BoxDecoration(
                              color: Colors.black54,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.close,
                              size: 16,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),

        // Input row
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: Row(
            children: [
              // Identity switcher (Premium skin wearer icon)
              InkWell(
                onTap: () => _showIdentityPicker(context),
                borderRadius: BorderRadius.circular(24),
                child: Padding(
                  padding: const EdgeInsets.all(4.0),
                  child: Tooltip(
                    message: loc.get('switchSpeakerIdentity'),
                    child: _buildCurrentIdentityAvatar(theme),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                icon: const Icon(Icons.bolt_outlined),
                tooltip: loc.get('quickReplies'),
                onPressed: widget.isSending || widget.quickReplies.isEmpty
                    ? null
                    : () => _showQuickReplyPicker(context),
              ),
              IconButton(
                icon: const Icon(Icons.add_photo_alternate_outlined),
                tooltip: loc.get('attachImage'),
                onPressed: widget.isSending ? null : _pickImage,
              ),
              IconButton(
                icon: const Icon(Icons.photo_library_outlined),
                tooltip: loc.get('insertGalleryAsset'),
                onPressed: widget.isSending || galleryAssets.isEmpty
                    ? null
                    : () => _showGalleryAssetPicker(context, galleryAssets),
              ),
              Expanded(
                child: TextField(
                  controller: _controller,
                  focusNode: _focusNode,
                  maxLines: 4,
                  minLines: 1,
                  decoration: InputDecoration(
                    hintText: _selectedSenderId == 'dm'
                        ? loc.get('dmInputHint')
                        : (_selectedSenderId != null
                              ? loc.get('characterInputHint')
                              : loc.get('typeMessage')),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                  onSubmitted: (_) => _handleSend(),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                icon: widget.isSending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.send),
                onPressed: widget.isSending ? null : _handleSend,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PendingAttachment {
  final Uint8List bytes;
  final String mimeType;

  const _PendingAttachment({required this.bytes, required this.mimeType});

  MessageAttachment toMessageAttachment() {
    return MessageAttachment(path: base64Encode(bytes), mimeType: mimeType);
  }
}

String _mimeTypeFromPath(String path) {
  final lower = path.toLowerCase();
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.webp')) return 'image/webp';
  if (lower.endsWith('.gif')) return 'image/gif';
  return 'image/jpeg';
}
