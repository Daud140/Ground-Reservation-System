import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/supabase_config.dart';
import '../../auth/providers/auth_provider.dart';
import 'player_tour.dart';

import 'package:flutter/material.dart';

import '../../auth/widgets/demo_bar.dart';
import '../../../core/constants/app_colors.dart';
import 'customer_home_screen.dart';
import 'customer_explore_screen.dart';
import 'customer_bookings_screen.dart';
import '../../ai/screens/ai_assistant_screen.dart';
import 'customer_profile_screen.dart';

class CustomerMainShell extends ConsumerStatefulWidget {
  final int initialTab;

  const CustomerMainShell({super.key, this.initialTab = 0});

  @override
  ConsumerState<CustomerMainShell> createState() => _CustomerMainShellState();
}

class _CustomerMainShellState extends ConsumerState<CustomerMainShell> {
  late int _currentIndex;
  final _nav = List.generate(5, (_) => GlobalKey());
  final _alerts = GlobalKey(), _slot = GlobalKey();
  final _scroll = ScrollController();
  bool _tour = false;
  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _claim() async {
    if (!mounted || !SupabaseConfig.isReady) return;
    final user = ref.read(authProvider).user;
    if (user == null ||
        user.isDemo ||
        user.isOwner ||
        SupabaseConfig.client.auth.currentUser?.id != user.id) {
      return;
    }
    try {
      final claimed = await SupabaseConfig.client.rpc('claim_first_tour');
      if (mounted &&
          claimed == true &&
          ref.read(authProvider).user?.id == user.id) {
        _startTour();
      }
    } catch (_) {
      /* Leave replay available when offline. */
    }
  }

  void _startTour() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _currentIndex = 0;
      _tour = true;
    });
  }

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialTab;
    WidgetsBinding.instance.addPostFrameCallback((_) => _claim());
  }

  void _onTabSelected(int index) {
    setState(() => _currentIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> screens = [
      CustomerHomeScreen(
        alertKey: _alerts,
        slotKey: _slot,
        scroll: _scroll,
        onNavigateTab: _onTabSelected,
      ),
      const CustomerExploreScreen(),
      const CustomerBookingsScreen(),
      const AiAssistantScreen(),
      CustomerProfileScreen(
        onBookings: () => _onTabSelected(2),
        onReplayTour: _startTour,
      ),
    ];

    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          excluding: _tour,
          child: AbsorbPointer(
            absorbing: _tour,
            child: Scaffold(
              body: DemoBar(
                child: IndexedStack(index: _currentIndex, children: screens),
              ),
              bottomNavigationBar: Container(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  border: Border(top: BorderSide(color: AppColors.borderLight)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05),
                      blurRadius: 16,
                      offset: const Offset(0, -2),
                    ),
                  ],
                ),
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _buildNavItem(0, Icons.sports_soccer_rounded, 'Home'),
                        _buildNavItem(1, Icons.explore_outlined, 'Explore'),
                        _buildNavItem(
                          2,
                          Icons.confirmation_number_outlined,
                          'Bookings',
                        ),
                        _buildNavItem(3, Icons.smart_toy_outlined, 'GroundBot'),
                        _buildNavItem(
                          4,
                          Icons.person_outline_rounded,
                          'Profile',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_tour)
          PlayerTour(
            targets: [_nav[0], _nav[1], _slot, _nav[2], _alerts, _nav[3]],
            onClose: () => setState(() => _tour = false),
          ),
      ],
    );
  }

  Widget _buildNavItem(int index, IconData icon, String label) {
    final isSelected = _currentIndex == index;
    return Expanded(
      child: Semantics(
        key: _nav[index],
        button: true,
        selected: isSelected,
        child: GestureDetector(
          onTap: () => _onTabSelected(index),
          behavior: HitTestBehavior.opaque,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppColors.emeraldContainer
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 22,
                  color: isSelected
                      ? AppColors.emeraldDark
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
                    color: isSelected
                        ? AppColors.emeraldDark
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
