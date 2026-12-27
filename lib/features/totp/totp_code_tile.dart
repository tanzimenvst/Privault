import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/crypto/totp_engine.dart';
import '../../core/theme/app_theme.dart';

/// Live-ticking RFC 6238 TOTP code display with circular countdown ring and 1-tap copy.
class TotpCodeTile extends StatefulWidget {
  final String label;
  final String rawSecretOrUri;
  final Future<void> Function(String code) onCopyCode;
  final VoidCallback? onTap;
  final String? subtitle;
  final Widget? leading;

  const TotpCodeTile({
    super.key,
    required this.label,
    required this.rawSecretOrUri,
    required this.onCopyCode,
    this.onTap,
    this.subtitle,
    this.leading,
  });

  @override
  State<TotpCodeTile> createState() => _TotpCodeTileState();
}

class _TotpCodeTileState extends State<TotpCodeTile> {
  Timer? _ticker;
  bool _showRawKey = false;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final config = TotpConfig.tryParse(widget.rawSecretOrUri);
    if (config == null) {
      return ListTile(
        leading: widget.leading ?? const Icon(Icons.error_outline_rounded),
        title: Text(widget.label),
        subtitle: const Text(
          'Invalid 2FA setup key — edit entry to fix',
          style: TextStyle(color: AppTheme.crimsonDanger),
        ),
      );
    }

    final now = DateTime.now().toUtc();
    final code = TotpEngine.generateCode(config, timestamp: now);
    final formatted = TotpEngine.formatCode(code);
    final remaining = TotpEngine.remainingSeconds(config.period, timestamp: now);
    final fraction = TotpEngine.remainingFraction(config.period, timestamp: now);
    final isUrgent = remaining <= 5;
    final ringColor = isUrgent ? AppTheme.amberWarn : theme.colorScheme.primary;
    final hasNonDefaultParams = config.algorithm != TotpAlgorithm.sha1 ||
        config.digits != 6 ||
        config.period != 30;

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: widget.onTap ?? () => widget.onCopyCode(code),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            if (widget.leading != null) ...[
              widget.leading!,
              const SizedBox(width: 14),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          widget.label,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (hasNonDefaultParams) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${config.algorithm.label} · ${config.period}s',
                            style: const TextStyle(fontSize: 10.5),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (widget.subtitle != null && widget.subtitle!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Text(
                        widget.subtitle!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    formatted,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.bold,
                      letterSpacing: 2.5,
                      color: isUrgent
                          ? AppTheme.amberWarn
                          : theme.colorScheme.primary,
                    ),
                  ),
                  if (_showRawKey)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: SelectableText(
                        'Key: ${config.secret} (${config.algorithm.label}, ${config.digits}d, ${config.period}s)',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFamily: 'monospace',
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            // Countdown Ring
            SizedBox(
              width: 40,
              height: 40,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CircularProgressIndicator(
                    value: fraction,
                    strokeWidth: 3.5,
                    color: ringColor,
                    backgroundColor: ringColor.withValues(alpha: 0.18),
                  ),
                  Text(
                    '$remaining',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: ringColor,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: _showRawKey ? 'Hide setup key' : 'Show setup key',
              icon: Icon(
                _showRawKey
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                size: 20,
              ),
              onPressed: () => setState(() => _showRawKey = !_showRawKey),
            ),
            IconButton(
              tooltip: 'Copy 2FA code',
              icon: const Icon(Icons.copy_rounded),
              onPressed: () => widget.onCopyCode(code),
            ),
          ],
        ),
      ),
    );
  }
}
