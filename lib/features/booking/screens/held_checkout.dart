import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

import '../../../data/repositories/payment_repository.dart';
import '../../../data/repositories/pitch_service.dart';

enum CheckoutResult { booked, cancelled, expired, failed, uncertain }

class HeldCheckout extends StatefulWidget {
  const HeldCheckout({
    super.key,
    required this.hold,
    required this.service,
    required this.payments,
    required this.method,
    required this.summary,
    this.now = DateTime.now,
  });
  final PitchHold hold;
  final PitchService service;
  final PaymentRepository payments;
  final PaymentProviderOption method;
  final String summary;
  final DateTime Function() now;

  @override
  State<HeldCheckout> createState() => _HeldCheckoutState();
}

class _HeldCheckoutState extends State<HeldCheckout>
    with WidgetsBindingObserver {
  late final Timer _timer;
  late int _seconds;
  String _team = 'orange';
  PaymentUiState _state = PaymentUiState.idle;
  late PaymentProviderOption _method = widget.method;
  bool get _busy =>
      _state == PaymentUiState.processing ||
      _state == PaymentUiState.awaitingApproval ||
      _state == PaymentUiState.success;
  late final Future<Map<String, dynamic>?> _split = _loadSplit();
  Future<Map<String, dynamic>?> _loadSplit() async {
    final service = widget.service;
    if (service is! SupabasePitchService) return null;
    return await service.client
        .rpc('checkout_summary', params: {'p_booking': widget.hold.id})
        .timeout(const Duration(seconds: 8));
  }

  Future<void> _success() async {
    if (!mounted || _finished) return;
    _timer.cancel();
    setState(() => _state = PaymentUiState.success);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    _finish(CheckoutResult.booked);
  }

  bool _finished = false;
  final _key = const Uuid().v4();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _seconds = widget.hold.secondsLeft(widget.now());
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _tick();
  }

  void _tick() {
    if (!mounted || _finished || _state == PaymentUiState.success) return;
    final left = widget.hold.secondsLeft(widget.now());
    if (left == 0) {
      _finish(_busy ? CheckoutResult.uncertain : CheckoutResult.expired);
      return;
    }
    if (left != _seconds) setState(() => _seconds = left);
  }

  void _finish(CheckoutResult result) {
    if (!mounted || _finished) return;
    _finished = true;
    _timer.cancel();
    Navigator.of(context).pop(result);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer.cancel();
    super.dispose();
  }

  Future<void> _pay() async {
    if (_busy || _finished) return;
    _tick();
    if (_finished) return;
    setState(() => _state = PaymentUiState.processing);
    var attempted = false;
    try {
      final id = widget.hold.id;
      final service = widget.service;
      if (service is SupabasePitchService) {
        await service.client
            .rpc(
              'prepare_checkout',
              params: {
                'p_booking': id,
                'p_team': _team,
                'p_method': _method.apiValue,
              },
            )
            .timeout(const Duration(seconds: 10));
      } else {
        await service
            .chooseTeam(id, _team)
            .timeout(const Duration(seconds: 10));
      }
      if (!mounted || _finished) return;
      attempted = true;
      Future<PaymentSessionResult> create() => widget.payments
          .createPaymentSession(
            bookingId: id,
            provider: _method,
            idempotencyKey: _key,
          )
          .timeout(const Duration(seconds: 20));
      PaymentSessionResult session;
      try {
        session = await create();
      } on TimeoutException {
        if (!mounted || _finished) return;
        session = await create();
      }
      if (!mounted || _finished) return;
      if (session.bookingId != id ||
          session.provider != _method ||
          (session.amount * 100).round() != widget.hold.totalPaisa) {
        _finish(CheckoutResult.uncertain);
        return;
      }
      if (session.status == 'failed') {
        _finish(CheckoutResult.failed);
        return;
      }
      if (_method == PaymentProviderOption.payAtVenue) {
        if (session.status != 'initiated') {
          _finish(CheckoutResult.uncertain);
          return;
        }
        await _success();
        return;
      }
      setState(() => _state = PaymentUiState.awaitingApproval);
      final uri = Uri.tryParse(session.checkoutUrl ?? '');
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host.isEmpty ||
          !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        _finish(CheckoutResult.failed);
        return;
      }
      if (!mounted || _finished) return;
      final state = await widget.payments.awaitServerConfirmation(
        bookingId: id,
        timeout: Duration(seconds: _seconds),
      );
      if (!mounted || _finished) return;
      if (state == PaymentUiState.success) {
        await _success();
        return;
      }
      _state = state;
      _finish(switch (state) {
        PaymentUiState.success => CheckoutResult.booked,
        PaymentUiState.failed => CheckoutResult.failed,
        PaymentUiState.expiredHold => CheckoutResult.expired,
        _ => CheckoutResult.uncertain,
      });
    } catch (_) {
      if (!mounted || _finished) return;
      if (attempted) {
        _finish(CheckoutResult.uncertain);
        return;
      }
      setState(() => _state = PaymentUiState.failed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final remaining =
        '${_seconds ~/ 60}:${(_seconds % 60).toString().padLeft(2, '0')}';
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        scrollable: true,
        title: Text(switch (_state) {
          PaymentUiState.success =>
            _method == PaymentProviderOption.payAtVenue
                ? 'Request sent'
                : 'Booking confirmed',
          PaymentUiState.awaitingApproval => 'Approve payment',
          PaymentUiState.processing => 'Checking payment',
          _ => 'Your squad',
        }),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(widget.summary),
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(Icons.timer_outlined, size: 20),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Held for $remaining',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: _seconds <= 60
                          ? Theme.of(context).colorScheme.error
                          : null,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FutureBuilder<Map<String, dynamic>?>(
              future: _split,
              builder: (context, s) {
                if (s.connectionState == ConnectionState.waiting) {
                  return const SizedBox(
                    height: 44,
                    child: Center(child: LinearProgressIndicator()),
                  );
                }
                final row = s.data;
                if (row == null) {
                  return Text(
                    s.hasError
                        ? 'Squad unavailable. Full total due.'
                        : 'Full total due',
                  );
                }
                return Text(splitLabel(row, widget.hold.totalPaisa));
              },
            ),
            if (!_busy) ...[
              DropdownButton<PaymentProviderOption>(
                isExpanded: true,
                value: _method,
                items: [
                  for (final m in PaymentProviderOption.values)
                    DropdownMenuItem(
                      value: m,
                      enabled: m.available,
                      child: Text(m.displayName),
                    ),
                ],
                onChanged: (m) {
                  if (m != null) setState(() => _method = m);
                },
              ),
              if (_state == PaymentUiState.failed)
                const Text(
                  'Could not save your choice. Retry or switch method.',
                ),
              const Text('Choose your team'),
              Wrap(
                spacing: 8,
                children: [
                  for (final team in ['orange', 'lime'])
                    ChoiceChip(
                      label: Text(team == 'orange' ? 'Orange' : 'Lime'),
                      selected: _team == team,
                      onSelected: (_) => setState(() => _team = team),
                    ),
                ],
              ),
            ] else if (_state == PaymentUiState.success) ...[
              Center(
                child: TweenAnimationBuilder<double>(
                  duration: const Duration(milliseconds: 250),
                  tween: Tween(begin: 0, end: 1),
                  builder: (_, value, child) =>
                      Transform.scale(scale: value, child: child),
                  child: const Icon(Icons.check_circle, size: 52),
                ),
              ),
            ] else ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 12),
              const Text(
                'Waiting for the server. Please keep this screen open.',
              ),
            ],
            const SizedBox(height: 12),
            Text(
              '${_method.displayName} · ${formatPkr(widget.hold.totalPaisa)}',
            ),
          ],
        ),
        actions: [
          if (!_busy)
            TextButton(
              onPressed: () => _finish(CheckoutResult.cancelled),
              child: const Text('Cancel hold'),
            ),
          if (!_busy)
            FilledButton(
              onPressed: _seconds == 0 ? null : _pay,
              child: Text(
                _state == PaymentUiState.failed
                    ? 'Retry'
                    : _method == PaymentProviderOption.payAtVenue
                    ? 'Send request'
                    : 'Proceed to pay',
              ),
            ),
        ],
      ),
    );
  }
}

String splitLabel(Map<String, dynamic> row, int total) {
  String rs(int n) => formatPkr(n)
      .replaceFirst('PKR', 'Rs')
      .replaceAllMapped(RegExp(r'\d(?=(?:\d{3})+(?:\.|$))'), (m) => '${m[0]},');
  return 'Your share ${rs(row["share"])} of ${rs(total)} · ${row["paid"]} of ${row["count"]} paid\nOrganiser pays the full total.';
}
