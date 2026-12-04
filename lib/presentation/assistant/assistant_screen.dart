import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../core/utils/arabic_numbers.dart';
import '../../data/models/chat_message.dart';
import '../../data/models/weather_model.dart';
import '../../data/repositories/assistant_repository.dart';
import '../../data/repositories/device_listening.dart';
import '../../data/repositories/device_speech.dart';
import '../../logic/assistant/assistant_cubit.dart';
import '../../logic/assistant/assistant_state.dart';
import '../../logic/language/language_cubit.dart';
import '../../logic/read_aloud/read_aloud_cubit.dart';
import '../scan/listen_button.dart';

/// Chat with the PalmSense assistant by typing or speaking; replies can be
/// heard, and replies to spoken questions are read aloud by themselves.
class AssistantScreen extends StatelessWidget {
  final AssistantRepository? repository;
  final DeviceListening? listening;
  final DeviceSpeech? speech;

  /// The weather Home shows when a question is asked, if any.
  final WeatherModel? Function()? currentWeather;

  const AssistantScreen(
      {super.key,
      this.repository,
      this.listening,
      this.speech,
      this.currentWeather});

  @override
  Widget build(BuildContext context) => MultiBlocProvider(providers: [
        BlocProvider(
            create: (_) => AssistantCubit(
                repository: repository,
                listening: listening,
                weather: currentWeather)),
        BlocProvider(create: (_) => ReadAloudCubit(speech: speech)),
      ], child: const _AssistantView());
}

/// A reply's lines, read one after another.
List<String> _lines(String text) => text
    .split('\n')
    .map((line) => line.trim())
    .where((line) => line.isNotEmpty)
    .toList();

class _AssistantView extends StatefulWidget {
  const _AssistantView();

  @override
  State<_AssistantView> createState() => _AssistantViewState();
}

class _AssistantViewState extends State<_AssistantView> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _send(bool isAr, [String? question]) {
    final text = (question ?? _input.text).trim();
    if (text.isEmpty) return;
    _input.clear();
    context.read<AssistantCubit>().ask(text, arabic: isAr);
  }

  Future<void> _toggleMicrophone(bool isAr) async {
    final assistant = context.read<AssistantCubit>();
    final readAloud = context.read<ReadAloudCubit>();
    final messenger = ScaffoldMessenger.of(context);
    if (assistant.state.listening) return assistant.stopListening();
    // The microphone must not hear the phone's own voice.
    await readAloud.stop();
    if (await assistant.startListening(arabic: isAr)) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text(isAr
              ? 'لا يمكن الاستماع على هذا الهاتف. اسمح للتطبيق باستخدام الميكروفون، أو اكتب سؤالك.'
              : 'This phone cannot listen right now. Allow the microphone for the app, or type your question.')));
  }

  String _problemText(AssistantState state, bool isAr) {
    final wait = state.retryAfterSeconds;
    return switch (state.problem) {
      'rate_limit' => isAr
          ? 'المساعد مشغول الآن. حاول مرة أخرى ${wait != null ? 'بعد ${wait.toArabicDigits(true)} ثانية' : 'بعد قليل'}.'
          : 'The assistant is busy right now. Try again ${wait != null ? 'in $wait seconds' : 'shortly'}.',
      'timeout' => isAr
          ? 'استغرق الرد وقتًا طويلًا. حاول مرة أخرى.'
          : 'The answer took too long. Try again.',
      'not_configured' || 'auth_error' || 'project_restricted' => isAr
          ? 'المساعد غير مُعد على الخادم.'
          : 'The assistant is not set up on the server.',
      'signed_out' => isAr
          ? 'انتهى تسجيل الدخول. سجّل الخروج ثم سجّل الدخول مرة أخرى.'
          : 'Your sign-in has ended. Sign out and sign in again.',
      'in_progress' => isAr
          ? 'انتظر رد سؤالك السابق.'
          : 'Wait for the answer to your previous question.',
      _ => isAr
          ? 'تعذر على المساعد الرد. حاول مرة أخرى.'
          : 'The assistant could not answer. Try again.',
    };
  }

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<LanguageCubit, String>(builder: (context, language) {
        final isAr = language.toLowerCase().contains('ar');
        String t(String en, String ar) => isAr ? ar : en;
        return MultiBlocListener(
          listeners: [
            // The words heard so far appear in the input while listening.
            BlocListener<AssistantCubit, AssistantState>(
                listenWhen: (previous, current) =>
                    previous.listening != current.listening ||
                    previous.heard != current.heard,
                listener: (context, state) => _input.value = TextEditingValue(
                    text: state.heard,
                    selection:
                        TextSelection.collapsed(offset: state.heard.length))),
            BlocListener<AssistantCubit, AssistantState>(
                listenWhen: (previous, current) =>
                    current.replyToRead != null &&
                    previous.replyToRead != current.replyToRead,
                listener: (context, state) {
                  final index = state.replyToRead!;
                  final reply = state.messages[index];
                  context.read<ReadAloudCubit>().toggle(
                      'chat-$index', _lines(reply.text),
                      arabic: reply.isArabic);
                }),
          ],
          child: BlocBuilder<AssistantCubit, AssistantState>(
              builder: (context, state) {
            final canRetry = state.problem != null &&
                state.messages.isNotEmpty &&
                state.messages.last.fromFarmer &&
                !const {
                  'not_configured',
                  'auth_error',
                  'project_restricted',
                  'signed_out'
                }.contains(state.problem);
            return Scaffold(
              appBar: AppBar(
                title: Text(t('PalmSense assistant', 'مساعد PalmSense')),
                actions: [
                  if (state.messages.isNotEmpty)
                    IconButton(
                        tooltip: t('New conversation', 'محادثة جديدة'),
                        icon: const Icon(Icons.add_comment_outlined),
                        onPressed: () {
                          context.read<ReadAloudCubit>().stop();
                          context.read<AssistantCubit>().clear();
                        }),
                ],
              ),
              body: SafeArea(
                child: Column(children: [
                  Expanded(
                      child: state.messages.isEmpty
                          ? _Intro(
                              isAr: isAr,
                              onAsk: (question) => _send(isAr, question))
                          : ListView(
                              reverse: true,
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                              children: [
                                  if (state.waiting) _Thinking(isAr: isAr),
                                  for (var index = state.messages.length - 1;
                                      index >= 0;
                                      index--)
                                    _Bubble(
                                        message: state.messages[index],
                                        card: 'chat-$index'),
                                ])),
                  if (state.problem != null)
                    Container(
                      key: const Key('assistant-problem'),
                      width: double.infinity,
                      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.errorContainer,
                          borderRadius: BorderRadius.circular(12)),
                      child: Row(children: [
                        Expanded(
                            child: Text(_problemText(state, isAr),
                                style: TextStyle(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onErrorContainer))),
                        if (canRetry)
                          TextButton(
                              onPressed: () => context
                                  .read<AssistantCubit>()
                                  .retry(arabic: isAr),
                              child: Text(t('Try again', 'حاول مرة أخرى'))),
                      ]),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                    child: Row(children: [
                      IconButton.filledTonal(
                          key: const Key('assistant-microphone'),
                          tooltip: state.listening
                              ? t('Stop and send', 'إيقاف وإرسال')
                              : t('Speak your question', 'تكلّم بسؤالك'),
                          onPressed: state.waiting
                              ? null
                              : () => _toggleMicrophone(isAr),
                          icon: Icon(state.listening
                              ? Icons.stop_rounded
                              : Icons.mic_rounded)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          key: const Key('assistant-input'),
                          controller: _input,
                          readOnly: state.listening,
                          minLines: 1,
                          maxLines: 4,
                          maxLength: AssistantCubit.maxQuestionLength,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _send(isAr),
                          decoration: InputDecoration(
                            hintText: state.listening
                                ? t('Listening…', 'جارٍ الاستماع…')
                                : t('Type your question…', 'اكتب سؤالك…'),
                            counterText: '',
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 12),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(24)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                          key: const Key('assistant-send'),
                          tooltip: t('Send', 'إرسال'),
                          onPressed: state.waiting || state.listening
                              ? null
                              : () => _send(isAr),
                          icon: const Icon(Icons.send_rounded)),
                    ]),
                  ),
                ]),
              ),
            );
          }),
        );
      });
}

class _Intro extends StatelessWidget {
  final bool isAr;
  final ValueChanged<String> onAsk;

  const _Intro({required this.isAr, required this.onAsk});

  @override
  Widget build(BuildContext context) {
    final questions = isAr
        ? const [
            'كيف ألتقط صورة جيدة للورقة؟',
            'ماذا تعني ثقة الموديل؟',
            'ما علامات اللفحة السوداء؟',
            'كم فحصًا أجريت حتى الآن؟',
          ]
        : const [
            'How do I take a good leaf photo?',
            'What does model confidence mean?',
            'What are the signs of Black Scorch?',
            'How many scans have I done so far?',
          ];
    return ListView(padding: const EdgeInsets.all(20), children: [
      Icon(Icons.chat_rounded,
          size: 48, color: Theme.of(context).colorScheme.primary),
      const SizedBox(height: 12),
      Text(
          isAr
              ? 'أهلًا! اسألني عن استخدام PalmSense أو عن صحة نخيل التمر. اكتب سؤالك، أو اضغط على الميكروفون وتكلّم.'
              : 'Hello! Ask me about using PalmSense or about date-palm health. Type your question, or tap the microphone and speak.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      Text(
          isAr
              ? 'إجابات الذكاء الاصطناعي قد تكون خاطئة، وليست تشخيصًا. استشر متخصصًا زراعيًا قبل أي علاج.'
              : 'AI answers can be wrong and are not a diagnosis. Ask an agricultural specialist before any treatment.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 20),
      Text(isAr ? 'جرّب أن تسأل' : 'Try asking',
          style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 8),
      for (final question in questions)
        Card(
          child: ListTile(
              leading: const Icon(Icons.help_outline_rounded),
              title: Text(question),
              onTap: () => onAsk(question)),
        ),
    ]);
  }
}

class _Thinking extends StatelessWidget {
  final bool isAr;

  const _Thinking({required this.isAr});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          const SizedBox.square(
              dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 10),
          Text(isAr ? 'جارٍ إعداد الرد…' : 'Preparing an answer…'),
        ]),
      );
}

class _Bubble extends StatelessWidget {
  final ChatMessage message;

  /// Names the reply for its listen button.
  final String card;

  const _Bubble({required this.message, required this.card});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final farmer = message.fromFarmer;
    return Align(
      alignment: farmer
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.82),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          decoration: BoxDecoration(
              color: farmer
                  ? colors.primaryContainer
                  : Theme.of(context).cardColor,
              border: farmer
                  ? null
                  : Border.all(color: Theme.of(context).dividerColor),
              borderRadius: BorderRadius.circular(16)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(message.text,
                textDirection:
                    message.isArabic ? TextDirection.rtl : TextDirection.ltr,
                style: farmer
                    ? TextStyle(color: colors.onPrimaryContainer)
                    : null),
            if (!farmer)
              Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: ListenButton(
                      card: card,
                      lines: _lines(message.text),
                      isArabic: message.isArabic)),
            if (farmer) const SizedBox(height: 4),
          ]),
        ),
      ),
    );
  }
}
