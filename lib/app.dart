import 'package:material_ui/material_ui.dart';

import 'core/state/vault_controller.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/lock_screen.dart';
import 'features/auth/onboarding_screen.dart';
import 'features/vault/vault_home_screen.dart';

class PrivaultApp extends StatefulWidget {
  final VaultController controller;

  const PrivaultApp({super.key, required this.controller});

  @override
  State<PrivaultApp> createState() => _PrivaultAppState();
}

class _PrivaultAppState extends State<PrivaultApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Auto-lock on Android whenever the user leaves/backgrounds Privault
    // (unless temporarily suspended for in-app Google Sign-In or file picker).
    if (widget.controller.isAndroid &&
        widget.controller.isUnlocked &&
        !widget.controller.suspendBackgroundLock &&
        (state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden)) {
      widget.controller.lockVault();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => widget.controller.recordUserActivity(),
          child: MaterialApp(
            title: 'Privault',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: widget.controller.themeMode,
            home: _buildHome(),
          ),
        );
      },
    );
  }

  Widget _buildHome() {
    if (!widget.controller.initialized) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Image.asset('Icon.png', width: 76, height: 76),
              ),
              const SizedBox(height: 18),
              const CircularProgressIndicator(),
            ],
          ),
        ),
      );
    }

    if (!widget.controller.vaultExists) {
      return OnboardingScreen(controller: widget.controller);
    }

    if (!widget.controller.isUnlocked) {
      return LockScreen(controller: widget.controller);
    }

    return VaultHomeScreen(controller: widget.controller);
  }
}
