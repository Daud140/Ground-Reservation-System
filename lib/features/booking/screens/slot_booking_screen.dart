import '../../notifications/models/notification_model.dart';
import '../../notifications/providers/notification_provider.dart';
import '../../payment/models/payment_method_model.dart';
import '../../payment/providers/payment_provider.dart';
import '../../payment/widgets/payment_methods_sheet.dart';

import 'dart:async';

import '../models/slot_availability.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/error_handler.dart';
import '../../../data/repositories/payment_repository.dart';
import '../../../data/repositories/pitch_service.dart';
import 'held_checkout.dart';
import '../../../data/repositories/repository_providers.dart';
import '../../auth/providers/auth_provider.dart';
import '../../customer/models/ground_model.dart';
import '../models/booking_model.dart';

class SlotBookingScreen extends ConsumerStatefulWidget {
  final String groundId;

  const SlotBookingScreen({super.key, required this.groundId});

  @override
  ConsumerState<SlotBookingScreen> createState() => _SlotBookingScreenState();
}

class _SlotBookingScreenState extends ConsumerState<SlotBookingScreen> {
  late DateTime _selectedDate;
  String _selectedCourt = 'Pitch A (5v5)';
  String? _selectedTimeSlot;
  bool _isBookingLoading = false;
  PaymentProviderOption get _selectedPayment =>
      switch (ref.read(selectedPaymentMethodProvider).type) {
        PaymentType.jazzcash => PaymentProviderOption.jazzcash,
        PaymentType.easypaisa => PaymentProviderOption.easypaisa,
        PaymentType.cash => PaymentProviderOption.payAtVenue,
        PaymentType.card => PaymentProviderOption.card,
      };
  void _notifyBooking(String id, {bool received = false}) {
    ref
        .read(notificationsProvider.notifier)
        .addNotification(
          title: received ? 'Booking received' : 'Booking confirmed',
          body: '$_bookingDay · $_selectedTimeSlot',
          type: NotificationType.bookingConfirmed,
          bookingId: id,
        );
  }

  final List<String> _morningSlots = [
    '07:00 AM - 08:00 AM',
    '08:00 AM - 09:00 AM',
    '09:00 AM - 10:00 AM',
    '10:00 AM - 11:00 AM',
  ];

  final List<String> _afternoonSlots = [
    '03:00 PM - 04:00 PM',
    '04:00 PM - 05:00 PM',
    '05:00 PM - 06:00 PM',
  ];

  final List<String> _eveningSlots = [
    '06:00 PM - 07:00 PM',
    '07:00 PM - 08:00 PM',
    '08:00 PM - 09:00 PM', // Default match in screenshot
    '09:00 PM - 10:00 PM',
    '10:00 PM - 11:00 PM',
    '11:00 PM - 12:00 AM',
  ];

  int _generation = 0;
  int _minutes = 60;
  List<Pitch>? _pitches;
  bool _legacy = false;
  Map<String, PitchSlot> _options = {};
  StreamSubscription<void>? _updates;
  String? _watchedPitch;
  Pitch? get _pitch =>
      _pitches?.where((p) => p.name == _selectedCourt).firstOrNull;

  List<String> _section(List<String> fallback, int first, int end) {
    if (_pitches == null) return fallback;
    return [
      for (final slot in _options.values)
        if ((slot.start.hour + 5) % 24 >= first &&
            (slot.start.hour + 5) % 24 < end)
          slot.label,
    ];
  }

  void _stopUpdates() {
    _watchedPitch = null;
    unawaited(_updates?.cancel());
    _updates = null;
  }

  void _watch(PitchService service, String id) {
    if (_watchedPitch == id) return;
    _stopUpdates();
    _watchedPitch = id;
    _updates = service
        .changes(id)
        .listen(
          (_) {
            if (mounted && _watchedPitch == id && !_isBookingLoading) {
              _loadBookedSlots();
            }
          },
          onError: (Object _) {
            // The six-second refresh remains active.
            if (mounted && _watchedPitch == id) _stopUpdates();
          },
        );
  }

  Timer? _timer;
  late Future<GroundModel?> _ground;
  SlotAvailability? _slots;
  bool _unavailable = false;
  DateTime get _today => DateTime.now().toUtc().add(const Duration(hours: 5));
  // The selected value already represents the Karachi calendar day.
  // Keep the database key independent of locale data and device time zone.
  String get _bookingDay => _selectedDate.toIso8601String().substring(0, 10);
  bool _past(String label) {
    // The schedule RPC has already applied server time and the venue lead time.
    if (_pitch != null) return false;
    final start = SlotAvailability.range(label)?.$1;
    if (start == null) return true;
    return !DateTime.utc(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
    ).add(Duration(minutes: start)).isAfter(_today);
  }

  @override
  void initState() {
    super.initState();
    _selectedDate = _today;
    _ground = ref.read(groundRepositoryProvider).getGroundById(widget.groundId);
    _resetSlots();
  }

  @override
  void didUpdateWidget(covariant SlotBookingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.groundId != widget.groundId) {
      _ground = ref
          .read(groundRepositoryProvider)
          .getGroundById(widget.groundId);
      _selectedCourt = 'Pitch A (5v5)';
      _pitches = null;
      _legacy = false;
      _minutes = 60;
      _stopUpdates();
      _resetSlots();
    }
  }

  @override
  void dispose() {
    _stopUpdates();
    _timer?.cancel();
    super.dispose();
  }

  void _resetSlots() {
    _timer?.cancel();
    _options = {};
    _slots = null;
    _unavailable = false;
    _selectedTimeSlot = null;
    _loadBookedSlots();
  }

  Future<void> _loadBookedSlots({String? lost}) async {
    final generation = ++_generation;
    _timer?.cancel();
    try {
      final service = ref.read(pitchServiceProvider);
      if (service != null && _pitches == null && !_legacy) {
        final pitches = await service
            .pitches(widget.groundId)
            .timeout(const Duration(seconds: 8));
        if (!mounted || generation != _generation) return;
        _legacy = pitches == null;
        _pitches = pitches;
        if (pitches != null && pitches.isNotEmpty) {
          _selectedCourt = pitches.first.name;
        }
      }
      final pitch = _pitch;
      final SlotAvailability result;
      if (service != null && _pitches != null) {
        if (pitch == null) {
          result = const SlotAvailability({}, {});
        } else {
          _watch(service, pitch.id);
          final rows = await service
              .schedule(widget.groundId, pitch.id, _bookingDay, _minutes)
              .timeout(const Duration(seconds: 8));
          if (!mounted || generation != _generation) return;
          _options = {for (final r in rows) r.label: r};
          // Rows already represent full candidate intervals, never expand an overlap twice.
          result = SlotAvailability.exact(
            {
              for (final r in rows)
                if (r.state != 'open') r.label,
            },
            {
              for (final r in rows)
                if (r.state == 'yours') r.label,
            },
          );
        }
      } else {
        result = await ref
            .read(bookingRepositoryProvider)
            .availability(
              groundId: widget.groundId,
              date: _bookingDay,
              courtName: _selectedCourt,
              customerId: ref.read(authProvider).user?.id,
            )
            .timeout(const Duration(seconds: 8));
      }
      if (!mounted || generation != _generation) return;
      final previous = lost ?? _selectedTimeSlot;
      final taken =
          previous != null &&
          (lost != null ||
              result.blocked(previous) ||
              _past(previous) ||
              (pitch != null && !_options.containsKey(previous)));
      setState(() {
        _slots = result;
        _unavailable = false;
        if (taken) _selectedTimeSlot = null;
      });
      if (taken &&
          !_isBookingLoading &&
          ModalRoute.of(context)?.isCurrent == true) {
        final other = result.alternatives(
          previous,
          (pitch != null
                  ? _options.keys
                  : [..._morningSlots, ..._afternoonSlots, ..._eveningSlots])
              .where((s) => !_past(s)),
        );
        final hint = other.isEmpty
            ? 'Try another pitch or day.'
            : 'Nearest available times are ${other.join(' and ')}.';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Someone just took this slot. $hint')),
        );
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() {
          _slots = null;
          _unavailable = true;
          _selectedTimeSlot = null;
        });
      }
    } finally {
      if (mounted && generation == _generation) {
        _scheduleRefresh();
      }
    }
  }

  void _scheduleRefresh() {
    _timer = Timer(const Duration(seconds: 6), () {
      if (!mounted) return;
      if (_isBookingLoading ||
          ModalRoute.of(context)?.isCurrent != true ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) {
        _scheduleRefresh();
        return;
      }
      _loadBookedSlots();
    });
  }

  Future<void> _reserve(Pitch pitch, PitchSlot option) async {
    final service = ref.read(pitchServiceProvider)!;
    final groundId = widget.groundId;
    final method = _selectedPayment;
    _timer?.cancel();
    _generation++;
    setState(() => _isBookingLoading = true);
    PitchHold? active;
    bool booked = false;
    bool uncertain = false;
    bool conflict = false;
    String? message;
    try {
      final hold = await service
          .hold(groundId, pitch.id, option.start, _minutes, method)
          .timeout(const Duration(seconds: 15));
      active = hold;
      if (!mounted || groundId != widget.groundId) return;
      final result = await showDialog<CheckoutResult>(
        context: context,
        barrierDismissible: false,
        builder: (_) => HeldCheckout(
          hold: hold,
          service: service,
          payments: ref.read(paymentRepositoryProvider),
          method: method,
          summary: '${pitch.name} · $_bookingDay\n${option.label}',
        ),
      );
      booked = result == CheckoutResult.booked;
      uncertain = result == CheckoutResult.uncertain;
      if (!mounted || groundId != widget.groundId) return;
      if (booked) {
        _notifyBooking(hold.id);
        context.pushReplacement('/customer/ticket/${hold.id}');
      } else {
        message = switch (result) {
          CheckoutResult.expired => 'Your hold expired. Choose a new time.',
          CheckoutResult.failed =>
            'Payment failed. Choose a slot to try again.',
          CheckoutResult.uncertain =>
            'Payment status is unclear. Check My Games before paying again.',
          _ => 'Hold cancelled.',
        };
      }
    } catch (e) {
      message = AppErrorHandler.friendlyMessage(e);
      conflict = active == null && message.contains('already reserved');
    } finally {
      if (active != null && !booked && !uncertain) {
        try {
          await service.release(active.id).timeout(const Duration(seconds: 5));
        } catch (_) {
          message = 'Could not verify release. Unpaid holds expire automatically. Check My Games.';
        }
      }
      if (mounted) {
        setState(() {
          _isBookingLoading = false;
          _selectedTimeSlot = null;
        });
        if (!booked && groundId == widget.groundId) {
          if (!conflict && message != null) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(message)));
          }
          _loadBookedSlots(lost: conflict ? option.label : null);
        }
      }
    }
  }

  Future<void> _handleConfirmBooking(GroundModel ground) async {
    if (!_selectedPayment.available) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Choose a wallet or pay at the venue.')),
      );
      return;
    }
    if (_isBookingLoading ||
        _slots == null ||
        _selectedTimeSlot == null ||
        _past(_selectedTimeSlot!)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select an available time slot')),
      );
      return;
    }

    if (ref.read(authProvider).user?.isDemo == true) {
      await showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Demo checkout'),
          content: Text(
            '${ground.name}\n$_selectedTimeSlot\n${_selectedPayment.displayName} • PKR ${ground.pricePerHour.toInt()}\n\nThis is a simulation. No money was charged or time slot reserved.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Done'),
            ),
          ],
        ),
      );
      return;
    }

    final pitch = _pitch;
    if (pitch != null) {
      final option = _options[_selectedTimeSlot];
      if (option == null || option.state != 'open') return;
      await _reserve(pitch, option);
      return;
    }
    _timer?.cancel();
    _generation++;
    final requested = _selectedTimeSlot!;
    bool created = false;
    setState(() => _isBookingLoading = true);

    try {
      final authState = ref.read(authProvider);
      final user = authState.user;
      final bookingRepo = ref.read(bookingRepositoryProvider);

      final dateStr = _bookingDay;
      final bookingId = 'GZ-${const Uuid().v4().substring(0, 6).toUpperCase()}';

      final newBooking = BookingModel(
        id: bookingId,
        groundId: ground.id,
        groundName: ground.name,
        groundLocation: ground.location,
        sportType: ground.sportType,
        customerId: user?.id ?? 'customer_1',
        customerName: user?.name ?? 'Ali Raza',
        customerPhone: user?.phone ?? '+92 300 1234567',
        ownerId: ground.ownerId,
        date: dateStr,
        timeSlot: requested,
        courtName: _selectedCourt,
        totalPrice: ground.pricePerHour,
        status: BookingStatus.pending,
        paymentMethod: _selectedPayment.displayName,
        qrCodeData: 'GROUNDZERO-$bookingId-${ground.id}-$dateStr',
        createdAt: DateTime.now(),
      );

      final createdBooking = await bookingRepo.createBooking(
        newBooking,
        courtName: _selectedCourt,
      );

      created = true;
      final paymentRepo = ref.read(paymentRepositoryProvider);
      final idempotencyKey = const Uuid().v4();
      final session = await paymentRepo.createPaymentSession(
        bookingId: createdBooking.id,
        provider: _selectedPayment,
        idempotencyKey: idempotencyKey,
      );

      if (!mounted) return;

      if (_selectedPayment == PaymentProviderOption.payAtVenue) {
        _notifyBooking(createdBooking.id, received: true);
        context.pushReplacement(
          '/customer/ticket/${createdBooking.id}',
          extra: createdBooking,
        );
        return;
      }

      // Show online sandbox payment state dialog (opens hosted checkout + polls server every 3s up to 2m)
      final confirmed = await _showPaymentStateDialog(
        bookingId: createdBooking.id,
        session: session,
      );
      if (!mounted) return;
      if (confirmed) {
        _notifyBooking(createdBooking.id);
        context.pushReplacement('/customer/ticket/${createdBooking.id}');
      }
    } catch (e) {
      if (!mounted) return;
      final message = AppErrorHandler.friendlyMessage(e);
      if (!created &&
          (message.contains('already reserved') ||
              e.toString().toLowerCase().contains('double-booking'))) {
        setState(() => _isBookingLoading = false);
        await _loadBookedSlots(lost: requested);
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), backgroundColor: AppColors.error),
      );
    } finally {
      if (mounted && _isBookingLoading) {
        setState(() {
          _isBookingLoading = false;
          if (created) _selectedTimeSlot = null;
        });
        _loadBookedSlots();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final chosen = ref.watch(selectedPaymentMethodProvider);
    final methods = ref.watch(paymentMethodsProvider);
    return FutureBuilder<GroundModel?>(
      future: _ground,
      builder: (context, snapshot) {
        final ground = snapshot.data;

        if (ground == null) {
          return const Scaffold(
            body: Center(
              child: CircularProgressIndicator(color: AppColors.emerald),
            ),
          );
        }

        final quote = _options[_selectedTimeSlot];
        final double baseRate = quote != null
            ? quote.basePaisa / 100
            : ground.pricePerHour * _minutes / 60;
        const double serviceFee = 200.0;
        const double platformDiscount = 500.0;
        final double totalPayable = (baseRate + serviceFee - platformDiscount)
            .clamp(0, double.infinity);

        return Scaffold(
          backgroundColor: Theme.of(context).colorScheme.surface,
          appBar: AppBar(
            backgroundColor: Theme.of(context).colorScheme.surface,
            elevation: 0,
            leading: IconButton(
              icon: Icon(
                Icons.arrow_back_ios_new_rounded,
                color: Theme.of(context).colorScheme.onSurface,
                size: 20,
              ),
              onPressed: () => context.pop(),
            ),
            title: Text(
              ground.name,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            actions: [
              IconButton(
                icon: Icon(
                  Icons.info_outline_rounded,
                  color: Theme.of(context).colorScheme.onSurface,
                  size: 22,
                ),
                onPressed: () {},
              ),
            ],
          ),
          body: Stack(
            children: [
              SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Date Selector Header & Day Cards
                    Text(
                      'Select Date',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildHorizontalDatePicker(),

                    const SizedBox(height: 20),

                    // Court / Pitch Selector
                    Text(
                      'Select Court',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        if (_pitches != null)
                          for (final pitch in _pitches!)
                            _buildCourtPill(pitch.name)
                        else if (_legacy ||
                            ref.read(pitchServiceProvider) == null) ...[
                          _buildCourtPill('Pitch A (5v5)'),
                          _buildCourtPill('Pitch B (7v7)'),
                        ],
                      ],
                    ),

                    const SizedBox(height: 24),

                    if (_pitch != null) ...[
                      Text(
                        'Duration',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final mins in [60, 90, 120])
                            ChoiceChip(
                              label: Text('$mins min'),
                              selected: _minutes == mins,
                              selectedColor: AppColors.emeraldContainer,
                              onSelected: _isBookingLoading
                                  ? null
                                  : (_) {
                                      if (_minutes != mins) {
                                        setState(() {
                                          _minutes = mins;
                                          _resetSlots();
                                        });
                                      }
                                    },
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Your slot is held for 7 minutes when you continue.',
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (_legacy)
                      const Text(
                        'Standard booking · 60 min. Live holds are unavailable for this venue.',
                      ),
                    if (_unavailable)
                      TextButton.icon(
                        onPressed: _loadBookedSlots,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Availability unavailable. Retry'),
                      )
                    else if (_slots == null)
                      const LinearProgressIndicator()
                    else if (_pitches != null && _options.isEmpty)
                      Text(
                        _pitches!.isEmpty
                            ? 'No active pitches at this ground.'
                            : 'No slots for this duration. Try another day or duration.',
                      ),
                    // Slot Legend
                    Wrap(
                      spacing: 14,
                      runSpacing: 8,
                      children: [
                        _buildLegendItem(AppColors.emerald, 'Selected'),
                        _buildLegendItem(
                          Theme.of(context).colorScheme.outlineVariant,
                          'Available',
                          isBorder: true,
                        ),
                        _buildLegendItem(const Color(0xFFE2E8F0), 'Booked'),
                      ],
                    ),

                    const SizedBox(height: 20),

                    // Slot Category: Afternoon
                    _buildSlotSection(
                      'Afternoon Slots',
                      _section(_afternoonSlots, 12, 18),
                    ),
                    const SizedBox(height: 16),

                    // Slot Category: Evening / Night (Peak)
                    _buildSlotSection(
                      'Evening & Night Slots (Floodlit)',
                      _section(_eveningSlots, 18, 24),
                    ),
                    const SizedBox(height: 16),

                    // Slot Category: Morning
                    _buildSlotSection(
                      'Morning Slots',
                      _section(_morningSlots, 0, 12),
                    ),

                    const SizedBox(height: 24),

                    // Booking Breakdown Card
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Booking Breakdown',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 12),
                          _buildCostRow(
                            'Pitch · $_minutes min',
                            formatPkr((baseRate * 100).round()),
                          ),
                          const SizedBox(height: 6),
                          _buildCostRow(
                            'Lighting & Service Fee',
                            'PKR ${serviceFee.toInt()}',
                          ),
                          const SizedBox(height: 6),
                          _buildCostRow(
                            'App Welcome Voucher',
                            '- PKR ${platformDiscount.toInt()}',
                            isDiscount: true,
                          ),
                          Divider(
                            height: 20,
                            color: Theme.of(context).colorScheme.outlineVariant,
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  'Total Payable',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurface,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                formatPkr((totalPayable * 100).round()),
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  color: AppColors.emeraldDark,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 18),

                    // Payment Method Selector
                    TextButton.icon(
                      onPressed: _isBookingLoading
                          ? null
                          : () => showPaymentMethodsSheet(context),
                      icon: const Icon(Icons.wallet_outlined),
                      label: Text(
                        chosen.title,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      'Payment Method',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: PaymentProviderOption.values.map((opt) {
                        final match = methods
                            .where(
                              (m) =>
                                  m.type.name == opt.name ||
                                  (m.type == PaymentType.cash &&
                                      opt == PaymentProviderOption.payAtVenue),
                            )
                            .firstOrNull;
                        final isSelected = _selectedPayment == opt;
                        return ChoiceChip(
                          label: Text(opt.displayName),
                          selected: isSelected,
                          selectedColor: AppColors.emeraldContainer,
                          labelStyle: TextStyle(
                            fontSize: 12,
                            fontWeight: isSelected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: isSelected
                                ? AppColors.emeraldDark
                                : Theme.of(context).colorScheme.onSurface,
                          ),
                          onSelected:
                              _isBookingLoading ||
                                  !opt.available ||
                                  match == null
                              ? null
                              : (_) => ref
                                    .read(
                                      selectedPaymentMethodProvider.notifier,
                                    )
                                    .selectMethod(match),
                        );
                      }).toList(),
                    ),

                    const SizedBox(
                      height: 120,
                    ), // Bottom padding for sticky button
                  ],
                ),
              ),

              // Sticky Bottom Payment Bar
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.08),
                        blurRadius: 20,
                        offset: const Offset(0, -4),
                      ),
                    ],
                  ),
                  child: SafeArea(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Total Amount',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                              ),
                              Text(
                                formatPkr((totalPayable * 100).round()),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        ConstrainedBox(
                          constraints: const BoxConstraints(
                            minWidth: 140,
                            maxWidth: 190,
                            minHeight: 48,
                            maxHeight: 50,
                          ),
                          child: ElevatedButton(
                            onPressed:
                                _isBookingLoading ||
                                    _selectedTimeSlot == null ||
                                    _slots == null
                                ? null
                                : () => _handleConfirmBooking(ground),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.emerald,
                              foregroundColor: Colors.white,
                              elevation: 3,
                              shadowColor: AppColors.emerald.withValues(
                                alpha: 0.4,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: _isBookingLoading
                                ? const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      color: Colors.white,
                                      strokeWidth: 2.5,
                                    ),
                                  )
                                : Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          _pitch == null
                                              ? 'Proceed to Pay'
                                              : 'Hold slot',
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      SizedBox(width: 6),
                                      Icon(
                                        Icons.arrow_forward_rounded,
                                        size: 18,
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildHorizontalDatePicker() {
    final now = _today;
    final days = List.generate(7, (index) => now.add(Duration(days: index)));

    return SizedBox(
      height: 80,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: days.length,
        itemBuilder: (context, index) {
          final day = days[index];
          final isSelected =
              day.day == _selectedDate.day &&
              day.month == _selectedDate.month &&
              day.year == _selectedDate.year;

          final weekDay = DateFormat('EEE').format(day);
          final dayNum = DateFormat('dd').format(day);

          return GestureDetector(
            onTap: () {
              if (_isBookingLoading || isSelected) return;
              setState(() {
                _selectedDate = day;
                _resetSlots();
              });
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 58,
              margin: const EdgeInsets.only(right: 10),
              decoration: BoxDecoration(
                color: isSelected
                    ? const Color(0xFF064E3B)
                    : Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isSelected
                      ? const Color(0xFF064E3B)
                      : Theme.of(context).colorScheme.outlineVariant,
                  width: isSelected ? 2 : 1,
                ),
                boxShadow: isSelected
                    ? [
                        BoxShadow(
                          color: AppColors.emerald.withValues(alpha: 0.3),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ]
                    : null,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    weekDay,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: isSelected
                          ? Colors.white70
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    dayNum,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: isSelected
                          ? Colors.white
                          : Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildCourtPill(String courtName) {
    final isSelected = _selectedCourt == courtName;
    return GestureDetector(
      onTap: () {
        if (_isBookingLoading || isSelected) return;
        setState(() {
          _selectedCourt = courtName;
          _resetSlots();
        });
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.emeraldContainer
              : Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected
                ? AppColors.emerald
                : Theme.of(context).colorScheme.outlineVariant,
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Text(
          courtName,
          style: TextStyle(
            fontSize: 13,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected
                ? AppColors.emeraldDark
                : Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ),
    );
  }

  Widget _buildLegendItem(Color color, String text, {bool isBorder = false}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: isBorder ? Colors.white : color,
            borderRadius: BorderRadius.circular(3),
            border: isBorder ? Border.all(color: color, width: 1.5) : null,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          text,
          style: TextStyle(
            fontSize: 11,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildSlotSection(String title, List<String> slots) {
    if (slots.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: slots.map((slot) {
            final isSelected = _selectedTimeSlot == slot;
            final mine = _slots?.yours(slot) ?? false;
            final closed = _options[slot]?.state == 'closed';
            final reserved = _slots?.blocked(slot) ?? false;
            final isBooked = reserved || _past(slot) || _slots == null;

            return GestureDetector(
              onTap: isBooked || _isBookingLoading
                  ? null
                  : () {
                      ScaffoldMessenger.of(context).hideCurrentSnackBar();
                      setState(() => _selectedTimeSlot = slot);
                    },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.emerald
                      : isBooked
                      ? Theme.of(context).colorScheme.surfaceContainerHighest
                      : Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isSelected
                        ? AppColors.emerald
                        : isBooked
                        ? const Color(0xFFE2E8F0)
                        : Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isSelected) ...[
                      const Icon(
                        Icons.check_circle,
                        size: 14,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 4),
                    ],
                    Flexible(
                      child: Text(
                        mine
                            ? '$slot · Yours'
                            : closed
                            ? '$slot · Unavailable'
                            : reserved
                            ? '$slot · Booked'
                            : slot,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: isSelected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: isSelected
                              ? Colors.white
                              : isBooked
                              ? Theme.of(context).colorScheme.onSurfaceVariant
                              : Theme.of(context).colorScheme.onSurface,
                          decoration: isBooked && !reserved
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  Future<bool> _showPaymentStateDialog({
    required String bookingId,
    required PaymentSessionResult session,
  }) async {
    PaymentUiState uiState = PaymentUiState.idle;
    String? errorMessage;

    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            Future<void> openCheckoutAndPoll() async {
              setDialogState(() {
                uiState = PaymentUiState.processing;
                errorMessage = null;
              });
              try {
                if (session.holdExpiresAt != null &&
                    DateTime.now().isAfter(session.holdExpiresAt!)) {
                  setDialogState(() {
                    uiState = PaymentUiState.expiredHold;
                    errorMessage = 'Your reservation hold has expired.';
                  });
                  return;
                }

                if (session.checkoutUrl != null) {
                  final uri = Uri.tryParse(session.checkoutUrl!);
                  if (uri != null && await canLaunchUrl(uri)) {
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                  }
                }

                final serverState = await ref
                    .read(paymentRepositoryProvider)
                    .awaitServerConfirmation(bookingId: bookingId);

                setDialogState(() {
                  if (serverState == PaymentUiState.timedOut) {
                    uiState = PaymentUiState.expiredHold;
                    errorMessage = 'Still awaiting confirmation. Check My Games before paying again.';
                    return;
                  }
                  uiState = serverState;
                  if (serverState == PaymentUiState.expiredHold) {
                    errorMessage =
                        'Reservation hold expired before payment completed.';
                  } else if (serverState == PaymentUiState.failed) {
                    errorMessage =
                        'Payment was not confirmed in time. You can retry.';
                  }
                });
              } catch (e) {
                setDialogState(() {
                  uiState = PaymentUiState.failed;
                  errorMessage = AppErrorHandler.friendlyMessage(e);
                });
              }
            }

            return AlertDialog(
              title: Text('${session.provider.displayName} Checkout'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Amount: PKR ${session.amount.toInt()}'),
                  const SizedBox(height: 12),
                  if (uiState == PaymentUiState.idle)
                    const Text(
                      'Tap Proceed to open hosted checkout. Wait for payment confirmation before leaving.',
                    ),
                  if (uiState == PaymentUiState.processing)
                    const Row(
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Waiting for payment confirmation from server...',
                          ),
                        ),
                      ],
                    ),
                  if (uiState == PaymentUiState.success)
                    const Text(
                      'Payment verified by server! Your booking is now confirmed.',
                      style: TextStyle(
                        color: AppColors.emeraldDark,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  if (uiState == PaymentUiState.failed ||
                      uiState == PaymentUiState.expiredHold)
                    Text(
                      errorMessage ?? 'Payment could not be completed.',
                      style: const TextStyle(
                        color: AppColors.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
              actions: [
                if (uiState == PaymentUiState.idle) ...[
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Cancel'),
                  ),
                  ElevatedButton(
                    onPressed: openCheckoutAndPoll,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.emerald,
                      foregroundColor: Theme.of(context).colorScheme.surface,
                    ),
                    child: const Text('Proceed to Checkout'),
                  ),
                ],
                if (uiState == PaymentUiState.processing)
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Cancel'),
                  ),
                if (uiState == PaymentUiState.failed) ...[
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Close'),
                  ),
                  ElevatedButton(
                    onPressed: openCheckoutAndPoll,
                    child: const Text('Retry Payment'),
                  ),
                ],
                if (uiState == PaymentUiState.expiredHold)
                  ElevatedButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Choose Another Slot'),
                  ),
                if (uiState == PaymentUiState.success)
                  ElevatedButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.emerald,
                      foregroundColor: Theme.of(context).colorScheme.surface,
                    ),
                    child: const Text('View Match Pass'),
                  ),
              ],
            );
          },
        );
      },
    );

    return result ?? false;
  }

  Widget _buildCostRow(String title, String amount, {bool isDiscount = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            title,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              color: isDiscount
                  ? AppColors.emeraldDark
                  : Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          amount,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: isDiscount
                ? AppColors.emeraldDark
                : Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ],
    );
  }
}
