part of '../../../app/komekci_app.dart';

/// Opened from the "an earlier time slot has become available" push. Shows the
/// freed time next to the client's current one and lets them move the booking
/// or keep it; nothing is ever moved without the client tapping "move".
///
/// The push already carries the times, so the screen can paint at once; the
/// open offer is still fetched from `GET /waitlist/offers` for its expiry and
/// to learn when it has gone (expired, or handed to the next client).
class EarlierSlotOfferScreen extends StatefulWidget {
  const EarlierSlotOfferScreen({
    super.key,
    required this.offerId,
    this.offeredStartsAt,
    this.currentStartsAt,
    this.durationMin,
  });
  final int offerId;
  final DateTime? offeredStartsAt;
  final DateTime? currentStartsAt;
  final int? durationMin;

  @override
  State<EarlierSlotOfferScreen> createState() => _EarlierSlotOfferScreenState();
}

class _EarlierSlotOfferScreenState extends State<EarlierSlotOfferScreen> {
  WaitlistOffer? _offer;
  bool _loading = true;
  bool _gone = false;
  bool _busy = false;

  DateTime? get _offered => _offer?.startsAt ?? widget.offeredStartsAt;
  DateTime? get _current => _offer?.currentStartsAt ?? widget.currentStartsAt;
  int? get _duration => _offer?.serviceDurationMin ?? widget.durationMin;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final offers = await context
          .read<ClientBookingsProvider>()
          .waitlistOffers();
      final match = offers.where((o) => o.id == widget.offerId);
      if (!mounted) return;
      setState(() {
        _offer = match.isEmpty ? null : match.first;
        // Open offers are listed, so a missing one has expired or moved on.
        _gone = match.isEmpty;
        _loading = false;
      });
    } catch (_) {
      // Offline or a hiccup: keep the push data and let accept/decline report.
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _accept() async {
    final language = context.read<LanguageProvider>().language;
    final toast = AppToast.of(context);
    final navigator = Navigator.of(context);
    setState(() => _busy = true);
    try {
      await context.read<ClientBookingsProvider>().acceptWaitlistOffer(
        widget.offerId,
      );
      toast.success(AppStrings.earlierSlotMoved.select(language));
      navigator.maybePop();
    } on ApiException catch (error) {
      if (error.code == ApiErrors.offerExpired) {
        if (mounted) setState(() => _gone = true);
      } else {
        toast.error(apiErrorMessage(error, language));
      }
    } catch (error) {
      toast.error(apiErrorMessage(error, language));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _decline() async {
    final language = context.read<LanguageProvider>().language;
    final toast = AppToast.of(context);
    final navigator = Navigator.of(context);
    setState(() => _busy = true);
    try {
      await context.read<ClientBookingsProvider>().declineWaitlistOffer(
        widget.offerId,
      );
      toast.success(AppStrings.earlierSlotKept.select(language));
      navigator.maybePop();
    } on ApiException catch (error) {
      // Already gone: the booking is unchanged either way.
      if (error.code == ApiErrors.offerExpired) {
        navigator.maybePop();
      } else {
        toast.error(apiErrorMessage(error, language));
      }
    } catch (error) {
      toast.error(apiErrorMessage(error, language));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>().language;
    final tokens = context.appTokens;
    final expiresAt = _offer?.expiresAt;
    final minutesLeft = expiresAt
        ?.difference(DateTime.now())
        .inMinutes
        .clamp(0, 99);
    final canAct = !_gone && _offered != null;

    return Scaffold(
      backgroundColor: tokens.surface,
      appBar: CabinetAppBar(
        title: AppStrings.earlierSlotTitle.select(language),
      ),
      body: SafeArea(
        child: _loading && _offered == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                children: [
                  Text(
                    _gone
                        ? AppStrings.earlierSlotExpired.select(language)
                        : AppStrings.earlierSlotQuestion.select(language),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      height: 1.4,
                    ),
                  ),
                  if (_offered != null && _current != null) ...[
                    const SizedBox(height: 20),
                    _OfferTimeCard(
                      label: AppStrings.earlierSlotNewTime.select(language),
                      time: _offered!,
                      minutes: _duration,
                      highlighted: !_gone,
                    ),
                    const SizedBox(height: 10),
                    _OfferTimeCard(
                      label: AppStrings.earlierSlotCurrentTime.select(language),
                      time: _current!,
                      minutes: _duration,
                      highlighted: false,
                    ),
                  ],
                  if (!_gone && minutesLeft != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      AppStrings.earlierSlotExpiresIn(
                        minutesLeft,
                      ).select(language),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  if (canAct)
                    SizedBox(
                      height: 50,
                      child: FilledButton(
                        onPressed: _busy ? null : _accept,
                        style: FilledButton.styleFrom(
                          backgroundColor: tokens.textPrimary,
                          shape: const StadiumBorder(),
                        ),
                        child: Text(
                          AppStrings.earlierSlotMove.select(language),
                        ),
                      ),
                    ),
                  if (canAct) const SizedBox(height: 10),
                  SizedBox(
                    height: 50,
                    child: OutlinedButton(
                      onPressed: _busy
                          ? null
                          : (_gone
                                ? () => Navigator.maybePop(context)
                                : _decline),
                      style: OutlinedButton.styleFrom(
                        shape: const StadiumBorder(),
                        side: BorderSide(color: tokens.border),
                      ),
                      child: Text(
                        _gone
                            ? AppStrings.authClose.select(language)
                            : AppStrings.earlierSlotKeep.select(language),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _OfferTimeCard extends StatelessWidget {
  const _OfferTimeCard({
    required this.label,
    required this.time,
    required this.highlighted,
    this.minutes,
  });
  final String label;
  final DateTime time;
  final int? minutes;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTokens;
    final end = minutes == null || minutes == 0
        ? null
        : time.add(Duration(minutes: minutes!));
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: highlighted
            ? tokens.accent.withValues(alpha: .1)
            : tokens.surfaceElevated,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: highlighted ? tokens.accent : tokens.border,
          width: highlighted ? 1.5 : 1,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(fontSize: 12, color: tokens.textSecondary),
                ),
                const SizedBox(height: 4),
                Text(
                  formatDate(time),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          Text(
            end == null
                ? formatTime(TimeOfDay.fromDateTime(time))
                : '${formatTime(TimeOfDay.fromDateTime(time))} – ${formatTime(TimeOfDay.fromDateTime(end))}',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: highlighted ? tokens.accent : tokens.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
