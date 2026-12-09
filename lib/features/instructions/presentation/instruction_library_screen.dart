import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';

import '../../../core/localization/app_strings.dart';
import '../../../core/localization/language_provider.dart';
import '../../../core/theme/app_theme_tokens.dart';
import '../data/instruction_repository.dart';

class InstructionLibraryScreen extends StatelessWidget {
  const InstructionLibraryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTokens;
    final language = context.watch<LanguageProvider>().language;
    final repo = context.read<InstructionRepository>();
    final locale = language.name;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: tokens.surface,
        appBar: AppBar(
          backgroundColor: tokens.surface,
          surfaceTintColor: Colors.transparent,
          centerTitle: true,
          leadingWidth: 56,
          titleSpacing: 8,
          leading: const _InstructionBackButton(),
          title: Text(
            AppStrings.guideTitle.select(language),
            maxLines: 2,
            softWrap: true,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: tokens.textPrimary,
              fontSize: 17,
              height: 1.15,
              fontWeight: FontWeight.w600,
            ),
          ),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(68),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Container(
                height: 52,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: tokens.surfaceElevated,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: tokens.border),
                ),
                child: TabBar(
                  dividerColor: Colors.transparent,
                  indicatorSize: TabBarIndicatorSize.tab,
                  labelPadding: const EdgeInsets.symmetric(horizontal: 8),
                  splashBorderRadius: BorderRadius.circular(12),
                  labelColor: tokens.buttonText,
                  unselectedLabelColor: tokens.textSecondary,
                  labelStyle: const TextStyle(
                    fontSize: 12,
                    height: 1.15,
                    fontWeight: FontWeight.w600,
                  ),
                  indicator: BoxDecoration(
                    color: tokens.button,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  tabs: [
                    _GuideTab(
                      icon: HugeIcons.strokeRoundedPlayCircle,
                      label: AppStrings.guideVideos.select(language),
                    ),
                    _GuideTab(
                      icon: HugeIcons.strokeRoundedBookOpen01,
                      label: AppStrings.guidePhotos.select(language),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        body: TabBarView(
          children: [
            _PagedInstructions<VideoInstruction>(
              key: ValueKey('videos-$locale'),
              locale: locale,
              isGrid: true,
              load: repo.videos,
              card: (item, index) => _VideoCard(
                video: item,
                index: index,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => _VideoInstructionScreen(id: item.id),
                  ),
                ),
              ),
            ),
            _PagedInstructions<PhotoInstruction>(
              key: ValueKey('photos-$locale'),
              locale: locale,
              isGrid: false,
              load: repo.photos,
              card: (item, index) => _PhotoCard(
                photo: item,
                index: index,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => _PhotoInstructionScreen(id: item.id),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// App bar shared by the guide detail screens: round back button, centred
/// title with a small accent icon, and a hairline under it.
PreferredSizeWidget _guideAppBar(
  BuildContext context,
  AppThemeTokens tokens, {
  required String title,
  required List<List<dynamic>> icon,
}) => AppBar(
  backgroundColor: tokens.surface,
  surfaceTintColor: Colors.transparent,
  scrolledUnderElevation: 0,
  centerTitle: true,
  leadingWidth: 56,
  titleSpacing: 8,
  leading: const _InstructionBackButton(),
  title: Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: tokens.accent.withValues(alpha: .14),
          borderRadius: BorderRadius.circular(10),
        ),
        child: HugeIcon(icon: icon, size: 17, color: tokens.accent),
      ),
      const SizedBox(width: 10),
      Flexible(
        child: Text(
          title,
          maxLines: 2,
          softWrap: true,
          style: TextStyle(
            color: tokens.textPrimary,
            fontSize: 16,
            height: 1.15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ],
  ),
  bottom: PreferredSize(
    preferredSize: const Size.fromHeight(1),
    child: Divider(height: 1, thickness: 1, color: tokens.border),
  ),
);

class _InstructionBackButton extends StatelessWidget {
  const _InstructionBackButton();

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTokens;
    return IconButton(
      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
      onPressed: () => Navigator.maybePop(context),
      padding: EdgeInsets.zero,
      icon: Container(
        width: 32,
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: tokens.surfaceElevated,
          shape: BoxShape.circle,
          border: Border.all(color: tokens.border),
        ),
        child: HugeIcon(
          icon: HugeIcons.strokeRoundedArrowLeft02,
          color: tokens.textPrimary,
          size: 17,
        ),
      ),
    );
  }
}

class _GuideTab extends StatelessWidget {
  const _GuideTab({required this.icon, required this.label});
  final List<List<dynamic>> icon;
  final String label;
  @override
  Widget build(BuildContext context) => Tab(
    height: 44,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        HugeIcon(icon: icon, size: 16, color: IconTheme.of(context).color),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            maxLines: 2,
            softWrap: true,
            textAlign: TextAlign.center,
          ),
        ),
      ],
    ),
  );
}

class _PagedInstructions<T> extends StatefulWidget {
  const _PagedInstructions({
    super.key,
    required this.locale,
    required this.isGrid,
    required this.load,
    required this.card,
  });
  final String locale;
  final bool isGrid;
  final Future<InstructionPageData<T>> Function(String, int) load;
  final Widget Function(T item, int index) card;
  @override
  State<_PagedInstructions<T>> createState() => _PagedInstructionsState<T>();
}

class _PagedInstructionsState<T> extends State<_PagedInstructions<T>> {
  final _scroll = ScrollController();
  final _items = <T>[];
  int _page = 0;
  bool _hasMore = true;
  bool _loading = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _fetch();
  }

  void _onScroll() {
    if (!_scroll.hasClients || _loading || !_hasMore) return;
    if (_scroll.position.extentAfter < 300) _fetch();
  }

  Future<void> _refresh() async {
    setState(() {
      _items.clear();
      _page = 0;
      _hasMore = true;
      _error = null;
    });
    await _fetch();
  }

  Future<void> _fetch() async {
    if (_loading || !_hasMore) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.load(widget.locale, _page + 1);
      if (!mounted) return;
      setState(() {
        _items.addAll(result.items);
        _page = result.page;
        _hasMore = result.hasMore;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTokens;
    final language = context.watch<LanguageProvider>().language;
    if (_items.isEmpty && _loading) {
      return Center(child: CircularProgressIndicator(color: tokens.accent));
    }
    if (_items.isEmpty && _error != null) {
      return _InstructionState(
        icon: HugeIcons.strokeRoundedWifiOff01,
        title: AppStrings.guideLoadError.select(language),
        onRetry: _fetch,
      );
    }
    if (_items.isEmpty) {
      return _InstructionState(
        icon: HugeIcons.strokeRoundedBookOpen01,
        title: AppStrings.guideEmpty.select(language),
        onRetry: _refresh,
      );
    }
    final footer = _loading || _error != null ? 1 : 0;
    return RefreshIndicator(
      onRefresh: _refresh,
      color: tokens.accent,
      child: widget.isGrid
          ? GridView.builder(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 14,
                crossAxisSpacing: 14,
                childAspectRatio: .78,
              ),
              itemCount: _items.length + footer,
              itemBuilder: (context, index) => index == _items.length
                  ? _footer(tokens, language)
                  : widget.card(_items[index], index + 1),
            )
          : ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
              itemCount: _items.length + footer,
              itemBuilder: (context, index) => index == _items.length
                  ? _footer(tokens, language)
                  : widget.card(_items[index], index + 1),
            ),
    );
  }

  Widget _footer(AppThemeTokens tokens, dynamic language) => Center(
    child: _loading
        ? Padding(
            padding: const EdgeInsets.all(14),
            child: CircularProgressIndicator(color: tokens.accent),
          )
        : TextButton(
            onPressed: _fetch,
            child: Text(AppStrings.chatRetry.select(language)),
          ),
  );
}

class _InstructionState extends StatelessWidget {
  const _InstructionState({
    required this.icon,
    required this.title,
    required this.onRetry,
  });
  final List<List<dynamic>> icon;
  final String title;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) {
    final tokens = context.appTokens;
    final language = context.watch<LanguageProvider>().language;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            HugeIcon(icon: icon, size: 44, color: tokens.accent),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: tokens.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: onRetry,
              icon: const HugeIcon(
                icon: HugeIcons.strokeRoundedRefresh,
                size: 18,
              ),
              label: Text(AppStrings.chatRetry.select(language)),
            ),
          ],
        ),
      ),
    );
  }
}

class _VideoCard extends StatelessWidget {
  const _VideoCard({
    required this.video,
    required this.index,
    required this.onTap,
  });
  final VideoInstruction video;
  final int index;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final tokens = context.appTokens;
    final repo = context.read<InstructionRepository>();
    final thumb = video.thumbnailUrl;
    return Material(
      color: tokens.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: tokens.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (thumb != null && thumb.isNotEmpty)
                    Image.network(
                      repo.media(thumb).toString(),
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => _videoPlaceholder(tokens),
                    )
                  else
                    _videoPlaceholder(tokens),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, Color(0x66000000)],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 8,
                    top: 8,
                    child: Container(
                      width: 24,
                      height: 24,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: tokens.button,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '$index',
                        style: TextStyle(
                          color: tokens.buttonText,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  Center(
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: .65),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: const HugeIcon(
                        icon: HugeIcons.strokeRoundedPlay,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                  ),
                  if (video.duration case final duration?)
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: .75),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${duration ~/ 60}:${(duration % 60).toString().padLeft(2, '0')}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 11, 12, 13),
              child: Text(
                video.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: tokens.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _videoPlaceholder(AppThemeTokens tokens) => ColoredBox(
    color: tokens.accent.withValues(alpha: .14),
    child: Center(
      child: HugeIcon(
        icon: HugeIcons.strokeRoundedVideo01,
        size: 36,
        color: tokens.accent,
      ),
    ),
  );
}

class _PhotoCard extends StatelessWidget {
  const _PhotoCard({
    required this.photo,
    required this.index,
    required this.onTap,
  });
  final PhotoInstruction photo;
  final int index;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final tokens = context.appTokens;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: tokens.surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: tokens.border),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 54,
                  height: 54,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: tokens.accent.withValues(alpha: .14),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    '$index',
                    style: TextStyle(
                      color: tokens.accent,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        photo.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (photo.description.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          photo.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: tokens.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                HugeIcon(
                  icon: HugeIcons.strokeRoundedArrowRight01,
                  color: tokens.textSecondary,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PhotoInstructionScreen extends StatefulWidget {
  const _PhotoInstructionScreen({required this.id});
  final int id;
  @override
  State<_PhotoInstructionScreen> createState() =>
      _PhotoInstructionScreenState();
}

class _PhotoInstructionScreenState extends State<_PhotoInstructionScreen> {
  late Future<PhotoInstruction> _future;
  final _pages = PageController();
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _future = context.read<InstructionRepository>().photo(widget.id);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _move(int index) => _pages.animateToPage(
    index,
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 250),
    curve: Curves.easeOutCubic,
  );

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTokens;
    final language = context.watch<LanguageProvider>().language;
    final repo = context.read<InstructionRepository>();
    return Scaffold(
      backgroundColor: tokens.surface,
      appBar: _guideAppBar(
        context,
        tokens,
        title: AppStrings.guidePhotos.select(language),
        icon: HugeIcons.strokeRoundedBookOpen01,
      ),
      body: FutureBuilder<PhotoInstruction>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return Center(
              child: CircularProgressIndicator(color: tokens.accent),
            );
          }
          if (!snapshot.hasData) {
            return _InstructionState(
              icon: HugeIcons.strokeRoundedWifiOff01,
              title: AppStrings.guideLoadError.select(language),
              onRetry: () => setState(() => _future = repo.photo(widget.id)),
            );
          }
          final guide = snapshot.data!;
          final steps = guide.steps;
          if (steps.isEmpty) {
            return _InstructionState(
              icon: HugeIcons.strokeRoundedBookOpen01,
              title: AppStrings.guideEmpty.select(language),
              onRetry: () => setState(() => _future = repo.photo(widget.id)),
            );
          }
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      guide.title,
                      style: TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.w800,
                        color: tokens.textPrimary,
                      ),
                    ),
                    if (guide.description.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        guide.description,
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 13.5,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    LinearProgressIndicator(
                      value: (_index + 1) / steps.length,
                      color: tokens.accent,
                      backgroundColor: tokens.border,
                      minHeight: 4,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: PageView.builder(
                  controller: _pages,
                  itemCount: steps.length,
                  onPageChanged: (value) => setState(() => _index = value),
                  itemBuilder: (context, index) {
                    final step = steps[index];
                    return SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(20),
                            child: AspectRatio(
                              aspectRatio: 4 / 5,
                              child: step.imageUrl == null
                                  ? _photoPlaceholder(tokens)
                                  : Image.network(
                                      repo.media(step.imageUrl).toString(),
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, _, _) =>
                                          _photoPlaceholder(tokens),
                                    ),
                            ),
                          ),
                          const SizedBox(height: 20),
                          Text(
                            '${AppStrings.guideStep.select(language)} ${step.number}',
                            style: TextStyle(
                              color: tokens.accent,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            step.title,
                            style: TextStyle(
                              color: tokens.textPrimary,
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (step.description.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(
                              step.description,
                              style: TextStyle(
                                color: tokens.textSecondary,
                                fontSize: 14,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
                  child: Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: _index > 0 ? () => _move(_index - 1) : null,
                        icon: const Icon(Icons.arrow_back_rounded),
                        label: Text(AppStrings.guidePrevious.select(language)),
                      ),
                      const Spacer(),
                      Text(
                        '${_index + 1} / ${steps.length}',
                        style: TextStyle(color: tokens.textSecondary),
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: _index < steps.length - 1
                            ? () => _move(_index + 1)
                            : null,
                        child: Text(AppStrings.guideNext.select(language)),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _photoPlaceholder(AppThemeTokens tokens) => ColoredBox(
    color: tokens.surfaceElevated,
    child: Center(
      child: Icon(
        Icons.image_not_supported_outlined,
        color: tokens.textSecondary,
        size: 44,
      ),
    ),
  );
}

class _VideoInstructionScreen extends StatefulWidget {
  const _VideoInstructionScreen({required this.id});
  final int id;
  @override
  State<_VideoInstructionScreen> createState() =>
      _VideoInstructionScreenState();
}

class _VideoInstructionScreenState extends State<_VideoInstructionScreen> {
  late Future<VideoInstruction> _future;
  @override
  void initState() {
    super.initState();
    _future = context.read<InstructionRepository>().video(widget.id);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTokens;
    final language = context.watch<LanguageProvider>().language;
    final repo = context.read<InstructionRepository>();
    return Scaffold(
      backgroundColor: tokens.surface,
      appBar: _guideAppBar(
        context,
        tokens,
        title: AppStrings.guideVideos.select(language),
        icon: HugeIcons.strokeRoundedPlayCircle,
      ),
      body: FutureBuilder<VideoInstruction>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return Center(
              child: CircularProgressIndicator(color: tokens.accent),
            );
          }
          final video = snapshot.data;
          if (video == null ||
              video.videoUrl == null ||
              video.videoUrl!.isEmpty) {
            return _InstructionState(
              icon: HugeIcons.strokeRoundedWifiOff01,
              title: AppStrings.guideLoadError.select(language),
              onRetry: () => setState(() => _future = repo.video(widget.id)),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _InstructionVideoPlayer(
                key: ValueKey(video.videoUrl),
                url: repo.media(video.videoUrl),
              ),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      video.title,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 23,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (video.description.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        video.description,
                        style: TextStyle(
                          color: tokens.textSecondary,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _InstructionVideoPlayer extends StatefulWidget {
  const _InstructionVideoPlayer({
    super.key,
    required this.url,
    this.fullScreen = false,
    this.initialPosition,
  });
  final Uri url;
  final bool fullScreen;
  final Duration? initialPosition;
  @override
  State<_InstructionVideoPlayer> createState() =>
      _InstructionVideoPlayerState();
}

class _InstructionVideoPlayerState extends State<_InstructionVideoPlayer> {
  late final VideoPlayerController _controller;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.networkUrl(widget.url)
      ..addListener(_update);
    _controller
        .initialize()
        .then((_) async {
          if (mounted) {
            if (widget.initialPosition != null) {
              await _controller.seekTo(widget.initialPosition!);
            }
            setState(() {});
            await _controller.play();
          }
        })
        .catchError((Object error) {
          if (mounted) setState(() => _error = error);
        });
  }

  void _update() {
    if (mounted) setState(() {});
  }

  Future<void> _openFullScreen() async {
    await _controller.pause();
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    try {
      if (!mounted) return;
      final position = await Navigator.push<Duration>(
        context,
        MaterialPageRoute(
          builder: (_) => Scaffold(
            backgroundColor: Colors.black,
            body: _InstructionVideoPlayer(
              url: widget.url,
              fullScreen: true,
              initialPosition: _controller.value.position,
            ),
          ),
        ),
      );
      if (!mounted) return;
      if (position != null) await _controller.seekTo(position);
      await _controller.play();
    } finally {
      await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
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
    if (_error != null || _controller.value.hasError) {
      return AspectRatio(
        aspectRatio: 16 / 9,
        child: ColoredBox(
          color: Colors.black,
          child: Center(
            child: Text(
              AppStrings.chatMediaError.select(language),
              style: const TextStyle(color: Colors.white),
            ),
          ),
        ),
      );
    }
    if (!_controller.value.isInitialized) {
      return const AspectRatio(
        aspectRatio: 16 / 9,
        child: ColoredBox(
          color: Colors.black,
          child: Center(child: CircularProgressIndicator(color: Colors.white)),
        ),
      );
    }
    final value = _controller.value;
    final max = value.duration.inMilliseconds
        .toDouble()
        .clamp(1, double.infinity)
        .toDouble();
    final player = AspectRatio(
      aspectRatio: value.aspectRatio,
      child: GestureDetector(
        onTap: () => value.isPlaying ? _controller.pause() : _controller.play(),
        child: Stack(
          alignment: Alignment.center,
          children: [
            VideoPlayer(_controller),
            if (!value.isPlaying)
              const Icon(
                Icons.play_circle_fill_rounded,
                color: Colors.white,
                size: 62,
              ),
          ],
        ),
      ),
    );
    return Container(
      color: Colors.black,
      height: widget.fullScreen ? MediaQuery.sizeOf(context).height : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.fullScreen)
            Expanded(child: Center(child: player))
          else
            player,
          Row(
            children: [
              IconButton(
                onPressed: () =>
                    value.isPlaying ? _controller.pause() : _controller.play(),
                icon: Icon(
                  value.isPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                ),
                color: Colors.white,
              ),
              Expanded(
                child: Slider(
                  value: value.position.inMilliseconds
                      .toDouble()
                      .clamp(0, max)
                      .toDouble(),
                  max: max,
                  activeColor: tokens.accent,
                  onChanged: (position) => _controller.seekTo(
                    Duration(milliseconds: position.round()),
                  ),
                ),
              ),
              IconButton(
                onPressed: widget.fullScreen
                    ? () => Navigator.pop(context, _controller.value.position)
                    : _openFullScreen,
                icon: Icon(
                  widget.fullScreen
                      ? Icons.fullscreen_exit_rounded
                      : Icons.fullscreen_rounded,
                ),
                color: Colors.white,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
