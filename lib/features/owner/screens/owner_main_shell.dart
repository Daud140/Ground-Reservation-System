import 'package:flutter/material.dart';
import '../../auth/widgets/demo_bar.dart';
import '../../../core/constants/app_colors.dart';
import 'owner_dashboard_screen.dart';
import 'owner_booking_requests_screen.dart';
import 'owner_ground_management_screen.dart';
import '../../customer/screens/customer_profile_screen.dart';

class OwnerMainShell extends StatefulWidget {
  final int initialTab;

  const OwnerMainShell({super.key, this.initialTab = 0});

  @override
  State<OwnerMainShell> createState() => _OwnerMainShellState();
}

class _OwnerMainShellState extends State<OwnerMainShell> {
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialTab;
  }

  void _onTabSelected(int index) {
    setState(() => _currentIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> screens = [
      OwnerDashboardScreen(onNavigateTab: _onTabSelected),
      const OwnerBookingRequestsScreen(),
      const OwnerGroundManagementScreen(),
      const CustomerProfileScreen(),
    ];

    return Scaffold(
      body: DemoBar(
        child: IndexedStack(index: _currentIndex, children: screens),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: Colors.white,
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
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildNavItem(0, Icons.dashboard_rounded, 'Dashboard'),
                _buildNavItem(1, Icons.pending_actions_rounded, 'Requests'),
                _buildNavItem(2, Icons.tune_rounded, 'Manage Ground'),
                _buildNavItem(3, Icons.person_outline_rounded, 'Profile'),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem(int index, IconData icon, String label) {
    final isSelected = _currentIndex == index;
    return Expanded(child: Semantics(button: true, selected: isSelected, child: GestureDetector(
      onTap: () => _onTabSelected(index),
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.emeraldContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 22,
              color: isSelected ? AppColors.emeraldDark : AppColors.textSecondaryLight,
            ),
            const SizedBox(height: 3),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
                color: isSelected ? AppColors.emeraldDark : AppColors.textSecondaryLight,
              ),
            ),
          ],
        ),
      ),
    )));
  }
}
