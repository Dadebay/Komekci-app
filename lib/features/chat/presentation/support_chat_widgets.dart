part of 'support_chat_screen.dart';

extension _SupportChatPieces on _SupportChatScreenState {
  Widget _loadErrorView(AppThemeTokens tokens, dynamic language) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          HugeIcon(
            icon: HugeIcons.strokeRoundedMessage02,
            size: 42,
            color: tokens.accent,
          ),
          const SizedBox(height: 16),
          Text(
            AppStrings.chatLoadError.select(language),
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: tokens.textPrimary,
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _load,
            icon: HugeIcon(icon: HugeIcons.strokeRoundedRefresh, size: 20),
            label: Text(AppStrings.chatRetry.select(language)),
          ),
        ],
      ),
    ),
  );

  Widget _emptyView(AppThemeTokens tokens, dynamic language) => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 34),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 84,
            height: 84,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: tokens.accent.withValues(alpha: .12),
            ),
            child: HugeIcon(
              icon: HugeIcons.strokeRoundedMessage01,
              size: 32,
              color: tokens.accent,
            ),
          ),
          const SizedBox(height: 22),
          Text(
            AppStrings.chatWelcome.select(language),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w700,
              color: tokens.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            AppStrings.chatWelcomeDetail.select(language),
            textAlign: TextAlign.center,
            style: TextStyle(
              height: 1.45,
              fontSize: 14,
              color: tokens.textSecondary,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _messageBubble(
    SupportMessage message,
    AppThemeTokens tokens,
    dynamic language,
  ) {
    final mine = message.isMine;
    final foreground = mine ? tokens.buttonText : tokens.textPrimary;
    final background = mine ? tokens.button : tokens.surfaceElevated;
    return TweenAnimationBuilder<double>(
      key: ValueKey('chat-message-${message.id}'),
      tween: Tween(begin: 0, end: 1),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, progress, child) => Opacity(
        opacity: progress,
        child: Transform.translate(
          offset: Offset((mine ? 10 : -10) * (1 - progress), 0),
          child: child,
        ),
      ),
      child: Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: GestureDetector(
          onLongPress: () => _messageActions(message, tokens, language),
          child: Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * .78,
            ),
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.fromLTRB(13, 10, 13, 8),
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(20),
                topRight: const Radius.circular(20),
                bottomLeft: Radius.circular(mine ? 20 : 5),
                bottomRight: Radius.circular(mine ? 5 : 20),
              ),
              border: mine ? null : Border.all(color: tokens.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (message.reply != null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(9),
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: foreground.withValues(alpha: .10),
                      borderRadius: BorderRadius.circular(10),
                      border: Border(
                        left: BorderSide(color: tokens.accent, width: 3),
                      ),
                    ),
                    child: Text(
                      '${message.reply!['body'] ?? AppStrings.chatReply.select(language)}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: foreground.withValues(alpha: .8),
                        fontSize: 12,
                      ),
                    ),
                  ),
                if (message.deletedAt != null)
                  Text(
                    AppStrings.chatDeleted.select(language),
                    style: TextStyle(
                      color: foreground.withValues(alpha: .65),
                      fontStyle: FontStyle.italic,
                    ),
                  )
                else if (message.type == 'voice')
                  _voiceBubble(message, tokens, language, foreground)
                else if (message.attachments.isNotEmpty)
                  _attachmentBubble(
                    message.attachments.first,
                    tokens,
                    language,
                    foreground,
                  )
                else
                  Text(
                    message.body ?? '',
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.4,
                      color: foreground,
                    ),
                  ),
                const SizedBox(height: 4),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (message.editedAt != null)
                      Text(
                        '${AppStrings.chatEdited.select(language)} · ',
                        style: TextStyle(
                          color: foreground.withValues(alpha: .58),
                          fontSize: 10,
                        ),
                      ),
                    Text(
                      _time(message.createdAt),
                      style: TextStyle(
                        color: foreground.withValues(alpha: .58),
                        fontSize: 10,
                      ),
                    ),
                    if (mine) ...[
                      const SizedBox(width: 5),
                      HugeIcon(
                        icon: message.status == 'read'
                            ? HugeIcons.strokeRoundedTickDouble02
                            : message.status == 'delivered'
                            ? HugeIcons.strokeRoundedTickDouble02
                            : HugeIcons.strokeRoundedTick02,
                        size: 12,
                        color: message.status == 'read'
                            ? tokens.accent
                            : foreground.withValues(alpha: .58),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _time(DateTime date) {
    final ashgabat = date.toUtc().add(const Duration(hours: 5));
    return '${ashgabat.hour.toString().padLeft(2, '0')}:${ashgabat.minute.toString().padLeft(2, '0')}';
  }

  Widget _attachmentBubble(
    SupportAttachment attachment,
    AppThemeTokens tokens,
    dynamic language,
    Color foreground,
  ) {
    if (attachment.kind == 'image') {
      return GestureDetector(
        onTap: () => _openAttachment(attachment),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: FutureBuilder<File>(
            future: _attachmentPreviewFile(attachment),
            builder: (context, snapshot) {
              if (snapshot.hasData) {
                return Image.file(
                  snapshot.data!,
                  width: 210,
                  height: 180,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => _filePlaceholder(
                    HugeIcons.strokeRoundedImageNotFound01,
                    tokens,
                    foreground,
                  ),
                );
              }
              if (snapshot.hasError) {
                return _filePlaceholder(
                  HugeIcons.strokeRoundedImageNotFound01,
                  tokens,
                  foreground,
                );
              }
              return SizedBox(
                width: 210,
                height: 180,
                child: Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: tokens.accent,
                  ),
                ),
              );
            },
          ),
        ),
      );
    }
    return InkWell(
      onTap: () => _openAttachment(attachment),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: foreground.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: HugeIcon(
                icon: attachment.kind == 'video'
                    ? HugeIcons.strokeRoundedPlay
                    : HugeIcons.strokeRoundedPdf01,
                color: foreground,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                attachment.name.isNotEmpty
                    ? attachment.name
                    : attachment.kind == 'video'
                    ? AppStrings.chatVideo.select(language)
                    : AppStrings.chatDocument.select(language),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: foreground,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filePlaceholder(
    List<List<dynamic>> icon,
    AppThemeTokens tokens,
    Color color,
  ) => SizedBox(
    width: 210,
    height: 180,
    child: Center(
      child: HugeIcon(icon: icon, color: color, size: 32),
    ),
  );

  Widget _voiceBubble(
    SupportMessage message,
    AppThemeTokens tokens,
    dynamic language,
    Color foreground,
  ) {
    final active = _playingMessageId == message.id;
    final duration = active
        ? _duration
        : Duration(
            milliseconds:
                ((message.attachments.firstOrNull?.duration ?? 0) * 1000)
                    .round(),
          );
    final position = active ? _position : Duration.zero;
    final max = duration.inMilliseconds <= 0
        ? 1.0
        : duration.inMilliseconds.toDouble();
    final rawPeaks = message.metadata?['peaks'];
    final peaks = rawPeaks is List && rawPeaks.isNotEmpty
        ? rawPeaks.whereType<num>().take(32).map((n) => n.toDouble()).toList()
        : List<double>.filled(24, .18);
    return SizedBox(
      width: 230,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton.filled(
                onPressed: () => _toggleVoice(message),
                icon: HugeIcon(
                  icon: active && _isPlaying
                      ? HugeIcons.strokeRoundedPause
                      : HugeIcons.strokeRoundedPlay,
                  size: 20,
                ),
                style: IconButton.styleFrom(
                  backgroundColor: foreground.withValues(alpha: .15),
                  foregroundColor: foreground,
                ),
              ),
              Expanded(
                child: Slider(
                  value: position.inMilliseconds.toDouble().clamp(0, max),
                  max: max,
                  activeColor: tokens.accent,
                  inactiveColor: foreground.withValues(alpha: .25),
                  onChanged: active && duration > Duration.zero
                      ? (value) =>
                            _player.seek(Duration(milliseconds: value.round()))
                      : null,
                ),
              ),
            ],
          ),
          Semantics(
            excludeSemantics: true,
            child: SizedBox(
              height: 20,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var i = 0; i < peaks.length; i++)
                    Container(
                      width: 3,
                      height: 4 + peaks[i].clamp(0, 1) * 16,
                      decoration: BoxDecoration(
                        color: i / peaks.length <= position.inMilliseconds / max
                            ? tokens.accent
                            : foreground.withValues(alpha: .32),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            '${_clock(position)} / ${_clock(duration)}',
            style: TextStyle(
              fontSize: 11,
              color: foreground.withValues(alpha: .7),
            ),
          ),
        ],
      ),
    );
  }

  String _clock(Duration value) =>
      '${value.inMinutes.toString().padLeft(2, '0')}:${(value.inSeconds % 60).toString().padLeft(2, '0')}';

  void _messageActions(
    SupportMessage message,
    AppThemeTokens tokens,
    dynamic language,
  ) {
    if (message.deletedAt != null) return;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: tokens.surface,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: HugeIcon(icon: HugeIcons.strokeRoundedReply, size: 20),
              title: Text(AppStrings.chatReply.select(language)),
              onTap: () {
                Navigator.pop(sheetContext);
                _setReply(message);
              },
            ),
            if (message.canEdit)
              ListTile(
                leading: HugeIcon(
                  icon: HugeIcons.strokeRoundedEdit02,
                  size: 20,
                ),
                title: Text(AppStrings.chatEdit.select(language)),
                onTap: () {
                  Navigator.pop(sheetContext);
                  unawaited(_editMessage(message));
                },
              ),
            if (message.isMine)
              ListTile(
                leading: HugeIcon(
                  icon: HugeIcons.strokeRoundedDelete02,
                  color: tokens.danger,
                  size: 20,
                ),
                title: Text(
                  AppStrings.chatDelete.select(language),
                  style: TextStyle(color: tokens.danger),
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  unawaited(_deleteMessage(message));
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _typingIndicator(AppThemeTokens tokens, dynamic language) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
    child: Row(
      children: [
        MediaQuery.disableAnimationsOf(context)
            ? HugeIcon(
                icon: HugeIcons.strokeRoundedMoreHorizontal,
                size: 16,
                color: tokens.accent,
              )
            : _TypingDots(color: tokens.accent),
        const SizedBox(width: 6),
        Text(
          AppStrings.chatTyping.select(language),
          style: TextStyle(fontSize: 12, color: tokens.textSecondary),
        ),
      ],
    ),
  );

  Widget _replyBar(AppThemeTokens tokens, dynamic language) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(18, 8, 8, 6),
    color: tokens.surfaceElevated,
    child: Row(
      children: [
        Container(width: 3, height: 30, color: tokens.accent),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                AppStrings.chatReply.select(language),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: tokens.accent,
                ),
              ),
              Text(
                _reply?.body ?? AppStrings.chatRecording.select(language),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: tokens.textSecondary),
              ),
            ],
          ),
        ),
        IconButton(
          onPressed: () => _setReply(null),
          icon: HugeIcon(
            icon: HugeIcons.strokeRoundedCancel01,
            color: tokens.textSecondary,
            size: 20,
          ),
        ),
      ],
    ),
  );

  Widget _retryBar(AppThemeTokens tokens, dynamic language) => Material(
    color: tokens.warning.withValues(alpha: .12),
    child: InkWell(
      onTap: _sendPending,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
        child: Row(
          children: [
            HugeIcon(
              icon: HugeIcons.strokeRoundedAlert02,
              color: tokens.warning,
              size: 16,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                AppStrings.chatFailed.select(language),
                style: TextStyle(color: tokens.textPrimary, fontSize: 12),
              ),
            ),
            Text(
              AppStrings.chatRetry.select(language),
              style: TextStyle(
                color: tokens.warning,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _composer(AppThemeTokens tokens, dynamic language) => SafeArea(
    top: false,
    child: Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: tokens.surface,
        border: Border(top: BorderSide(color: tokens.border)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Material(
              color: tokens.accent.withValues(alpha: .1),
              shape: const CircleBorder(),
              child: InkResponse(
                customBorder: const CircleBorder(),
                onTap: _sending ? null : _showAttachmentPicker,
                child: Tooltip(
                  message: AppStrings.chatAttach.select(language),
                  child: SizedBox.square(
                    dimension: 42,
                    child: Center(
                      child: HugeIcon(
                        icon: HugeIcons.strokeRoundedAttachment01,
                        color: _sending ? tokens.textSecondary : tokens.accent,
                        size: 20,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              constraints: const BoxConstraints(minHeight: 46),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: tokens.surfaceElevated,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: tokens.border),
              ),
              alignment: Alignment.center,
              child: TextField(
                controller: _text,
                onChanged: _onTextChanged,
                minLines: 1,
                maxLines: 5,
                maxLength: 4000,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.newline,
                cursorColor: tokens.accent,
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontSize: 15,
                  height: 1.3,
                ),
                decoration: InputDecoration(
                  hintText: AppStrings.chatHint.select(language),
                  hintStyle: TextStyle(color: tokens.textSecondary),
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  errorBorder: InputBorder.none,
                  focusedErrorBorder: InputBorder.none,
                  counterText: '',
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 13),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _text,
              builder: (context, value, _) {
                final canSend =
                    _pending != null || value.text.trim().isNotEmpty;
                return AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 160),
                  transitionBuilder: (child, animation) =>
                      ScaleTransition(scale: animation, child: child),
                  child: _sending
                      ? SizedBox.square(
                          key: const ValueKey('sending'),
                          dimension: 42,
                          child: Padding(
                            padding: const EdgeInsets.all(11),
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: tokens.accent,
                            ),
                          ),
                        )
                      : AnimatedContainer(
                          key: const ValueKey('send'),
                          duration: const Duration(milliseconds: 160),
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: canSend
                                ? tokens.button
                                : tokens.button.withValues(alpha: .28),
                          ),
                          child: Material(
                            color: Colors.transparent,
                            shape: const CircleBorder(),
                            child: InkResponse(
                              customBorder: const CircleBorder(),
                              onTap: canSend
                                  ? (_pending == null
                                        ? _sendText
                                        : _sendPending)
                                  : null,
                              child: Tooltip(
                                message: AppStrings.chatSend.select(language),
                                child: Center(
                                  child: HugeIcon(
                                    icon: HugeIcons.strokeRoundedArrowUp02,
                                    color: tokens.buttonText,
                                    size: 20,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}

class _TypingDots extends StatefulWidget {
  const _TypingDots({required this.color});
  final Color color;
  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _pulse,
    builder: (_, _) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 3; i++)
          Container(
            width: 5,
            height: 5,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
              color: widget.color.withValues(
                alpha:
                    .45 +
                    .55 *
                        ((math.sin(_pulse.value * math.pi * 2 - i * .8) + 1) /
                            2),
              ),
              shape: BoxShape.circle,
            ),
          ),
      ],
    ),
  );
}

class _SupportVideoPage extends StatefulWidget {
  const _SupportVideoPage({required this.uri, required this.headers});
  final Uri uri;
  final Map<String, String> headers;
  @override
  State<_SupportVideoPage> createState() => _SupportVideoPageState();
}

class _SupportVideoPageState extends State<_SupportVideoPage> {
  late final VideoPlayerController _controller;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.networkUrl(
      widget.uri,
      httpHeaders: widget.headers,
    )..addListener(_update);
    _controller
        .initialize()
        .then((_) {
          if (mounted) setState(() {});
        })
        .catchError((Object error) {
          if (mounted) setState(() => _error = error);
        });
  }

  void _update() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_update);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>().language;
    final tokens = context.appTokens;
    final value = _controller.value;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(AppStrings.chatVideo.select(language)),
      ),
      body: _error != null
          ? Center(
              child: Text(
                AppStrings.chatMediaError.select(language),
                style: const TextStyle(color: Colors.white),
              ),
            )
          : !value.isInitialized
          ? const Center(child: CircularProgressIndicator(color: Colors.white))
          : Column(
              children: [
                Expanded(
                  child: Center(
                    child: GestureDetector(
                      onTap: () => value.isPlaying
                          ? _controller.pause()
                          : _controller.play(),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          AspectRatio(
                            aspectRatio: value.aspectRatio,
                            child: VideoPlayer(_controller),
                          ),
                          if (!value.isPlaying)
                            HugeIcon(
                              icon: HugeIcons.strokeRoundedPlayCircle,
                              color: Colors.white,
                              size: 56,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => value.isPlaying
                            ? _controller.pause()
                            : _controller.play(),
                        icon: HugeIcon(
                          icon: value.isPlaying
                              ? HugeIcons.strokeRoundedPause
                              : HugeIcons.strokeRoundedPlay,
                          size: 20,
                        ),
                        color: Colors.white,
                      ),
                      Expanded(
                        child: Slider(
                          value: value.position.inMilliseconds
                              .toDouble()
                              .clamp(
                                0,
                                value.duration.inMilliseconds.toDouble().clamp(
                                  1,
                                  double.infinity,
                                ),
                              )
                              .toDouble(),
                          max: value.duration.inMilliseconds
                              .toDouble()
                              .clamp(1, double.infinity)
                              .toDouble(),
                          activeColor: tokens.accent,
                          onChanged: (position) => _controller.seekTo(
                            Duration(milliseconds: position.round()),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
