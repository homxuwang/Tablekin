import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../utils/language.dart';

String responseLabel(BuildContext context, String status) => switch (status) {
  'going' => copyFor(context, 'Going', '参加'),
  'maybe' => copyFor(context, 'Maybe', '待定'),
  _ => copyFor(context, 'Can’t go', '不参加'),
};

class RsvpDialog extends StatefulWidget {
  const RsvpDialog({super.key, this.participant});
  final MealParticipant? participant;

  @override
  State<RsvpDialog> createState() => _RsvpDialogState();
}

class _RsvpDialogState extends State<RsvpDialog> {
  late String status = widget.participant?.rsvpStatus ?? 'going';
  late String note = widget.participant?.dietaryNote ?? '';

  @override
  Widget build(BuildContext context) {
    String t(String en, String zh) => copyFor(context, en, zh);
    return AlertDialog(
      scrollable: true,
      title: Text(t('Can you make it?', '这次能来吗？')),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: 6,
            children: [
              for (final value in ['going', 'maybe', 'declined'])
                ChoiceChip(
                  label: Text(responseLabel(context, value)),
                  selected: status == value,
                  onSelected: (_) => setState(() => status = value),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (status != 'declined') ...[
            TextFormField(
              initialValue: note,
              maxLength: 80,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: t('Dietary notes', '饮食备注'),
                hintText: t('Allergies or preferences', '过敏原、忌口或偏好'),
              ),
              onChanged: (value) => note = value,
            ),
            Text(t('Only you and the host can see this note.', '仅你和饭局发起人可见。')),
          ] else if (note.isNotEmpty)
            Text(t('Declining removes your note.', '不参加将清除饮食备注。')),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('Cancel', '取消')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, (
            status,
            status == 'declined' ? '' : note.trim(),
          )),
          child: Text(t('Save', '保存')),
        ),
      ],
    );
  }
}
