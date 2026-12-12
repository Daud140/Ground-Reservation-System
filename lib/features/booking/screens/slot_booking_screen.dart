import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/error_handler.dart';
import '../../../data/repositories/payment_repository.dart';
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
  Set<String> _bookedSlots = {};
  PaymentProviderOption _selectedPayment = PaymentProviderOption.jazzcash;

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

  @override
  void initState() {
    super.initState();
    _selectedDate = DateTime.now();
    _selectedTimeSlot = '08:00 PM - 09:00 PM'; // Pre-selected as shown in UI
    Future.microtask(_loadBookedSlots);
  }

  Future<void> _loadBookedSlots() async {
    try {
      final dateStr = DateFormat('yyyy-MM-dd').format(_selectedDate);
      final booked = await ref.read(bookingRepositoryProvider).getBookedSlotsForDate(
            groundId: widget.groundId,
            date: dateStr,
            courtName: _selectedCourt,
          );
      if (!mounted) return;
      setState(() {
        _bookedSlots = booked;
        if (_selectedTimeSlot != null && _bookedSlots.contains(_selectedTimeSlot)) {
          _selectedTimeSlot = null;
        }
      });
    } catch (_) {}
  }

  Future<void> _handleConfirmBooking(GroundModel ground) async {
    if (_selectedTimeSlot == null) {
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
          content: Text('${ground.name}\n$_selectedTimeSlot\n${_selectedPayment.displayName} • PKR ${ground.pricePerHour.toInt()}\n\nThis is a simulation. No money was charged or time slot reserved.'),
          actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Done'))],
        ),
      );
      return;
    }

    setState(() => _isBookingLoading = true);

    try {
      final authState = ref.read(authProvider);
      final user = authState.user;
      final bookingRepo = ref.read(bookingRepositoryProvider);

      final dateStr = DateFormat('yyyy-MM-dd').format(_selectedDate);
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
        timeSlot: _selectedTimeSlot!,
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

      final paymentRepo = ref.read(paymentRepositoryProvider);
      final idempotencyKey = const Uuid().v4();
      final session = await paymentRepo.createPaymentSession(
        bookingId: createdBooking.id,
        provider: _selectedPayment,
        idempotencyKey: idempotencyKey,
      );

      if (!mounted) return;

      if (_selectedPayment == PaymentProviderOption.payAtVenue) {
        context.pushReplacement('/customer/ticket/${createdBooking.id}', extra: createdBooking);
        return;
      }

      // Show online sandbox payment state dialog (opens hosted checkout + polls server every 3s up to 2m)
      final confirmed = await _showPaymentStateDialog(
        bookingId: createdBooking.id,
        session: session,
      );
      if (!mounted) return;
      if (confirmed) {
        context.pushReplacement('/customer/ticket/${createdBooking.id}');
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppErrorHandler.friendlyMessage(e)),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _isBookingLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final groundRepo = ref.watch(groundRepositoryProvider);

    return FutureBuilder<GroundModel?>(
      future: groundRepo.getGroundById(widget.groundId),
      builder: (context, snapshot) {
        final ground = snapshot.data;

        if (ground == null) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator(color: AppColors.emerald)),
          );
        }

        final double baseRate = ground.pricePerHour;
        const double serviceFee = 200.0;
        const double platformDiscount = 500.0;
        final double totalPayable = (baseRate + serviceFee - platformDiscount).clamp(0, 99999);

        return Scaffold(
          backgroundColor: Colors.white,
          appBar: AppBar(
            backgroundColor: Colors.white,
            elevation: 0,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new_rounded, color: AppColors.navy, size: 20),
              onPressed: () => context.pop(),
            ),
            title: Text(
              ground.name,
              style: const TextStyle(
                color: AppColors.navy,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.info_outline_rounded, color: AppColors.navy, size: 22),
                onPressed: () {},
              ),
            ],
          ),
          body: Stack(
            children: [
              SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Date Selector Header & Day Cards
                    const Text(
                      'Select Date',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildHorizontalDatePicker(),

                    const SizedBox(height: 20),

                    // Court / Pitch Selector
                    const Text(
                      'Select Court',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        _buildCourtPill('Pitch A (5v5)'),
                        _buildCourtPill('Pitch B (7v7)'),
                      ],
                    ),

                    const SizedBox(height: 24),

                    // Slot Legend
                    Wrap(
                      spacing: 14,
                      runSpacing: 8,
                      children: [
                        _buildLegendItem(AppColors.emerald, 'Selected'),
                        _buildLegendItem(AppColors.borderLight, 'Available', isBorder: true),
                        _buildLegendItem(const Color(0xFFE2E8F0), 'Booked'),
                      ],
                    ),

                    const SizedBox(height: 20),

                    // Slot Category: Afternoon
                    _buildSlotSection('Afternoon Slots', _afternoonSlots),
                    const SizedBox(height: 16),

                    // Slot Category: Evening / Night (Peak)
                    _buildSlotSection('Evening & Night Slots (Floodlit)', _eveningSlots),
                    const SizedBox(height: 16),

                    // Slot Category: Morning
                    _buildSlotSection('Morning Slots', _morningSlots),

                    const SizedBox(height: 24),

                    // Booking Breakdown Card
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSecondaryLight,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.borderLight),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Booking Breakdown',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: AppColors.navy,
                            ),
                          ),
                          const SizedBox(height: 12),
                          _buildCostRow('Hourly Pitch Rate', 'PKR ${baseRate.toInt()}'),
                          const SizedBox(height: 6),
                          _buildCostRow('Lighting & Service Fee', 'PKR ${serviceFee.toInt()}'),
                          const SizedBox(height: 6),
                          _buildCostRow('App Welcome Voucher', '- PKR ${platformDiscount.toInt()}', isDiscount: true),
                          const Divider(height: 20, color: AppColors.borderLight),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Expanded(
                                child: Text(
                                  'Total Payable',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.navy,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'PKR ${totalPayable.toInt()}',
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
                    const Text(
                      'Payment Method',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: PaymentProviderOption.values.map((opt) {
                        final isSelected = _selectedPayment == opt;
                        return ChoiceChip(
                          label: Text(opt.displayName),
                          selected: isSelected,
                          selectedColor: AppColors.emeraldContainer,
                          labelStyle: TextStyle(
                            fontSize: 12,
                            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                            color: isSelected ? AppColors.emeraldDark : AppColors.navy,
                          ),
                          onSelected: (_) => setState(() => _selectedPayment = opt),
                        );
                      }).toList(),
                    ),

                    const SizedBox(height: 120), // Bottom padding for sticky button
                  ],
                ),
              ),

              // Sticky Bottom Payment Bar
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  decoration: BoxDecoration(
                    color: Colors.white,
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
                              const Text(
                                'Total Amount',
                                style: TextStyle(fontSize: 11, color: AppColors.textSecondaryLight),
                              ),
                              Text(
                                'PKR ${totalPayable.toInt()}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                  color: AppColors.navy,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 140, maxWidth: 190, minHeight: 48, maxHeight: 50),
                          child: ElevatedButton(
                            onPressed: _isBookingLoading ? null : () => _handleConfirmBooking(ground),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.emerald,
                              foregroundColor: Colors.white,
                              elevation: 3,
                              shadowColor: AppColors.emerald.withValues(alpha: 0.4),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: _isBookingLoading
                                ? const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                                  )
                                : const Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          'Proceed to Pay',
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      SizedBox(width: 6),
                                      Icon(Icons.arrow_forward_rounded, size: 18),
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
    final now = DateTime.now();
    final days = List.generate(7, (index) => now.add(Duration(days: index)));

    return SizedBox(
      height: 80,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: days.length,
        itemBuilder: (context, index) {
          final day = days[index];
          final isSelected = day.day == _selectedDate.day &&
              day.month == _selectedDate.month &&
              day.year == _selectedDate.year;

          final weekDay = DateFormat('EEE').format(day);
          final dayNum = DateFormat('dd').format(day);

          return GestureDetector(
            onTap: () {
              setState(() => _selectedDate = day);
              _loadBookedSlots();
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 58,
              margin: const EdgeInsets.only(right: 10),
              decoration: BoxDecoration(
                color: isSelected ? const Color(0xFF064E3B) : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isSelected ? const Color(0xFF064E3B) : AppColors.borderLight,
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
                      color: isSelected ? Colors.white70 : AppColors.textSecondaryLight,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    dayNum,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: isSelected ? Colors.white : AppColors.navy,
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
        setState(() => _selectedCourt = courtName);
        _loadBookedSlots();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.emeraldContainer : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? AppColors.emerald : AppColors.borderLight,
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Text(
          courtName,
          style: TextStyle(
            fontSize: 13,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? AppColors.emeraldDark : AppColors.navy,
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
          style: const TextStyle(fontSize: 11, color: AppColors.textSecondaryLight),
        ),
      ],
    );
  }

  Widget _buildSlotSection(String title, List<String> slots) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: AppColors.textSecondaryLight,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: slots.map((slot) {
            final isSelected = _selectedTimeSlot == slot;
            final isBooked = _bookedSlots.contains(slot);

            return GestureDetector(
              onTap: isBooked ? null : () => setState(() => _selectedTimeSlot = slot),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.emerald
                      : isBooked
                          ? const Color(0xFFF1F5F9)
                          : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isSelected
                        ? AppColors.emerald
                        : isBooked
                            ? const Color(0xFFE2E8F0)
                            : AppColors.borderLight,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isSelected) ...[
                      const Icon(Icons.check_circle, size: 14, color: Colors.white),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      slot,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                        color: isSelected
                            ? Colors.white
                            : isBooked
                                ? AppColors.textMutedLight
                                : AppColors.navy,
                        decoration: isBooked ? TextDecoration.lineThrough : null,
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
                    errorMessage = 'Your 10-minute reservation hold has expired.';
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
                  uiState = serverState;
                  if (serverState == PaymentUiState.expiredHold) {
                    errorMessage = 'Reservation hold expired before payment completed.';
                  } else if (serverState == PaymentUiState.failed) {
                    errorMessage = 'Payment was not confirmed in time. You can retry.';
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
                    const Text('Tap Proceed to open hosted checkout. Your slot is held for 10 minutes.'),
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
                          child: Text('Waiting for payment confirmation from server...'),
                        ),
                      ],
                    ),
                  if (uiState == PaymentUiState.success)
                    const Text(
                      'Payment verified by server! Your booking is now confirmed.',
                      style: TextStyle(color: AppColors.emeraldDark, fontWeight: FontWeight.w700),
                    ),
                  if (uiState == PaymentUiState.failed || uiState == PaymentUiState.expiredHold)
                    Text(
                      errorMessage ?? 'Payment could not be completed.',
                      style: const TextStyle(color: AppColors.error, fontWeight: FontWeight.w600),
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
                    style: ElevatedButton.styleFrom(backgroundColor: AppColors.emerald, foregroundColor: Colors.white),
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
                    style: ElevatedButton.styleFrom(backgroundColor: AppColors.emerald, foregroundColor: Colors.white),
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
              color: isDiscount ? AppColors.emeraldDark : AppColors.textSecondaryLight,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          amount,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: isDiscount ? AppColors.emeraldDark : AppColors.navy,
          ),
        ),
      ],
    );
  }
}
