import 'package:flutter/material.dart';

import '../../../core/utils/validators.dart';

class NewPasswordFields extends StatefulWidget {
  const NewPasswordFields({
    super.key,
    required this.password,
    required this.confirmation,
    required this.enabled,
    this.passwordError,
    this.compact = false,
    this.onEdit,
  });
  final TextEditingController password, confirmation;
  final bool enabled;
  final bool compact;
  final String? passwordError;
  final VoidCallback? onEdit;

  static bool valid(String password, String confirmation) =>
      Validators.validateStrongPassword(password) == null &&
      confirmation == password;

  @override
  State<NewPasswordFields> createState() => _NewPasswordFieldsState();
}

class _NewPasswordFieldsState extends State<NewPasswordFields> {
  bool _hidden = true, _confirmHidden = true;

  Widget _field(bool confirm) {
    final hidden = confirm ? _confirmHidden : _hidden;
    final label = confirm ? 'Confirm password' : 'New password';
    return TextField(
      controller: confirm ? widget.confirmation : widget.password,
      onChanged: confirm ? null : (_) => widget.onEdit?.call(),
      enabled: widget.enabled,
      obscureText: hidden,
      autocorrect: false,
      enableSuggestions: false,
      autofillHints: const [AutofillHints.newPassword],
      textInputAction: confirm ? TextInputAction.done : TextInputAction.next,
      decoration: InputDecoration(
        labelText: label,
        isDense: widget.compact,
        contentPadding: widget.compact
            ? const EdgeInsets.symmetric(horizontal: 12, vertical: 12)
            : null,
        errorText: confirm ? null : widget.passwordError,
        errorMaxLines: 3,
        border: const OutlineInputBorder(),
        suffixIcon: IconButton(
          tooltip: '${hidden ? "Show" : "Hide"} ${label.toLowerCase()}',
          onPressed: widget.enabled
              ? () => setState(() {
                  if (confirm) {
                    _confirmHidden = !hidden;
                  } else {
                    _hidden = !hidden;
                  }
                })
              : null,
          icon: Icon(
            hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
          ),
        ),
      ),
    );
  }

  Widget _status(String label, bool met, {bool mismatch = false}) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = met
        ? (dark ? Colors.greenAccent : const Color(0xff006748))
        : mismatch
        ? Theme.of(context).colorScheme.error
        : Theme.of(context).colorScheme.onSurfaceVariant;
    return Semantics(
      liveRegion: mismatch || label == 'Passwords match',
      excludeSemantics: true,
      label: mismatch ? label : '$label, ${met ? "met" : "not met"}',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Icon(
              met
                  ? Icons.check_circle
                  : mismatch
                  ? Icons.error_outline
                  : Icons.circle_outlined,
              size: 18,
              color: color,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(label, style: TextStyle(color: color)),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AutofillGroup(
    child: ListenableBuilder(
      listenable: Listenable.merge([widget.password, widget.confirmation]),
      builder: (context, child) {
        final value = widget.password.text;
        final rules = Validators.passwordRules.map(
          (label, test) => MapEntry(label, test(value)),
        );
        final count = rules.values.where((met) => met).length;
        final strong = count == rules.length;
        final strength = strong
            ? 'Strong'
            : count >= 3
            ? 'Medium'
            : 'Weak';
        final match = value == widget.confirmation.text;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _field(false),
            SizedBox(height: widget.compact ? 4 : 12),
            if (widget.compact)
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 6,
                children: [
                  Text(
                    'Password strength: $strength',
                    style: const TextStyle(fontSize: 12),
                  ),
                  Text(
                    strong
                        ? 'All five requirements met'
                        : '8+ · A–Z a–z 0–9 !@#',
                    semanticsLabel: strong
                        ? 'All five requirements met'
                        : rules.entries
                              .where((rule) => !rule.value)
                              .map((rule) => rule.key)
                              .join(', '),
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              )
            else
              Text('Password strength: $strength'),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: count / rules.length,
              minHeight: 6,
              borderRadius: BorderRadius.circular(6),
              semanticsLabel:
                  'Password requirements: $count of ${rules.length} met',
              color: strong
                  ? const Color(0xff007451)
                  : count >= 3
                  ? Colors.orange
                  : Colors.red,
            ),
            if (!widget.compact) ...[
              const SizedBox(height: 8),
              for (final rule in rules.entries) _status(rule.key, rule.value),
            ],
            SizedBox(height: widget.compact ? 8 : 16),
            _field(true),
            if (widget.confirmation.text.isNotEmpty)
              _status(
                match ? 'Passwords match' : 'Passwords do not match',
                match,
                mismatch: !match,
              ),
          ],
        );
      },
    ),
  );
}
