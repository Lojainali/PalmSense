/// One turn of the assistant conversation.
class ChatMessage {
  final bool fromFarmer;
  final String text;
  const ChatMessage({required this.fromFarmer, required this.text});

  /// Mostly Arabic letters: shown right to left and read with the Arabic
  /// voice. A disease's Arabic name inside an English reply does not count.
  bool get isArabic =>
      RegExp(r'[؀-ۿ]').allMatches(text).length >
      RegExp(r'[A-Za-z]').allMatches(text).length;

  Map<String, dynamic> toJson() =>
      {'role': fromFarmer ? 'user' : 'assistant', 'text': text};
}

/// The server's answer to one question: a reply, or why there is none.
class AssistantReply {
  final String? text;
  final String? reason;
  final int? retryAfterSeconds;

  const AssistantReply.ready(String this.text)
      : reason = null,
        retryAfterSeconds = null;

  const AssistantReply.unavailable(String this.reason, {this.retryAfterSeconds})
      : text = null;

  bool get isReady => text != null;

  factory AssistantReply.fromJson(Object? value) {
    if (value is! Map) throw const FormatException('Invalid assistant reply');
    if (value['status'] == 'ready') {
      final text = value['reply'];
      if (text is! String || text.trim().isEmpty) {
        throw const FormatException('Empty assistant reply');
      }
      return AssistantReply.ready(text.trim());
    }
    final reason =
        value['reason'] is String ? value['reason'] as String : 'service_error';
    final wait = value['retryAfterSeconds'];
    return AssistantReply.unavailable(reason,
        retryAfterSeconds:
            reason == 'rate_limit' && wait is int && wait > 0 ? wait : null);
  }
}
