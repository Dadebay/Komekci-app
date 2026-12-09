import 'package:hugeicons/hugeicons.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';

import '../../../core/localization/app_strings.dart';
import '../../../core/localization/language_provider.dart';
import '../../../core/network/api_client.dart';
import '../../../core/theme/app_theme_tokens.dart';
import '../../../shared/utils/api_errors.dart';
import '../application/support_unread_provider.dart';
import '../data/support_chat_repository.dart';
import '../data/support_chat_socket.dart';

part 'support_chat_widgets.dart';

class SupportChatScreen extends StatefulWidget {
  const SupportChatScreen({
    super.key,
    this.socketFactory = SupportChatSocket.new,
  });
  final SupportChatSocketFactory socketFactory;
  static bool isOpen = false;

  @override
  State<SupportChatScreen> createState() => _SupportChatScreenState();
}

class _PendingMessage {
  _PendingMessage({
    required this.id,
    required this.kind,
    this.text,
    this.file,
    this.replyToId,
  });
  final String id;
  final String kind;
  final String? text;
  final File? file;
  final int? replyToId;
  int? attachmentId;
}

class _SupportChatScreenState extends State<SupportChatScreen>
    with WidgetsBindingObserver {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  final _player = AudioPlayer(useProxyForRequestHeaders: false);
  final _mediaFiles = <String, Future<File>>{};
  final _messages = <SupportMessage>[];
  late final SupportChatRepository _repo;
  late final ApiClient _api;
  SupportConversation? _conversation;
  SupportChatSocket? _socket;
  Timer? _pollTimer;
  Timer? _reconcileTimer;
  Timer? _presenceTimer;
  Timer? _typingTimer;
  Timer? _typingHeartbeat;
  Timer? _adminTypingTimer;
  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<Duration?>? _durationSubscription;
  StreamSubscription<bool>? _playingSubscription;
  _PendingMessage? _pending;
  SupportMessage? _reply;
  Object? _loadError;
  bool _loading = true;
  bool _loadingOlder = false;
  bool _hasOlder = false;
  bool _sending = false;
  bool _polling = false;
  bool _reconciling = false;
  bool _typing = false;
  bool _adminTyping = false;
  bool _active = true;
  int? _olderCursor;
  int? _playingMessageId;
  int _lastReadId = 0;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _isPlaying = false;

  @override
  void initState() {
    super.initState();
    SupportChatScreen.isOpen = true;
    _repo = context.read<SupportChatRepository>();
    _api = context.read<ApiClient>();
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(_onScroll);
    _positionSubscription = _player.positionStream.listen((position) {
      if (mounted) setState(() => _position = position);
    });
    _durationSubscription = _player.durationStream.listen((duration) {
      if (mounted) setState(() => _duration = duration ?? Duration.zero);
    });
    _playingSubscription = _player.playingStream.listen((playing) {
      if (mounted) setState(() => _isPlaying = playing);
    });
    unawaited(_load());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _active = true;
      unawaited(_repo.presence(true).catchError((_) {}));
      unawaited(_poll());
      _startRealtime();
    } else if (state == AppLifecycleState.paused) {
      _active = false;
      _stopTyping();
      _stopRealtime();
      unawaited(_repo.presence(false).catchError((_) {}));
      unawaited(_player.pause());
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final conversation = await _repo.conversation();
      final page = await _repo.messages(conversation.id);
      if (!mounted) return;
      setState(() {
        _conversation = conversation;
        _messages
          ..clear()
          ..addAll(page.messages..sort((a, b) => a.id.compareTo(b.id)));
        _hasOlder = page.hasMore;
        _olderCursor = page.nextCursor;
        _loading = false;
      });
      _scrollToBottom();
      unawaited(_repo.presence(true).catchError((_) {}));
      _startRealtime();
      await _readVisible();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = error;
      });
    }
  }

  void _startRealtime() {
    final conversation = _conversation;
    if (conversation == null || !mounted || !_active) return;
    _presenceTimer?.cancel();
    _presenceTimer = Timer.periodic(
      const Duration(seconds: 60),
      (_) => unawaited(_repo.presence(true).catchError((_) {})),
    );
    _setPollInterval(const Duration(seconds: 1));
    _reconcileTimer?.cancel();
    _reconcileTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _reconcile(),
    );
    _socket?.close();
    _socket = widget.socketFactory(
      _repo,
      conversation.id,
      _onSocketEvent,
      () {
        if (!mounted || !_active) return;
        _setPollInterval(const Duration(seconds: 10));
        unawaited(_poll());
      },
      url: conversation.realtimeUrl,
      onDisconnected: () {
        if (!mounted || !_active) return;
        _setPollInterval(const Duration(seconds: 1));
        _clearAdminTyping();
        unawaited(_poll());
      },
    )..connect();
  }

  void _setPollInterval(Duration interval) {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(interval, (_) => _poll());
  }

  void _stopRealtime() {
    _pollTimer?.cancel();
    _reconcileTimer?.cancel();
    _presenceTimer?.cancel();
    _adminTypingTimer?.cancel();
    _adminTyping = false;
    _socket?.close();
    _socket = null;
  }

  void _merge(Iterable<SupportMessage> incoming) {
    if (!mounted) return;
    var changed = false;
    var receivedAdminMessage = false;
    final current = {for (final message in _messages) message.id: message};
    for (final message in incoming) {
      final old = current[message.id];
      if (old == null && !message.isMine) receivedAdminMessage = true;
      if (old == null ||
          old.status != message.status ||
          old.body != message.body ||
          old.deletedAt != message.deletedAt ||
          old.editedAt != message.editedAt ||
          old.attachments.length != message.attachments.length ||
          old.attachments.firstOrNull?.thumbnailUrl !=
              message.attachments.firstOrNull?.thumbnailUrl) {
        current[message.id] = message;
        changed = true;
      }
    }
    if (!changed) return;
    final nearBottom =
        !_scroll.hasClients ||
        _scroll.position.maxScrollExtent - _scroll.offset < 120;
    setState(() {
      if (receivedAdminMessage) {
        _adminTypingTimer?.cancel();
        _adminTyping = false;
      }
      _messages
        ..clear()
        ..addAll(current.values.toList()..sort((a, b) => a.id.compareTo(b.id)));
    });
    if (nearBottom) _scrollToBottom();
    unawaited(_readVisible());
  }

  Future<void> _poll() async {
    final conversation = _conversation;
    if (_polling || conversation == null || !mounted || !_active) return;
    _polling = true;
    try {
      int? cursor = _messages.isEmpty ? null : _messages.last.id;
      while (mounted && _active) {
        final page = await _repo.messages(conversation.id, afterId: cursor);
        if (!mounted || !_active || page.messages.isEmpty) break;
        _merge(page.messages);
        final next = page.messages
            .map((message) => message.id)
            .reduce(math.max);
        if (!page.hasMore || cursor == null || next <= cursor) break;
        cursor = next;
      }
    } catch (_) {
      // A transient outage is handled by the next refresh or socket event.
    } finally {
      _polling = false;
    }
  }

  // Edits, read receipts and presence need occasional reconciliation; keep
  // those extra requests out of the fast incoming-message poll.
  Future<void> _reconcile() async {
    final conversation = _conversation;
    if (_reconciling || conversation == null || !mounted || !_active) return;
    _reconciling = true;
    try {
      await Future.wait([
        () async {
          final page = await _repo.messages(conversation.id);
          _merge(page.messages);
        }(),
        () async {
          final updated = await _repo.conversation();
          if (!mounted || !_active) return;
          final urlChanged = updated.realtimeUrl != _conversation?.realtimeUrl;
          setState(() => _conversation = updated);
          if (urlChanged) _startRealtime();
        }(),
      ]);
    } catch (_) {
      // The next reconciliation can recover after a temporary outage.
    } finally {
      _reconciling = false;
    }
  }

  Future<void> _readVisible() async {
    final conversation = _conversation;
    if (conversation == null || _messages.isEmpty || !_active) return;
    final lastAdmin = _messages.where((m) => !m.isMine).lastOrNull;
    if (lastAdmin == null || lastAdmin.id <= _lastReadId) return;
    try {
      await _repo.read(conversation.id, lastAdmin.id);
      _lastReadId = lastAdmin.id;
      if (mounted) unawaited(context.read<SupportUnreadProvider>().refresh());
    } catch (_) {}
  }

  void _onSocketEvent(String event, Map<String, dynamic> data) {
    if (!mounted) return;
    if (event == 'ChatMessageCreated') {
      final raw = data['message'];
      if (raw is Map<String, dynamic>) {
        final message = SupportMessage.fromJson(raw);
        _merge([message]);
      }
    } else if (event == 'ChatTypingStarted' && data['sender_type'] == 'admin') {
      setState(() => _adminTyping = true);
      _adminTypingTimer?.cancel();
      _adminTypingTimer = Timer(const Duration(seconds: 5), () {
        if (mounted) setState(() => _adminTyping = false);
      });
    } else if (event == 'ChatTypingStopped' && data['sender_type'] == 'admin') {
      _clearAdminTyping();
    } else if (event == 'ChatMessageDelivered' ||
        event == 'ChatMessageRead' ||
        event == 'ChatConversationStatusChanged') {
      unawaited(_reconcile());
    }
  }

  void _clearAdminTyping() {
    _adminTypingTimer?.cancel();
    if (_adminTyping && mounted) setState(() => _adminTyping = false);
  }

  /// True while the list sits at (or near) the newest message; decides
  /// whether the keyboard opening should keep the latest message in view.
  bool _atBottom = true;

  void _onScroll() {
    if (!_scroll.hasClients) return;
    _atBottom = _scroll.position.maxScrollExtent - _scroll.offset < 120;
    if (_scroll.offset < 120) unawaited(_loadOlder());
  }

  /// The keyboard shrinks the list a little every frame while it slides in;
  /// following it keeps the latest message visible instead of hiding it.
  @override
  void didChangeMetrics() {
    if (!_atBottom) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final max = _scroll.position.maxScrollExtent;
      if (_scroll.offset < max) _scroll.jumpTo(max);
    });
  }

  Future<void> _loadOlder() async {
    final conversation = _conversation;
    final cursor = _olderCursor;
    if (!_hasOlder || _loadingOlder || conversation == null || cursor == null) {
      return;
    }
    setState(() => _loadingOlder = true);
    try {
      final oldExtent = _scroll.position.maxScrollExtent;
      final page = await _repo.messages(conversation.id, beforeId: cursor);
      if (!mounted) return;
      setState(() {
        final known = _messages.map((m) => m.id).toSet();
        _messages.insertAll(
          0,
          page.messages.where((m) => !known.contains(m.id)),
        );
        _hasOlder = page.hasMore;
        _olderCursor = page.nextCursor;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.jumpTo(
            _scroll.offset + _scroll.position.maxScrollExtent - oldExtent,
          );
        }
      });
    } catch (_) {
      // Keep the cursor so pulling to the top can retry.
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _onTextChanged(String value) {
    final conversation = _conversation;
    if (conversation == null) return;
    if (value.trim().isEmpty) {
      _stopTyping();
      return;
    }
    if (!_typing) {
      _typing = true;
      unawaited(_repo.typing(conversation.id, true).catchError((_) {}));
      _typingHeartbeat = Timer.periodic(const Duration(seconds: 3), (_) {
        unawaited(_repo.typing(conversation.id, true).catchError((_) {}));
      });
    }
    _typingTimer?.cancel();
    _typingTimer = Timer(const Duration(milliseconds: 1500), _stopTyping);
  }

  void _stopTyping() {
    _typingTimer?.cancel();
    _typingHeartbeat?.cancel();
    if (!_typing || _conversation == null) return;
    _typing = false;
    unawaited(_repo.typing(_conversation!.id, false).catchError((_) {}));
  }

  Future<void> _sendText() async {
    final body = _text.text.trim();
    if (body.isEmpty || body.length > 4000 || _sending) return;
    _pending ??= _PendingMessage(
      id: _repo.newMessageId,
      kind: 'text',
      text: body,
      replyToId: _reply?.id,
    );
    await _sendPending();
  }

  Future<void> _sendPending() async {
    final conversation = _conversation;
    final pending = _pending;
    if (_sending || conversation == null || pending == null) return;
    setState(() => _sending = true);
    try {
      late final SupportMessage sent;
      if (pending.kind == 'text') {
        sent = await _repo.sendText(
          conversation.id,
          pending.text!,
          replyToId: pending.replyToId,
          clientMessageId: pending.id,
        );
      } else {
        pending.attachmentId ??= (await _repo.upload(
          pending.kind,
          pending.file!,
        )).id;
        sent = await _repo.sendAttachment(
          conversation.id,
          pending.kind,
          pending.attachmentId!,
          replyToId: pending.replyToId,
          clientMessageId: pending.id,
        );
      }
      if (!mounted) return;
      if (pending.kind == 'text') _text.clear();
      setState(() {
        _pending = null;
        _reply = null;
      });
      _stopTyping();
      _merge([sent]);
      // Whatever the reader was looking at, their own message goes to the
      // bottom of the chat and the view follows it there.
      _atBottom = true;
      _scrollToBottom();
    } catch (error) {
      if (!mounted) return;
      final language = context.read<LanguageProvider>().language;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(apiErrorMessage(error, language))));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _pickAttachment(String kind) async {
    if (_sending || _pending != null) return;
    File? file;
    if (kind == 'image') {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (picked != null) file = File(picked.path);
    } else if (kind == 'video') {
      final picked = await ImagePicker().pickVideo(source: ImageSource.gallery);
      if (picked != null) file = File(picked.path);
    } else {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (picked?.path != null) {
        file = File(picked!.path!);
      }
    }
    if (file == null || !mounted) return;
    final language = context.read<LanguageProvider>().language;
    final extension = file.path.split('.').last.toLowerCase();
    final allowed = switch (kind) {
      'image' => ['jpg', 'jpeg', 'png', 'webp'],
      'video' => ['mp4', 'webm'],
      _ => ['pdf'],
    };
    final limit = switch (kind) {
      'image' => 10 * 1024 * 1024,
      'video' => 100 * 1024 * 1024,
      _ => 20 * 1024 * 1024,
    };
    if (!allowed.contains(extension) || await file.length() > limit) {
      _toast(AppStrings.chatTooLarge.select(language));
      return;
    }
    if (kind == 'video') {
      try {
        final controller = VideoPlayerController.file(file);
        await controller.initialize();
        final duration = controller.value.duration;
        await controller.dispose();
        if (duration > const Duration(minutes: 5)) {
          _toast(AppStrings.chatVideoTooLong.select(language));
          return;
        }
      } catch (_) {
        _toast(AppStrings.chatMediaError.select(language));
        return;
      }
    }
    _pending = _PendingMessage(
      id: _repo.newMessageId,
      kind: kind,
      file: file,
      replyToId: _reply?.id,
    );
    await _sendPending();
  }

  Future<void> _showAttachmentPicker() async {
    final language = context.read<LanguageProvider>().language;
    final tokens = context.appTokens;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: tokens.surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _attachmentChoice(
                sheetContext,
                HugeIcons.strokeRoundedImage02,
                AppStrings.chatPhoto.select(language),
                'image',
                tokens,
              ),
              _attachmentChoice(
                sheetContext,
                HugeIcons.strokeRoundedVideo01,
                AppStrings.chatVideo.select(language),
                'video',
                tokens,
              ),
              _attachmentChoice(
                sheetContext,
                HugeIcons.strokeRoundedPdf01,
                AppStrings.chatDocument.select(language),
                'file',
                tokens,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _attachmentChoice(
    BuildContext sheetContext,
    List<List<dynamic>> icon,
    String label,
    String kind,
    AppThemeTokens tokens,
  ) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
    leading: CircleAvatar(
      backgroundColor: tokens.accent.withValues(alpha: .12),
      child: HugeIcon(icon: icon, color: tokens.accent, size: 20),
    ),
    title: Text(label, style: TextStyle(color: tokens.textPrimary)),
    trailing: HugeIcon(
      icon: HugeIcons.strokeRoundedArrowRight01,
      color: tokens.textSecondary,
      size: 20,
    ),
    onTap: () {
      Navigator.pop(sheetContext);
      unawaited(_pickAttachment(kind));
    },
  );

  Future<void> _editMessage(SupportMessage message) async {
    final language = context.read<LanguageProvider>().language;
    final controller = TextEditingController(text: message.body);
    final body = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(AppStrings.chatEdit.select(language)),
        content: TextField(
          controller: controller,
          maxLength: 4000,
          maxLines: 4,
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(AppStrings.chatCancel.select(language)),
          ),
          TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: Text(AppStrings.chatSave.select(language)),
          ),
        ],
      ),
    );
    controller.dispose();
    if (body == null || body.isEmpty || !mounted || _conversation == null) {
      return;
    }
    try {
      _merge([await _repo.edit(_conversation!.id, message.id, body)]);
    } catch (error) {
      _toast(apiErrorMessage(error, language));
    }
  }

  Future<void> _deleteMessage(SupportMessage message) async {
    final language = context.read<LanguageProvider>().language;
    try {
      _merge([await _repo.delete(_conversation!.id, message.id)]);
    } catch (error) {
      _toast(apiErrorMessage(error, language));
    }
  }

  void _toast(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  void _setReply(SupportMessage? message) => setState(() => _reply = message);

  Future<File> _attachmentFile(SupportAttachment attachment) {
    final extension = attachment.name.split('.').last.toLowerCase();
    return _mediaFile(attachment.url, attachment.id, 'full', extension);
  }

  Future<File> _attachmentPreviewFile(SupportAttachment attachment) async {
    final thumbnail = attachment.thumbnailUrl;
    if (thumbnail == null || thumbnail.isEmpty) {
      return _attachmentFile(attachment);
    }
    try {
      return await _mediaFile(thumbnail, attachment.id, 'thumb', 'jpg');
    } catch (_) {
      // Processing may still be underway when a thumbnail URL first appears.
      return _attachmentFile(attachment);
    }
  }

  Future<File> _mediaFile(
    String url,
    int attachmentId,
    String variant,
    String extension,
  ) {
    return _mediaFiles.putIfAbsent(url, () async {
      final directory = await getTemporaryDirectory();
      final safeExtension = RegExp(r'^[a-z0-9]{1,5}$').hasMatch(extension)
          ? extension
          : 'bin';
      final file = File(
        '${directory.path}/support_chat_${attachmentId}_$variant.$safeExtension',
      );
      try {
        return await _api.downloadMedia(url, file);
      } catch (_) {
        _mediaFiles.remove(url);
        rethrow;
      }
    });
  }

  Future<void> _openAttachment(SupportAttachment attachment) async {
    final language = context.read<LanguageProvider>().language;
    try {
      if (attachment.kind == 'video') {
        await Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => _SupportVideoPage(
              uri: _api.privateMediaUri(attachment.url),
              headers: _api.mediaHeaders,
            ),
          ),
        );
      } else {
        final file = await _attachmentFile(attachment);
        if (!mounted) return;
        if (attachment.kind == 'image') {
          await showDialog<void>(
            context: context,
            builder: (_) => Dialog(
              backgroundColor: Colors.black,
              insetPadding: const EdgeInsets.all(12),
              child: InteractiveViewer(child: Image.file(file)),
            ),
          );
        } else {
          final result = await OpenFilex.open(
            file.path,
            type: 'application/pdf',
          );
          if (result.type != ResultType.done && mounted) {
            _toast(AppStrings.chatMediaError.select(language));
          }
        }
      }
    } catch (_) {
      if (mounted) {
        _toast(AppStrings.chatMediaError.select(language));
      }
    }
  }

  Future<void> _toggleVoice(SupportMessage message) async {
    final attachment = message.attachments.firstOrNull;
    if (attachment == null) return;
    final language = context.read<LanguageProvider>().language;
    try {
      if (_playingMessageId == message.id) {
        if (_isPlaying) {
          await _player.pause();
        } else {
          await _player.play();
        }
        return;
      }
      await _player.stop();
      setState(() {
        _playingMessageId = message.id;
        _position = Duration.zero;
        _duration = Duration(
          milliseconds: ((attachment.duration ?? 0) * 1000).round(),
        );
      });
      await _player.setUrl(
        _api.privateMediaUri(attachment.audioUrl ?? attachment.url).toString(),
        headers: _api.mediaHeaders,
      );
      await _player.play();
    } catch (_) {
      if (mounted) {
        setState(() => _playingMessageId = null);
        _toast(AppStrings.chatVoiceError.select(language));
      }
    }
  }

  @override
  void dispose() {
    SupportChatScreen.isOpen = false;
    WidgetsBinding.instance.removeObserver(this);
    _stopRealtime();
    _typingTimer?.cancel();
    _adminTypingTimer?.cancel();
    _stopTyping();
    unawaited(_repo.presence(false).catchError((_) {}));
    _positionSubscription?.cancel();
    _durationSubscription?.cancel();
    _playingSubscription?.cancel();
    _player.dispose();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTokens;
    final language = context.watch<LanguageProvider>().language;
    return Scaffold(
      backgroundColor: tokens.surface,
      appBar: AppBar(
        backgroundColor: tokens.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: HugeIcon(icon: HugeIcons.strokeRoundedArrowLeft01, size: 18),
          onPressed: () => Navigator.pop(context),
        ),
        titleSpacing: 0,
        title: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: tokens.accent.withValues(alpha: .14),
                borderRadius: BorderRadius.circular(15),
              ),
              child: HugeIcon(
                icon: HugeIcons.strokeRoundedCustomerSupport,
                color: tokens.accent,
                size: 20,
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    AppStrings.chatTitle.select(language),
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: _conversation?.supportOnline == true
                              ? tokens.success
                              : tokens.textSecondary,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _conversation?.supportOnline == true
                              ? AppStrings.chatOnline.select(language)
                              : AppStrings.chatOffline.select(language),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: tokens.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Divider(height: 1, color: tokens.border),
          Expanded(
            child: AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _loadError != null
                  ? _loadErrorView(tokens, language)
                  : _messages.isEmpty
                  ? _emptyView(tokens, language)
                  : ListView.builder(
                      key: const ValueKey('messages'),
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(16, 20, 16, 18),
                      itemCount: _messages.length + (_loadingOlder ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (_loadingOlder && index == 0) {
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text(
                                AppStrings.chatLoadingMore.select(language),
                              ),
                            ),
                          );
                        }
                        final message =
                            _messages[index - (_loadingOlder ? 1 : 0)];
                        return _messageBubble(message, tokens, language);
                      },
                    ),
            ),
          ),
          if (_adminTyping) _typingIndicator(tokens, language),
          if (_reply != null) _replyBar(tokens, language),
          if (_pending != null && !_sending) _retryBar(tokens, language),
          _composer(tokens, language),
        ],
      ),
    );
  }
}
