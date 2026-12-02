import 'dart:async';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:record/record.dart';

import 'package:app/main.dart';
import 'package:app/src/data/offline_store.dart';
import 'package:app/src/models/expense_model.dart';
import 'package:app/src/models/todo_model.dart';
import 'package:app/src/models/vault_model.dart';
import 'package:app/src/navigation/minimal_morphing_bottom_bar.dart';
import 'package:app/src/screens/add_transaction_screen.dart';
import 'package:app/src/screens/auth/components/pin_input_boxes.dart';
import 'package:app/src/screens/privacy_policy_screen.dart';
import 'package:app/src/services/audio_note_helper.dart';
import 'package:app/src/services/auth_service.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Top-level app destinations with matching Lucide icons.
enum AppTab {
  expenses(label: 'Expenses', icon: FLucideIcons.wallet),
  todos(label: 'My Notes', icon: FLucideIcons.notebookPen),
  vault(label: 'Vault', icon: FLucideIcons.lock),
  profile(label: 'Profile', icon: FLucideIcons.circleUser);

  const AppTab({
    required this.label,
    required this.icon,
  });

  final String label;
  final IconData icon;
}

/// Tactile micro-interaction wrapper providing subtle scale bounce feedback on press.
class AnimatedPressable extends StatefulWidget {
  const AnimatedPressable({
    super.key,
    required this.child,
    this.onTap,
    this.scaleFactor = 0.96,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double scaleFactor;

  @override
  State<AnimatedPressable> createState() => _AnimatedPressableState();
}

class _AnimatedPressableState extends State<AnimatedPressable> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 90),
      reverseDuration: const Duration(milliseconds: 130),
    );
    _scaleAnimation = Tween<double>(begin: 1.0, end: widget.scaleFactor).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _controller.forward(),
      onTapUp: (_) {
        _controller.reverse();
        widget.onTap?.call();
      },
      onTapCancel: () => _controller.reverse(),
      child: AnimatedBuilder(
        animation: _scaleAnimation,
        builder: (context, child) => Transform.scale(
          scale: _scaleAnimation.value,
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}

/// Root application shell with balanced, comfortable typography and component sizes.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _currentIndex = AppTab.todos.index;
  final List<int> _tabHistory = [AppTab.todos.index];

  static const String _keySkipExitDialog = 'skip_exit_confirmation';
  static bool _sessionSkipExit = false;
  String? _lastAuthToken;

  @override
  void initState() {
    super.initState();
    _lastAuthToken = AuthService.instance.token;
    AuthService.instance.addListener(_onAuthStateChanged);
  }

  @override
  void dispose() {
    AuthService.instance.removeListener(_onAuthStateChanged);
    super.dispose();
  }

  void _onAuthStateChanged() {
    final currentToken = AuthService.instance.token;
    final hadNoToken = _lastAuthToken == null || _lastAuthToken!.isEmpty;
    _lastAuthToken = currentToken;
    if (hadNoToken && currentToken != null && currentToken.isNotEmpty) {
      OfflineStore.instance.syncExpensesWithLiveDb(silent: true);
      OfflineStore.instance.syncNotesWithLiveDb(silent: true);
      OfflineStore.instance.syncVaultWithLiveDb(silent: true);
    }
  }

  void _onSelectTab(int index) {
    if (_currentIndex == index) return;
    setState(() {
      _tabHistory.remove(index);
      _tabHistory.add(index);
      _currentIndex = index;
    });
  }

  Future<void> _handleBackAction() async {
    if (_tabHistory.length > 1) {
      HapticFeedback.lightImpact();
      setState(() {
        _tabHistory.removeLast();
        _currentIndex = _tabHistory.last;
      });
      return;
    }

    // At root screen (Expenses) with no previous back history
    final shouldExit = await _showExitConfirmationDialog();
    if (shouldExit) {
      await SystemNavigator.pop();
    }
  }

  Future<bool> _showExitConfirmationDialog() async {
    if (_sessionSkipExit) return true;

    try {
      final prefs = await SharedPreferences.getInstance();
      final skip = prefs.getBool(_keySkipExitDialog) ?? false;
      if (skip) return true;
    } catch (_) {}

    if (!mounted) return false;

    bool dontAskAgain = false;
    final theme = context.theme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final shouldExit = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: theme.colors.card,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: theme.colors.destructive.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(FLucideIcons.logOut, color: theme.colors.destructive, size: 18),
                  ),
                  const SizedBox(width: 10),
                  const Text('Exit App?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Are you sure you want to close SecureVault?',
                    style: TextStyle(fontSize: 13, height: 1.4),
                  ),
                  const SizedBox(height: 16),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setDialogState(() => dontAskAgain = !dontAskAgain),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 20,
                          height: 20,
                          child: Checkbox(
                            value: dontAskAgain,
                            activeColor: theme.colors.primary,
                            checkColor: theme.colors.primaryForeground,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                            onChanged: (val) => setDialogState(() => dontAskAgain = val ?? false),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          "Don't ask again",
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: isDark ? const Color(0xFFD4D4D8) : const Color(0xFF3F3F46),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(false),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.colors.primary,
                    foregroundColor: theme.colors.primaryForeground,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () => Navigator.of(dialogCtx).pop(true),
                  child: const Text('Exit'),
                ),
              ],
            );
          },
        );
      },
    );

    if (shouldExit == true && dontAskAgain) {
      _sessionSkipExit = true;
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(_keySkipExitDialog, true);
      } catch (_) {}
    }

    return shouldExit ?? false;
  }

  void _showQuickNavigationSheet(BuildContext context) {
    final theme = context.theme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return Container(
          decoration: BoxDecoration(
            color: theme.colors.card,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(
              top: BorderSide(
                color: isDark ? const Color(0xFF2E323B) : const Color(0xFFE2E8F0),
                width: 1.2,
              ),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 24,
                offset: const Offset(0, -6),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Drag Handle
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: theme.colors.mutedForeground.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: theme.colors.primary.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(FLucideIcons.compass, size: 18, color: theme.colors.primary),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'Quick Navigation',
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                          color: theme.colors.foreground,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  for (var i = 0; i < AppTab.values.length; i++) ...[
                    Builder(builder: (context) {
                      final tab = AppTab.values[i];
                      final isSelected = _currentIndex == i;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            Navigator.of(sheetCtx).pop();
                            _onSelectTab(i);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? theme.colors.primary.withValues(alpha: 0.12)
                                  : theme.colors.secondary,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isSelected
                                    ? theme.colors.primary.withValues(alpha: 0.5)
                                    : theme.colors.border.withValues(alpha: 0.5),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  tab.icon,
                                  size: 18,
                                  color: isSelected ? theme.colors.primary : theme.colors.foreground,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    tab.label,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                                      color: isSelected ? theme.colors.primary : theme.colors.foreground,
                                    ),
                                  ),
                                ),
                                if (isSelected)
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: theme.colors.primary,
                                      shape: BoxShape.circle,
                                    ),
                                  )
                                else
                                  Icon(
                                    FLucideIcons.chevronRight,
                                    size: 16,
                                    color: theme.colors.mutedForeground,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeTab = AppTab.values[_currentIndex];
    final store = OfflineStore.instance;

    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final theme = context.theme;
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (bool didPop, dynamic result) async {
            if (didPop) return;
            await _handleBackAction();
          },
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: FScaffold(
              childPad: false,
              scaffoldStyle: .delta(
                childPadding: .value(EdgeInsets.zero),
                footerDecoration: .value(const BoxDecoration()),
              ),
            header: activeTab == AppTab.expenses
                ? null
                : FHeader(
              title: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_tabHistory.length <= 1) ...[
                    // Root screen header: App Logo Emblem only
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: theme.colors.primary.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: theme.colors.primary.withValues(alpha: 0.4),
                          width: 1.0,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.asset(
                          'assets/icons/app_icon.png',
                          width: 30,
                          height: 30,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) => Icon(
                            FLucideIcons.shieldCheck,
                            size: 17,
                            color: theme.colors.primary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ] else ...[
                    // Other screens header: Smooth, well-designed back arrow
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _handleBackAction,
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: theme.colors.secondary,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: theme.colors.border.withValues(alpha: 0.7),
                            width: 1.0,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.08),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                        child: Center(
                          child: Icon(
                            FLucideIcons.arrowLeft,
                            size: 17,
                            color: theme.colors.foreground,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Text(
                    activeTab.label,
                    style: TextStyle(
                      fontSize: 19.0,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                      color: theme.colors.foreground,
                    ),
                  ),
                ],
              ),
              suffixes: [
                if (activeTab == AppTab.expenses) ...[
                  FBadge(
                    variant: FBadgeVariant.secondary,
                    child: const Text('INR (â‚¹)'),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.lightImpact();
                      _showQuickNavigationSheet(context);
                    },
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: theme.colors.secondary,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: theme.colors.border.withValues(alpha: 0.7),
                          width: 1.0,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 4,
                            offset: const Offset(0, 1),
                          ),
                        ],
                      ),
                      child: Center(
                        child: Icon(
                          FLucideIcons.compass,
                          size: 17,
                          color: theme.colors.foreground,
                        ),
                      ),
                    ),
                  ),
                ],
                if (activeTab == AppTab.vault)
                  FBadge(
                    variant: FBadgeVariant.outline,
                    child: const Text('Secure Vault'),
                  ),
              ],
            ),
            footer: MinimalMorphingBottomBar(
              currentIndex: _currentIndex,
              onTap: _onSelectTab,
              items: [
                for (final tab in AppTab.values)
                  MinimalBarItem(
                    label: tab.label,
                    icon: tab.icon,
                  ),
              ],
            ),
            child: IndexedStack(
              index: _currentIndex,
              children: [
                ExpensesView(onOpenQuickNav: () => _showQuickNavigationSheet(context)),
                const TodosView(),
                const VaultView(),
                const ProfileView(),
              ],
            ),
          ),
        ),
      );
      },
    );
  }
}

void showAppSnackBar(BuildContext context, String message) {
  try {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger != null) {
      final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
      final bottomMargin = 66.0 + (bottomInset > 0 ? bottomInset : 10.0);
      final theme = context.theme;

      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(FLucideIcons.checkCheck, size: 16, color: theme.colors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: theme.colors.foreground,
                  ),
                ),
              ),
            ],
          ),
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.fromLTRB(16, 0, 16, bottomMargin),
          backgroundColor: theme.colors.card,
          elevation: 8,
          duration: const Duration(milliseconds: 2400),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: theme.colors.border,
              width: 1.0,
            ),
          ),
        ),
      );
    }
  } catch (_) {}
}

/// Shows a confirmation popup before saving updates to any record or setting.
Future<bool> showUpdateConfirmationDialog(
  BuildContext context, {
  String title = 'Confirm Update',
  String message = 'Are you sure you want to save these changes?',
}) async {
  final theme = context.theme;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogCtx) {
      return AlertDialog(
        backgroundColor: theme.colors.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: theme.colors.primary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(FLucideIcons.save, color: theme.colors.primary, size: 18),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Text(
          message,
          style: const TextStyle(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: theme.colors.primary,
              foregroundColor: theme.colors.primaryForeground,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('Confirm', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      );
    },
  );
  return confirmed ?? false;
}

/// Prompts the user for their 6-digit security PIN before performing a delete action.
Future<bool> showPinDeleteConfirmationDialog(
  BuildContext context, {
  required String title,
  required String message,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogCtx) => _PinDeleteConfirmDialog(
      title: title,
      message: message,
    ),
  );
  return result ?? false;
}

class _PinDeleteConfirmDialog extends StatefulWidget {
  const _PinDeleteConfirmDialog({
    required this.title,
    required this.message,
  });

  final String title;
  final String message;

  @override
  State<_PinDeleteConfirmDialog> createState() => _PinDeleteConfirmDialogState();
}

class _PinDeleteConfirmDialogState extends State<_PinDeleteConfirmDialog> {
  final _pinController = TextEditingController();
  bool _obscurePin = true;
  bool _isVerifying = false;
  String? _errorText;

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _verifyAndConfirm() async {
    if (_isVerifying) return;
    final pin = _pinController.text.trim();
    if (pin.length != 6 || !RegExp(r'^\d{6}$').hasMatch(pin)) {
      setState(() => _errorText = 'Please enter your 6-digit security PIN');
      return;
    }

    setState(() {
      _isVerifying = true;
      _errorText = null;
    });

    final ok = await AuthService.instance.verifySecurityPin(pin);
    if (!mounted) return;

    if (ok) {
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop(true);
    } else {
      HapticFeedback.heavyImpact();
      setState(() {
        _isVerifying = false;
        _errorText = 'Incorrect 6-digit security PIN';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;

    return Dialog(
      backgroundColor: theme.colors.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: theme.colors.destructive.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(FLucideIcons.shieldAlert, size: 18, color: theme.colors.destructive),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.title,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                widget.message,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: theme.colors.mutedForeground,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Enter 6-Digit PIN',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: theme.colors.foreground,
                    ),
                  ),
                  GestureDetector(
                    onTap: () => setState(() => _obscurePin = !_obscurePin),
                    child: Row(
                      children: [
                        Icon(
                          _obscurePin ? FLucideIcons.eyeOff : FLucideIcons.eye,
                          size: 14,
                          color: theme.colors.mutedForeground,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _obscurePin ? 'Show' : 'Hide',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: theme.colors.mutedForeground,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              PinInputBoxes(
                controller: _pinController,
                obscureText: _obscurePin,
                onCompleted: (_) => _verifyAndConfirm(),
              ),
              if (_errorText != null) ...[
                const SizedBox(height: 10),
                Text(
                  _errorText!,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: theme.colors.destructive,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.colors.foreground,
                        side: BorderSide(color: theme.colors.border),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      onPressed: _isVerifying ? null : () => Navigator.of(context).pop(false),
                      child: const Text('Cancel', style: TextStyle(fontWeight: FontWeight.w600)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: theme.colors.destructive,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      onPressed: _isVerifying ? null : _verifyAndConfirm,
                      child: _isVerifying
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text('Verify & Delete', style: TextStyle(fontWeight: FontWeight.w700)),
                            ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// BALANCED EXPENSES VIEW
// =============================================================================
String _formatExpenseDate(DateTime d) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day.toString().padLeft(2, '0')} ${months[(d.month - 1) % 12]} ${d.year}';
}

class ExpensesView extends StatefulWidget {
  const ExpensesView({super.key, this.onOpenQuickNav});

  final VoidCallback? onOpenQuickNav;

  @override
  State<ExpensesView> createState() => _ExpensesViewState();
}

class _ExpensesViewState extends State<ExpensesView> {
  String _selectedFilter = 'All'; // 'All', 'Income', 'Expense', 'Borrowed'
  bool _isBalanceObscured = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      OfflineStore.instance.syncExpensesWithLiveDb(silent: true);
    });
  }

  void _openAddTransactionScreen() {
    HapticFeedback.lightImpact();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const AddTransactionScreen(),
      ),
    );
  }

  void _showTransactionDetails(ExpenseItem initialItem) {
    HapticFeedback.lightImpact();
    final theme = context.theme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBorder = isDark ? const Color(0xFF2E323B) : const Color(0xFFE2E8F0);
    String selectedSettlePayUsing = initialItem.payUsing.isNotEmpty && initialItem.payUsing != 'Slice'
        ? initialItem.payUsing
        : 'UPI';
    bool isSettling = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: theme.colors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (bottomCtx) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final item = OfflineStore.instance.expenses.firstWhere(
              (e) => e.id == initialItem.id,
              orElse: () => initialItem,
            );
            return SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  16,
                  20,
                  MediaQuery.viewInsetsOf(bottomCtx).bottom + 20,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: theme.colors.mutedForeground.withValues(alpha: 0.3),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          _PaymentLogoBadge(item: item),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.title,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: theme.colors.foreground,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${item.type} \u2022 ${_formatExpenseDate(item.date)}',
                                  style: TextStyle(fontSize: 12, color: theme.colors.mutedForeground),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            item.isExpense
                                ? '-₹${item.amount.toStringAsFixed(2)}'
                                : item.isBorrowed
                                    ? '+₹${item.amount.toStringAsFixed(2)}'
                                    : '+₹${item.amount.toStringAsFixed(2)}',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: item.isExpense
                                  ? const Color(0xFFEF4444)
                                  : item.isBorrowed
                                      ? const Color(0xFFF59E0B)
                                      : const Color(0xFF10B981),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: theme.colors.secondary,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: cardBorder),
                        ),
                        child: Column(
                          children: [
                            _buildDetailRow('Status', item.status),
                            if (item.isBorrowed) ...[
                              const SizedBox(height: 6),
                              _buildDetailRow(
                                'Settlement',
                                item.isSettled ? 'Settled (Completed)' : 'Pending Settlement',
                                valueColor: item.isSettled
                                    ? const Color(0xFF10B981)
                                    : const Color(0xFFF59E0B),
                              ),
                            ],
                            const SizedBox(height: 6),
                            _buildDetailRow(
                              item.isBorrowed && item.isSettled ? 'Settled Using' : 'Payment Mode',
                              item.payUsing,
                            ),
                            if (item.category.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              _buildDetailRow('Category', item.category),
                            ],
                            if (item.lenderName != null && item.lenderName!.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              _buildDetailRow('Lender', item.lenderName!),
                            ],
                            if (item.notes != null && item.notes!.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              _buildDetailRow('Notes', item.notes!),
                            ],
                          ],
                        ),
                      ),

                      // Settle Borrowed Option with Payment Selection
                      if (item.isBorrowed && !item.isSettled) ...[
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: theme.colors.secondary.withValues(alpha: isDark ? 0.6 : 0.8),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: cardBorder),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(FLucideIcons.handCoins, size: 16, color: theme.colors.primary),
                                  const SizedBox(width: 8),
                                  Text(
                                    'SETTLE USING',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.5,
                                      color: theme.colors.foreground,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Choose how this borrowed amount was repaid or settled:',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: theme.colors.mutedForeground,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 7,
                                runSpacing: 7,
                                children: const [
                                  'Cash',
                                  'UPI',
                                  'Google Pay',
                                  'PhonePe',
                                  'Paytm',
                                  'Amazon Pay',
                                  'MobiKwik',
                                  'PayPal',
                                  'IMPS',
                                  'Credit Card',
                                  'Debit Card',
                                  'Other',
                                ].map((option) {
                                  final isSelected = selectedSettlePayUsing == option;
                                  return GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      setSheetState(() => selectedSettlePayUsing = option);
                                    },
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 160),
                                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6.5),
                                      decoration: BoxDecoration(
                                        color: isSelected
                                            ? theme.colors.primary
                                            : theme.colors.card,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: isSelected ? theme.colors.primary : cardBorder,
                                        ),
                                      ),
                                      child: Text(
                                        option,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                                          color: isSelected
                                              ? theme.colors.primaryForeground
                                              : theme.colors.foreground,
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                              const SizedBox(height: 14),
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: theme.colors.primary,
                                    foregroundColor: theme.colors.primaryForeground,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    padding: const EdgeInsets.symmetric(vertical: 12),
                                    elevation: 0,
                                  ),
                                  icon: isSettling
                                      ? const SizedBox.shrink()
                                      : const Icon(FLucideIcons.checkCheck, size: 16),
                                  label: Text(
                                    isSettling
                                        ? 'Settling...'
                                        : 'Settle ${item.amount > 0 ? "₹${item.amount.toStringAsFixed(2)}" : ""} via $selectedSettlePayUsing',
                                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                  ),
                                  onPressed: isSettling
                                      ? null
                                      : () async {
                                          final confirmed = await showUpdateConfirmationDialog(
                                            bottomCtx,
                                            title: 'Confirm Settlement?',
                                            message: 'Mark "${item.title}" as settled using $selectedSettlePayUsing?',
                                          );
                                          if (!confirmed) return;
                                          setSheetState(() => isSettling = true);
                                          HapticFeedback.mediumImpact();
                                          await OfflineStore.instance.settleBorrowedExpense(
                                            id: item.id,
                                            settledUsing: selectedSettlePayUsing,
                                          );
                                          if (bottomCtx.mounted) {
                                            Navigator.of(bottomCtx).pop();
                                          }
                                          if (context.mounted) {
                                            showAppSnackBar(context, 'Borrowed amount settled using $selectedSettlePayUsing');
                                          }
                                        },
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],

                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFEF4444),
                                side: const BorderSide(color: Color(0xFFEF4444)),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                padding: const EdgeInsets.symmetric(vertical: 12),
                              ),
                              icon: const Icon(FLucideIcons.trash2, size: 15),
                              label: const Text('Delete', style: TextStyle(fontWeight: FontWeight.w600)),
                              onPressed: () async {
                                final confirmed = await showPinDeleteConfirmationDialog(
                                  bottomCtx,
                                  title: 'Delete Transaction',
                                  message: 'Enter your 6-digit security PIN to delete "${item.title}". This cannot be undone.',
                                );
                                if (!confirmed) return;
                                if (bottomCtx.mounted) {
                                  Navigator.of(bottomCtx).pop();
                                }
                                OfflineStore.instance.deleteExpense(item.id);
                                if (context.mounted) {
                                  showAppSnackBar(context, 'Transaction deleted');
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: theme.colors.secondary,
                                foregroundColor: theme.colors.foreground,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                padding: const EdgeInsets.symmetric(vertical: 12),
                              ),
                              onPressed: () => Navigator.of(bottomCtx).pop(),
                              child: const Text('Close', style: TextStyle(fontWeight: FontWeight.w700)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildDetailRow(String label, String value, {Color? valueColor}) {
    final theme = context.theme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 12, color: theme.colors.mutedForeground),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            softWrap: true,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: valueColor ?? theme.colors.foreground,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMetricTile({
    required String label,
    required String value,
    required IconData icon,
    required Color iconColor,
    required bool isDark,
    required Color accentColor,
  }) {
    final bgColor = isDark
        ? Color.alphaBlend(accentColor.withValues(alpha: 0.08), const Color(0xFF14171E))
        : Color.alphaBlend(accentColor.withValues(alpha: 0.06), Colors.white);
    final borderColor = isDark
        ? accentColor.withValues(alpha: 0.22)
        : accentColor.withValues(alpha: 0.28);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: borderColor, width: 1.0),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.15 : 0.02),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: isDark ? 0.2 : 0.14),
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Icon(icon, size: 10, color: iconColor),
                ),
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: accentColor,
              letterSpacing: -0.2,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final store = OfflineStore.instance;
    final cardBorder = isDark ? const Color(0xFF2E323B) : const Color(0xFFE2E8F0);

    final all = store.expenses;
    final filtered = all.where((e) {
      if (_selectedFilter == 'Income') return e.isIncome;
      if (_selectedFilter == 'Expense') return e.isExpense;
      if (_selectedFilter == 'Borrowed') return e.isBorrowed;
      return true;
    }).toList();

    // Stats
    final netBalance = (store.expenseStats?.netBalance ?? OfflineStore.formatRupees(store.netBalance))
        .replaceAll('₹', '')
        .trim();
    final totalIncome = (store.expenseStats?.totalIncome ?? OfflineStore.formatRupees(store.totalIncome))
        .replaceAll('₹', '')
        .trim();
    final totalExpense = (store.expenseStats?.totalExpense ?? OfflineStore.formatRupees(store.totalExpenses))
        .replaceAll('₹', '')
        .trim();
    final totalBorrowed = (store.expenseStats?.totalBorrowed ?? OfflineStore.formatRupees(store.totalBorrowed, showSign: false))
        .replaceAll('₹', '')
        .trim();

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          Column(
            children: [
              // 1. Classic Full-Width Sticky Header
              Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF0F1115) : Colors.white,
                  border: Border(
                    bottom: BorderSide(
                      color: cardBorder.withValues(alpha: isDark ? 0.8 : 0.6),
                      width: 1.0,
                    ),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.04),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                padding: EdgeInsets.fromLTRB(
                  16,
                  MediaQuery.paddingOf(context).top + 8,
                  16,
                  14,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // A. Top Bar: App Emblem + Title + Records Count + Eye Toggle
                    Row(
                      children: [
                        // App Logo Emblem
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: theme.colors.primary.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(
                              color: theme.colors.primary.withValues(alpha: 0.35),
                              width: 1.2,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.asset(
                              'assets/icons/app_icon.png',
                              width: 36,
                              height: 36,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) => Icon(
                                FLucideIcons.wallet,
                                size: 18,
                                color: theme.colors.primary,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),

                        // Title & Records Indicator
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Expense Manager',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: theme.colors.foreground,
                                  letterSpacing: -0.3,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Row(
                                children: [
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: theme.colors.primary,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    '${all.length} Records \u2022 Overview',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: theme.colors.mutedForeground,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),

                        // Privacy Eye Toggle Button
                        AnimatedPressable(
                          onTap: () {
                            HapticFeedback.lightImpact();
                            setState(() => _isBalanceObscured = !_isBalanceObscured);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF181B22) : const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: cardBorder),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _isBalanceObscured ? FLucideIcons.eyeOff : FLucideIcons.eye,
                                  size: 13,
                                  color: theme.colors.mutedForeground,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  _isBalanceObscured ? 'Show' : 'Hide',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: theme.colors.foreground,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // B. Hero Balance Card (Dark Primary-Color Gradient Card)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          stops: const [0.0, 0.52, 1.0],
                          colors: [
                            Color.alphaBlend(
                              theme.colors.primary.withValues(alpha: 0.72),
                              const Color(0xFF0E0B1A),
                            ),
                            Color.alphaBlend(
                              theme.colors.primary.withValues(alpha: 0.42),
                              const Color(0xFF100E1B),
                            ),
                            Color.alphaBlend(
                              theme.colors.primary.withValues(alpha: 0.16),
                              const Color(0xFF0B0C12),
                            ),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: theme.colors.primary.withValues(alpha: 0.42),
                          width: 1.0,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: theme.colors.primary.withValues(alpha: isDark ? 0.22 : 0.24),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'TOTAL NET BALANCE',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.8,
                                  color: Colors.white.withValues(alpha: 0.75),
                                ),
                              ),
                              // Cash Flow indicator
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7.5, vertical: 3),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.28),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: (store.netBalance >= 0
                                            ? const Color(0xFF34D399)
                                            : const Color(0xFFF87171))
                                        .withValues(alpha: 0.35),
                                    width: 0.8,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      store.netBalance >= 0 ? FLucideIcons.trendingUp : FLucideIcons.trendingDown,
                                      size: 10,
                                      color: store.netBalance >= 0 ? const Color(0xFF34D399) : const Color(0xFFF87171),
                                    ),
                                    const SizedBox(width: 3.5),
                                    Text(
                                      store.netBalance >= 0 ? 'Surplus' : 'Deficit',
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                        color: store.netBalance >= 0 ? const Color(0xFF34D399) : const Color(0xFFF87171),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _isBalanceObscured
                                ? '\u20B9 \u2022\u2022\u2022\u2022\u2022\u2022'
                                : '\u20B9 $netBalance',
                            style: const TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                              letterSpacing: -0.8,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // C. 3 Segmented Stat Tiles (Income | Expenses | Borrowed)
                    Row(
                      children: [
                        // 1. Income Tile
                        Expanded(
                          child: _buildMetricTile(
                            label: 'Income',
                            value: _isBalanceObscured ? '\u20B9 \u2022\u2022\u2022' : '\u20B9 $totalIncome',
                            icon: FLucideIcons.arrowDownLeft,
                            iconColor: const Color(0xFF10B981),
                            isDark: isDark,
                            accentColor: const Color(0xFF10B981),
                          ),
                        ),
                        const SizedBox(width: 8),

                        // 2. Expenses Tile
                        Expanded(
                          child: _buildMetricTile(
                            label: 'Expenses',
                            value: _isBalanceObscured ? '\u20B9 \u2022\u2022\u2022' : '\u20B9 $totalExpense',
                            icon: FLucideIcons.arrowUpRight,
                            iconColor: const Color(0xFFEF4444),
                            isDark: isDark,
                            accentColor: const Color(0xFFEF4444),
                          ),
                        ),
                        const SizedBox(width: 8),

                        // 3. Borrowed Tile
                        Expanded(
                          child: _buildMetricTile(
                            label: 'Borrowed',
                            value: _isBalanceObscured ? '\u20B9 \u2022\u2022\u2022' : '\u20B9 $totalBorrowed',
                            icon: FLucideIcons.arrowLeftRight,
                            iconColor: const Color(0xFFF59E0B),
                            isDark: isDark,
                            accentColor: const Color(0xFFF59E0B),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

                // 2. Modernized Floating Filter Strip (Zero lining / borders)
                Container(
                  width: double.infinity,
                  color: isDark ? const Color(0xFF0F1115) : Colors.white,
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    child: Row(
                      children: [
                        (key: 'All', label: 'All', icon: FLucideIcons.layoutGrid, count: all.length),
                        (key: 'Income', label: 'Income', icon: FLucideIcons.arrowDownLeft, count: all.where((e) => e.isIncome).length),
                        (key: 'Expense', label: 'Expense', icon: FLucideIcons.arrowUpRight, count: all.where((e) => e.isExpense).length),
                        (key: 'Borrowed', label: 'Borrowed', icon: FLucideIcons.arrowLeftRight, count: all.where((e) => e.isBorrowed).length),
                      ].map((item) {
                        final isSelected = _selectedFilter == item.key;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: AnimatedPressable(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _selectedFilter = item.key);
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              curve: Curves.easeOutCubic,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7.5),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? theme.colors.primary
                                    : (isDark ? const Color(0xFF181B22) : const Color(0xFFF1F5F9)),
                                borderRadius: BorderRadius.circular(22),
                                border: Border.all(
                                  color: isSelected
                                      ? theme.colors.primary
                                      : (isDark ? const Color(0xFF222733) : const Color(0xFFE2E8F0)),
                                  width: 0.8,
                                ),
                                boxShadow: isSelected
                                    ? [
                                        BoxShadow(
                                          color: theme.colors.primary.withValues(alpha: 0.28),
                                          blurRadius: 8,
                                          offset: const Offset(0, 2),
                                        ),
                                      ]
                                    : null,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    item.icon,
                                    size: 13,
                                    color: isSelected
                                        ? theme.colors.primaryForeground
                                        : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
                                  ),
                                  const SizedBox(width: 5.5),
                                  Text(
                                    item.label,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                                      color: isSelected
                                          ? theme.colors.primaryForeground
                                          : (isDark ? const Color(0xFFE2E8F0) : const Color(0xFF334155)),
                                      letterSpacing: -0.1,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1.5),
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? theme.colors.primaryForeground.withValues(alpha: 0.20)
                                          : (isDark ? const Color(0xFF232834) : const Color(0xFFE2E8F0)),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      '${item.count}',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: isSelected
                                            ? theme.colors.primaryForeground
                                            : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),

                // 3. Transactions List (ONLY THIS SECTION SCROLLS)
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: () => store.syncExpensesWithLiveDb(),
                    color: theme.colors.primary,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: EdgeInsets.zero,
                      children: [
                        if (filtered.isEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 48),
                    child: Center(
                      child: Column(
                        children: [
                          Icon(FLucideIcons.receipt, size: 40, color: theme.colors.mutedForeground),
                          const SizedBox(height: 12),
                          Text(
                            'No transactions found',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: theme.colors.mutedForeground,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ] else ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'RECENT TRANSACTIONS',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                            color: theme.colors.mutedForeground,
                          ),
                        ),
                        Text(
                          '${filtered.length} of ${all.length}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: theme.colors.mutedForeground,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Column(
                      children: [
                        for (final item in filtered) ...[
                          _ExpenseCard(
                            item: item,
                            onTap: () => _showTransactionDetails(item),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],

                // 4. Bottom count
                const SizedBox(height: 14),
                Center(
                  child: Text(
                    'Showing ${filtered.length} of ${all.length} transactions',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: theme.colors.mutedForeground,
                    ),
                  ),
                ),
                const SizedBox(height: 90),
              ],
            ),
          ),
        ),
      ],
    ),

    // 5. Floating Action Button (+) with exact standardized position across all screens
    Positioned(
            bottom: 16,
            right: 16,
            child: AnimatedPressable(
              onTap: _openAddTransactionScreen,
              child: Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: theme.colors.primary,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: theme.colors.primary.withValues(alpha: 0.38),
                      blurRadius: 14,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Center(
                  child: Icon(FLucideIcons.plus, size: 26, color: theme.colors.primaryForeground),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Category Icon Resolver
IconData _getCategoryIcon(String category) {
  switch (category.trim().toLowerCase()) {
    case 'salary':
      return FLucideIcons.banknote;
    case 'food':
      return FLucideIcons.utensils;
    case 'transport':
      return FLucideIcons.car;
    case 'shopping':
      return FLucideIcons.shoppingBag;
    case 'entertainment':
      return FLucideIcons.clapperboard;
    case 'health':
      return FLucideIcons.heartPulse;
    case 'education':
      return FLucideIcons.graduationCap;
    case 'bills':
      return FLucideIcons.receiptText;
    case 'groceries':
      return FLucideIcons.shoppingCart;
    case 'travel':
      return FLucideIcons.plane;
    default:
      return FLucideIcons.tag;
  }
}

/// Redesigned Modern Fintech Transaction Card
class _ExpenseCard extends StatelessWidget {
  const _ExpenseCard({
    required this.item,
    required this.onTap,
  });

  final ExpenseItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBorder = isDark ? const Color(0xFF262A33) : const Color(0xFFE2E8F0);
    final cardBg = isDark ? const Color(0xFF14161B) : Colors.white;

    // Transaction direction indicator
    final Color directionColor;
    final IconData directionIcon;
    final Color amountColor;
    final String amountSign;

    if (item.isExpense) {
      directionColor = const Color(0xFFEF4444);
      directionIcon = FLucideIcons.arrowUpRight;
      amountColor = const Color(0xFFEF4444);
      amountSign = '-';
    } else if (item.isBorrowed) {
      directionColor = const Color(0xFFF59E0B);
      directionIcon = FLucideIcons.arrowLeftRight;
      amountColor = item.isSettled ? const Color(0xFF10B981) : const Color(0xFFD97706);
      amountSign = '';
    } else {
      directionColor = const Color(0xFF10B981);
      directionIcon = FLucideIcons.arrowDownLeft;
      amountColor = const Color(0xFF10B981);
      amountSign = '+';
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4.5),
      child: AnimatedPressable(
        onTap: () {
          HapticFeedback.lightImpact();
          onTap();
        },
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: cardBorder, width: 1.0),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.035),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              // 1. Payment Logo with Stacked Direction Badge
              Stack(
                clipBehavior: Clip.none,
                children: [
                  _PaymentLogoBadge(item: item),
                  Positioned(
                    bottom: -2,
                    right: -2,
                    child: Container(
                      width: 17,
                      height: 17,
                      decoration: BoxDecoration(
                        color: directionColor,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: cardBg,
                          width: 2.0,
                        ),
                      ),
                      child: Center(
                        child: Icon(
                          directionIcon,
                          size: 9.5,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 12),

              // 2. Middle Information (Title, Category Chip, Status Badge, Date)
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: theme.colors.foreground,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        // Category Chip
                        if (item.category.isNotEmpty && item.category != 'Other') ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: theme.colors.secondary.withValues(alpha: isDark ? 0.8 : 0.9),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _getCategoryIcon(item.category),
                                  size: 10,
                                  color: theme.colors.mutedForeground,
                                ),
                                const SizedBox(width: 3.5),
                                Text(
                                  item.category,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: theme.colors.mutedForeground,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 5),
                        ],

                        // Borrowed Status Chip (Settled vs Pending)
                        if (item.isBorrowed) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: item.isSettled
                                  ? const Color(0xFF10B981).withValues(alpha: 0.14)
                                  : const Color(0xFFF59E0B).withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: item.isSettled
                                    ? const Color(0xFF10B981).withValues(alpha: 0.3)
                                    : const Color(0xFFF59E0B).withValues(alpha: 0.3),
                                width: 0.8,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  item.isSettled ? FLucideIcons.checkCheck : FLucideIcons.clock,
                                  size: 9.5,
                                  color: item.isSettled ? const Color(0xFF10B981) : const Color(0xFFD97706),
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  item.isSettled ? 'Settled' : 'Pending',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: item.isSettled ? const Color(0xFF10B981) : const Color(0xFFD97706),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 5),
                        ],

                        // Date
                        Flexible(
                          child: Text(
                            _formatExpenseDate(item.date),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),

              // 3. Right Side: Amount & Payment Mode
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$amountSign\u20B9${item.amount.toStringAsFixed(2)}',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: amountColor,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 2.5),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        item.isBorrowed && item.isSettled ? 'via ${item.payUsing}' : item.payUsing,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                          color: theme.colors.mutedForeground,
                        ),
                      ),
                      const SizedBox(width: 2.5),
                      Icon(
                        FLucideIcons.chevronRight,
                        size: 11,
                        color: theme.colors.mutedForeground.withValues(alpha: 0.45),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Logo Badge Widget supporting UPI, Google Pay, PhonePe, Paytm, Amazon Pay, MobiKwik, PayPal, IMPS, Slice, Cash, Cards, etc.
class _PaymentLogoBadge extends StatelessWidget {
  const _PaymentLogoBadge({required this.item});

  final ExpenseItem item;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final payUsingLower = item.payUsing.toLowerCase().replaceAll(' ', '');
    final lenderLower = (item.lenderName ?? '').toLowerCase();
    final titleLower = item.title.toLowerCase();

    // 1. Google Pay
    if (payUsingLower.contains('googlepay') || payUsingLower.contains('gpay') || titleLower.contains('gpay')) {
      return Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Center(
          child: RichText(
            text: const TextSpan(
              children: [
                TextSpan(text: 'G', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: Color(0xFF4285F4))),
                TextSpan(text: 'P', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 11, color: Color(0xFFEA4335))),
                TextSpan(text: 'a', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 11, color: Color(0xFFFBBC05))),
                TextSpan(text: 'y', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 11, color: Color(0xFF34A853))),
              ],
            ),
          ),
        ),
      );
    }

    // 2. PhonePe
    if (payUsingLower.contains('phonepe') || payUsingLower.contains('phonepay') || titleLower.contains('phonepe')) {
      return Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: const Color(0xFF5F259F),
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Center(
          child: Text(
            'पे',
            style: TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 19,
              color: Colors.white,
            ),
          ),
        ),
      );
    }

    // 3. Paytm
    if (payUsingLower.contains('paytm') || titleLower.contains('paytm')) {
      return Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Center(
          child: RichText(
            text: const TextSpan(
              children: [
                TextSpan(text: 'Pay', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 10.5, color: Color(0xFF002E6E))),
                TextSpan(text: 'tm', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 10.5, color: Color(0xFF00B9F5))),
              ],
            ),
          ),
        ),
      );
    }

    // 4. Amazon Pay
    if (payUsingLower.contains('amazon') || titleLower.contains('amazon')) {
      return Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: const Color(0xFF232F3E),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: const [
              Text(
                'amazon',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 8.5, color: Colors.white, letterSpacing: -0.2),
              ),
              Text(
                'pay',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 9.5, color: Color(0xFFFF9900), letterSpacing: -0.2),
              ),
            ],
          ),
        ),
      );
    }

    // 5. MobiKwik
    if (payUsingLower.contains('mobikwik') || titleLower.contains('mobikwik')) {
      return Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Center(
          child: RichText(
            text: const TextSpan(
              children: [
                TextSpan(text: 'Mobi', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 8.5, color: Color(0xFF008CE4))),
                TextSpan(text: 'Kwik', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 8.5, color: Color(0xFFE21E79))),
              ],
            ),
          ),
        ),
      );
    }

    // 6. PayPal
    if (payUsingLower.contains('paypal') || titleLower.contains('paypal')) {
      return Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Center(
          child: RichText(
            text: const TextSpan(
              children: [
                TextSpan(text: 'Pay', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 10, color: Color(0xFF003087))),
                TextSpan(text: 'Pal', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 10, color: Color(0xFF0079C1))),
              ],
            ),
          ),
        ),
      );
    }

    // 7. Slice
    if (lenderLower.contains('slice') || payUsingLower.contains('slice') || titleLower.contains('slice')) {
      return Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(
                    color: Color(0xFF4F46E5),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 2.5),
                const Text(
                  'slice',
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 11,
                    color: Color(0xFF1E1B4B),
                    letterSpacing: -0.3,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // 8. IMPS
    if (payUsingLower.contains('imps') || titleLower.contains('imps')) {
      return Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: const Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'IMPS',
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 9.5,
                    color: Color(0xFF1F2937),
                    letterSpacing: -0.2,
                  ),
                ),
                SizedBox(width: 1),
                Icon(FLucideIcons.chevronsRight, size: 9, color: Color(0xFFDC2626)),
              ],
            ),
          ),
        ),
      );
    }

    // 9. UPI
    if (payUsingLower.contains('upi') || titleLower.contains('upi') || titleLower.contains('repayment')) {
      return Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RichText(
                text: const TextSpan(
                  children: [
                    TextSpan(
                      text: 'UPI',
                      style: TextStyle(
                        fontStyle: FontStyle.italic,
                        fontWeight: FontWeight.w900,
                        fontSize: 12,
                        color: Color(0xFF0F766E),
                      ),
                    ),
                    TextSpan(
                      text: ' ▶',
                      style: TextStyle(fontSize: 8, color: Color(0xFFEA580C)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 1),
              Container(
                height: 1.5,
                width: 22,
                color: const Color(0xFF0F766E).withValues(alpha: 0.4),
              ),
            ],
          ),
        ),
      );
    }

    // 10. Cash
    if (payUsingLower.contains('cash')) {
      return Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: const Color(0xFF10B981).withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Center(
          child: Icon(FLucideIcons.banknote, size: 20, color: Color(0xFF10B981)),
        ),
      );
    }

    // 11. Credit Card
    if (payUsingLower.contains('creditcard') || payUsingLower.contains('credit')) {
      return Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Center(
          child: Icon(FLucideIcons.creditCard, size: 19, color: Color(0xFFD97706)),
        ),
      );
    }

    // 12. Debit Card
    if (payUsingLower.contains('debitcard') || payUsingLower.contains('debit') || payUsingLower.contains('card')) {
      return Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: const Color(0xFF3B82F6).withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Center(
          child: Icon(FLucideIcons.creditCard, size: 19, color: Color(0xFF2563EB)),
        ),
      );
    }

    // 13. Default Category Icon Badge following App Theme
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: theme.colors.primary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Center(
        child: Icon(
          item.isIncome
              ? FLucideIcons.wallet
              : item.isBorrowed
                  ? FLucideIcons.arrowLeftRight
                  : FLucideIcons.receipt,
          size: 19,
          color: theme.colors.primary,
        ),
      ),
    );
  }
}


// =============================================================================
// MY NOTES VIEW (Text Notes, Grouped Todo Checklists, Audio Memos)
// =============================================================================

class TodosView extends StatelessWidget {
  const TodosView({super.key});

  @override
  Widget build(BuildContext context) => const NotesView();
}

class NotesView extends StatefulWidget {
  const NotesView({super.key});

  @override
  State<NotesView> createState() => _NotesViewState();
}

String _formatTodayDate() {
  final now = DateTime.now();
  return '${now.month.toString().padLeft(2, '0')}/${now.day.toString().padLeft(2, '0')}/${now.year}';
}

String _formatTodayDay() {
  const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  final weekday = DateTime.now().weekday;
  return days[(weekday - 1) % 7];
}

class _NotesViewState extends State<NotesView> with SingleTickerProviderStateMixin {
  String _selectedFilter = 'All';
  late final AnimationController _dialController;
  late final Animation<double> _dialAnimation;
  bool _isDialOpen = false;

  @override
  void initState() {
    super.initState();
    _dialController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
    _dialAnimation = CurvedAnimation(
      parent: _dialController,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
  }

  @override
  void dispose() {
    _dialController.dispose();
    super.dispose();
  }

  void _toggleSpeedDial() {
    HapticFeedback.lightImpact();
    setState(() {
      _isDialOpen = !_isDialOpen;
      if (_isDialOpen) {
        _dialController.forward();
      } else {
        _dialController.reverse();
      }
    });
  }

  void _closeSpeedDial() {
    if (_isDialOpen) {
      setState(() {
        _isDialOpen = false;
        _dialController.reverse();
      });
    }
  }

  Widget _buildSpeedDialItem({
    required BuildContext context,
    required IconData icon,
    required Color iconColor,
    required String label,
    required VoidCallback onTap,
  }) {
    final theme = context.theme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBorder = isDark ? const Color(0xFF2E323B) : const Color(0xFFE2E8F0);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.lightImpact();
        _closeSpeedDial();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
        decoration: BoxDecoration(
          color: theme.colors.card,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: cardBorder, width: 1.0),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: iconColor, size: 17),
            ),
            const SizedBox(width: 10),
            Text(
              label,
              style: TextStyle(
                color: theme.colors.foreground,
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.1,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openTextNoteScreen(BuildContext context, {TodoItem? existingNote, String? initialCategory}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TextNoteScreen(existingNote: existingNote, initialCategory: initialCategory),
      ),
    );
  }

  void _openTodoChecklistScreen(BuildContext context, {TodoItem? existingNote}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TodoChecklistScreen(existingNote: existingNote),
      ),
    );
  }

  void _showTextNoteDrawer(BuildContext context, {TodoItem? existingNote}) {
    _openTextNoteScreen(context, existingNote: existingNote);
  }

  // ==========================================
  // 2. TODO CHECKLIST DRAWER (MATCHING USER REFERENCE DESIGN)
  // ==========================================
  void _showTodoChecklistDrawer(BuildContext context, {TodoItem? existingNote}) {
    _openTodoChecklistScreen(context, existingNote: existingNote);
  }
  // ==========================================
  // 3. AUDIO NOTE DRAWER
  // ==========================================
  void _showAudioNoteDrawer(BuildContext context, {TodoItem? existingNote}) {
    final parentContext = context;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => _AudioNoteSheet(
        parentContext: parentContext,
        existingNote: existingNote,
      ),
    );
  }


  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBorder = isDark ? const Color(0xFF2E323B) : const Color(0xFFE2E8F0);
    final store = OfflineStore.instance;

    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final allNotes = store.todos;
        final filteredNotes = allNotes.where((note) {
          if (_selectedFilter == 'All') return true;
          if (_selectedFilter == 'Checklists') return note.type == 'todo' || note.type == 'list';
          if (_selectedFilter == 'Text') return note.type == 'text';
          if (_selectedFilter == 'Audio') return note.type == 'audio';
          return true;
        }).toList();

        return Stack(
          children: [
            ListView(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 84),
              children: [
                // 1. Themed Filter Pills Strip (with inline Add Note action)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _NoteFilterPill(
                        label: 'All (${allNotes.length})',
                        icon: FLucideIcons.layoutGrid,
                        isSelected: _selectedFilter == 'All',
                        onTap: () => setState(() => _selectedFilter = 'All'),
                      ),
                      const SizedBox(width: 8),
                      _NoteFilterPill(
                        label: 'Checklists (${allNotes.where((n) => n.type == 'todo' || n.type == 'list').length})',
                        icon: FLucideIcons.checkSquare,
                        isSelected: _selectedFilter == 'Checklists',
                        onTap: () => setState(() => _selectedFilter = 'Checklists'),
                      ),
                      const SizedBox(width: 8),
                      _NoteFilterPill(
                        label: 'Text (${allNotes.where((n) => n.type == 'text').length})',
                        icon: FLucideIcons.fileText,
                        isSelected: _selectedFilter == 'Text',
                        onTap: () => setState(() => _selectedFilter = 'Text'),
                      ),
                      const SizedBox(width: 8),
                      _NoteFilterPill(
                        label: 'Audio (${allNotes.where((n) => n.type == 'audio').length})',
                        icon: FLucideIcons.mic,
                        isSelected: _selectedFilter == 'Audio',
                        onTap: () => setState(() => _selectedFilter = 'Audio'),
                      ),
                      const SizedBox(width: 8),
                      // Add Note Action Button in strip (matching Vault's strip action)
                      AnimatedPressable(
                        onTap: () {
                          HapticFeedback.lightImpact();
                          _toggleSpeedDial();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                          decoration: BoxDecoration(
                            color: theme.colors.secondary.withValues(alpha: 0.6),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: theme.colors.border,
                              width: 1.0,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(FLucideIcons.plus, size: 13, color: theme.colors.primary),
                              const SizedBox(width: 5),
                              Text(
                                'Add Note',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: theme.colors.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // 2. Notes List
                if (filteredNotes.isEmpty) ...[
                  FCard(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(color: theme.colors.secondary, shape: BoxShape.circle),
                            child: Icon(FLucideIcons.notebookPen, size: 28, color: theme.colors.mutedForeground),
                          ),
                          const SizedBox(height: 10),
                          Text('No notes in $_selectedFilter', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 4),
                          Text('Tap "+ Add Note" to create text, checklists, or audio notes.', style: TextStyle(fontSize: 12, color: theme.colors.mutedForeground)),
                        ],
                      ),
                    ),
                  ),
                ] else ...[
                  for (var i = 0; i < filteredNotes.length; i++) ...[
                    TweenAnimationBuilder<double>(
                      key: ValueKey(filteredNotes[i].id),
                      tween: Tween<double>(begin: 0.0, end: 1.0),
                      duration: Duration(milliseconds: 220 + (i * 35).clamp(0, 300)),
                      curve: Curves.easeOutCubic,
                      builder: (context, val, child) => Opacity(
                        opacity: val,
                        child: Transform.translate(offset: Offset(0, 14 * (1.0 - val)), child: child),
                      ),
                      child: _buildNoteCard(filteredNotes[i]),
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
              ],
            ),

            // 2. Transparent backdrop when speed dial is open (tapping outside dismisses)
            if (_isDialOpen)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _closeSpeedDial,
                  child: const ColoredBox(
                    color: Colors.transparent,
                  ),
                ),
              ),

            // 3. Floating Speed Dial Options (Only Text, Todo, Audio following app theme)
            if (_isDialOpen)
              Positioned(
                bottom: 82,
                right: 16,
                child: AnimatedBuilder(
                  animation: _dialAnimation,
                  builder: (context, child) {
                    return Opacity(
                      opacity: _dialAnimation.value.clamp(0.0, 1.0),
                      child: Transform.translate(
                        offset: Offset(0, 18 * (1.0 - _dialAnimation.value)),
                        child: child,
                      ),
                    );
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildSpeedDialItem(
                        context: context,
                        icon: FLucideIcons.mic,
                        iconColor: Colors.deepOrangeAccent,
                        label: 'Audio',
                        onTap: () => _showAudioNoteDrawer(context),
                      ),
                      const SizedBox(height: 10),
                      _buildSpeedDialItem(
                        context: context,
                        icon: FLucideIcons.checkSquare,
                        iconColor: const Color(0xFF10B981),
                        label: 'Todo',
                        onTap: () => _openTodoChecklistScreen(context),
                      ),
                      const SizedBox(height: 10),
                      _buildSpeedDialItem(
                        context: context,
                        icon: FLucideIcons.fileText,
                        iconColor: const Color(0xFF3B82F6),
                        label: 'Text',
                        onTap: () => _openTextNoteScreen(context),
                      ),
                    ],
                  ),
                ),
              ),

            // 4. Floating Action Button following app theme
            Positioned(
              bottom: 16,
              right: 16,
              child: AnimatedPressable(
                onTap: _toggleSpeedDial,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color: _isDialOpen ? theme.colors.secondary : theme.colors.primary,
                    borderRadius: BorderRadius.circular(_isDialOpen ? 18 : 27),
                    border: _isDialOpen ? Border.all(color: cardBorder, width: 1.2) : null,
                    boxShadow: [
                      BoxShadow(
                        color: _isDialOpen
                            ? Colors.black.withValues(alpha: 0.18)
                            : theme.colors.primary.withValues(alpha: 0.38),
                        blurRadius: 14,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child: Center(
                    child: AnimatedRotation(
                      turns: _isDialOpen ? 0.25 : 0.0,
                      duration: const Duration(milliseconds: 220),
                      child: Icon(
                        _isDialOpen ? FLucideIcons.x : FLucideIcons.plus,
                        size: _isDialOpen ? 24 : 26,
                        color: _isDialOpen ? theme.colors.foreground : theme.colors.primaryForeground,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildNoteCard(TodoItem note) {
    if (note.type == 'text') {
      return _TextNoteCard(
        note: note,
        onEdit: () => _showTextNoteDrawer(context, existingNote: note),
        onDelete: () => _confirmDeleteNote(context, note),
      );
    } else if (note.type == 'audio') {
      return _AudioNoteCard(
        note: note,
        onEdit: () => _showAudioNoteDrawer(context, existingNote: note),
        onDelete: () => _confirmDeleteNote(context, note),
      );
    } else {
      // 'todo' or 'list' checklist
      return _TodoChecklistCard(
        note: note,
        onOpen: () => _showTodoChecklistDrawer(context, existingNote: note),
        onDelete: () => _confirmDeleteNote(context, note),
        onToggleTask: (secId, taskId) {
          OfflineStore.instance.toggleNoteTask(noteId: note.id, sectionId: secId, taskId: taskId);
        },
      );
    }
  }

  Future<void> _confirmDeleteNote(BuildContext context, TodoItem note) async {
    final confirmed = await showPinDeleteConfirmationDialog(
      context,
      title: 'Delete Note',
      message: 'Enter your 6-digit security PIN to delete "${note.title}".',
    );
    if (!confirmed) return;
    OfflineStore.instance.deleteNote(note.id);
    if (context.mounted) {
      showAppSnackBar(context, 'Note "${note.title}" deleted');
    }
  }
}

// ==========================================
// CARD WIDGETS
// ==========================================

/// Checklist Card matching reference image with section headers and tasks
class _TodoChecklistCard extends StatelessWidget {
  const _TodoChecklistCard({
    required this.note,
    required this.onOpen,
    required this.onDelete,
    required this.onToggleTask,
  });

  final TodoItem note;
  final VoidCallback onOpen;
  final VoidCallback onDelete;
  final void Function(String sectionId, String taskId) onToggleTask;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBorder = isDark ? const Color(0xFF2E323B) : const Color(0xFFE2E8F0);
    final fieldBg = isDark ? const Color(0xFF14161B) : const Color(0xFFF8FAFC);

    final totalTasks = note.totalTasksCount;
    final completedTasks = note.completedTasksCount;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.lightImpact();
        onOpen();
      },
      child: FCard(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
            // Top Row: Title, Date & Day, Actions
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(FLucideIcons.checkSquare, size: 18, color: Color(0xFF10B981)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        note.title,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          color: theme.colors.foreground,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${note.date ?? 'Today'} \u2022 ${note.day ?? 'Notes'}',
                        style: TextStyle(fontSize: 11, color: theme.colors.mutedForeground),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: (completedTasks == totalTasks && totalTasks > 0)
                        ? const Color(0xFF10B981).withValues(alpha: 0.15)
                        : theme.colors.secondary,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    totalTasks > 0 ? '$completedTasks/$totalTasks Done' : 'Checklist',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: (completedTasks == totalTasks && totalTasks > 0)
                          ? const Color(0xFF10B981)
                          : theme.colors.foreground,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  padding: EdgeInsets.zero,
                  icon: Icon(FLucideIcons.trash2, size: 15, color: theme.colors.destructive),
                  onPressed: onDelete,
                ),
              ],
            ),

            // Progress bar
            if (totalTasks > 0) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: note.progressPercentage,
                  backgroundColor: theme.colors.secondary,
                  valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF10B981)),
                  minHeight: 4,
                ),
              ),
            ],
            const SizedBox(height: 10),

            // Section Previews (Matching user's reference)
            if (note.sections.isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: fieldBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final sec in note.sections.take(2)) ...[
                      Row(
                        children: [
                          Text('\u2022 ', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: theme.colors.foreground)),
                          Expanded(
                            child: Text(
                              sec.title,
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: theme.colors.foreground),
                            ),
                          ),
                        ],
                      ),
                      for (final task in sec.tasks.take(3)) ...[
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onToggleTask(sec.id, task.id),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2.5),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: Checkbox(
                                    value: task.completed,
                                    activeColor: const Color(0xFF10B981),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
                                    onChanged: (_) => onToggleTask(sec.id, task.id),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    task.text,
                                    style: TextStyle(
                                      fontSize: 12,
                                      decoration: task.completed ? TextDecoration.lineThrough : null,
                                      color: task.completed ? theme.colors.mutedForeground : theme.colors.foreground,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (task.time != null && task.time!.isNotEmpty) ...[
                                  const SizedBox(width: 4),
                                  Text(
                                    task.time!,
                                    style: const TextStyle(fontSize: 10.5, color: Colors.grey),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 4),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),

            // Open Checklist button
            Align(
              alignment: Alignment.centerRight,
              child: AnimatedPressable(
                onTap: onOpen,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
                  decoration: BoxDecoration(
                    color: theme.colors.secondary,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: cardBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(FLucideIcons.penLine, size: 11, color: theme.colors.primary),
                      const SizedBox(width: 4),
                      Text(
                        'Open Checklist',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: theme.colors.foreground),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
}

/// Text Note Card with paragraph preview
class _TextNoteCard extends StatelessWidget {
  const _TextNoteCard({
    required this.note,
    required this.onEdit,
    required this.onDelete,
  });

  final TodoItem note;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.lightImpact();
        onEdit();
      },
      child: FCard(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: Colors.blueAccent.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(FLucideIcons.fileText, size: 18, color: Colors.blueAccent),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        note.title,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          color: theme.colors.foreground,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${note.date ?? 'Today'} \u2022 ${note.day ?? 'Notes'}',
                        style: TextStyle(fontSize: 11, color: theme.colors.mutedForeground),
                      ),
                    ],
                  ),
                ),
                FBadge(
                  variant: FBadgeVariant.secondary,
                  child: Text(note.tag),
                ),
                const SizedBox(width: 4),
                IconButton(
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  padding: EdgeInsets.zero,
                  icon: Icon(FLucideIcons.trash2, size: 15, color: theme.colors.destructive),
                  onPressed: onDelete,
                ),
              ],
            ),
            if (note.body.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                note.body,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: theme.colors.foreground.withValues(alpha: 0.85),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
}

/// Shared audio waveform strip used in both audio note cards and the audio drawer.
class _WaveformBars extends StatelessWidget {
  const _WaveformBars({
    required this.barCount,
    required this.progress,
    required this.activeColor,
    required this.inactiveColor,
    this.maxHeight = 22.0,
    this.liveLevels,
    this.onSeekPercent,
  });

  final int barCount;
  final double progress;
  final Color activeColor;
  final Color inactiveColor;
  final double maxHeight;
  final List<double>? liveLevels;
  final ValueChanged<double>? onSeekPercent;

  static const List<double> _pattern = [
    0.35, 0.62, 0.90, 0.45, 0.80, 1.00, 0.50, 0.72, 0.95, 0.38, 0.78, 0.88,
    0.45, 0.82, 0.98, 0.42, 0.72, 0.58, 0.85, 0.48, 0.76, 0.92, 0.52, 0.75,
  ];

  @override
  Widget build(BuildContext context) {
    final normalizedProgress = progress.clamp(0.0, 1.0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final bars = SizedBox(
          height: maxHeight,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: List.generate(barCount, (index) {
              final factor = (liveLevels != null && liveLevels!.isNotEmpty)
                  ? liveLevels![index % liveLevels!.length].clamp(0.15, 1.0)
                  : _pattern[index % _pattern.length];
              final isPassed = liveLevels != null
                  ? true
                  : (normalizedProgress > 0 && ((index + 1) / barCount) <= normalizedProgress);
              return AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: 3,
                height: (maxHeight * factor).clamp(4.0, maxHeight),
                decoration: BoxDecoration(
                  color: isPassed ? activeColor : inactiveColor,
                  borderRadius: BorderRadius.circular(1.5),
                ),
              );
            }),
          ),
        );

        if (onSeekPercent == null || constraints.maxWidth <= 0) {
          return bars;
        }
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (details) {
            final pct = (details.localPosition.dx / constraints.maxWidth).clamp(0.0, 1.0);
            onSeekPercent!(pct);
          },
          child: bars,
        );
      },
    );
  }
}

/// Modal bottom sheet for recording, previewing, and editing Voice Notes.
class _AudioNoteSheet extends StatefulWidget {
  const _AudioNoteSheet({
    required this.parentContext,
    this.existingNote,
  });

  final BuildContext parentContext;
  final TodoItem? existingNote;

  @override
  State<_AudioNoteSheet> createState() => _AudioNoteSheetState();
}

class _AudioNoteSheetState extends State<_AudioNoteSheet> {
  late final TextEditingController _titleController;
  late final TextEditingController _transcriptController;

  AudioRecorder? _recorder;
  AudioPlayer? _player;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;
  StreamSubscription<void>? _completeSub;
  StreamSubscription<PlayerState>? _stateSub;

  Timer? _recordTimer;
  final Stopwatch _recordStopwatch = Stopwatch();
  final List<double> _liveAmplitudes = List<double>.filled(18, 0.2, growable: true);

  String? _audioUri;
  String? _unpersistedFilePath;
  int _durationSecs = 0;
  int _recordingElapsedSecs = 0;
  Duration _playbackPosition = Duration.zero;
  Duration? _actualAudioDuration;

  bool _isRecording = false;
  bool _isPlaying = false;
  bool _isSubmitting = false;
  bool _isPluginUnavailable = false;
  bool _didSave = false;
  String? _localError;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.existingNote?.title ?? 'Voice Memo');
    _transcriptController = TextEditingController(text: widget.existingNote?.body ?? '');
    _audioUri = widget.existingNote?.audioUri;
    _durationSecs = widget.existingNote?.audioDuration ?? 0;
  }

  @override
  void dispose() {
    _recordTimer?.cancel();
    _recordStopwatch.stop();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _completeSub?.cancel();
    _stateSub?.cancel();

    if (_isRecording && _recorder != null) {
      unawaited(_recorder!.cancel().catchError((_) {}));
    }
    unawaited(_recorder?.dispose().catchError((_) {}) ?? Future<void>.value());
    unawaited(_player?.dispose().catchError((_) {}) ?? Future<void>.value());

    if (!_didSave && _unpersistedFilePath != null) {
      unawaited(AudioNoteHelper.deleteTemporaryLocalFile(_unpersistedFilePath));
    }

    _titleController.dispose();
    _transcriptController.dispose();
    super.dispose();
  }

  Future<void> _ensurePlayerInitialized() async {
    if (_player != null) return;
    final player = AudioPlayer();
    _player = player;

    _positionSub = player.onPositionChanged.listen((pos) {
      if (!mounted) return;
      setState(() => _playbackPosition = pos);
    });

    _durationSub = player.onDurationChanged.listen((dur) {
      if (!mounted || dur <= Duration.zero) return;
      setState(() {
        _actualAudioDuration = dur;
        if (dur.inSeconds > 0) {
          _durationSecs = dur.inSeconds;
        }
      });
    });

    _completeSub = player.onPlayerComplete.listen((_) {
      if (!mounted) return;
      setState(() {
        _isPlaying = false;
        _playbackPosition = Duration.zero;
      });
    });

    _stateSub = player.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      final playing = state == PlayerState.playing;
      if (playing != _isPlaying) {
        setState(() => _isPlaying = playing);
      }
    });
  }

  Future<void> _stopPlayback() async {
    if (_isPluginUnavailable) {
      if (mounted) {
        setState(() {
          _isPlaying = false;
          _playbackPosition = Duration.zero;
        });
      }
      return;
    }

    try {
      await _player?.stop();
    } catch (_) {}
    if (mounted) {
      setState(() {
        _isPlaying = false;
        _playbackPosition = Duration.zero;
      });
    }
  }

  Future<void> _toggleRecording() async {
    HapticFeedback.heavyImpact();
    if (_isRecording) {
      await _stopRecording();
      return;
    }

    await _stopPlayback();
    if (!mounted) return;
    setState(() => _localError = null);

    try {
      _recorder ??= AudioRecorder();
      final hasPermission = await _recorder!.hasPermission();
      if (!hasPermission) {
        if (!mounted) return;
        setState(() {
          _localError = 'Microphone permission is required to record audio notes.';
        });
        return;
      }

      final targetPath = await AudioNoteHelper.createRecordingFilePath();
      await _recorder!.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 64000,
          sampleRate: 44100,
        ),
        path: targetPath,
      );

      _recordStopwatch
        ..reset()
        ..start();
      _recordTimer?.cancel();
      _recordTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
        unawaited(_onRecordingTick());
      });

      if (!mounted) return;
      setState(() {
        _isPluginUnavailable = false;
        _isRecording = true;
        _recordingElapsedSecs = 0;
        _liveAmplitudes.fillRange(0, _liveAmplitudes.length, 0.25);
      });
    } on MissingPluginException {
      _recordStopwatch
        ..reset()
        ..start();
      if (!mounted) return;
      setState(() {
        _isPluginUnavailable = true;
        _isRecording = true;
        _recordingElapsedSecs = 0;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isRecording = false;
        _localError = 'Unable to start audio recording: $e';
      });
    }
  }

  Future<void> _onRecordingTick() async {
    if (!mounted || !_isRecording) return;
    final elapsed = _recordStopwatch.elapsed.inSeconds;
    double nextAmp = _liveAmplitudes.last;

    if (!_isPluginUnavailable && _recorder != null) {
      try {
        final amp = await _recorder!.getAmplitude();
        nextAmp = AudioNoteHelper.normalizeDbAmplitude(amp.current);
      } catch (_) {}
    }

    if (!mounted || !_isRecording) return;
    setState(() {
      _recordingElapsedSecs = elapsed;
      _liveAmplitudes.removeAt(0);
      _liveAmplitudes.add(nextAmp);
    });
  }

  Future<void> _stopRecording() async {
    _recordTimer?.cancel();
    _recordTimer = null;
    _recordStopwatch.stop();
    final elapsedMs = _recordStopwatch.elapsedMilliseconds;
    final fallbackSecs = max(1, (elapsedMs / 1000).round());

    if (_isPluginUnavailable) {
      final simulatedSecs = max(1, _recordingElapsedSecs > 0 ? _recordingElapsedSecs : 32);
      if (!mounted) return;
      setState(() {
        _isRecording = false;
        _durationSecs = simulatedSecs;
        _audioUri = 'audio_memo_${DateTime.now().millisecondsSinceEpoch}.m4a';
        _playbackPosition = Duration.zero;
        _isPlaying = false;
      });
      return;
    }

    try {
      final recordedPath = await _recorder?.stop();
      if (recordedPath != null && recordedPath.trim().isNotEmpty) {
        if (_unpersistedFilePath != null && _unpersistedFilePath != recordedPath) {
          unawaited(AudioNoteHelper.deleteTemporaryLocalFile(_unpersistedFilePath));
        }
        _unpersistedFilePath = recordedPath;

        if (!mounted) return;
        setState(() {
          _isRecording = false;
          _audioUri = recordedPath;
          _durationSecs = fallbackSecs;
          _playbackPosition = Duration.zero;
          _actualAudioDuration = null;
          _isPlaying = false;
          _localError = null;
        });
      } else {
        if (!mounted) return;
        setState(() {
          _isRecording = false;
          _localError = 'No audio was captured. Please try recording again.';
        });
      }
    } on MissingPluginException {
      if (!mounted) return;
      setState(() {
        _isPluginUnavailable = true;
        _isRecording = false;
        _durationSecs = max(1, fallbackSecs);
        _audioUri = 'audio_memo_${DateTime.now().millisecondsSinceEpoch}.m4a';
        _playbackPosition = Duration.zero;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isRecording = false;
        _localError = 'Failed to save recording: $e';
      });
    }
  }

  Future<void> _removeAudio() async {
    HapticFeedback.mediumImpact();
    await _stopPlayback();
    if (_unpersistedFilePath != null) {
      unawaited(AudioNoteHelper.deleteTemporaryLocalFile(_unpersistedFilePath));
      _unpersistedFilePath = null;
    }
    if (!mounted) return;
    setState(() {
      _durationSecs = 0;
      _audioUri = null;
      _playbackPosition = Duration.zero;
      _actualAudioDuration = null;
      _isPlaying = false;
      _localError = null;
    });
  }

  Future<void> _togglePlayback() async {
    HapticFeedback.lightImpact();

    if (_isPluginUnavailable) {
      setState(() => _isPlaying = !_isPlaying);
      return;
    }

    if (_isPlaying) {
      try {
        await _player?.pause();
        if (mounted) setState(() => _isPlaying = false);
      } catch (_) {}
      return;
    }

    final source = AudioNoteHelper.resolvePlaybackSource(_audioUri);
    if (source == null) {
      setState(() {
        _localError = 'Audio file unavailable on this device. Tap Remove Audio to record a new voice memo.';
      });
      return;
    }

    try {
      await _ensurePlayerInitialized();
      setState(() => _localError = null);

      if (_player!.state == PlayerState.paused && _playbackPosition > Duration.zero) {
        await _player!.resume();
      } else {
        await _player!.play(source);
      }
      if (mounted) {
        setState(() => _isPlaying = true);
      }
    } on MissingPluginException {
      if (mounted) {
        setState(() {
          _isPluginUnavailable = true;
          _isPlaying = true;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isPlaying = false;
          _localError = 'Could not play audio note: $e';
        });
      }
    }
  }

  Future<void> _seekToPercent(double pct) async {
    final totalMs = (_actualAudioDuration?.inMilliseconds ?? (_durationSecs * 1000));
    if (totalMs <= 0) return;
    final target = Duration(milliseconds: (totalMs * pct.clamp(0.0, 1.0)).round());
    if (mounted) {
      setState(() => _playbackPosition = target);
    }
    if (!_isPluginUnavailable && _player != null) {
      try {
        await _player!.seek(target);
      } catch (_) {}
    }
  }

  Future<void> _submit() async {
    final title = _titleController.text.trim();
    final body = _transcriptController.text.trim();
    if (title.isEmpty) {
      setState(() => _localError = 'Please enter an audio memo title');
      return;
    }

    if (_isRecording) {
      await _stopRecording();
      if (!mounted) return;
    }
    await _stopPlayback();

    if (widget.existingNote != null && mounted) {
      final confirmed = await showUpdateConfirmationDialog(
        context,
        title: 'Update Audio Note?',
        message: 'Save changes to "$title"?',
      );
      if (!confirmed || !mounted) return;
    }

    setState(() {
      _localError = null;
      _isSubmitting = true;
    });
    HapticFeedback.mediumImpact();
    await Future.delayed(const Duration(milliseconds: 180));

    final hasAudio = _durationSecs > 0 && (_audioUri?.trim().isNotEmpty ?? false);
    final oldAudioUri = widget.existingNote?.audioUri;
    final note = TodoItem(
      id: widget.existingNote?.id ?? 'note_${DateTime.now().millisecondsSinceEpoch}',
      title: title,
      body: body,
      type: 'audio',
      tag: 'Voice Memo',
      date: widget.existingNote?.date ?? _formatTodayDate(),
      day: widget.existingNote?.day ?? _formatTodayDay(),
      dueDate: hasAudio ? 'Recorded' : 'Draft',
      audioUri: hasAudio ? _audioUri : null,
      audioDuration: hasAudio ? _durationSecs : 0,
      updatedAt: DateTime.now(),
      isSynced: false,
    );

    _didSave = true;
    if (oldAudioUri != null && oldAudioUri != note.audioUri) {
      unawaited(AudioNoteHelper.deleteTemporaryLocalFile(oldAudioUri));
    }

    if (widget.existingNote == null) {
      OfflineStore.instance.addNote(note);
    } else {
      OfflineStore.instance.updateNote(note);
    }

    if (mounted) {
      Navigator.of(context).pop();
    }
    if (widget.parentContext.mounted) {
      showAppSnackBar(widget.parentContext, 'Audio Note "$title" saved!');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBorder = isDark ? const Color(0xFF2E323B) : const Color(0xFFE2E8F0);
    final fieldBg = isDark ? const Color(0xFF181A20) : const Color(0xFFF8FAFC);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    final totalMs = _actualAudioDuration?.inMilliseconds ?? (_durationSecs * 1000);
    final playbackProgress = _isPluginUnavailable && _isPlaying
        ? 0.65
        : (totalMs > 0 ? (_playbackPosition.inMilliseconds / totalMs).clamp(0.0, 1.0) : 0.0);
    final hasPlayableFile = _isPluginUnavailable || AudioNoteHelper.isPlayable(_audioUri);
    final displayDurationSecs = _actualAudioDuration != null && _actualAudioDuration!.inSeconds > 0
        ? _actualAudioDuration!.inSeconds
        : _durationSecs;
    final positionLabel = _isPluginUnavailable && _isPlaying
        ? '0:21'
        : AudioNoteHelper.formatDuration(_playbackPosition.inSeconds);

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.90,
      ),
      decoration: BoxDecoration(
        color: theme.colors.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: cardBorder, width: 1.2)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 24,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 10, 20, bottomInset + 18),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: theme.colors.mutedForeground.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.deepOrangeAccent.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(FLucideIcons.mic, size: 20, color: Colors.deepOrangeAccent),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.existingNote == null ? 'New Audio Note' : 'Edit Audio Note',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: theme.colors.foreground,
                            ),
                          ),
                          Text(
                            'Voice memo with recording and playback controls',
                            style: TextStyle(fontSize: 11.5, color: theme.colors.mutedForeground),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(FLucideIcons.x, size: 18, color: theme.colors.mutedForeground),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                if (_localError != null) ...[
                  const SizedBox(height: 10),
                  Text(_localError!, style: TextStyle(color: theme.colors.destructive, fontSize: 12)),
                ],
                const SizedBox(height: 16),

                Text('Memo Title', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: theme.colors.foreground)),
                const SizedBox(height: 6),
                TextField(
                  controller: _titleController,
                  decoration: InputDecoration(
                    hintText: 'Voice Note Title (e.g. Sprint Ideas)',
                    filled: true,
                    fillColor: fieldBg,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: cardBorder)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: cardBorder)),
                  ),
                ),
                const SizedBox(height: 16),

                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF14161B) : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: _isRecording ? Colors.deepOrangeAccent : cardBorder,
                      width: _isRecording ? 1.5 : 1.0,
                    ),
                  ),
                  child: (_durationSecs > 0 && !_isRecording)
                      ? Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Flexible(
                                  child: Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(6),
                                        decoration: BoxDecoration(
                                          color: theme.colors.primary.withValues(alpha: 0.15),
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(FLucideIcons.mic, size: 16, color: theme.colors.primary),
                                      ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          'Audio Ready (${AudioNoteHelper.formatDuration(displayDurationSecs)})',
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: theme.colors.foreground,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: _removeAudio,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: theme.colors.destructive.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: theme.colors.destructive.withValues(alpha: 0.25),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(FLucideIcons.trash2, size: 12, color: theme.colors.destructive),
                                        const SizedBox(width: 4),
                                        Text(
                                          'Remove Audio',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: theme.colors.destructive,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                IconButton(
                                  icon: Icon(
                                    _isPlaying ? FLucideIcons.pauseCircle : FLucideIcons.playCircle,
                                    size: 34,
                                    color: hasPlayableFile ? theme.colors.primary : theme.colors.mutedForeground,
                                  ),
                                  onPressed: _togglePlayback,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    children: [
                                      _WaveformBars(
                                        barCount: 24,
                                        progress: playbackProgress,
                                        activeColor: theme.colors.primary,
                                        inactiveColor: theme.colors.mutedForeground.withValues(alpha: 0.35),
                                        maxHeight: 24,
                                        onSeekPercent: hasPlayableFile ? _seekToPercent : null,
                                      ),
                                      const SizedBox(height: 4),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            positionLabel,
                                            style: TextStyle(fontSize: 10.5, color: theme.colors.mutedForeground),
                                          ),
                                          Text(
                                            AudioNoteHelper.formatDuration(displayDurationSecs),
                                            style: TextStyle(fontSize: 10.5, color: theme.colors.mutedForeground),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            if (!hasPlayableFile) ...[
                              const SizedBox(height: 6),
                              Text(
                                'Audio file not present on this device. Tap Remove Audio to record a new memo.',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 11, color: theme.colors.mutedForeground),
                              ),
                            ],
                          ],
                        )
                      : Column(
                          children: [
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: _toggleRecording,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 250),
                                width: _isRecording ? 66 : 58,
                                height: _isRecording ? 66 : 58,
                                decoration: BoxDecoration(
                                  color: _isRecording ? Colors.deepOrangeAccent : theme.colors.primary,
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(
                                      color: (_isRecording ? Colors.deepOrangeAccent : theme.colors.primary).withValues(alpha: 0.4),
                                      blurRadius: _isRecording ? 20 : 10,
                                      spreadRadius: _isRecording ? 4 : 0,
                                    ),
                                  ],
                                ),
                                child: Center(
                                  child: Icon(
                                    _isRecording ? FLucideIcons.square : FLucideIcons.mic,
                                    size: 26,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                            if (_isRecording) ...[
                              const SizedBox(height: 12),
                              Text(
                                AudioNoteHelper.formatDuration(_recordingElapsedSecs),
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.deepOrangeAccent,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                              const SizedBox(height: 8),
                              _WaveformBars(
                                barCount: 18,
                                progress: 1.0,
                                activeColor: Colors.deepOrangeAccent,
                                inactiveColor: Colors.deepOrangeAccent.withValues(alpha: 0.25),
                                maxHeight: 20,
                                liveLevels: _liveAmplitudes,
                              ),
                            ],
                            const SizedBox(height: 12),
                            Text(
                              _isRecording ? 'Recording audio... Tap to stop' : 'Tap mic to record audio',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: _isRecording ? Colors.deepOrangeAccent : theme.colors.foreground,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Capture your voice notes, thoughts or meetings',
                              style: TextStyle(fontSize: 11, color: theme.colors.mutedForeground),
                            ),
                          ],
                        ),
                ),
                const SizedBox(height: 16),

                Text('Voice Notes Transcript / Summary', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: theme.colors.foreground)),
                const SizedBox(height: 6),
                TextField(
                  controller: _transcriptController,
                  minLines: 4,
                  maxLines: 8,
                  decoration: InputDecoration(
                    hintText: 'Start typing or speaking notes...',
                    filled: true,
                    fillColor: fieldBg,
                    contentPadding: const EdgeInsets.all(14),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: cardBorder)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: cardBorder)),
                  ),
                ),
                const SizedBox(height: 20),

                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.colors.primary,
                    foregroundColor: theme.colors.primaryForeground,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    elevation: 0,
                  ),
                  onPressed: _isSubmitting ? null : _submit,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    child: _isSubmitting
                        ? SizedBox(
                            key: const ValueKey('audio_note_spinner'),
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: theme.colors.primaryForeground,
                            ),
                          )
                        : Row(
                            key: const ValueKey('audio_note_btn'),
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(FLucideIcons.check, size: 16),
                              const SizedBox(width: 6),
                              Text(
                                widget.existingNote == null ? 'Save Audio Note' : 'Update Audio Note',
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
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
    );
  }
}

/// Audio Voice Note Card
class _AudioNoteCard extends StatefulWidget {
  const _AudioNoteCard({
    required this.note,
    required this.onEdit,
    required this.onDelete,
  });

  final TodoItem note;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  State<_AudioNoteCard> createState() => _AudioNoteCardState();
}

class _AudioNoteCardState extends State<_AudioNoteCard> {
  AudioPlayer? _player;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;
  StreamSubscription<void>? _completeSub;
  StreamSubscription<PlayerState>? _stateSub;

  bool _isPlaying = false;
  bool _isPluginUnavailable = false;
  Duration _position = Duration.zero;
  Duration? _actualDuration;

  @override
  void didUpdateWidget(covariant _AudioNoteCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.note.audioUri != widget.note.audioUri) {
      unawaited(_resetPlayback());
    }
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _durationSub?.cancel();
    _completeSub?.cancel();
    _stateSub?.cancel();
    unawaited(_player?.dispose().catchError((_) {}) ?? Future<void>.value());
    super.dispose();
  }

  Future<void> _resetPlayback() async {
    try {
      await _player?.stop();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _isPlaying = false;
      _position = Duration.zero;
      _actualDuration = null;
    });
  }

  Future<void> _ensurePlayerInitialized() async {
    if (_player != null) return;
    final player = AudioPlayer();
    _player = player;

    _positionSub = player.onPositionChanged.listen((pos) {
      if (!mounted) return;
      setState(() => _position = pos);
    });

    _durationSub = player.onDurationChanged.listen((dur) {
      if (!mounted || dur <= Duration.zero) return;
      setState(() => _actualDuration = dur);
    });

    _completeSub = player.onPlayerComplete.listen((_) {
      if (!mounted) return;
      setState(() {
        _isPlaying = false;
        _position = Duration.zero;
      });
    });

    _stateSub = player.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      final playing = state == PlayerState.playing;
      if (playing != _isPlaying) {
        setState(() => _isPlaying = playing);
      }
    });
  }

  Future<void> _togglePlay() async {
    HapticFeedback.lightImpact();

    if (_isPluginUnavailable) {
      setState(() => _isPlaying = !_isPlaying);
      return;
    }

    if (_isPlaying) {
      try {
        await _player?.pause();
        if (mounted) setState(() => _isPlaying = false);
      } catch (_) {}
      return;
    }

    final source = AudioNoteHelper.resolvePlaybackSource(widget.note.audioUri);
    if (source == null) {
      final hasRecordedMeta = (widget.note.audioDuration ?? 0) > 0 &&
          (widget.note.audioUri?.trim().isNotEmpty ?? false);
      showAppSnackBar(
        context,
        hasRecordedMeta
            ? 'Audio file unavailable on this device. Tap card to record.'
            : 'No recording yet. Tap card to record audio.',
      );
      return;
    }

    try {
      await _ensurePlayerInitialized();
      if (_player!.state == PlayerState.paused && _position > Duration.zero) {
        await _player!.resume();
      } else {
        await _player!.play(source);
      }
      if (mounted) {
        setState(() => _isPlaying = true);
      }
    } on MissingPluginException {
      if (mounted) {
        setState(() {
          _isPluginUnavailable = true;
          _isPlaying = true;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isPlaying = false);
        showAppSnackBar(context, 'Unable to play audio: $e');
      }
    }
  }

  Future<void> _seekToPercent(double pct) async {
    final totalSecs = _actualDuration?.inSeconds ?? (widget.note.audioDuration ?? 0);
    final totalMs = _actualDuration?.inMilliseconds ?? (totalSecs * 1000);
    if (totalMs <= 0) return;

    final target = Duration(milliseconds: (totalMs * pct.clamp(0.0, 1.0)).round());
    if (mounted) {
      setState(() => _position = target);
    }
    if (!_isPluginUnavailable && _player != null) {
      try {
        await _player!.seek(target);
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBorder = isDark ? const Color(0xFF2E323B) : const Color(0xFFE2E8F0);
    final fieldBg = isDark ? const Color(0xFF14161B) : const Color(0xFFF8FAFC);

    final durationSecs = (_actualDuration != null && _actualDuration!.inSeconds > 0)
        ? _actualAudioDurationSeconds()
        : (widget.note.audioDuration ?? 0);
    final hasRecordedAudio = durationSecs > 0 && (widget.note.audioUri?.trim().isNotEmpty ?? false);
    final isPlayable = AudioNoteHelper.isPlayable(widget.note.audioUri);
    final totalMs = _actualDuration?.inMilliseconds ?? (durationSecs * 1000);
    final progress = (_isPluginUnavailable && _isPlaying)
        ? 0.61
        : (totalMs > 0 ? (_position.inMilliseconds / totalMs).clamp(0.0, 1.0) : 0.0);

    final badgeLabel = hasRecordedAudio ? AudioNoteHelper.formatDuration(durationSecs) : 'Draft';
    final stripTimeLabel = (_isPlaying || _position > Duration.zero)
        ? (_isPluginUnavailable && _isPlaying
            ? '0:21'
            : AudioNoteHelper.formatDuration(_position.inSeconds))
        : AudioNoteHelper.formatDuration(durationSecs);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.lightImpact();
        widget.onEdit();
      },
      child: FCard(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: Colors.deepOrangeAccent.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(FLucideIcons.mic, size: 18, color: Colors.deepOrangeAccent),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.note.title,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                            color: theme.colors.foreground,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${widget.note.date ?? 'Today'} \u2022 ${widget.note.day ?? 'Audio'}',
                          style: TextStyle(fontSize: 11, color: theme.colors.mutedForeground),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.deepOrangeAccent.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      badgeLabel,
                      style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Colors.deepOrangeAccent),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                    padding: EdgeInsets.zero,
                    icon: Icon(FLucideIcons.trash2, size: 15, color: theme.colors.destructive),
                    onPressed: widget.onDelete,
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Audio Player Strip
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: fieldBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: cardBorder),
                ),
                child: Row(
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _togglePlay,
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: (isPlayable || _isPluginUnavailable)
                              ? Colors.deepOrangeAccent
                              : Colors.deepOrangeAccent.withValues(alpha: 0.45),
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: Icon(
                            _isPlaying ? FLucideIcons.pause : FLucideIcons.play,
                            size: 16,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _WaveformBars(
                        barCount: 18,
                        progress: progress,
                        activeColor: Colors.deepOrangeAccent,
                        inactiveColor: theme.colors.mutedForeground.withValues(alpha: 0.4),
                        maxHeight: 20,
                        onSeekPercent: isPlayable ? _seekToPercent : null,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      stripTimeLabel,
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: theme.colors.mutedForeground),
                    ),
                  ],
                ),
              ),

              if (widget.note.body.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  widget.note.body,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontStyle: FontStyle.italic,
                    color: theme.colors.foreground.withValues(alpha: 0.8),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: AnimatedPressable(
                  onTap: widget.onEdit,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
                    decoration: BoxDecoration(
                      color: theme.colors.secondary,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: cardBorder),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(FLucideIcons.penLine, size: 11, color: theme.colors.primary),
                        const SizedBox(width: 4),
                        Text(
                          'Edit Audio Note',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: theme.colors.foreground),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  int _actualAudioDurationSeconds() => _actualDuration?.inSeconds ?? 0;
}

class _NoteFilterPill extends StatelessWidget {
  const _NoteFilterPill({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? theme.colors.primary.withValues(alpha: 0.15) : theme.colors.secondary,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? theme.colors.primary : theme.colors.border,
            width: isSelected ? 1.4 : 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13,
              color: isSelected ? theme.colors.primary : theme.colors.mutedForeground,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? theme.colors.primary : theme.colors.mutedForeground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EditableSection {
  _EditableSection({
    required this.id,
    required this.titleController,
    required this.tasks,
  });

  final String id;
  final TextEditingController titleController;
  final List<_EditableTask> tasks;
}

class _EditableTask {
  _EditableTask({
    required this.id,
    required this.textController,
    required this.timeController,
    required this.completed,
  });

  final String id;
  final TextEditingController textController;
  final TextEditingController timeController;
  bool completed;
}

/// Full-screen text note editor
class TextNoteScreen extends StatefulWidget {
  const TextNoteScreen({super.key, this.existingNote, this.initialCategory});
  final TodoItem? existingNote;
  final String? initialCategory;

  @override
  State<TextNoteScreen> createState() => _TextNoteScreenState();
}

class _TextNoteScreenState extends State<TextNoteScreen> {
  late final TextEditingController _titleController;
  late final TextEditingController _bodyController;
  late String _selectedTag;
  bool _isSaving = false;
  int _selectedColorIndex = 0;

  static const List<Map<String, dynamic>> _notePaletteColors = [
    {'name': 'Default', 'light': Color(0xFFFFFFFF), 'dark': Color(0xFF14161B)},
    {'name': 'Amber', 'light': Color(0xFFFFFBEB), 'dark': Color(0xFF2E2413)},
    {'name': 'Mint', 'light': Color(0xFFF0FDF4), 'dark': Color(0xFF14291F)},
    {'name': 'Blue', 'light': Color(0xFFEFF6FF), 'dark': Color(0xFF14243B)},
    {'name': 'Lavender', 'light': Color(0xFFFAF5FF), 'dark': Color(0xFF291B38)},
    {'name': 'Coral', 'light': Color(0xFFFFF1F2), 'dark': Color(0xFF331B21)},
  ];

  @override
  void initState() {
    super.initState();
    final defaultTitle = widget.existingNote?.title ??
        (widget.initialCategory == 'Drawing'
            ? 'Drawing'
            : widget.initialCategory == 'Image'
                ? 'Photo Note'
                : '');
    _titleController = TextEditingController(text: defaultTitle);
    _bodyController = TextEditingController(text: widget.existingNote?.body ?? '');
    _selectedTag = widget.existingNote?.tag ?? widget.initialCategory ?? 'Personal';
    _selectedColorIndex = widget.existingNote?.colorIndex ?? 0;
    if (_selectedColorIndex < 0 || _selectedColorIndex >= _notePaletteColors.length) {
      _selectedColorIndex = 0;
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  Future<void> _saveAndExit() async {
    final title = _titleController.text.trim();
    final body = _bodyController.text.trim();

    if (title.isEmpty && body.isEmpty) {
      if (mounted) Navigator.of(context).pop();
      return;
    }

    final finalTitle = title.isEmpty
        ? (body.length > 25 ? '${body.substring(0, 25)}...' : body)
        : title;

    if (widget.existingNote != null) {
      final existing = widget.existingNote!;
      final hasChanges = finalTitle != existing.title ||
          body != existing.body ||
          _selectedTag != existing.tag ||
          _selectedColorIndex != existing.colorIndex;
      if (!hasChanges) {
        if (mounted) Navigator.of(context).pop();
        return;
      }
      final confirmed = await showUpdateConfirmationDialog(
        context,
        title: 'Update Note?',
        message: 'Save changes to "$finalTitle"?',
      );
      if (!confirmed || !mounted) return;
    }

    setState(() => _isSaving = true);
    HapticFeedback.mediumImpact();

    final now = DateTime.now();
    final todayDate = '${now.month.toString().padLeft(2, '0')}/${now.day.toString().padLeft(2, '0')}/${now.year}';
    const dayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    final todayDay = dayNames[(now.weekday - 1) % 7];

    final note = TodoItem(
      id: widget.existingNote?.id ?? 'note_${DateTime.now().millisecondsSinceEpoch}',
      title: finalTitle,
      body: body,
      type: 'text',
      tag: _selectedTag,
      date: widget.existingNote?.date ?? todayDate,
      day: widget.existingNote?.day ?? todayDay,
      dueDate: widget.existingNote?.dueDate ?? 'General',
      colorIndex: _selectedColorIndex,
      updatedAt: DateTime.now(),
      isSynced: false,
    );

    if (widget.existingNote == null) {
      OfflineStore.instance.addNote(note);
    } else {
      OfflineStore.instance.updateNote(note);
    }

    if (mounted) {
      Navigator.of(context).pop();
      showAppSnackBar(context, 'Text Note "$finalTitle" saved!');
    }
  }

  void _showColorPicker() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final theme = context.theme;
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
          decoration: BoxDecoration(
            color: theme.colors.card,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Note Color', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: theme.colors.foreground)),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: List.generate(_notePaletteColors.length, (idx) {
                  final item = _notePaletteColors[idx];
                  final isChosen = _selectedColorIndex == idx;
                  final color = isDark ? (item['dark'] as Color) : (item['light'] as Color);
                  return GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _selectedColorIndex = idx);
                      Navigator.of(sheetCtx).pop();
                    },
                    child: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isChosen ? theme.colors.primary : theme.colors.border,
                          width: isChosen ? 2.5 : 1.0,
                        ),
                      ),
                      child: isChosen
                          ? Icon(FLucideIcons.check, size: 18, color: theme.colors.primary)
                          : null,
                    ),
                  );
                }),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorItem = _notePaletteColors[_selectedColorIndex];
    final bgColor = isDark ? (colorItem['dark'] as Color) : (colorItem['light'] as Color);

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(FLucideIcons.arrowLeft, color: theme.colors.foreground),
          onPressed: _saveAndExit,
        ),
        title: Text(
          widget.existingNote == null ? 'New Text Note' : 'Edit Text Note',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: theme.colors.foreground,
          ),
        ),
        actions: [
          IconButton(
            icon: Icon(FLucideIcons.palette, color: theme.colors.mutedForeground, size: 20),
            tooltip: 'Color note',
            onPressed: _showColorPicker,
          ),
          const SizedBox(width: 4),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: theme.colors.primary,
                foregroundColor: theme.colors.primaryForeground,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                elevation: 0,
              ),
              icon: const Icon(FLucideIcons.check, size: 15),
              label: const Text(
                'Save Text Note',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
              onPressed: _isSaving ? null : _saveAndExit,
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Category Tags
                    Row(
                      children: [
                        Text('Tag: ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: theme.colors.mutedForeground)),
                        const SizedBox(width: 6),
                        Wrap(
                          spacing: 6,
                          children: ['Personal', 'Ideas', 'Work', 'Finance'].map((tag) {
                            final isSelected = _selectedTag == tag;
                            return GestureDetector(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() => _selectedTag = tag);
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: isSelected ? theme.colors.primary.withValues(alpha: 0.18) : theme.colors.secondary.withValues(alpha: 0.5),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: isSelected ? theme.colors.primary : theme.colors.border.withValues(alpha: 0.6),
                                  ),
                                ),
                                child: Text(
                                  tag,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                                    color: isSelected ? theme.colors.primary : theme.colors.foreground,
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Title Field (Borderless Large Typography)
                    TextField(
                      controller: _titleController,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        color: theme.colors.foreground,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Enter title (e.g. Ideas, Strategy, Memo)',
                        hintStyle: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w500,
                          color: theme.colors.mutedForeground.withValues(alpha: 0.45),
                        ),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    const SizedBox(height: 8),

                    // Timestamp strip
                    Row(
                      children: [
                        Icon(FLucideIcons.clock, size: 12, color: theme.colors.mutedForeground),
                        const SizedBox(width: 5),
                        Text(
                          '${widget.existingNote?.date ?? _formatTodayDate()} \u2022 ${widget.existingNote?.day ?? _formatTodayDay()}',
                          style: TextStyle(fontSize: 11.5, color: theme.colors.mutedForeground),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),

                    // Note Body Field
                    TextField(
                      controller: _bodyController,
                      maxLines: null,
                      minLines: 15,
                      keyboardType: TextInputType.multiline,
                      style: TextStyle(
                        fontSize: 16,
                        height: 1.5,
                        color: theme.colors.foreground,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Start typing note...',
                        hintStyle: TextStyle(
                          fontSize: 16,
                          color: theme.colors.mutedForeground.withValues(alpha: 0.45),
                        ),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Bottom Action Dock
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: theme.colors.border.withValues(alpha: 0.5), width: 0.8)),
                color: bgColor,
              ),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(FLucideIcons.plusSquare, size: 20),
                    tooltip: 'Add checkbox',
                    color: theme.colors.mutedForeground,
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      final currentText = _bodyController.text;
                      _bodyController.text = currentText.isEmpty ? '☐ ' : '$currentText\n☐ ';
                      _bodyController.selection = TextSelection.fromPosition(TextPosition(offset: _bodyController.text.length));
                    },
                  ),
                  IconButton(
                    icon: const Icon(FLucideIcons.palette, size: 20),
                    tooltip: 'Color note',
                    color: theme.colors.mutedForeground,
                    onPressed: _showColorPicker,
                  ),
                  const Spacer(),
                  Text(
                    'Edited just now',
                    style: TextStyle(fontSize: 11, color: theme.colors.mutedForeground),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(FLucideIcons.undo2, size: 19),
                    tooltip: 'Undo',
                    color: theme.colors.mutedForeground,
                    onPressed: () {},
                  ),
                  IconButton(
                    icon: const Icon(FLucideIcons.redo2, size: 19),
                    tooltip: 'Redo',
                    color: theme.colors.mutedForeground,
                    onPressed: () {},
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Project / Todo Checklist Full Screen Editor with interactive Time Picker
class TodoChecklistScreen extends StatefulWidget {
  const TodoChecklistScreen({super.key, this.existingNote});
  final TodoItem? existingNote;

  @override
  State<TodoChecklistScreen> createState() => _TodoChecklistScreenState();
}

class _TodoChecklistScreenState extends State<TodoChecklistScreen> {
  late final TextEditingController _titleController;
  late final TextEditingController _dateController;
  late final TextEditingController _dayController;
  late final List<_EditableSection> _editableSections;
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.existingNote?.title ?? '');
    _dateController = TextEditingController(text: widget.existingNote?.date ?? _formatTodayDate());
    _dayController = TextEditingController(text: widget.existingNote?.day ?? _formatTodayDay());

    _editableSections = [];
    if (widget.existingNote != null && widget.existingNote!.sections.isNotEmpty) {
      for (final s in widget.existingNote!.sections) {
        final tasks = s.tasks.map((t) => _EditableTask(
          id: t.id,
          textController: TextEditingController(text: t.text),
          timeController: TextEditingController(text: t.time ?? ''),
          completed: t.completed,
        )).toList();
        _editableSections.add(_EditableSection(
          id: s.id,
          titleController: TextEditingController(text: s.title),
          tasks: tasks,
        ));
      }
    } else {
      _editableSections.add(
        _EditableSection(
          id: 'sec_1',
          titleController: TextEditingController(text: ''),
          tasks: [
            _EditableTask(
              id: 't_1',
              textController: TextEditingController(text: ''),
              timeController: TextEditingController(text: ''),
              completed: false,
            ),
          ],
        ),
      );
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _dateController.dispose();
    _dayController.dispose();
    for (final s in _editableSections) {
      s.titleController.dispose();
      for (final t in s.tasks) {
        t.textController.dispose();
        t.timeController.dispose();
      }
    }
    super.dispose();
  }

  Future<void> _pickTimeForTask(_EditableTask task) async {
    HapticFeedback.lightImpact();
    TimeOfDay initial = TimeOfDay.now();
    try {
      final raw = task.timeController.text.trim();
      if (raw.isNotEmpty) {
        final parts = raw.split(' ');
        final timeParts = parts[0].split(':');
        int hour = int.parse(timeParts[0]);
        final int minute = int.parse(timeParts[1]);
        if (parts.length > 1 && parts[1].toUpperCase() == 'PM' && hour < 12) {
          hour += 12;
        } else if (parts.length > 1 && parts[1].toUpperCase() == 'AM' && hour == 12) {
          hour = 0;
        }
        initial = TimeOfDay(hour: hour, minute: minute);
      }
    } catch (_) {}

    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
    );
    if (picked != null) {
      final formatted = picked.format(context);
      setState(() {
        task.timeController.text = formatted;
      });
    }
  }

  Future<void> _pickDate() async {
    HapticFeedback.lightImpact();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null) {
      setState(() {
        _dateController.text = '${picked.month.toString().padLeft(2, '0')}/${picked.day.toString().padLeft(2, '0')}/${picked.year}';
        const dayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
        _dayController.text = dayNames[(picked.weekday - 1) % 7];
      });
    }
  }

  Future<void> _saveChecklist() async {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _errorMessage = 'Please enter a checklist title');
      return;
    }

    if (widget.existingNote != null) {
      final confirmed = await showUpdateConfirmationDialog(
        context,
        title: 'Update Checklist?',
        message: 'Save changes to "$title"?',
      );
      if (!confirmed || !mounted) return;
    }

    setState(() {
      _errorMessage = null;
      _isSaving = true;
    });
    HapticFeedback.mediumImpact();
    await Future.delayed(const Duration(milliseconds: 180));

    final builtSections = _editableSections.map((s) {
      final builtTasks = s.tasks.map((t) => NoteTask(
        id: t.id,
        text: t.textController.text.trim().isEmpty ? 'Untitled task' : t.textController.text.trim(),
        time: t.timeController.text.trim(),
        completed: t.completed,
      )).toList();
      return NoteSection(
        id: s.id,
        title: s.titleController.text.trim().isEmpty ? 'Section' : s.titleController.text.trim(),
        tasks: builtTasks,
      );
    }).toList();

    final total = builtSections.fold(0, (sum, s) => sum + s.tasks.length);
    final completed = builtSections.fold(0, (sum, s) => sum + s.tasks.where((t) => t.completed).length);

    final note = TodoItem(
      id: widget.existingNote?.id ?? 'note_${DateTime.now().millisecondsSinceEpoch}',
      title: title,
      type: 'todo',
      date: _dateController.text.trim(),
      day: _dayController.text.trim(),
      dueDate: 'Checklist',
      sections: builtSections,
      isCompleted: total > 0 && completed == total,
      updatedAt: DateTime.now(),
      isSynced: false,
    );

    if (widget.existingNote == null) {
      OfflineStore.instance.addNote(note);
    } else {
      OfflineStore.instance.updateNote(note);
    }

    if (mounted) {
      Navigator.of(context).pop();
      showAppSnackBar(context, 'Checklist "$title" saved!');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBorder = isDark ? const Color(0xFF2E323B) : const Color(0xFFE2E8F0);
    final fieldBg = isDark ? const Color(0xFF181A20) : const Color(0xFFF8FAFC);

    return Scaffold(
      backgroundColor: theme.colors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(FLucideIcons.arrowLeft, color: theme.colors.foreground),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          widget.existingNote == null ? 'New Project Checklist' : 'Edit Checklist',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: theme.colors.foreground,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                elevation: 0,
              ),
              icon: const Icon(FLucideIcons.check, size: 15),
              label: const Text(
                'Save Checklist',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
              onPressed: _isSaving ? null : _saveChecklist,
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Title with double underline (matching user's reference image)
              Center(
                child: Column(
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 180, maxWidth: 320),
                      child: IntrinsicWidth(
                        child: TextField(
                          controller: _titleController,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: theme.colors.foreground,
                            letterSpacing: -0.3,
                          ),
                          decoration: const InputDecoration(
                            hintText: 'Checklist Title',
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                          ),
                        ),
                      ),
                    ),
                    Container(
                      height: 3,
                      width: 140,
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF4B5563) : const Color(0xFF64748B),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Container(
                      height: 1,
                      width: 140,
                      color: isDark ? const Color(0xFF4B5563) : const Color(0xFF64748B),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Date and Day Row with interactive Date Picker
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Date
                  InkWell(
                    onTap: _pickDate,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                      child: Row(
                        children: [
                          const Text('Date - ', style: TextStyle(fontSize: 13.5, fontStyle: FontStyle.italic)),
                          Text(
                            _dateController.text,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(FLucideIcons.calendar, size: 14, color: Colors.grey),
                        ],
                      ),
                    ),
                  ),
                  // Day
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                    child: Row(
                      children: [
                        const Text('Day - ', style: TextStyle(fontSize: 13.5, fontStyle: FontStyle.italic)),
                        Text(
                          _dayController.text,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Time column label on top right (matching reference image)
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.only(right: 32),
                  child: Text(
                    'Time',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: theme.colors.foreground,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),

              if (_errorMessage != null) ...[
                Text(_errorMessage!, style: TextStyle(color: theme.colors.destructive, fontSize: 12)),
                const SizedBox(height: 8),
              ],

              // Sections and task list
              for (var sIdx = 0; sIdx < _editableSections.length; sIdx++) ...[
                Builder(builder: (context) {
                  final section = _editableSections[sIdx];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Section Header (e.g. • Live deployment with trash icon)
                      Row(
                        children: [
                          Text('• ', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: theme.colors.foreground)),
                          Expanded(
                            child: TextField(
                              controller: section.titleController,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: theme.colors.foreground,
                              ),
                              decoration: const InputDecoration(
                                hintText: 'Section Title (e.g. Work)',
                                border: InputBorder.none,
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(vertical: 4),
                              ),
                            ),
                          ),
                          IconButton(
                            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                            padding: EdgeInsets.zero,
                            icon: Icon(FLucideIcons.trash2, size: 15, color: theme.colors.mutedForeground),
                            onPressed: () {
                              setState(() {
                                _editableSections.removeAt(sIdx);
                              });
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),

                      // Task rows under section
                      for (var tIdx = 0; tIdx < section.tasks.length; tIdx++) ...[
                        Builder(builder: (context) {
                          final task = section.tasks[tIdx];
                          return Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  color: isDark ? const Color(0xFF262930) : const Color(0xFFE2E8F0),
                                  width: 0.8,
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                // Checkbox
                                SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: Checkbox(
                                    value: task.completed,
                                    activeColor: const Color(0xFF10B981),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                                    onChanged: (val) {
                                      setState(() {
                                        task.completed = val ?? false;
                                      });
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),

                                // Task Text
                                Expanded(
                                  child: TextField(
                                    controller: task.textController,
                                    style: TextStyle(
                                      fontSize: 13,
                                      decoration: task.completed ? TextDecoration.lineThrough : null,
                                      color: task.completed ? theme.colors.mutedForeground : theme.colors.foreground,
                                    ),
                                    decoration: const InputDecoration(
                                      hintText: 'Task description',
                                      border: InputBorder.none,
                                      isDense: true,
                                      contentPadding: EdgeInsets.symmetric(vertical: 4),
                                    ),
                                  ),
                                ),

                                // Divider |
                                Container(
                                  height: 18,
                                  width: 1.0,
                                  margin: const EdgeInsets.symmetric(horizontal: 8),
                                  color: theme.colors.border,
                                ),

                                // Time with interactive Material Time Picker
                                InkWell(
                                  onTap: () => _pickTimeForTask(task),
                                  borderRadius: BorderRadius.circular(8),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(FLucideIcons.timer, size: 14, color: Color(0xFF10B981)),
                                        const SizedBox(width: 4),
                                        Text(
                                          task.timeController.text.isEmpty ? 'Set time' : task.timeController.text,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: task.timeController.text.isEmpty
                                                ? theme.colors.mutedForeground
                                                : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569)),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),

                                // Red Delete X
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () {
                                    setState(() {
                                      section.tasks.removeAt(tIdx);
                                    });
                                  },
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                    child: Text(
                                      '×',
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.redAccent,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                      ],

                      // + Add Line button under each section
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () {
                            setState(() {
                              section.tasks.add(_EditableTask(
                                id: 't_${DateTime.now().millisecondsSinceEpoch}',
                                textController: TextEditingController(),
                                timeController: TextEditingController(text: ''),
                                completed: false,
                              ));
                            });
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Text(
                              '+ Add Line',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontStyle: FontStyle.italic,
                                fontWeight: FontWeight.w600,
                                color: theme.colors.primary,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                  );
                }),
              ],

              // + Add New Header button (matching reference)
              Center(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: cardBorder),
                    backgroundColor: fieldBg,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  ),
                  icon: const Icon(FLucideIcons.plus, size: 14),
                  label: const Text('+ Add New Header', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                  onPressed: () {
                    setState(() {
                      _editableSections.add(_EditableSection(
                        id: 'sec_${DateTime.now().millisecondsSinceEpoch}',
                        titleController: TextEditingController(text: ''),
                        tasks: [
                          _EditableTask(
                            id: 't_${DateTime.now().millisecondsSinceEpoch}',
                            textController: TextEditingController(),
                            timeController: TextEditingController(text: ''),
                            completed: false,
                          ),
                        ],
                      ));
                    });
                  },
                ),
              ),
              const SizedBox(height: 24),

              // Action Button: Save Checklist
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  elevation: 0,
                ),
                onPressed: _isSaving ? null : _saveChecklist,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: _isSaving
                      ? const SizedBox(
                          key: ValueKey('todo_checklist_spinner'),
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: Colors.white,
                          ),
                        )
                      : Row(
                          key: const ValueKey('todo_checklist_btn'),
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(FLucideIcons.check, size: 16),
                            const SizedBox(width: 6),
                            Text(
                              widget.existingNote == null ? 'Save Checklist' : 'Update Checklist',
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                            ),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// BALANCED VAULT VIEW (SecureVault with Themed Categories & Credentials)
// =============================================================================
/// Maps category names and icon keys to clean, professional Lucide icons.
IconData getVaultCategoryIcon(String? categoryName, [String? iconKey]) {
  final cleanKey = (iconKey ?? '').toLowerCase().trim();
  switch (cleanKey) {
    case 'briefcase':
    case 'work':
      return FLucideIcons.briefcase;
    case 'credit-card':
    case 'finance':
    case 'financial':
      return FLucideIcons.creditCard;
    case 'user':
    case 'individual':
    case 'personal':
      return FLucideIcons.user;
    case 'mail':
    case 'email':
      return FLucideIcons.mail;
    case 'share-2':
    case 'social':
      return FLucideIcons.share2;
    case 'shopping-bag':
    case 'shopping':
      return FLucideIcons.shoppingBag;
    case 'tv':
    case 'media':
    case 'streaming':
      return FLucideIcons.tv;
    case 'gamepad-2':
    case 'gaming':
      return FLucideIcons.gamepad2;
    case 'shield-check':
    case 'security':
      return FLucideIcons.shieldCheck;
    case 'globe':
    case 'web':
    case 'website':
      return FLucideIcons.globe;
    case 'key-round':
    case 'keys':
      return FLucideIcons.keyRound;
    case 'smartphone':
    case 'apps':
      return FLucideIcons.smartphone;
    case 'code':
    case 'dev':
      return FLucideIcons.code;
    case 'folder':
      return FLucideIcons.folder;
  }

  final name = (categoryName ?? '').toLowerCase().trim();
  if (name.contains('all')) return FLucideIcons.layoutGrid;
  if (name.contains('work') || name.contains('office') || name.contains('job')) {
    return FLucideIcons.briefcase;
  }
  if (name.contains('finan') ||
      name.contains('bank') ||
      name.contains('card') ||
      name.contains('money') ||
      name.contains('pay') ||
      name.contains('invest')) {
    return FLucideIcons.creditCard;
  }
  if (name.contains('indiv') ||
      name.contains('person') ||
      name.contains('user') ||
      name.contains('profile')) {
    return FLucideIcons.user;
  }
  if (name.contains('mail') || name.contains('email') || name.contains('gmail')) {
    return FLucideIcons.mail;
  }
  if (name.contains('social') ||
      name.contains('media') ||
      name.contains('chat') ||
      name.contains('network')) {
    return FLucideIcons.share2;
  }
  if (name.contains('stream') ||
      name.contains('movie') ||
      name.contains('tv') ||
      name.contains('video') ||
      name.contains('netflix')) {
    return FLucideIcons.tv;
  }
  if (name.contains('game') || name.contains('gaming') || name.contains('play')) {
    return FLucideIcons.gamepad2;
  }
  if (name.contains('shop') || name.contains('store') || name.contains('buy') || name.contains('cart')) {
    return FLucideIcons.shoppingBag;
  }
  if (name.contains('secur') || name.contains('pass') || name.contains('protect') || name.contains('safe')) {
    return FLucideIcons.shieldCheck;
  }
  if (name.contains('code') || name.contains('dev') || name.contains('git') || name.contains('tech')) {
    return FLucideIcons.code;
  }
  if (name.contains('web') || name.contains('site') || name.contains('online')) {
    return FLucideIcons.globe;
  }
  return FLucideIcons.folder;
}

class VaultView extends StatefulWidget {
  const VaultView({super.key});

  @override
  State<VaultView> createState() => _VaultViewState();
}

class _VaultViewState extends State<VaultView> {
  String _selectedCategory = 'All';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      OfflineStore.instance.syncVaultWithLiveDb(silent: true);
    });
  }

  String _generateStrongPassword() {
    const chars = 'abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789!@#%&*';
    final rnd = Random.secure();
    return List.generate(14, (_) => chars[rnd.nextInt(chars.length)]).join();
  }

  void _showAddCategoryDialog(BuildContext context) {
    final parentContext = context;
    final theme = context.theme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final nameController = TextEditingController();
    String selectedIconKey = 'folder';
    String? localError;
    bool isSubmitting = false;

    const availableIcons = <Map<String, dynamic>>[
      {'key': 'folder', 'icon': FLucideIcons.folder, 'name': 'Folder'},
      {'key': 'briefcase', 'icon': FLucideIcons.briefcase, 'name': 'Work'},
      {'key': 'user', 'icon': FLucideIcons.user, 'name': 'Personal'},
      {'key': 'credit-card', 'icon': FLucideIcons.creditCard, 'name': 'Finance'},
      {'key': 'mail', 'icon': FLucideIcons.mail, 'name': 'Mail'},
      {'key': 'share-2', 'icon': FLucideIcons.share2, 'name': 'Social'},
      {'key': 'shopping-bag', 'icon': FLucideIcons.shoppingBag, 'name': 'Shopping'},
      {'key': 'tv', 'icon': FLucideIcons.tv, 'name': 'Media'},
      {'key': 'gamepad-2', 'icon': FLucideIcons.gamepad2, 'name': 'Gaming'},
      {'key': 'shield-check', 'icon': FLucideIcons.shieldCheck, 'name': 'Security'},
      {'key': 'globe', 'icon': FLucideIcons.globe, 'name': 'Web'},
      {'key': 'key-round', 'icon': FLucideIcons.keyRound, 'name': 'Keys'},
      {'key': 'smartphone', 'icon': FLucideIcons.smartphone, 'name': 'Mobile'},
      {'key': 'code', 'icon': FLucideIcons.code, 'name': 'Dev'},
    ];

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            final bottomInset = MediaQuery.viewInsetsOf(sheetCtx).bottom;
            final fieldBg = isDark ? const Color(0xFF181A20) : const Color(0xFFF8FAFC);
            final cardBorder = isDark ? const Color(0xFF2E323B) : const Color(0xFFE2E8F0);

            return Container(
              decoration: BoxDecoration(
                color: theme.colors.card,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border(
                  top: BorderSide(
                    color: cardBorder,
                    width: 1.2,
                  ),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 24,
                    offset: const Offset(0, -6),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, 10, 20, bottomInset + 18),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Drag Handle
                        Center(
                          child: Container(
                            width: 38,
                            height: 4,
                            margin: const EdgeInsets.only(bottom: 14),
                            decoration: BoxDecoration(
                              color: theme.colors.mutedForeground.withValues(alpha: 0.3),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),

                        // Header with Folder Emblem
                        Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: theme.colors.primary.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: theme.colors.primary.withValues(alpha: 0.35),
                                  width: 1.2,
                                ),
                              ),
                              child: Center(
                                child: Icon(
                                  getVaultCategoryIcon(null, selectedIconKey),
                                  size: 22,
                                  color: theme.colors.primary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Add New Category',
                                    style: TextStyle(
                                      fontSize: 17.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.3,
                                      color: theme.colors.foreground,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Create a custom folder for your passwords',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: theme.colors.mutedForeground,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              decoration: BoxDecoration(
                                color: theme.colors.secondary,
                                shape: BoxShape.circle,
                              ),
                              child: IconButton(
                                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                padding: EdgeInsets.zero,
                                icon: Icon(FLucideIcons.x, size: 17, color: theme.colors.mutedForeground),
                                onPressed: () => Navigator.of(sheetCtx).pop(),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),

                        // Error banner
                        if (localError != null) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: theme.colors.destructive.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: theme.colors.destructive.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(FLucideIcons.alertCircle, size: 16, color: theme.colors.destructive),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    localError!,
                                    style: TextStyle(fontSize: 11.5, color: theme.colors.destructive),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],

                        // Category Name Input
                        Text(
                          'Category Name',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: theme.colors.foreground,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          decoration: BoxDecoration(
                            color: fieldBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: cardBorder),
                          ),
                          child: TextField(
                            controller: nameController,
                            style: TextStyle(color: theme.colors.foreground, fontSize: 14),
                            decoration: InputDecoration(
                              isDense: true,
                              prefixIcon: Icon(FLucideIcons.folder, size: 16, color: theme.colors.mutedForeground),
                              hintText: 'e.g., Gaming, Streaming, Work',
                              hintStyle: TextStyle(color: theme.colors.mutedForeground, fontSize: 13),
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Choose Category Icon Picker
                        Text(
                          'Choose Category Icon',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: theme.colors.foreground,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: availableIcons.map((item) {
                            final key = item['key'] as String;
                            final icon = item['icon'] as IconData;
                            final isChosen = selectedIconKey == key;
                            return GestureDetector(
                              onTap: () => setModalState(() => selectedIconKey = key),
                              child: Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: isChosen
                                      ? theme.colors.primary.withValues(alpha: 0.18)
                                      : theme.colors.secondary,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: isChosen ? theme.colors.primary : cardBorder,
                                    width: isChosen ? 2.0 : 1.0,
                                  ),
                                ),
                                child: Center(
                                  child: Icon(
                                    icon,
                                    size: 18,
                                    color: isChosen ? theme.colors.primary : theme.colors.foreground,
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 22),

                        // Action Buttons
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  side: BorderSide(color: cardBorder),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  padding: const EdgeInsets.symmetric(vertical: 13),
                                ),
                                onPressed: isSubmitting ? null : () => Navigator.of(sheetCtx).pop(),
                                child: Text('Cancel', style: TextStyle(color: theme.colors.foreground)),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: theme.colors.primary,
                                  foregroundColor: theme.colors.primaryForeground,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  padding: const EdgeInsets.symmetric(vertical: 13),
                                  elevation: 0,
                                ),
                                onPressed: isSubmitting
                                    ? null
                                    : () async {
                                        final name = nameController.text.trim();
                                        if (name.isEmpty) {
                                          setModalState(() => localError = 'Please enter a category name');
                                          return;
                                        }
                                        setModalState(() {
                                          localError = null;
                                          isSubmitting = true;
                                        });
                                        HapticFeedback.mediumImpact();
                                        await Future.delayed(const Duration(milliseconds: 260));
                                        OfflineStore.instance.addVaultCategory(name: name, emoji: selectedIconKey);
                                        if (sheetCtx.mounted) {
                                          Navigator.of(sheetCtx).pop();
                                        }
                                        if (parentContext.mounted) {
                                          showAppSnackBar(parentContext, 'Category "$name" created!');
                                        }
                                      },
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 180),
                                  child: isSubmitting
                                      ? SizedBox(
                                          key: const ValueKey('category_spinner'),
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.2,
                                            color: theme.colors.primaryForeground,
                                          ),
                                        )
                                      : const Row(
                                          key: ValueKey('category_content'),
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Icon(FLucideIcons.plus, size: 15),
                                            SizedBox(width: 6),
                                            Text(
                                              'Create Category',
                                              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                            ),
                                          ],
                                        ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showAddPasswordDrawer(BuildContext context) {
    final parentContext = context;
    final theme = context.theme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final store = OfflineStore.instance;

    final titleController = TextEditingController();
    final usernameController = TextEditingController();
    final passwordController = TextEditingController();
    final websiteController = TextEditingController();
    final notesController = TextEditingController();

    String selectedCategory = _selectedCategory != 'All'
        ? _selectedCategory
        : (store.vaultCategories.isNotEmpty ? store.vaultCategories.first.name : 'Work');

    bool obscurePassword = true;
    String? localError;
    bool isSubmitting = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            final bottomInset = MediaQuery.viewInsetsOf(sheetCtx).bottom;
            final fieldBg = isDark ? const Color(0xFF181A20) : const Color(0xFFF8FAFC);
            final cardBorder = isDark ? const Color(0xFF2E323B) : const Color(0xFFE2E8F0);

            return Container(
              decoration: BoxDecoration(
                color: theme.colors.card,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border(
                  top: BorderSide(
                    color: cardBorder,
                    width: 1.2,
                  ),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 24,
                    offset: const Offset(0, -6),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, 10, 20, bottomInset + 18),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Drag Handle
                        Center(
                          child: Container(
                            width: 38,
                            height: 4,
                            margin: const EdgeInsets.only(bottom: 12),
                            decoration: BoxDecoration(
                              color: theme.colors.mutedForeground.withValues(alpha: 0.3),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),

                        // Title Bar
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Add New Password',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.3,
                                    color: theme.colors.foreground,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Secure your digital life',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: theme.colors.mutedForeground,
                                  ),
                                ),
                              ],
                            ),
                            Container(
                              decoration: BoxDecoration(
                                color: theme.colors.secondary,
                                shape: BoxShape.circle,
                              ),
                              child: IconButton(
                                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                                padding: EdgeInsets.zero,
                                icon: Icon(FLucideIcons.x, size: 18, color: theme.colors.mutedForeground),
                                onPressed: () => Navigator.of(sheetCtx).pop(),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        // Error Banner
                        if (localError != null) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: theme.colors.destructive.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: theme.colors.destructive.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(FLucideIcons.alertCircle, size: 16, color: theme.colors.destructive),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    localError!,
                                    style: TextStyle(fontSize: 11.5, color: theme.colors.destructive),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],

                        // Title Input
                        Row(
                          children: [
                            Icon(FLucideIcons.tag, size: 14, color: theme.colors.mutedForeground),
                            const SizedBox(width: 6),
                            Text(
                              'Title',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: theme.colors.foreground,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Container(
                          decoration: BoxDecoration(
                            color: fieldBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: cardBorder),
                          ),
                          child: TextField(
                            controller: titleController,
                            style: TextStyle(color: theme.colors.foreground, fontSize: 14),
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: 'e.g., Facebook, Gmail, Netflix',
                              hintStyle: TextStyle(color: theme.colors.mutedForeground.withValues(alpha: 0.7), fontSize: 13),
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Username / Email Input
                        Row(
                          children: [
                            Icon(FLucideIcons.user, size: 14, color: theme.colors.mutedForeground),
                            const SizedBox(width: 6),
                            Text(
                              'Username / Email',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: theme.colors.foreground,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Container(
                          decoration: BoxDecoration(
                            color: fieldBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: cardBorder),
                          ),
                          child: TextField(
                            controller: usernameController,
                            style: TextStyle(color: theme.colors.foreground, fontSize: 14),
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: 'your.email@example.com',
                              hintStyle: TextStyle(color: theme.colors.mutedForeground.withValues(alpha: 0.7), fontSize: 13),
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Password Input with Generator
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Icon(FLucideIcons.lock, size: 14, color: theme.colors.mutedForeground),
                                const SizedBox(width: 6),
                                Text(
                                  'Password',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: theme.colors.foreground,
                                  ),
                                ),
                              ],
                            ),
                            GestureDetector(
                              onTap: () {
                                final gen = _generateStrongPassword();
                                setModalState(() {
                                  passwordController.text = gen;
                                  obscurePassword = false;
                                });
                                HapticFeedback.lightImpact();
                              },
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(FLucideIcons.sparkles, size: 12, color: theme.colors.primary),
                                  const SizedBox(width: 4),
                                  Text(
                                    'Generate',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: theme.colors.primary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Container(
                          decoration: BoxDecoration(
                            color: fieldBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: cardBorder),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: passwordController,
                                  obscureText: obscurePassword,
                                  style: TextStyle(color: theme.colors.foreground, fontSize: 14),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    hintText: 'Enter your password',
                                    hintStyle: TextStyle(color: theme.colors.mutedForeground.withValues(alpha: 0.7), fontSize: 13),
                                    border: InputBorder.none,
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: Icon(
                                  obscurePassword ? FLucideIcons.eyeOff : FLucideIcons.eye,
                                  size: 16,
                                  color: theme.colors.mutedForeground,
                                ),
                                onPressed: () => setModalState(() => obscurePassword = !obscurePassword),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Select Category
                        Row(
                          children: [
                            Icon(FLucideIcons.folder, size: 14, color: theme.colors.mutedForeground),
                            const SizedBox(width: 6),
                            Text(
                              'Select Category',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: theme.colors.foreground,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                          decoration: BoxDecoration(
                            color: fieldBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: cardBorder),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              value: store.vaultCategories.any((c) => c.name == selectedCategory)
                                  ? selectedCategory
                                  : (store.vaultCategories.isNotEmpty ? store.vaultCategories.first.name : null),
                              isExpanded: true,
                              icon: Icon(FLucideIcons.chevronDown, size: 16, color: theme.colors.mutedForeground),
                              dropdownColor: theme.colors.card,
                              items: store.vaultCategories.map((c) {
                                return DropdownMenuItem<String>(
                                  value: c.name,
                                  child: Row(
                                    children: [
                                      Icon(getVaultCategoryIcon(c.name, c.emoji), size: 15, color: theme.colors.primary),
                                      const SizedBox(width: 8),
                                      Text(
                                        c.name,
                                        style: TextStyle(
                                          color: theme.colors.foreground,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }).toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  setModalState(() => selectedCategory = val);
                                }
                              },
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Website (optional)
                        Row(
                          children: [
                            Icon(FLucideIcons.globe, size: 14, color: theme.colors.mutedForeground),
                            const SizedBox(width: 6),
                            Text(
                              'Website (optional)',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: theme.colors.foreground,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Container(
                          decoration: BoxDecoration(
                            color: fieldBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: cardBorder),
                          ),
                          child: TextField(
                            controller: websiteController,
                            style: TextStyle(color: theme.colors.foreground, fontSize: 14),
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: 'https://example.com',
                              hintStyle: TextStyle(color: theme.colors.mutedForeground.withValues(alpha: 0.7), fontSize: 13),
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Notes (optional)
                        Row(
                          children: [
                            Icon(FLucideIcons.notepadText, size: 14, color: theme.colors.mutedForeground),
                            const SizedBox(width: 6),
                            Text(
                              'Notes (optional)',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: theme.colors.foreground,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Container(
                          decoration: BoxDecoration(
                            color: fieldBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: cardBorder),
                          ),
                          child: TextField(
                            controller: notesController,
                            maxLines: 3,
                            style: TextStyle(color: theme.colors.foreground, fontSize: 13.5),
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: 'Any additional notes...',
                              hintStyle: TextStyle(color: theme.colors.mutedForeground.withValues(alpha: 0.7), fontSize: 13),
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            ),
                          ),
                        ),
                        const SizedBox(height: 22),

                        // Action Buttons (Cancel & Save Password)
                        Row(
                          children: [
                            Expanded(
                              flex: 1,
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  side: BorderSide(color: cardBorder),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  padding: const EdgeInsets.symmetric(vertical: 13),
                                ),
                                onPressed: () => Navigator.of(sheetCtx).pop(),
                                child: Text('Cancel', style: TextStyle(color: theme.colors.foreground)),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 2,
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: theme.colors.primary,
                                  foregroundColor: theme.colors.primaryForeground,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  padding: const EdgeInsets.symmetric(vertical: 13),
                                  elevation: 0,
                                ),
                                onPressed: isSubmitting
                                    ? null
                                    : () async {
                                        final title = titleController.text.trim();
                                        final username = usernameController.text.trim();
                                        final password = passwordController.text.trim();
                                        final website = websiteController.text.trim();
                                        final notes = notesController.text.trim();

                                        if (title.isEmpty) {
                                          setModalState(() => localError = 'Please enter a title (e.g. Facebook)');
                                          return;
                                        }
                                        if (username.isEmpty) {
                                          setModalState(() => localError = 'Please enter username or email');
                                          return;
                                        }
                                        if (password.isEmpty) {
                                          setModalState(() => localError = 'Please enter a password');
                                          return;
                                        }

                                        final cat = store.vaultCategories.firstWhere(
                                          (c) => c.name.toLowerCase() == selectedCategory.toLowerCase(),
                                          orElse: () => const VaultCategory(id: 'work', name: 'Work', emoji: 'folder'),
                                        );

                                        setModalState(() {
                                          localError = null;
                                          isSubmitting = true;
                                        });
                                        HapticFeedback.mediumImpact();
                                        await Future.delayed(const Duration(milliseconds: 260));

                                        store.addVaultItem(
                                          title: title,
                                          username: username,
                                          password: password,
                                          group: cat.name,
                                          website: website.isNotEmpty ? website : null,
                                          notes: notes.isNotEmpty ? notes : null,
                                          iconEmoji: cat.emoji,
                                        );

                                        if (sheetCtx.mounted) {
                                          Navigator.of(sheetCtx).pop();
                                        }
                                        if (parentContext.mounted) {
                                          showAppSnackBar(parentContext, 'Password for "$title" saved to vault!');
                                        }
                                      },
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 180),
                                  child: isSubmitting
                                      ? SizedBox(
                                          key: const ValueKey('add_pw_spinner'),
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.2,
                                            color: theme.colors.primaryForeground,
                                          ),
                                        )
                                      : Row(
                                          key: const ValueKey('add_pw_content'),
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Icon(FLucideIcons.check, size: 16, color: theme.colors.primaryForeground),
                                            const SizedBox(width: 6),
                                            Text(
                                              'Save Password',
                                              style: TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 14,
                                                color: theme.colors.primaryForeground,
                                              ),
                                            ),
                                          ],
                                        ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showEditPasswordDrawer(BuildContext context, VaultItem item) {
    final parentContext = context;
    final theme = context.theme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final store = OfflineStore.instance;

    final titleController = TextEditingController(text: item.title);
    final usernameController = TextEditingController(text: item.username);
    final passwordController = TextEditingController(text: item.password);
    final websiteController = TextEditingController(text: item.website ?? '');
    final notesController = TextEditingController(text: item.notes ?? '');

    String selectedCategory = item.group;
    bool obscurePassword = true;
    String? localError;
    bool isSubmitting = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            final bottomInset = MediaQuery.viewInsetsOf(sheetCtx).bottom;
            final fieldBg = isDark ? const Color(0xFF181A20) : const Color(0xFFF8FAFC);
            final cardBorder = isDark ? const Color(0xFF2E323B) : const Color(0xFFE2E8F0);

            return Container(
              decoration: BoxDecoration(
                color: theme.colors.card,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border(
                  top: BorderSide(
                    color: cardBorder,
                    width: 1.2,
                  ),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 24,
                    offset: const Offset(0, -6),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, 10, 20, bottomInset + 18),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Drag Handle
                        Center(
                          child: Container(
                            width: 38,
                            height: 4,
                            margin: const EdgeInsets.only(bottom: 12),
                            decoration: BoxDecoration(
                              color: theme.colors.mutedForeground.withValues(alpha: 0.3),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),

                        // Title Bar
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Edit Password',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.3,
                                    color: theme.colors.foreground,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Update credential details',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: theme.colors.mutedForeground,
                                  ),
                                ),
                              ],
                            ),
                            Container(
                              decoration: BoxDecoration(
                                color: theme.colors.secondary,
                                shape: BoxShape.circle,
                              ),
                              child: IconButton(
                                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                                padding: EdgeInsets.zero,
                                icon: Icon(FLucideIcons.x, size: 18, color: theme.colors.mutedForeground),
                                onPressed: () => Navigator.of(sheetCtx).pop(),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        // Error Banner
                        if (localError != null) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: theme.colors.destructive.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: theme.colors.destructive.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(FLucideIcons.alertCircle, size: 16, color: theme.colors.destructive),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    localError!,
                                    style: TextStyle(fontSize: 11.5, color: theme.colors.destructive),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],

                        // Title Input
                        Row(
                          children: [
                            Icon(FLucideIcons.tag, size: 14, color: theme.colors.mutedForeground),
                            const SizedBox(width: 6),
                            Text(
                              'Title',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: theme.colors.foreground,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Container(
                          decoration: BoxDecoration(
                            color: fieldBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: cardBorder),
                          ),
                          child: TextField(
                            controller: titleController,
                            style: TextStyle(color: theme.colors.foreground, fontSize: 14),
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: 'e.g., Facebook, Gmail, Netflix',
                              hintStyle: TextStyle(color: theme.colors.mutedForeground.withValues(alpha: 0.7), fontSize: 13),
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Username / Email Input
                        Row(
                          children: [
                            Icon(FLucideIcons.user, size: 14, color: theme.colors.mutedForeground),
                            const SizedBox(width: 6),
                            Text(
                              'Username / Email',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: theme.colors.foreground,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Container(
                          decoration: BoxDecoration(
                            color: fieldBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: cardBorder),
                          ),
                          child: TextField(
                            controller: usernameController,
                            style: TextStyle(color: theme.colors.foreground, fontSize: 14),
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: 'your.email@example.com',
                              hintStyle: TextStyle(color: theme.colors.mutedForeground.withValues(alpha: 0.7), fontSize: 13),
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Password Input with Generator
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Icon(FLucideIcons.lock, size: 14, color: theme.colors.mutedForeground),
                                const SizedBox(width: 6),
                                Text(
                                  'Password',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: theme.colors.foreground,
                                  ),
                                ),
                              ],
                            ),
                            GestureDetector(
                              onTap: () {
                                final gen = _generateStrongPassword();
                                setModalState(() {
                                  passwordController.text = gen;
                                  obscurePassword = false;
                                });
                                HapticFeedback.lightImpact();
                              },
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(FLucideIcons.sparkles, size: 12, color: theme.colors.primary),
                                  const SizedBox(width: 4),
                                  Text(
                                    'Generate',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: theme.colors.primary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Container(
                          decoration: BoxDecoration(
                            color: fieldBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: cardBorder),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: passwordController,
                                  obscureText: obscurePassword,
                                  style: TextStyle(color: theme.colors.foreground, fontSize: 14),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    hintText: 'Enter your password',
                                    hintStyle: TextStyle(color: theme.colors.mutedForeground.withValues(alpha: 0.7), fontSize: 13),
                                    border: InputBorder.none,
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: Icon(
                                  obscurePassword ? FLucideIcons.eyeOff : FLucideIcons.eye,
                                  size: 16,
                                  color: theme.colors.mutedForeground,
                                ),
                                onPressed: () => setModalState(() => obscurePassword = !obscurePassword),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Select Category
                        Row(
                          children: [
                            Icon(FLucideIcons.folder, size: 14, color: theme.colors.mutedForeground),
                            const SizedBox(width: 6),
                            Text(
                              'Select Category',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: theme.colors.foreground,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                          decoration: BoxDecoration(
                            color: fieldBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: cardBorder),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              value: store.vaultCategories.any((c) => c.name.toLowerCase() == selectedCategory.toLowerCase())
                                  ? store.vaultCategories.firstWhere((c) => c.name.toLowerCase() == selectedCategory.toLowerCase()).name
                                  : (store.vaultCategories.isNotEmpty ? store.vaultCategories.first.name : null),
                              isExpanded: true,
                              icon: Icon(FLucideIcons.chevronDown, size: 16, color: theme.colors.mutedForeground),
                              dropdownColor: theme.colors.card,
                              items: store.vaultCategories.map((c) {
                                return DropdownMenuItem<String>(
                                  value: c.name,
                                  child: Row(
                                    children: [
                                      Icon(getVaultCategoryIcon(c.name, c.emoji), size: 15, color: theme.colors.primary),
                                      const SizedBox(width: 8),
                                      Text(
                                        c.name,
                                        style: TextStyle(
                                          color: theme.colors.foreground,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }).toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  setModalState(() => selectedCategory = val);
                                }
                              },
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Website (optional)
                        Row(
                          children: [
                            Icon(FLucideIcons.globe, size: 14, color: theme.colors.mutedForeground),
                            const SizedBox(width: 6),
                            Text(
                              'Website (optional)',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: theme.colors.foreground,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Container(
                          decoration: BoxDecoration(
                            color: fieldBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: cardBorder),
                          ),
                          child: TextField(
                            controller: websiteController,
                            style: TextStyle(color: theme.colors.foreground, fontSize: 14),
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: 'https://example.com',
                              hintStyle: TextStyle(color: theme.colors.mutedForeground.withValues(alpha: 0.7), fontSize: 13),
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Notes (optional)
                        Row(
                          children: [
                            Icon(FLucideIcons.notepadText, size: 14, color: theme.colors.mutedForeground),
                            const SizedBox(width: 6),
                            Text(
                              'Notes (optional)',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: theme.colors.foreground,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Container(
                          decoration: BoxDecoration(
                            color: fieldBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: cardBorder),
                          ),
                          child: TextField(
                            controller: notesController,
                            maxLines: 3,
                            style: TextStyle(color: theme.colors.foreground, fontSize: 13.5),
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: 'Any additional notes...',
                              hintStyle: TextStyle(color: theme.colors.mutedForeground.withValues(alpha: 0.7), fontSize: 13),
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            ),
                          ),
                        ),
                        const SizedBox(height: 22),

                        // Action Buttons (Cancel & Save Changes)
                        Row(
                          children: [
                            Expanded(
                              flex: 1,
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  side: BorderSide(color: cardBorder),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  padding: const EdgeInsets.symmetric(vertical: 13),
                                ),
                                onPressed: () => Navigator.of(sheetCtx).pop(),
                                child: Text('Cancel', style: TextStyle(color: theme.colors.foreground)),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 2,
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: theme.colors.primary,
                                  foregroundColor: theme.colors.primaryForeground,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  padding: const EdgeInsets.symmetric(vertical: 13),
                                  elevation: 0,
                                ),
                                onPressed: isSubmitting
                                    ? null
                                    : () async {
                                        final title = titleController.text.trim();
                                        final username = usernameController.text.trim();
                                        final password = passwordController.text.trim();
                                        final website = websiteController.text.trim();
                                        final notes = notesController.text.trim();

                                        if (title.isEmpty) {
                                          setModalState(() => localError = 'Please enter a title (e.g. Facebook)');
                                          return;
                                        }
                                        if (username.isEmpty) {
                                          setModalState(() => localError = 'Please enter username or email');
                                          return;
                                        }
                                        if (password.isEmpty) {
                                          setModalState(() => localError = 'Please enter a password');
                                          return;
                                        }

                                        final confirmed = await showUpdateConfirmationDialog(
                                          sheetCtx,
                                          title: 'Update Credential?',
                                          message: 'Save updated credentials for "$title"?',
                                        );
                                        if (!confirmed) return;

                                        final cat = store.vaultCategories.firstWhere(
                                          (c) => c.name.toLowerCase() == selectedCategory.toLowerCase(),
                                          orElse: () => const VaultCategory(id: 'work', name: 'Work', emoji: 'folder'),
                                        );

                                        setModalState(() {
                                          localError = null;
                                          isSubmitting = true;
                                        });
                                        HapticFeedback.mediumImpact();
                                        await Future.delayed(const Duration(milliseconds: 260));

                                        store.updateVaultItem(
                                          id: item.id,
                                          title: title,
                                          username: username,
                                          password: password,
                                          group: cat.name,
                                          website: website.isNotEmpty ? website : null,
                                          notes: notes.isNotEmpty ? notes : null,
                                          iconEmoji: cat.emoji,
                                        );

                                        if (sheetCtx.mounted) {
                                          Navigator.of(sheetCtx).pop();
                                        }
                                        if (parentContext.mounted) {
                                          showAppSnackBar(parentContext, 'Password for "$title" updated!');
                                        }
                                      },
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 180),
                                  child: isSubmitting
                                      ? SizedBox(
                                          key: const ValueKey('edit_pw_spinner'),
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.2,
                                            color: theme.colors.primaryForeground,
                                          ),
                                        )
                                      : Row(
                                          key: const ValueKey('edit_pw_content'),
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Icon(FLucideIcons.check, size: 15, color: theme.colors.primaryForeground),
                                            const SizedBox(width: 6),
                                            Text(
                                              'Save Changes',
                                              style: TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 14,
                                                color: theme.colors.primaryForeground,
                                              ),
                                            ),
                                          ],
                                        ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showItemDetailsSheet(BuildContext context, VaultItem item) {
    final theme = context.theme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBorder = isDark ? const Color(0xFF2E323B) : const Color(0xFFE2E8F0);
    final fieldBg = isDark ? const Color(0xFF14161B) : const Color(0xFFF8FAFC);
    bool isPasswordRevealed = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (modalCtx, setDetailsState) {
            final bottomInset = MediaQuery.viewInsetsOf(sheetCtx).bottom;

            return Container(
              decoration: BoxDecoration(
                color: theme.colors.card,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border(
                  top: BorderSide(
                    color: cardBorder,
                    width: 1.2,
                  ),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 24,
                    offset: const Offset(0, -6),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, 10, 20, bottomInset + 18),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Drag Handle
                        Center(
                          child: Container(
                            width: 38,
                            height: 4,
                            margin: const EdgeInsets.only(bottom: 12),
                            decoration: BoxDecoration(
                              color: theme.colors.mutedForeground.withValues(alpha: 0.3),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),

                        // Header with App Icon, Title, Category Badge, and Close Button
                        Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: theme.colors.primary.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: theme.colors.primary.withValues(alpha: 0.35),
                                  width: 1.0,
                                ),
                              ),
                              child: Center(
                                child: Icon(
                                  getVaultCategoryIcon(item.displayGroup),
                                  size: 22,
                                  color: theme.colors.primary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          item.title,
                                          style: TextStyle(
                                            fontSize: 18,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: -0.3,
                                            color: theme.colors.foreground,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: theme.colors.primary.withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          item.displayGroup,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: theme.colors.primary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Stored securely on device',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: theme.colors.mutedForeground,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              decoration: BoxDecoration(
                                color: theme.colors.secondary,
                                shape: BoxShape.circle,
                              ),
                              child: IconButton(
                                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                padding: EdgeInsets.zero,
                                icon: Icon(FLucideIcons.x, size: 17, color: theme.colors.mutedForeground),
                                onPressed: () => Navigator.of(sheetCtx).pop(),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),

                        // Username Detail Box
                        _DetailRowBox(
                          theme: theme,
                          fieldBg: fieldBg,
                          cardBorder: cardBorder,
                          icon: FLucideIcons.user,
                          label: 'Username / Email',
                          value: item.username,
                          onCopy: () {
                            Clipboard.setData(ClipboardData(text: item.username));
                            HapticFeedback.lightImpact();
                            showAppSnackBar(context, 'Username copied to clipboard!');
                          },
                        ),
                        const SizedBox(height: 10),

                        // Password Detail Box
                        _DetailRowBox(
                          theme: theme,
                          fieldBg: fieldBg,
                          cardBorder: cardBorder,
                          icon: FLucideIcons.lock,
                          label: 'Password',
                          value: isPasswordRevealed ? item.password : '******',
                          trailingAction: IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                            icon: Icon(
                              isPasswordRevealed ? FLucideIcons.eyeOff : FLucideIcons.eye,
                              size: 16,
                              color: theme.colors.mutedForeground,
                            ),
                            onPressed: () => setDetailsState(() => isPasswordRevealed = !isPasswordRevealed),
                          ),
                          onCopy: () {
                            Clipboard.setData(ClipboardData(text: item.password));
                            HapticFeedback.lightImpact();
                            showAppSnackBar(context, 'Password copied to clipboard!');
                          },
                        ),
                        const SizedBox(height: 10),

                        // Website Detail Box (if present)
                        if (item.website != null && item.website!.trim().isNotEmpty) ...[
                          _DetailRowBox(
                            theme: theme,
                            fieldBg: fieldBg,
                            cardBorder: cardBorder,
                            icon: FLucideIcons.globe,
                            label: 'Website URL',
                            value: item.website!,
                            valueColor: theme.colors.primary,
                            onCopy: () {
                              Clipboard.setData(ClipboardData(text: item.website!));
                              HapticFeedback.lightImpact();
                              showAppSnackBar(context, 'Website URL copied to clipboard!');
                            },
                          ),
                          const SizedBox(height: 10),
                        ],

                        // Notes Detail Box (if present)
                        if (item.notes != null && item.notes!.trim().isNotEmpty) ...[
                          _DetailRowBox(
                            theme: theme,
                            fieldBg: fieldBg,
                            cardBorder: cardBorder,
                            icon: FLucideIcons.notepadText,
                            label: 'Notes & Sensitive Records',
                            value: item.notes!,
                            onCopy: () {
                              Clipboard.setData(ClipboardData(text: item.notes!));
                              HapticFeedback.lightImpact();
                              showAppSnackBar(context, 'Notes copied to clipboard!');
                            },
                          ),
                          const SizedBox(height: 10),
                        ],

                        // Security status metadata
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: theme.colors.secondary.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: cardBorder),
                          ),
                          child: Row(
                            children: [
                              Icon(FLucideIcons.shieldCheck, size: 16, color: theme.colors.primary),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Protected securely on device \u2022 ${item.timeAgoText}',
                                  style: TextStyle(fontSize: 11, color: theme.colors.mutedForeground),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),

                        // Action Buttons: Edit and Done
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  side: BorderSide(color: cardBorder),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                ),
                                icon: Icon(FLucideIcons.penLine, size: 14, color: theme.colors.foreground),
                                label: Text(
                                  'Edit Password',
                                  style: TextStyle(
                                    color: theme.colors.foreground,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                                onPressed: () {
                                  Navigator.of(sheetCtx).pop();
                                  _showEditPasswordDrawer(context, item);
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: theme.colors.primary,
                                  foregroundColor: theme.colors.primaryForeground,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                ),
                                onPressed: () => Navigator.of(sheetCtx).pop(),
                                child: const Text('Done', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _confirmDelete(BuildContext context, VaultItem item) async {
    final confirmed = await showPinDeleteConfirmationDialog(
      context,
      title: 'Delete Credential',
      message: 'Enter your 6-digit security PIN to delete "${item.title}". This cannot be undone.',
    );
    if (!confirmed) return;
    OfflineStore.instance.deleteVaultItem(item.id);
    HapticFeedback.lightImpact();
    if (context.mounted) {
      showAppSnackBar(context, 'Credential deleted');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final store = OfflineStore.instance;

    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final allItems = store.vaultItems;
        final filteredItems = _selectedCategory == 'All'
            ? allItems
            : allItems
                .where((i) => i.group.toLowerCase() == _selectedCategory.toLowerCase())
                .toList();

        return Stack(
          children: [
            RefreshIndicator(
              onRefresh: () async {
                await store.syncVaultWithLiveDb(silent: true);
              },
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 88),
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  // 1. Themed Category Filter Pills Bar (with inline + Category action)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        // 'All' Filter Pill
                        _CategoryPill(
                          icon: FLucideIcons.layoutGrid,
                          label: 'All',
                          isSelected: _selectedCategory == 'All',
                          onTap: () => setState(() => _selectedCategory = 'All'),
                        ),
                        // Dynamic Category Filter Pills
                        for (final cat in store.vaultCategories) ...[
                          const SizedBox(width: 6),
                          _CategoryPill(
                            icon: getVaultCategoryIcon(cat.name, cat.emoji),
                            label: cat.name,
                            isSelected: _selectedCategory.toLowerCase() == cat.name.toLowerCase(),
                            onTap: () => setState(() => _selectedCategory = cat.name),
                          ),
                        ],
                      const SizedBox(width: 6),
                      // Add Category Action Button in strip
                      AnimatedPressable(
                        onTap: () {
                          HapticFeedback.lightImpact();
                          _showAddCategoryDialog(context);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                          decoration: BoxDecoration(
                            color: theme.colors.secondary.withValues(alpha: 0.6),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: theme.colors.border,
                              width: 1.0,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(FLucideIcons.folderPlus, size: 13, color: theme.colors.primary),
                              const SizedBox(width: 5),
                              Text(
                                'Add Category',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: theme.colors.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // 3. Credential Items List
                if (filteredItems.isEmpty) ...[
                  FCard(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: theme.colors.secondary,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(FLucideIcons.shieldAlert, size: 24, color: theme.colors.mutedForeground),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'No passwords in $_selectedCategory',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: theme.colors.foreground,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Tap the Add Password button to create credentials in this folder.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 11.5, color: theme.colors.mutedForeground),
                          ),
                        ],
                      ),
                    ),
                  ),
                ] else ...[
                  for (var i = 0; i < filteredItems.length; i++) ...[
                    TweenAnimationBuilder<double>(
                      key: ValueKey(filteredItems[i].id),
                      tween: Tween<double>(begin: 0.0, end: 1.0),
                      duration: Duration(milliseconds: 220 + (i * 40).clamp(0, 300)),
                      curve: Curves.easeOutCubic,
                      builder: (context, value, child) {
                        return Opacity(
                          opacity: value,
                          child: Transform.translate(
                            offset: Offset(0, 16 * (1.0 - value)),
                            child: child,
                          ),
                        );
                      },
                      child: _VaultCredentialCard(
                        item: filteredItems[i],
                        onEdit: () => _showEditPasswordDrawer(context, filteredItems[i]),
                        onDelete: () => _confirmDelete(context, filteredItems[i]),
                        onShowDetails: () => _showItemDetailsSheet(context, filteredItems[i]),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
              ],
            ),
          ),

          // 4. Floating Action Button (Single Primary FAB) with exact standardized position across all screens
          Positioned(
            bottom: 16,
            right: 16,
            child: AnimatedPressable(
              onTap: () {
                HapticFeedback.lightImpact();
                _showAddPasswordDrawer(context);
              },
              child: Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: theme.colors.primary,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: theme.colors.primary.withValues(alpha: 0.38),
                      blurRadius: 14,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Center(
                  child: Icon(FLucideIcons.plus, size: 26, color: theme.colors.primaryForeground),
                ),
              ),
            ),
          ),
          ],
        );
      },
    );
  }
}

class _CategoryPill extends StatelessWidget {
  const _CategoryPill({
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected
              ? theme.colors.primary.withValues(alpha: 0.15)
              : theme.colors.secondary,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? theme.colors.primary : theme.colors.border,
            width: isSelected ? 1.4 : 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: isSelected ? theme.colors.primary : theme.colors.mutedForeground,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? theme.colors.primary : theme.colors.mutedForeground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailRowBox extends StatelessWidget {
  const _DetailRowBox({
    required this.theme,
    required this.fieldBg,
    required this.cardBorder,
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor,
    this.trailingAction,
    this.onCopy,
  });

  final dynamic theme;
  final Color fieldBg;
  final Color cardBorder;
  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;
  final Widget? trailingAction;
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: fieldBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: theme.colors.primary),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: theme.colors.mutedForeground,
                ),
              ),
              const Spacer(),
              ?trailingAction,
              if (onCopy != null)
                GestureDetector(
                  onTap: onCopy,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: theme.colors.secondary,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(FLucideIcons.copy, size: 11, color: theme.colors.primary),
                        const SizedBox(width: 3),
                        Text(
                          'Copy',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: theme.colors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          SelectableText(
            value,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: valueColor ?? theme.colors.foreground,
            ),
          ),
        ],
      ),
    );
  }
}

class _VaultCredentialCard extends StatefulWidget {
  const _VaultCredentialCard({
    required this.item,
    required this.onEdit,
    required this.onDelete,
    required this.onShowDetails,
  });

  final VaultItem item;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onShowDetails;

  @override
  State<_VaultCredentialCard> createState() => _VaultCredentialCardState();
}

class _VaultCredentialCardState extends State<_VaultCredentialCard> {
  bool _revealed = false;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fieldBg = isDark ? const Color(0xFF14161B) : const Color(0xFFF8FAFC);
    final cardBorder = isDark ? const Color(0xFF2E323B) : const Color(0xFFE2E8F0);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.lightImpact();
        widget.onEdit();
      },
      child: FCard(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
            // Top Row: App Icon Emblem, Title, Website Button, Show Details, Edit, Delete
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: theme.colors.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: theme.colors.primary.withValues(alpha: 0.35),
                      width: 1.0,
                    ),
                  ),
                  child: Center(
                    child: Icon(
                      getVaultCategoryIcon(widget.item.displayGroup),
                      size: 19,
                      color: theme.colors.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.item.title,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                          color: theme.colors.foreground,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.item.displayGroup,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: theme.colors.mutedForeground,
                        ),
                      ),
                    ],
                  ),
                ),

                // Button to Show Details
                AnimatedPressable(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    widget.onShowDetails();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
                    decoration: BoxDecoration(
                      color: theme.colors.secondary,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: cardBorder),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(FLucideIcons.info, size: 11, color: theme.colors.mutedForeground),
                        const SizedBox(width: 4),
                        Text(
                          'Details',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: theme.colors.foreground,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 4),

                IconButton(
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  padding: EdgeInsets.zero,
                  icon: Icon(FLucideIcons.trash2, size: 15, color: theme.colors.destructive),
                  onPressed: widget.onDelete,
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Middle Credential Box
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: fieldBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: cardBorder),
              ),
              child: Column(
                children: [
                  // Username
                  Row(
                    children: [
                      Icon(FLucideIcons.user, size: 14, color: theme.colors.mutedForeground),
                      const SizedBox(width: 6),
                      Text(
                        'Username: ',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: theme.colors.foreground,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          widget.item.username,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: theme.colors.foreground,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      GestureDetector(
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: widget.item.username));
                          HapticFeedback.lightImpact();
                          showAppSnackBar(context, 'Username copied to clipboard!');
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                          child: Icon(FLucideIcons.copy, size: 14, color: theme.colors.mutedForeground),
                        ),
                      ),
                    ],
                  ),
                  Divider(
                    height: 14,
                    thickness: 0.8,
                    color: isDark ? const Color(0xFF262930) : const Color(0xFFE2E8F0),
                  ),

                  // Password
                  Row(
                    children: [
                      Icon(FLucideIcons.lock, size: 14, color: theme.colors.mutedForeground),
                      const SizedBox(width: 6),
                      Text(
                        'Password: ',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: theme.colors.foreground,
                        ),
                      ),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            layoutBuilder: (currentChild, previousChildren) => Stack(
                              alignment: Alignment.centerLeft,
                              children: [
                                ...previousChildren,
                                ?currentChild,
                              ],
                            ),
                            child: Text(
                              _revealed ? widget.item.password : '******',
                              key: ValueKey(_revealed),
                              style: TextStyle(
                                fontSize: 12.5,
                                letterSpacing: _revealed ? 0 : 2.0,
                                color: theme.colors.foreground,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                      GestureDetector(
                        onTap: () => setState(() => _revealed = !_revealed),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                          child: Icon(
                            _revealed ? FLucideIcons.eyeOff : FLucideIcons.eye,
                            size: 15,
                            color: theme.colors.mutedForeground,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      GestureDetector(
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: widget.item.password));
                          HapticFeedback.lightImpact();
                          showAppSnackBar(context, 'Password copied to clipboard!');
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                          child: Icon(FLucideIcons.copy, size: 14, color: theme.colors.mutedForeground),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Prominent Notes Section directly on the card
            if (widget.item.notes != null && widget.item.notes!.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                decoration: BoxDecoration(
                  color: theme.colors.secondary.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: cardBorder.withValues(alpha: 0.7)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(FLucideIcons.notepadText, size: 13, color: theme.colors.mutedForeground),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Notes',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: theme.colors.foreground,
                                ),
                              ),
                              GestureDetector(
                                onTap: () {
                                  Clipboard.setData(ClipboardData(text: widget.item.notes!));
                                  HapticFeedback.lightImpact();
                                  showAppSnackBar(context, 'Notes copied to clipboard!');
                                },
                                child: Icon(FLucideIcons.copy, size: 12, color: theme.colors.mutedForeground),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.item.notes!,
                            style: TextStyle(
                              fontSize: 11.5,
                              height: 1.35,
                              color: theme.colors.foreground.withValues(alpha: 0.85),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 8),

            // Bottom Row: Timestamp on Left, Edit Action on Right
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(FLucideIcons.clock, size: 12, color: theme.colors.mutedForeground),
                    const SizedBox(width: 4),
                    Text(
                      widget.item.timeAgoText,
                      style: TextStyle(
                        fontSize: 11,
                        fontStyle: FontStyle.italic,
                        color: theme.colors.mutedForeground,
                      ),
                    ),
                  ],
                ),
                AnimatedPressable(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    widget.onEdit();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
                    decoration: BoxDecoration(
                      color: theme.colors.secondary,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: cardBorder),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(FLucideIcons.penLine, size: 11, color: theme.colors.primary),
                        const SizedBox(width: 4),
                        Text(
                          'Edit',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: theme.colors.foreground,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
}

// =============================================================================
// ENHANCED PROFILE VIEW
// =============================================================================
class ProfileView extends StatefulWidget {
  const ProfileView({super.key});

  @override
  State<ProfileView> createState() => _ProfileViewState();
}

class _ProfileViewState extends State<ProfileView> {
  void _showFeedbackSnackBar(BuildContext context, String message) {
    showAppSnackBar(context, message);
  }

  void _showEditProfileDrawer(BuildContext context) {
    final parentContext = context;
    final theme = context.theme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final user = AuthService.instance.currentUser;

    final nameController = TextEditingController(text: user?.name ?? '');
    final emailController = TextEditingController(text: user?.email ?? '');
    String rawMobile = user?.mobile ?? '';
    if (rawMobile.startsWith('+91')) {
      rawMobile = rawMobile.replaceFirst('+91', '').trim();
    }
    final mobileController = TextEditingController(text: rawMobile);
    String selectedGender = (user?.gender != null && user!.gender!.isNotEmpty)
        ? user.gender!
        : 'Male';
    String? localError;
    bool isSubmitting = false;

    String computeInitials(String rawName) {
      final parts = rawName.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
      if (parts.isEmpty) return 'SV';
      return parts.map((e) => e[0]).take(2).join().toUpperCase();
    }

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final bottomInset = MediaQuery.viewInsetsOf(sheetCtx).bottom;
            final fieldBg = isDark ? const Color(0xFF181A20) : const Color(0xFFF8FAFC);
            final cardBorder = isDark ? const Color(0xFF2E323B) : const Color(0xFFE2E8F0);

            return Container(
              decoration: BoxDecoration(
                color: theme.colors.card,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border(
                  top: BorderSide(
                    color: isDark ? const Color(0xFF2E323B) : const Color(0xFFE2E8F0),
                    width: 1.2,
                  ),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 24,
                    offset: const Offset(0, -6),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, 10, 20, bottomInset + 18),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Smooth Drag Handle
                        Center(
                          child: Container(
                            width: 38,
                            height: 4,
                            margin: const EdgeInsets.only(bottom: 14),
                            decoration: BoxDecoration(
                              color: theme.colors.mutedForeground.withValues(alpha: 0.3),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),

                        // Live Gender-Reactive Profile Avatar
                        Center(
                          child: ValueListenableBuilder<TextEditingValue>(
                            valueListenable: nameController,
                            builder: (context, nameVal, _) {
                              return AnimatedSwitcher(
                                duration: const Duration(milliseconds: 220),
                                transitionBuilder: (child, anim) => ScaleTransition(
                                  scale: CurvedAnimation(parent: anim, curve: Curves.easeOutBack),
                                  child: FadeTransition(opacity: anim, child: child),
                                ),
                                child: _GenderAvatar(
                                  key: ValueKey('edit_profile_avatar_${selectedGender.toLowerCase()}'),
                                  gender: selectedGender,
                                  initials: computeInitials(nameVal.text),
                                  size: 62,
                                  showBorderRing: true,
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 10),

                        Text(
                          'Edit Profile Details',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 17.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                            color: theme.colors.foreground,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Update your personal information & contact credentials',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            color: theme.colors.mutedForeground,
                          ),
                        ),
                        const SizedBox(height: 18),

                        // Error Banner
                        if (localError != null) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: theme.colors.destructive.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: theme.colors.destructive.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(FLucideIcons.alertCircle, size: 16, color: theme.colors.destructive),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    localError!,
                                    style: TextStyle(fontSize: 11.5, color: theme.colors.destructive),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],

                        // Input 1: Full Name
                        Text(
                          'Full Name',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: theme.colors.foreground,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          decoration: BoxDecoration(
                            color: fieldBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: cardBorder),
                          ),
                          child: TextField(
                            controller: nameController,
                            style: TextStyle(color: theme.colors.foreground, fontSize: 14),
                            decoration: InputDecoration(
                              isDense: true,
                              prefixIcon: Icon(FLucideIcons.user, size: 16, color: theme.colors.mutedForeground),
                              hintText: 'Enter your name',
                              hintStyle: TextStyle(color: theme.colors.mutedForeground, fontSize: 13),
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Input 2: Email Address (Read-only)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Email Address',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: theme.colors.foreground,
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(FLucideIcons.lock, size: 11, color: theme.colors.mutedForeground),
                                const SizedBox(width: 3),
                                Text(
                                  'Read-only',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: theme.colors.mutedForeground,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Container(
                          decoration: BoxDecoration(
                            color: theme.colors.muted.withValues(alpha: 0.25),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: cardBorder),
                          ),
                          child: TextField(
                            controller: emailController,
                            readOnly: true,
                            style: TextStyle(
                              color: theme.colors.foreground.withValues(alpha: 0.7),
                              fontSize: 14,
                            ),
                            decoration: InputDecoration(
                              isDense: true,
                              prefixIcon: Icon(FLucideIcons.mail, size: 16, color: theme.colors.mutedForeground),
                              suffixIcon: Icon(FLucideIcons.lock, size: 14, color: theme.colors.mutedForeground),
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Input 3: Mobile Number (Editable) with crisp phone +91 prefix
                        Text(
                          'Mobile Number',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: theme.colors.foreground,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          decoration: BoxDecoration(
                            color: fieldBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: cardBorder),
                          ),
                          child: Row(
                            children: [
                              // Clean phone icon + +91 prefix box
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                decoration: BoxDecoration(
                                  color: theme.colors.secondary.withValues(alpha: 0.55),
                                  borderRadius: const BorderRadius.horizontal(left: Radius.circular(11)),
                                  border: Border(
                                    right: BorderSide(color: cardBorder),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      FLucideIcons.phone,
                                      size: 14,
                                      color: theme.colors.mutedForeground,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '+91',
                                      style: TextStyle(
                                        color: theme.colors.foreground,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Expanded(
                                child: TextField(
                                  key: const ValueKey('edit_profile_mobile_field'),
                                  controller: mobileController,
                                  keyboardType: TextInputType.phone,
                                  maxLength: 10,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                    LengthLimitingTextInputFormatter(10),
                                  ],
                                  style: TextStyle(
                                    color: theme.colors.foreground,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                  ),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    counterText: '',
                                    hintText: '98765 43210',
                                    hintStyle: TextStyle(
                                      color: theme.colors.mutedForeground,
                                      fontSize: 13,
                                    ),
                                    border: InputBorder.none,
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Input 4: Gender Selector
                        Text(
                          'Gender',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: theme.colors.foreground,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: ['Male', 'Female', 'Other', 'Prefer not to say'].map((g) {
                            final isSelected = selectedGender.toLowerCase() == g.toLowerCase();
                            return GestureDetector(
                              onTap: () => setModalState(() => selectedGender = g),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? theme.colors.primary.withValues(alpha: 0.15)
                                      : theme.colors.secondary,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: isSelected ? theme.colors.primary : cardBorder,
                                    width: isSelected ? 1.5 : 1.0,
                                  ),
                                ),
                                child: Text(
                                  g,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                                    color: isSelected ? theme.colors.primary : theme.colors.foreground,
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 22),

                        // Save Button
                        SizedBox(
                          height: 46,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: theme.colors.primary,
                              foregroundColor: theme.colors.primaryForeground,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(23),
                              ),
                            ),
                            onPressed: isSubmitting
                                ? null
                                : () async {
                                    final name = nameController.text.trim();
                                    if (name.isEmpty) {
                                      setModalState(() => localError = 'Please enter your full name');
                                      return;
                                    }

                                    final mobile = mobileController.text.trim();
                                    if (mobile.length != 10 || !RegExp(r'^\d{10}$').hasMatch(mobile)) {
                                      setModalState(() => localError = 'Please enter a valid 10-digit mobile number');
                                      return;
                                    }

                                    final confirmed = await showUpdateConfirmationDialog(
                                      sheetCtx,
                                      title: 'Update Profile?',
                                      message: 'Are you sure you want to save your updated profile details?',
                                    );
                                    if (!confirmed) return;

                                    // Preserve existing email (read-only) and save updated mobile
                                    final userEmail = user?.email ?? emailController.text.trim();

                                    setModalState(() {
                                      localError = null;
                                      isSubmitting = true;
                                    });

                                    try {
                                      await AuthService.instance.updateProfile(
                                        name: name,
                                        email: userEmail,
                                        mobile: mobile,
                                        gender: selectedGender,
                                      );
                                      HapticFeedback.lightImpact();
                                    } catch (e) {
                                      setModalState(() {
                                        localError = e.toString().replaceFirst('Exception: ', '');
                                        isSubmitting = false;
                                      });
                                      return;
                                    }

                                    if (sheetCtx.mounted) {
                                      Navigator.of(sheetCtx).pop();
                                    }
                                    if (parentContext.mounted) {
                                      _showFeedbackSnackBar(parentContext, 'Profile updated successfully!');
                                    }
                                  },
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 180),
                              child: isSubmitting
                                  ? SizedBox(
                                      key: const ValueKey('profile_spinner'),
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: theme.colors.primaryForeground,
                                      ),
                                    )
                                  : const Row(
                                      key: ValueKey('profile_content'),
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Icon(FLucideIcons.check, size: 16),
                                        SizedBox(width: 6),
                                        Text(
                                          'Save Profile Changes',
                                          style: TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: -0.2,
                                          ),
                                        ),
                                      ],
                                    ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showUpdatePinDrawer(BuildContext context) {
    final parentContext = context;
    final theme = context.theme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currentPinController = TextEditingController();
    final newPinController = TextEditingController();
    final confirmPinController = TextEditingController();
    bool obscureCurrent = true;
    bool obscureNew = true;
    bool obscureConfirm = true;
    String? localError;
    bool isSubmitting = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final bottomInset = MediaQuery.viewInsetsOf(sheetCtx).bottom;
            return Container(
              decoration: BoxDecoration(
                color: theme.colors.card,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border(
                  top: BorderSide(
                    color: isDark ? const Color(0xFF2E323B) : const Color(0xFFE2E8F0),
                    width: 1.2,
                  ),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 24,
                    offset: const Offset(0, -6),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, 10, 20, bottomInset + 18),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Smooth Drag Handle
                        Center(
                          child: Container(
                            width: 38,
                            height: 4,
                            margin: const EdgeInsets.only(bottom: 14),
                            decoration: BoxDecoration(
                              color: theme.colors.mutedForeground.withValues(alpha: 0.3),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),

                        // Smooth App Logo Emblem
                        Center(
                          child: Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              color: theme.colors.primary.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: theme.colors.primary.withValues(alpha: 0.4),
                                width: 1.2,
                              ),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.asset(
                                'assets/icons/app_icon.png',
                                width: 40,
                                height: 40,
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) => Icon(
                                  FLucideIcons.lock,
                                  size: 22,
                                  color: theme.colors.primary,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),

                        // Drawer Title & Subtitle
                        Text(
                          'Update Security PIN',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                            color: theme.colors.foreground,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Enter your current PIN and choose a new 6-digit PIN',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            color: theme.colors.mutedForeground,
                          ),
                        ),
                        const SizedBox(height: 18),

                        // Error Banner
                        if (localError != null) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: theme.colors.destructive.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: theme.colors.destructive.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(FLucideIcons.alertCircle, size: 16, color: theme.colors.destructive),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    localError!,
                                    style: TextStyle(fontSize: 11.5, color: theme.colors.destructive),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],

                        // Input Box 1: Current 6-Digit PIN
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Current 6-Digit PIN',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: theme.colors.foreground,
                              ),
                            ),
                            GestureDetector(
                              onTap: () => setModalState(() => obscureCurrent = !obscureCurrent),
                              child: Text(
                                obscureCurrent ? 'Show' : 'Hide',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: theme.colors.mutedForeground,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        PinInputBoxes(
                          controller: currentPinController,
                          obscureText: obscureCurrent,
                        ),
                        const SizedBox(height: 14),

                        // Input Box 2: New 6-Digit PIN
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'New 6-Digit PIN',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: theme.colors.foreground,
                              ),
                            ),
                            GestureDetector(
                              onTap: () => setModalState(() => obscureNew = !obscureNew),
                              child: Text(
                                obscureNew ? 'Show' : 'Hide',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: theme.colors.mutedForeground,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        PinInputBoxes(
                          controller: newPinController,
                          obscureText: obscureNew,
                        ),
                        const SizedBox(height: 14),

                        // Input Box 3: Confirm New PIN
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Confirm New PIN',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: theme.colors.foreground,
                              ),
                            ),
                            GestureDetector(
                              onTap: () => setModalState(() => obscureConfirm = !obscureConfirm),
                              child: Text(
                                obscureConfirm ? 'Show' : 'Hide',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: theme.colors.mutedForeground,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        PinInputBoxes(
                          controller: confirmPinController,
                          obscureText: obscureConfirm,
                        ),
                        const SizedBox(height: 22),

                        // Action Button
                        SizedBox(
                          height: 46,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: theme.colors.primary,
                              foregroundColor: theme.colors.primaryForeground,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(23),
                              ),
                            ),
                            onPressed: isSubmitting
                                ? null
                                : () async {
                                    final oldPin = currentPinController.text.trim();
                                    final newPin = newPinController.text.trim();
                                    final confirm = confirmPinController.text.trim();

                                    if (oldPin.length != 6) {
                                      setModalState(() => localError = 'Current PIN must be 6 digits');
                                      return;
                                    }
                                    if (newPin.length != 6) {
                                      setModalState(() => localError = 'New PIN must be exactly 6 digits');
                                      return;
                                    }
                                    if (newPin != confirm) {
                                      setModalState(() => localError = 'New PIN and confirmation do not match');
                                      return;
                                    }

                                    final confirmed = await showUpdateConfirmationDialog(
                                      sheetCtx,
                                      title: 'Update Security PIN?',
                                      message: 'Are you sure you want to change your 6-digit security PIN?',
                                    );
                                    if (!confirmed) return;

                                    setModalState(() {
                                      localError = null;
                                      isSubmitting = true;
                                    });

                                    try {
                                      await AuthService.instance.updatePin(oldPin: oldPin, newPin: newPin);
                                      HapticFeedback.lightImpact();
                                    } catch (e) {
                                      setModalState(() {
                                        localError = e.toString().replaceFirst('Exception: ', '');
                                        isSubmitting = false;
                                      });
                                      return;
                                    }

                                    if (sheetCtx.mounted) {
                                      Navigator.of(sheetCtx).pop();
                                    }
                                    if (parentContext.mounted) {
                                      _showFeedbackSnackBar(parentContext, 'Security PIN successfully updated!');
                                    }
                                  },
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 180),
                              child: isSubmitting
                                  ? SizedBox(
                                      key: const ValueKey('pin_spinner'),
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: theme.colors.primaryForeground,
                                      ),
                                    )
                                  : const Row(
                                      key: ValueKey('pin_content'),
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          'Save New PIN',
                                          style: TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: -0.2,
                                          ),
                                        ),
                                        SizedBox(width: 6),
                                        Icon(FLucideIcons.arrowRight, size: 15),
                                      ],
                                    ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ListenableBuilder(
      listenable: AuthService.instance,
      builder: (context, _) {
        final user = AuthService.instance.currentUser;
        final displayName = user?.name ?? 'Alex Morgan';
        final displayEmail = user?.email ?? 'alex.morgan@example.com';
        final displayMobile = user?.mobile ?? '+91 9876543210';
        final initials = displayName.trim().isNotEmpty
            ? displayName.trim().split(' ').map((e) => e.isNotEmpty ? e[0] : '').take(2).join().toUpperCase()
            : 'AM';

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
          children: [
            // User Profile Header Card with Quick Edit Action
            FCard(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    _GenderAvatar(
                      gender: user?.gender,
                      initials: initials,
                      size: 48,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.cardStyle.titleTextStyle.copyWith(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            displayEmail,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.cardStyle.subtitleTextStyle.copyWith(fontSize: 11.5),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            displayMobile,
                            style: TextStyle(
                              fontSize: 11,
                              color: theme.colors.mutedForeground,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          if (user?.gender != null && user!.gender!.isNotEmpty && user.gender != 'Not Specified') ...[
                            const SizedBox(height: 2),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                              decoration: BoxDecoration(
                                color: theme.colors.primary.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                user.gender!,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w600,
                                  color: theme.colors.primary,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _showEditProfileDrawer(context),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: theme.colors.primary.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(
                            color: theme.colors.primary.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(FLucideIcons.userPen, size: 12, color: theme.colors.primary),
                            const SizedBox(width: 4),
                            Text(
                              'Edit',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: theme.colors.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),

            // Highlight Card: Invite Friends Option
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    theme.colors.primary.withValues(alpha: 0.18),
                    theme.colors.primary.withValues(alpha: 0.05),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: theme.colors.primary.withValues(alpha: 0.35),
                  width: 1.1,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: theme.colors.primary,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      FLucideIcons.gift,
                      size: 16,
                      color: theme.colors.primaryForeground,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Invite Friends & Family',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: theme.colors.foreground,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Share SecureVault with friends',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: theme.colors.mutedForeground,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: theme.colors.primary,
                      foregroundColor: theme.colors.primaryForeground,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      elevation: 0,
                    ),
                    icon: const Icon(FLucideIcons.share2, size: 13),
                    label: const Text(
                      'Share Now',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                    ),
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      Share.share(
                        'Track spending, manage budgets, and stay in control with SecureVault! Download now: https://play.google.com/store',
                        subject: 'SecureVault',
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Section: Personal Profile Details
            Text(
              'Account & Profile',
              style: theme.typography.body.lg.copyWith(
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
                color: theme.colors.foreground,
              ),
            ),
            const SizedBox(height: 5),

            _SettingsRow(
              icon: FLucideIcons.userPen,
              title: 'Edit Profile Information',
              subtitle: 'Update your name, email, mobile & gender',
              onTap: () => _showEditProfileDrawer(context),
            ),
            const SizedBox(height: 12),

            // Section: Security & Credentials
            Text(
              'Security & Credentials',
              style: theme.typography.body.lg.copyWith(
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
                color: theme.colors.foreground,
              ),
            ),
            const SizedBox(height: 5),

            // Update PIN Option
            _SettingsRow(
              icon: FLucideIcons.keyRound,
              title: 'Update Security PIN',
              subtitle: 'Change your 6-digit authentication PIN',
              onTap: () => _showUpdatePinDrawer(context),
            ),
            const SizedBox(height: 12),

            // Section: Data & Privacy Options
            Text(
              'Data & Privacy Options',
              style: theme.typography.body.lg.copyWith(
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
                color: theme.colors.foreground,
              ),
            ),
            const SizedBox(height: 5),

            // Privacy Policy & Data Protection Option
            _SettingsRow(
              icon: FLucideIcons.lockKeyhole,
              title: 'Privacy & Security Policy',
              subtitle: 'Zero-knowledge encryption & local privacy',
              onTap: () {
                HapticFeedback.lightImpact();
                Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (context) => const PrivacyPolicyScreen(),
                  ),
                );
              },
            ),
            const SizedBox(height: 12),

            // Section: Appearance & Currency
            Text(
              'Preferences & Appearance',
              style: theme.typography.body.lg.copyWith(
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
                color: theme.colors.foreground,
              ),
            ),
            const SizedBox(height: 5),

            // Currency Configuration
            _SettingsRow(
              icon: FLucideIcons.badgeIndianRupee,
              title: 'Primary Currency',
              subtitle: 'Indian Rupee (INR)',
              value: '\u20B9',
            ),
            const SizedBox(height: 5),

            // Theme Switcher Card
            FCard(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(FLucideIcons.palette, size: 16, color: theme.colors.primary),
                        const SizedBox(width: 8),
                        Text(
                          'App Theme',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: theme.colors.foreground,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ValueListenableBuilder<ThemeMode>(
                      valueListenable: MyApp.themeModeNotifier,
                      builder: (context, currentMode, _) {
                        return Row(
                          children: [
                            Expanded(
                              child: FButton(
                                variant: currentMode == ThemeMode.light
                                    ? FButtonVariant.primary
                                    : FButtonVariant.outline,
                                size: FButtonSizeVariant.sm,
                                onPress: () => MyApp.themeModeNotifier.value = ThemeMode.light,
                                child: const Text('Light'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: FButton(
                                variant: currentMode == ThemeMode.dark
                                    ? FButtonVariant.primary
                                    : FButtonVariant.outline,
                                size: FButtonSizeVariant.sm,
                                onPress: () => MyApp.themeModeNotifier.value = ThemeMode.dark,
                                child: const Text('Dark'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: FButton(
                                variant: currentMode == ThemeMode.system
                                    ? FButtonVariant.primary
                                    : FButtonVariant.outline,
                                size: FButtonSizeVariant.sm,
                                onPress: () => MyApp.themeModeNotifier.value = ThemeMode.system,
                                child: const Text('System'),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Section: Simple Sign Out
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.lightImpact();
                AuthService.instance.logout();
              },
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 13),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF26181A) : const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: const Color(0xFFEF4444).withValues(alpha: 0.35),
                  ),
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(FLucideIcons.logOut, size: 16, color: Color(0xFFEF4444)),
                    SizedBox(width: 8),
                    Text(
                      'Sign Out',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFEF4444),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
          ],
        );
      },
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.title,
    this.value,
    this.subtitle,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String? value;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;

    return FCard(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: theme.colors.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 16, color: theme.colors.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.typography.body.md.copyWith(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: theme.colors.foreground,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 1),
                      Text(
                        subtitle!,
                        style: theme.cardStyle.subtitleTextStyle.copyWith(fontSize: 11),
                      ),
                    ],
                  ],
                ),
              ),
              if (value != null)
                Text(
                  value!,
                  style: theme.cardStyle.subtitleTextStyle.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              if (onTap != null) ...[
                const SizedBox(width: 6),
                Icon(
                  FLucideIcons.chevronRight,
                  size: 16,
                  color: theme.colors.mutedForeground,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Vector-illustrated avatar that adapts dynamically to the selected gender.
class _GenderAvatar extends StatelessWidget {
  const _GenderAvatar({
    super.key,
    required this.gender,
    required this.initials,
    this.size = 48,
    this.showBorderRing = false,
  });

  final String? gender;
  final String initials;
  final double size;
  final bool showBorderRing;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final normalized = (gender ?? '').trim().toLowerCase();

    final List<Color> gradientColors;
    final Color ringColor;
    if (normalized == 'male') {
      gradientColors = const [Color(0xFF4F46E5), Color(0xFF2563EB)];
      ringColor = const Color(0xFF60A5FA);
    } else if (normalized == 'female') {
      gradientColors = const [Color(0xFF9333EA), Color(0xFFEC4899)];
      ringColor = const Color(0xFFF472B6);
    } else if (normalized == 'other') {
      gradientColors = const [Color(0xFF7C3AED), Color(0xFF14B8A6)];
      ringColor = const Color(0xFF2DD4BF);
    } else {
      gradientColors = [
        theme.colors.primary,
        Color.alphaBlend(Colors.black.withValues(alpha: 0.25), theme.colors.primary),
      ];
      ringColor = theme.colors.primary;
    }

    final isSilhouette = normalized == 'male' || normalized == 'female' || normalized == 'other';

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: gradientColors,
        ),
        border: Border.all(
          color: ringColor.withValues(alpha: showBorderRing ? 0.65 : 0.35),
          width: showBorderRing ? 2.0 : 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: gradientColors.first.withValues(alpha: showBorderRing ? 0.32 : 0.20),
            blurRadius: showBorderRing ? 14 : 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipOval(
        child: isSilhouette
            ? CustomPaint(
                size: Size.square(size),
                painter: _GenderAvatarPainter(gender: normalized),
              )
            : Center(
                child: Text(
                  initials,
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: size * 0.32,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
      ),
    );
  }
}

class _GenderAvatarPainter extends CustomPainter {
  const _GenderAvatarPainter({required this.gender});

  final String gender;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final bodyPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.94)
      ..style = PaintingStyle.fill;
    final shadePaint = Paint()
      ..color = const Color(0xFFE2E8F0)
      ..style = PaintingStyle.fill;
    final accentPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.6)
      ..style = PaintingStyle.fill;

    if (gender == 'male') {
      // Shoulders / collared shirt torso
      final torso = Path()
        ..moveTo(w * 0.16, h * 1.04)
        ..quadraticBezierTo(w * 0.20, h * 0.68, w * 0.50, h * 0.68)
        ..quadraticBezierTo(w * 0.80, h * 0.68, w * 0.84, h * 1.04)
        ..close();
      canvas.drawPath(torso, bodyPaint);

      // Subtle V-collar cutout shadow
      final collar = Path()
        ..moveTo(w * 0.40, h * 0.69)
        ..lineTo(w * 0.50, h * 0.81)
        ..lineTo(w * 0.60, h * 0.69)
        ..close();
      canvas.drawPath(collar, shadePaint);

      // Head
      canvas.drawCircle(Offset(w * 0.50, h * 0.42), w * 0.17, bodyPaint);

      // Short stylized hair cap
      final hair = Path()
        ..moveTo(w * 0.33, h * 0.40)
        ..quadraticBezierTo(w * 0.34, h * 0.21, w * 0.52, h * 0.21)
        ..quadraticBezierTo(w * 0.69, h * 0.22, w * 0.67, h * 0.39)
        ..quadraticBezierTo(w * 0.56, h * 0.29, w * 0.33, h * 0.40)
        ..close();
      canvas.drawPath(hair, accentPaint);
    } else if (gender == 'female') {
      // Flowing back hair silhouette behind head & shoulders
      final hairBack = Path()
        ..moveTo(w * 0.27, h * 0.66)
        ..quadraticBezierTo(w * 0.26, h * 0.20, w * 0.50, h * 0.19)
        ..quadraticBezierTo(w * 0.74, h * 0.20, w * 0.73, h * 0.66)
        ..quadraticBezierTo(w * 0.66, h * 0.60, w * 0.64, h * 0.50)
        ..lineTo(w * 0.36, h * 0.50)
        ..quadraticBezierTo(w * 0.34, h * 0.60, w * 0.27, h * 0.66)
        ..close();
      canvas.drawPath(hairBack, accentPaint);

      // Rounded shoulders
      final torso = Path()
        ..moveTo(w * 0.20, h * 1.04)
        ..quadraticBezierTo(w * 0.24, h * 0.69, w * 0.50, h * 0.69)
        ..quadraticBezierTo(w * 0.76, h * 0.69, w * 0.80, h * 1.04)
        ..close();
      canvas.drawPath(torso, bodyPaint);

      // Head
      canvas.drawCircle(Offset(w * 0.50, h * 0.43), w * 0.16, bodyPaint);
    } else {
      // 'other': Clean modern silhouette + 4-point sparkle accent
      final torso = Path()
        ..moveTo(w * 0.18, h * 1.04)
        ..quadraticBezierTo(w * 0.22, h * 0.68, w * 0.50, h * 0.68)
        ..quadraticBezierTo(w * 0.78, h * 0.68, w * 0.82, h * 1.04)
        ..close();
      canvas.drawPath(torso, bodyPaint);

      canvas.drawCircle(Offset(w * 0.50, h * 0.42), w * 0.165, bodyPaint);

      // 4-point sparkle star top-right
      final sx = w * 0.74;
      final sy = h * 0.26;
      final sr = w * 0.08;
      final sparkle = Path()
        ..moveTo(sx, sy - sr)
        ..quadraticBezierTo(sx, sy, sx + sr, sy)
        ..quadraticBezierTo(sx, sy, sx, sy + sr)
        ..quadraticBezierTo(sx, sy, sx - sr, sy)
        ..quadraticBezierTo(sx, sy, sx, sy - sr)
        ..close();
      canvas.drawPath(sparkle, accentPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _GenderAvatarPainter oldDelegate) =>
      oldDelegate.gender != gender;
}
