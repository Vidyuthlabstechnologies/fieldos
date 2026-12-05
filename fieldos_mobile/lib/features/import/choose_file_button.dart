/// "Choose an Excel or CSV file" for the Add many boxes: reads the file into
/// the box's text, where the person checks it before adding.
library;

import 'package:flutter/material.dart';

import 'package:fieldos_mobile/core/ui.dart';
import 'package:fieldos_mobile/features/import/table_file.dart';
import 'package:fieldos_mobile/l10n/language.dart';

class ChooseFileButton extends StatelessWidget {
  const ChooseFileButton({super.key, required this.onText});

  /// Called with the file's rows as text (one row per line).
  final ValueChanged<String> onText;

  @override
  Widget build(BuildContext context) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton.icon(
          key: const Key('choose-table-file'),
          icon: const Icon(Icons.upload_file_outlined),
          label: Text(tr('Choose an Excel or CSV file')),
          onPressed: () async {
            try {
              final text = await pickTableAsText();
              if (text != null) onText(text);
            } on TableFileError {
              if (context.mounted) {
                showSnack(context, tr('That file could not be read. Use an .xlsx or .csv file.'), error: true);
              }
            }
          },
        ),
      );
}
