import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../main.dart';
import '../mobile_dashboard_shell.dart';
import '../theme/racing_theme.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late AnimationController _glowController;
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    _glowController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    _startSequence();
  }

  @override
  void dispose() {
    _glowController.dispose();
    super.dispose();
  }

  void _navigateToShell() {
    if (_navigated || !mounted) return;
    _navigated = true;
    final bool isDesktop = kIsWeb || Platform.isWindows || Platform.isMacOS || Platform.isLinux;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 350),
        pageBuilder: (context, animation, secondaryAnimation) {
          return FadeTransition(
            opacity: animation,
            child: isDesktop ? const MainDashboardShell() : const MobileDashboardShell(),
          );
        },
      ),
    );
  }

  void _startSequence() async {
    await Future.delayed(const Duration(milliseconds: 1850));
    _navigateToShell();
  }

  @override
  Widget build(BuildContext context) {
    final accent = RacingTheme.primaryAccent;
    return GestureDetector(
      onTap: _navigateToShell,
      child: Scaffold(
        backgroundColor: RacingTheme.background,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedBuilder(
                  animation: _glowController,
                  builder: (context, child) {
                    final glowOpacity = 0.14 + (_glowController.value * 0.28);
                    return Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: accent.withValues(alpha: glowOpacity),
                            blurRadius: 44,
                            spreadRadius: 6,
                          ),
                        ],
                      ),
                      child: child,
                    );
                  },
                  child: Image.asset(
                    'assets/images/team_logo.png',
                    width: 170,
                    height: 170,
                    fit: BoxFit.contain,
                    errorBuilder: (c, e, s) => Icon(Icons.speed, size: 96, color: accent),
                  ),
                )
                    .animate()
                    .fadeIn(duration: 500.ms)
                    .scale(
                      begin: const Offset(0.75, 0.75),
                      end: const Offset(1.0, 1.0),
                      duration: 600.ms,
                      curve: Curves.easeOutBack,
                    ),
                const SizedBox(height: 32),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'TEAM ARION',
                    style: TextStyle(
                      color: RacingTheme.textPrimary,
                      fontSize: 40,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 10,
                    ),
                  ).animate().fadeIn(delay: 250.ms, duration: 400.ms).slideY(begin: 0.2, end: 0),
                ),
                const SizedBox(height: 12),
                Text(
                  'DAQ DASHBOARD',
                  style: TextStyle(
                    color: accent,
                    fontSize: 16,
                    fontFamily: 'JetBrains Mono',
                    fontWeight: FontWeight.bold,
                    letterSpacing: 4,
                  ),
                ).animate().fadeIn(delay: 450.ms, duration: 350.ms),
                const SizedBox(height: 8),
                Text(
                  'AR27 · TELEMETRY & PIT SYNC',
                  style: TextStyle(
                    color: RacingTheme.textMuted,
                    fontSize: 12,
                    letterSpacing: 2.0,
                  ),
                ).animate().fadeIn(delay: 600.ms, duration: 350.ms),
                const SizedBox(height: 32),
                SizedBox(
                  width: 240,
                  height: 3,
                  child: Stack(
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          color: RacingTheme.border.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      Container(
                        decoration: BoxDecoration(
                          color: accent,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ).animate().scaleX(
                            begin: 0,
                            end: 1,
                            alignment: Alignment.centerLeft,
                            delay: 450.ms,
                            duration: 1150.ms,
                            curve: Curves.easeInOut,
                          ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Tap anywhere to skip',
                  style: TextStyle(color: RacingTheme.textMuted.withValues(alpha: 0.7), fontSize: 11),
                ).animate().fadeIn(delay: 800.ms),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
