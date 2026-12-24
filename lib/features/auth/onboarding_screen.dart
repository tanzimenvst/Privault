import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/crypto/vault_crypto.dart';
import '../../core/state/vault_controller.dart';
import '../../core/theme/app_theme.dart';

class OnboardingScreen extends StatefulWidget {
  final VaultController controller;

  const OnboardingScreen({super.key, required this.controller});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  bool _isRestoreMode = false;
  Uint8List? _selectedRestoreBytes;
  String? _selectedFileLabel;

  final _passphraseCtrl = TextEditingController();
  final _confirmPassCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  final _confirmPinCtrl = TextEditingController();

  bool _obscurePass = true;
  bool _enableBiometric = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _passphraseCtrl.dispose();
    _confirmPassCtrl.dispose();
    _pinCtrl.dispose();
    _confirmPinCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickRestoreFile() async {
    final bytes = await widget.controller.externalBackup.pickEncryptedVaultFile();
    if (bytes == null) return;
    if (!VaultCrypto.isPrivaultFile(bytes)) {
      setState(() => _error = 'Selected file is not a valid .privault backup.');
      return;
    }
    setState(() {
      _selectedRestoreBytes = bytes;
      _selectedFileLabel =
          'Encrypted backup loaded (${(bytes.length / 1024).toStringAsFixed(1)} KB)';
      _error = null;
    });
  }

  Future<void> _submit() async {
    final pass = _passphraseCtrl.text;
    final confirmPass = _confirmPassCtrl.text;
    final pin = _pinCtrl.text.trim();
    final confirmPin = _confirmPinCtrl.text.trim();

    if (_isRestoreMode && _selectedRestoreBytes == null) {
      setState(() => _error = 'Please select your encrypted .privault file.');
      return;
    }
    if (pass.length < 8) {
      setState(() => _error = 'Master Passphrase must be at least 8 characters.');
      return;
    }
    if (!_isRestoreMode && pass != confirmPass) {
      setState(() => _error = 'Master Passphrases do not match.');
      return;
    }
    if (widget.controller.isWindows) {
      if (pin.length < 4 || pin.length > 8 || int.tryParse(pin) == null) {
        setState(() => _error = 'Please enter a 4 to 8 digit PIN for Windows unlock.');
        return;
      }
      if (pin != confirmPin) {
        setState(() => _error = 'PINs do not match.');
        return;
      }
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      if (_isRestoreMode) {
        await widget.controller.onboardingRestoreFromFile(
          encryptedBytes: _selectedRestoreBytes!,
          masterPassphrase: pass,
          pin: widget.controller.isWindows ? pin : null,
          enableBiometrics: widget.controller.isAndroid &&
              widget.controller.biometricAvailable &&
              _enableBiometric,
        );
      } else {
        await widget.controller.createNewVault(
          masterPassphrase: pass,
          pin: widget.controller.isWindows ? pin : null,
          enableBiometrics: widget.controller.isAndroid &&
              widget.controller.biometricAvailable &&
              _enableBiometric,
        );
      }
    } on VaultCryptoException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Setup failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isWindows = widget.controller.isWindows;
    final isAndroid = widget.controller.isAndroid;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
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
                        'Welcome to Privault',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        isAndroid
                            ? 'End-to-end encrypted personal vault with Fingerprint unlock.'
                            : 'End-to-end encrypted personal vault with PIN unlock.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 22),
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(
                            value: false,
                            icon: Icon(Icons.add_moderator_outlined),
                            label: Text('New Vault'),
                          ),
                          ButtonSegment(
                            value: true,
                            icon: Icon(Icons.upload_file_rounded),
                            label: Text('Restore .privault'),
                          ),
                        ],
                        selected: {_isRestoreMode},
                        onSelectionChanged: _busy
                            ? null
                            : (s) => setState(() {
                                  _isRestoreMode = s.first;
                                  _error = null;
                                }),
                      ),
                      const SizedBox(height: 20),
                      if (_isRestoreMode) ...[
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _pickRestoreFile,
                          icon: const Icon(Icons.folder_open_rounded),
                          label: Text(
                            _selectedFileLabel ?? 'Select .privault Backup File',
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      TextField(
                        controller: _passphraseCtrl,
                        obscureText: _obscurePass,
                        enabled: !_busy,
                        decoration: InputDecoration(
                          labelText: 'Master Passphrase',
                          helperText: _isRestoreMode
                              ? 'Enter the passphrase that encrypted this backup'
                              : 'Used to encrypt backups & sync across Phone and Laptop',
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
                      if (!_isRestoreMode) ...[
                        const SizedBox(height: 14),
                        TextField(
                          controller: _confirmPassCtrl,
                          obscureText: _obscurePass,
                          enabled: !_busy,
                          decoration: const InputDecoration(
                            labelText: 'Confirm Master Passphrase',
                            prefixIcon: Icon(Icons.check_circle_outline),
                          ),
                        ),
                      ],
                      if (isWindows) ...[
                        const SizedBox(height: 18),
                        const Divider(),
                        const SizedBox(height: 12),
                        Text(
                          'Laptop Quick Unlock PIN',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _pinCtrl,
                          obscureText: true,
                          enabled: !_busy,
                          keyboardType: TextInputType.number,
                          maxLength: 8,
                          decoration: const InputDecoration(
                            labelText: 'Create PIN (4–8 digits)',
                            prefixIcon: Icon(Icons.pin_rounded),
                            counterText: '',
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _confirmPinCtrl,
                          obscureText: true,
                          enabled: !_busy,
                          keyboardType: TextInputType.number,
                          maxLength: 8,
                          decoration: const InputDecoration(
                            labelText: 'Confirm PIN',
                            prefixIcon: Icon(Icons.pin_outlined),
                            counterText: '',
                          ),
                        ),
                      ],
                      if (isAndroid && widget.controller.biometricAvailable) ...[
                        const SizedBox(height: 14),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _enableBiometric,
                          onChanged: _busy
                              ? null
                              : (v) => setState(() => _enableBiometric = v),
                          secondary: const Icon(
                            Icons.fingerprint_rounded,
                            color: AppTheme.navyPrimary,
                          ),
                          title: const Text('Require Fingerprint Unlock'),
                          subtitle: const Text(
                            'Unlock Privault immediately with your fingerprint',
                          ),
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
                            style: const TextStyle(color: AppTheme.crimsonDanger),
                          ),
                        ),
                      ],
                      const SizedBox(height: 22),
                      FilledButton.icon(
                        onPressed: _busy ? null : _submit,
                        icon: _busy
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Icon(
                                _isRestoreMode
                                    ? Icons.lock_open_rounded
                                    : Icons.shield_rounded,
                              ),
                        label: Text(
                          _busy
                              ? 'Securing Vault (Argon2id)...'
                              : (_isRestoreMode
                                  ? 'Decrypt & Restore Vault'
                                  : 'Create Encrypted Vault'),
                        ),
                      ),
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
}
