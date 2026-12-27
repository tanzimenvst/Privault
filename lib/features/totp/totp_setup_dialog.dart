import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/crypto/totp_engine.dart';
import '../../core/state/vault_controller.dart';
import '../../core/theme/app_theme.dart';
import 'qr_scanner_screen.dart';

class TotpSetupResult {
  final String label;
  final TotpConfig config;

  const TotpSetupResult({
    required this.label,
    required this.config,
  });
}

/// Dialog supporting both Android QR Code scanning and manual Base32 / otpauth://
/// URI enrollment with configurable RFC 6238 algorithm, digits, and period.
Future<TotpSetupResult?> showTotpSetupDialog(
  BuildContext context, {
  required VaultController controller,
  String initialLabel = '2FA Authenticator',
  String initialRawValue = '',
}) {
  return showDialog<TotpSetupResult>(
    context: context,
    builder: (ctx) => _TotpSetupDialog(
      controller: controller,
      initialLabel: initialLabel,
      initialRawValue: initialRawValue,
    ),
  );
}

class _TotpSetupDialog extends StatefulWidget {
  final VaultController controller;
  final String initialLabel;
  final String initialRawValue;

  const _TotpSetupDialog({
    required this.controller,
    required this.initialLabel,
    required this.initialRawValue,
  });

  @override
  State<_TotpSetupDialog> createState() => _TotpSetupDialogState();
}

class _TotpSetupDialogState extends State<_TotpSetupDialog> {
  late final TextEditingController _labelCtrl;
  late final TextEditingController _secretCtrl;
  TotpAlgorithm _algorithm = TotpAlgorithm.sha1;
  int _digits = 6;
  int _period = 30;
  String _issuer = '';
  String _account = '';
  String? _error;
  Timer? _previewTicker;

  @override
  void initState() {
    super.initState();
    _labelCtrl = TextEditingController(text: widget.initialLabel);
    final parsed = TotpConfig.tryParse(widget.initialRawValue);
    if (parsed != null) {
      _secretCtrl = TextEditingController(text: parsed.secret);
      _algorithm = parsed.algorithm;
      _digits = parsed.digits;
      _period = parsed.period;
      _issuer = parsed.issuer;
      _account = parsed.account;
    } else {
      _secretCtrl = TextEditingController(text: widget.initialRawValue);
    }
    _previewTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _previewTicker?.cancel();
    _labelCtrl.dispose();
    _secretCtrl.dispose();
    super.dispose();
  }

  void _onSecretInputChanged(String raw) {
    setState(() => _error = null);
    if (raw.trim().toLowerCase().startsWith('otpauth://')) {
      final parsed = TotpConfig.tryParse(raw);
      if (parsed != null) {
        setState(() {
          _secretCtrl.text = parsed.secret;
          _secretCtrl.selection = TextSelection.collapsed(
            offset: _secretCtrl.text.length,
          );
          _algorithm = parsed.algorithm;
          _digits = parsed.digits;
          _period = parsed.period;
          _issuer = parsed.issuer;
          _account = parsed.account;
          if (_labelCtrl.text.trim().isEmpty ||
              _labelCtrl.text == '2FA Authenticator') {
            if (parsed.issuer.isNotEmpty) {
              _labelCtrl.text = '${parsed.issuer} 2FA';
            }
          }
        });
      }
    }
  }

  Future<void> _scanQrAndroid() async {
    final scanned = await widget.controller.runWithAutoLockSuspended(
      () => Navigator.push<TotpConfig>(
        context,
        MaterialPageRoute(builder: (_) => const QrScannerScreen()),
      ),
    );
    if (scanned == null || !mounted) return;
    setState(() {
      _secretCtrl.text = scanned.secret;
      _algorithm = scanned.algorithm;
      _digits = scanned.digits;
      _period = scanned.period;
      _issuer = scanned.issuer;
      _account = scanned.account;
      if (_labelCtrl.text.trim().isEmpty ||
          _labelCtrl.text == '2FA Authenticator') {
        if (scanned.issuer.isNotEmpty) {
          _labelCtrl.text = '${scanned.issuer} 2FA';
        }
      }
      _error = null;
    });
  }

  TotpConfig? _buildCurrentConfig() {
    final text = _secretCtrl.text.trim();
    if (text.isEmpty) return null;
    try {
      return TotpConfig.parse(
        text,
        defaultAlgorithm: _algorithm,
        defaultDigits: _digits,
        defaultPeriod: _period,
        defaultIssuer: _issuer,
        defaultAccount: _account,
      );
    } catch (_) {
      return null;
    }
  }

  void _save() {
    try {
      final cfg = TotpConfig.parse(
        _secretCtrl.text,
        defaultAlgorithm: _algorithm,
        defaultDigits: _digits,
        defaultPeriod: _period,
        defaultIssuer: _issuer,
        defaultAccount: _account,
      );
      final label = _labelCtrl.text.trim().isEmpty
          ? '2FA Authenticator'
          : _labelCtrl.text.trim();
      Navigator.pop(context, TotpSetupResult(label: label, config: cfg));
    } on TotpException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final previewCfg = _buildCurrentConfig();
    final previewCode =
        previewCfg != null ? TotpEngine.generateCode(previewCfg) : null;
    final rem =
        previewCfg != null ? TotpEngine.remainingSeconds(previewCfg.period) : 0;

    return AlertDialog(
      title: const Text('Setup 2FA Authenticator (TOTP)'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (Platform.isAndroid) ...[
                FilledButton.tonalIcon(
                  onPressed: _scanQrAndroid,
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                  label: const Text('Scan QR Code with Camera'),
                ),
                const SizedBox(height: 12),
                const Row(
                  children: [
                    Expanded(child: Divider()),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 10),
                      child: Text('or enter manually', style: TextStyle(fontSize: 12)),
                    ),
                    Expanded(child: Divider()),
                  ],
                ),
                const SizedBox(height: 12),
              ] else ...[
                Text(
                  'On GitHub, Google, GitLab, or AWS, click "setup key" below the QR code and paste the Base32 key (or full otpauth:// URI) here.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: _labelCtrl,
                decoration: const InputDecoration(
                  labelText: 'Field Label',
                  hintText: 'e.g., GitHub 2FA, AWS Authenticator',
                  prefixIcon: Icon(Icons.label_outline_rounded),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _secretCtrl,
                onChanged: _onSecretInputChanged,
                decoration: const InputDecoration(
                  labelText: 'Setup Key (Base32) or otpauth:// URI *',
                  hintText: 'JBSW Y3DP EHPK 3PXP',
                  prefixIcon: Icon(Icons.key_rounded),
                ),
              ),
              const SizedBox(height: 10),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(
                  'Advanced RFC 6238 Options (${_algorithm.label} · $_digits digits · ${_period}s)',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                children: [
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<TotpAlgorithm>(
                          initialValue: _algorithm,
                          decoration: const InputDecoration(
                            labelText: 'Algorithm',
                            isDense: true,
                          ),
                          items: TotpAlgorithm.values
                              .map((a) => DropdownMenuItem(
                                    value: a,
                                    child: Text(a.label),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _algorithm = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: _digits,
                          decoration: const InputDecoration(
                            labelText: 'Digits',
                            isDense: true,
                          ),
                          items: const [6, 7, 8]
                              .map((d) => DropdownMenuItem(
                                    value: d,
                                    child: Text('$d digits'),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _digits = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: _period,
                          decoration: const InputDecoration(
                            labelText: 'Period',
                            isDense: true,
                          ),
                          items: const [15, 30, 60]
                              .map((p) => DropdownMenuItem(
                                    value: p,
                                    child: Text('${p}s'),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _period = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
              ),
              if (previewCode != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.emeraldOk.withValues(alpha: 0.1),
                    border: Border.all(
                      color: AppTheme.emeraldOk.withValues(alpha: 0.4),
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Live Code Preview',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: AppTheme.emeraldOk,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            TotpEngine.formatCode(previewCode),
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 2,
                              color: AppTheme.emeraldOk,
                            ),
                          ),
                        ],
                      ),
                      Chip(
                        label: Text('${rem}s'),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: const TextStyle(color: AppTheme.crimsonDanger),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _save,
          icon: const Icon(Icons.verified_user_rounded, size: 18),
          label: const Text('Save 2FA'),
        ),
      ],
    );
  }
}
