import 'package:equatable/equatable.dart';
import '../../data/models/chat_message.dart';

class AssistantState extends Equatable {
  /// The conversation, oldest first.
  final List<ChatMessage> messages;

  /// A question is waiting for the server's reply.
  final bool waiting;

  /// The microphone is on; [heard] holds the words recognized so far.
  final bool listening;
  final String heard;

  /// Why the last question got no reply; it stays in [messages] for a retry.
  final String? problem;
  final int? retryAfterSeconds;

  /// Index in [messages] of a reply to a spoken question, to be read aloud.
  final int? replyToRead;

  const AssistantState({
    this.messages = const [],
    this.waiting = false,
    this.listening = false,
    this.heard = '',
    this.problem,
    this.retryAfterSeconds,
    this.replyToRead,
  });

  AssistantState copyWith({
    List<ChatMessage>? messages,
    bool? waiting,
    bool? listening,
    String? heard,
    String? problem,
    int? retryAfterSeconds,
    int? replyToRead,
  }) =>
      AssistantState(
        messages: messages ?? this.messages,
        waiting: waiting ?? this.waiting,
        listening: listening ?? this.listening,
        heard: heard ?? this.heard,
        problem: problem,
        retryAfterSeconds: retryAfterSeconds,
        replyToRead: replyToRead,
      );

  @override
  List<Object?> get props => [
        messages,
        waiting,
        listening,
        heard,
        problem,
        retryAfterSeconds,
        replyToRead
      ];
}
