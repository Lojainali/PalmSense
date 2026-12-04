import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../logic/read_aloud/read_aloud_cubit.dart';

/// Reads a card's text aloud with the phone's voice; a second tap stops it.
class ListenButton extends StatelessWidget {
  /// Names the card; one card is read at a time.
  final String card;

  /// The card's text in reading order.
  final List<String> lines;
  final bool isArabic;

  const ListenButton(
      {super.key,
      required this.card,
      required this.lines,
      required this.isArabic});

  Future<void> _toggle(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final found = await context
        .read<ReadAloudCubit>()
        .toggle(card, lines, arabic: isArabic);
    if (found) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text(isArabic
              ? 'لا يوجد صوت عربي على هذا الهاتف. أضفه من إعدادات الهاتف في «تحويل النص إلى كلام».'
              : 'This phone has no English voice. Add one in the phone settings under Text-to-speech.')));
  }

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<ReadAloudCubit, String?>(builder: (context, reading) {
        final active = reading == card;
        return IconButton.filledTonal(
            key: Key('listen-$card'),
            tooltip: active
                ? (isArabic ? 'إيقاف القراءة' : 'Stop reading')
                : (isArabic ? 'استمع' : 'Listen'),
            onPressed: () => _toggle(context),
            icon: Icon(active ? Icons.stop_rounded : Icons.volume_up_rounded));
      });
}
