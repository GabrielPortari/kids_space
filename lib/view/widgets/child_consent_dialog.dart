import 'package:flutter/material.dart';
import 'package:kids_space/util/localization_service.dart';

/// Consent captured for LGPD compliance (arts. 7, 8, 11 and 14) before a
/// child is registered. `acceptedByName` is always required; the backend
/// rejects child creation without a matching `consent` payload.
class ChildConsentResult {
  final bool accepted;
  final String acceptedByName;

  const ChildConsentResult({
    required this.accepted,
    required this.acceptedByName,
  });
}

/// Shows a confirmation dialog asking the legal guardian's consent for
/// processing the child's data, including health data. Returns null if the
/// user cancels, or a [ChildConsentResult] with `accepted: false` if they
/// close the dialog without checking the box.
Future<ChildConsentResult?> showChildConsentDialog(
  BuildContext context, {
  String? initialName,
}) {
  final nameController = TextEditingController(text: initialName ?? '');
  bool accepted = false;

  return showDialog<ChildConsentResult>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setState) {
          return AlertDialog(
            title: Text(
              translate(
                'ui.consent_title',
                defaultText: 'Consentimento (LGPD)',
              ),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    translate(
                      'ui.consent_message',
                      defaultText:
                          'Para cadastrar a criança, é necessário o consentimento do responsável legal para o tratamento de seus dados, incluindo dados de saúde (alergias, medicamentos e condições médicas), conforme a LGPD.',
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: nameController,
                    decoration: InputDecoration(
                      labelText: translate(
                        'ui.consent_name_label',
                        defaultText:
                            'Nome do responsável legal que está consentindo',
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: accepted,
                    onChanged: (value) =>
                        setState(() => accepted = value ?? false),
                    title: Text(
                      translate(
                        'ui.consent_checkbox_label',
                        defaultText:
                            'Declaro que li e aceito o tratamento dos dados desta criança.',
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(null),
                child: Text(translate('buttons.cancel', defaultText: 'Cancelar')),
              ),
              TextButton(
                onPressed: () {
                  final name = nameController.text.trim();
                  if (!accepted || name.isEmpty) {
                    setState(() {});
                    return;
                  }
                  Navigator.of(ctx).pop(
                    ChildConsentResult(accepted: true, acceptedByName: name),
                  );
                },
                child: Text(translate('buttons.confirm', defaultText: 'Confirmar')),
              ),
            ],
          );
        },
      );
    },
  );
}
