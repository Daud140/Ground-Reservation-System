import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/error_handler.dart';
import '../../../data/repositories/checkin_repository.dart';
import '../../../data/repositories/repository_providers.dart';
import '../../auth/providers/auth_provider.dart';

class OwnerCheckInScannerScreen extends ConsumerStatefulWidget {
  const OwnerCheckInScannerScreen({super.key});

  @override
  ConsumerState<OwnerCheckInScannerScreen> createState() =>
      _OwnerCheckInScannerScreenState();
}

class _OwnerCheckInScannerScreenState
    extends ConsumerState<OwnerCheckInScannerScreen> {
  final _manualController = TextEditingController();
  bool _isProcessing = false;
  CheckInResult? _lastSuccess;
  String? _lastError;

  @override
  void dispose() {
    _manualController.dispose();
    super.dispose();
  }

  Future<void> _verifyPayload(String payload) async {
    if (_isProcessing || payload.trim().isEmpty) return;

    setState(() {
      _isProcessing = true;
      _lastError = null;
      _lastSuccess = null;
    });

    try {
      final ownerId = ref.read(authProvider).user?.id ?? 'owner_1';
      final result = await ref.read(checkInRepositoryProvider).verifyAndCheckIn(
            qrPayload: payload.trim(),
            ownerId: ownerId,
          );
      if (!mounted) return;
      setState(() {
        _lastSuccess = result;
        _isProcessing = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _lastError = AppErrorHandler.friendlyMessage(e);
        _isProcessing = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundLight,
      appBar: AppBar(
        title: const Text(
          'QR Match Check-In',
          style: TextStyle(
            color: AppColors.navy,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        backgroundColor: Colors.white,
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: SizedBox(
                height: 260,
                child: MobileScanner(
                  onDetect: (capture) {
                    final code = capture.barcodes.firstOrNull?.rawValue;
                    if (code != null) {
                      _verifyPayload(code);
                    }
                  },
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Point camera at the player\'s QR Match Pass, or paste payload below:',
              style: TextStyle(fontSize: 13, color: AppColors.textSecondaryLight),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _manualController,
                    decoration: InputDecoration(
                      hintText: 'GROUNDZERO:GZ-XXXXXX:...',
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _isProcessing
                      ? null
                      : () => _verifyPayload(_manualController.text),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.emerald,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(76, 48),
                  ),
                  child: _isProcessing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Verify'),
                ),
              ],
            ),
            const SizedBox(height: 20),
            if (_lastSuccess != null)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.emeraldContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Check-In Approved',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.emeraldDark,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text('Pass: ${_lastSuccess!.bookingCode}'),
                    Text('Court: ${_lastSuccess!.courtName}'),
                    Text('Slot: ${_lastSuccess!.timeSlot}'),
                  ],
                ),
              ),
            if (_lastError != null)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEE2E2),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  _lastError!,
                  style: const TextStyle(
                    color: AppColors.error,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
