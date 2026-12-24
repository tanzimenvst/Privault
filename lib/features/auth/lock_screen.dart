import 'package:material_ui/material_ui.dart';

import '../../core/state/vault_controller.dart';
import '../../core/theme/app_theme.dart';

class LockScreen extends StatefulWidget {
  final VaultController controller;

  const LockScreen({super.key, required this.controller});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final _pinCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _pinFocus = FocusNode();

  bool _usePassphraseMode = false;
  bool _obscurePass = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // On Android, automatically prompt fingerprint unlock on opening the app!
    if (widget.controller.isAndroid && widget.controller.biometricEnabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _unlockBiometric();
      });
    } else if (widget.controller.isWindows && !widget.controller.pinConfigured) {
      _usePassphraseMode = true;
    } else if (widget.controller.isAndroid &&
        !widget.controller.biometricEnabled) {
      _usePassphraseMode = true;
    }
  }

  @override
  void dispose() {
    _pinCtrl.dispose();
    _passCtrl.dispose();
    _pinFocus.dispose();
    super.dispose();
  }

  Future<void> _unlockBiometric() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final res = await widget.controller.unlockWithBiometrics();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!res.success) _error = res.errorMessage;
    });
  }

  Future<void> _unlockPin() async {
    final pin = _pinCtrl.text.trim();
    if (pin.length < 4) {
      setState(() => _error = 'Enter your 4–8 digit PIN.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final res = await widget.controller.unlockWithPin(pin);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!res.success) {
        _error = res.errorMessage;
        _pinCtrl.clear();
      }
    });
  }

  Future<void> _unlockPassphrase() async {
    final pass = _passCtrl.text;
    if (pass.isEmpty) {
      setState(() => _error = 'Enter your Master Passphrase.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final res = await widget.controller.unlockWithPassphrase(pass);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!res.success) _error = res.errorMessage;
    });
  }

  void _appendPinDigit(String digit) {
    if (_busy || _pinCtrl.text.length >= 8) return;
    setState(() {
      _pinCtrl.text += digit;
      _error = null;
    });
  }

  void _backspacePin() {
    if (_busy || _pinCtrl.text.isEmpty) return;
    setState(() {
      _pinCtrl.text = _pinCtrl.text.substring(0, _pinCtrl.text.length - 1);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isAndroidBio =
        widget.controller.isAndroid && widget.controller.biometricEnabled;
    final isWindowsPin =
        widget.controller.isWindows && widget.controller.pinConfigured;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: Image.asset(
                            'Icon.png',
                            width: 72,
                            height: 72,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Privault Locked',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _usePassphraseMode
                            ? 'Enter your Master Passphrase to decrypt the vault'
                            : (isAndroidBio
                                ? 'Touch the fingerprint sensor to open your vault'
                                : 'Enter your PIN to unlock Privault'),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 24),

                      // 1. Android Fingerprint Unlock
                      if (!_usePassphraseMode && isAndroidBio) ...[
                        Center(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(48),
                            onTap: _busy ? null : _unlockBiometric,
                            child: Container(
                              width: 96,
                              height: 96,
                              decoration: BoxDecoration(
                                color: AppTheme.navyPrimary.withValues(alpha: 0.12),
                                shape: BoxShape.circle,
                              ),
                              child: _busy
                                  ? const Padding(
                                      padding: EdgeInsets.all(28),
                                      child: CircularProgressIndicator(),
                                    )
                                  : Icon(
                                      Icons.fingerprint_rounded,
                                      size: 56,
                                      color: theme.colorScheme.primary,
                                    ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        FilledButton.icon(
                          onPressed: _busy ? null : _unlockBiometric,
                          icon: const Icon(Icons.fingerprint_rounded),
                          label: const Text('Unlock with Fingerprint'),
                        ),
                      ],

                      // 2. Windows PIN Unlock
                      if (!_usePassphraseMode && isWindowsPin) ...[
                        TextField(
                          controller: _pinCtrl,
                          focusNode: _pinFocus,
                          autofocus: true,
                          obscureText: true,
                          enabled: !_busy,
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 22,
                            letterSpacing: 10,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLength: 8,
                          onSubmitted: (_) => _unlockPin(),
                          decoration: const InputDecoration(
                            hintText: '••••',
                            counterText: '',
                          ),
                        ),
                        const SizedBox(height: 16),
                        _buildPinKeypad(theme),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _busy ? null : _unlockPin,
                          icon: _busy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.lock_open_rounded),
                          label: Text(_busy ? 'Unlocking...' : 'Unlock Vault'),
                        ),
                      ],

                      // 3. Master Passphrase Fallback
                      if (_usePassphraseMode) ...[
                        TextField(
                          controller: _passCtrl,
                          autofocus: true,
                          obscureText: _obscurePass,
                          enabled: !_busy,
                          onSubmitted: (_) => _unlockPassphrase(),
                          decoration: InputDecoration(
                            labelText: 'Master Passphrase',
                            prefixIcon: const Icon(Icons.key_rounded),
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscurePass
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                              onPressed: () =>
                                  setState(() => _obscurePass = !_obscurePass),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _busy ? null : _unlockPassphrase,
                          icon: _busy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.lock_open_rounded),
                          label: Text(_busy ? 'Decrypting...' : 'Unlock Vault'),
                        ),
                      ],

                      if (_error != null) ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppTheme.crimsonDanger.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: AppTheme.crimsonDanger),
                          ),
                        ),
                      ],

                      if (isAndroidBio || isWindowsPin) ...[
                        const SizedBox(height: 14),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => setState(() {
                                    _usePassphraseMode = !_usePassphraseMode;
                                    _error = null;
                                  }),
                          child: Text(
                            _usePassphraseMode
                                ? (isAndroidBio
                                    ? 'Use Fingerprint Instead'
                                    : 'Use PIN Instead')
                                : 'Use Master Passphrase Instead',
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPinKeypad(ThemeData theme) {
    final rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['C', '0', '⌫'],
    ];
    return Column(
      children: rows.map((row) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: row.map((key) {
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: _busy
                        ? null
                        : () {
                            if (key == 'C') {
                              setState(() => _pinCtrl.clear());
                            } else if (key == '⌫') {
                              _backspacePin();
                            } else {
                              _appendPinDigit(key);
                            }
                          },
                    child: Text(
                      key,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        );
      }).toList(),
    );
  }
}
