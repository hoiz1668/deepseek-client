import 'package:flutter/material.dart';

import '../../core/export/encrypted_export.dart';
import '../../l10n/app_strings.dart';

/// Диалог пароля для шифрованного экспорта `.ownkey`.
///
/// При [confirm] = true просит ввести пароль дважды, иначе — один раз
/// (для импорта существующего файла).
class EncryptedPasswordDialog extends StatefulWidget {
  const EncryptedPasswordDialog({
    super.key,
    this.confirm = true,
    this.title,
    this.body,
  });

  final bool confirm;
  final String? title;
  final String? body;

  @override
  State<EncryptedPasswordDialog> createState() =>
      _EncryptedPasswordDialogState();
}

class _EncryptedPasswordDialogState extends State<EncryptedPasswordDialog> {
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _repeat.dispose();
    super.dispose();
  }

  void _submit() {
    final l10n = context.l10n;
    final password = _password.text;
    if (password.length < EncryptedExport.minPasswordLength) {
      setState(() {
        _error = l10n.t('lan.passwordShort', {
          'count': EncryptedExport.minPasswordLength,
        });
      });
      return;
    }
    if (widget.confirm && password != _repeat.text) {
      setState(() => _error = l10n.t('lan.passwordMismatch'));
      return;
    }
    Navigator.of(context).pop(password);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(widget.title ?? l10n.t('lan.passwordTitle')),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.body ?? l10n.t('lan.passwordBody'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              autofocus: true,
              obscureText: _obscure,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: l10n.t('lan.password'),
                suffixIcon: IconButton(
                  tooltip: l10n.t('lan.passwordToggle'),
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
              onSubmitted: widget.confirm ? null : (_) => _submit(),
            ),
            if (widget.confirm) ...[
              const SizedBox(height: 10),
              TextField(
                controller: _repeat,
                obscureText: _obscure,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: l10n.t('lan.passwordConfirm'),
                ),
                onSubmitted: (_) => _submit(),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.t('common.cancel')),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(
            widget.confirm
                ? l10n.t('lan.passwordEncrypt')
                : l10n.t('lan.passwordDecrypt'),
          ),
        ),
      ],
    );
  }
}
