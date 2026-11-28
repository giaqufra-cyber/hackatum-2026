import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/models.dart';
import '../data/weather.dart';
import '../theme.dart';

typedef ChatLine = ({bool fromTree, String text});

/// How opaque the bubbles and the chat field are (the tree shows through).
const _bubbleOpacity = 0.72;

/// The conversation with one tree (`POST /trees/<id>/chat`). Kept per tree
/// while the app runs, so it survives closing and reopening the tree.
class TreeChat extends ChangeNotifier {
  TreeChat._(this.tree) {
    lines.add((fromTree: true, text: _greeting(tree)));
    // Lets the tree mention the weather; the chat works without it.
    WeatherService.current(tree.lat, tree.lon).then<void>(
      (w) => _weather = '${w.temperatureC.round()}° · ${w.label}',
      onError: (Object _) {},
    );
  }

  static final Map<String, TreeChat> _chats = {};

  /// Whether the chat over the tree (speech bubbles and chat field) is shown,
  /// for all trees; the toggle in the tree view switches it. Sending a message
  /// shows it again, so you never miss the answer.
  static final showBubbles = ValueNotifier<bool>(true);

  static TreeChat of(RatschTree tree) =>
      _chats.putIfAbsent(tree.id, () => TreeChat._(tree));

  final RatschTree tree;
  final List<ChatLine> lines = [];

  /// Whether you're typing in the chat field with the keyboard open (the tree
  /// view hides its details then, to make room).
  final typing = ValueNotifier<bool>(false);

  /// Waiting for the tree's answer.
  bool waiting = false;

  /// Why the last message could not be sent, if it failed.
  String? error;

  String? _weather;

  /// Only backend trees can talk (the chat needs a login).
  bool get canTalk => tree.backendId != null;

  /// What the tree said last.
  String get lastReply => lines.lastWhere((l) => l.fromTree).text;

  /// Your newest message, while the tree hasn't answered it yet or right
  /// after it did.
  String? get lastQuestion => lines.length > 1 && !lines.last.fromTree
      ? lines.last.text
      : lines.length > 1 && !lines[lines.length - 2].fromTree
      ? lines[lines.length - 2].text
      : null;

  static String _greeting(RatschTree t) => switch (math.Random().nextInt(3)) {
    0 => "Servus! I'm ${t.name}. What's on your mind?",
    1 => 'Oh, hello down there! ${t.name} here. Fancy a chat?',
    _ => "Psst, up here! It's me, ${t.name}. How's your day going?",
  };

  /// Sends [text] and waits for the reply. Returns false if it failed
  /// ([error] says why); the message is then taken back out.
  Future<bool> send(ApiClient api, String text) async {
    final id = tree.backendId;
    if (text.trim().isEmpty || waiting || id == null) return false;
    lines.add((fromTree: false, text: text.trim()));
    showBubbles.value = true;
    waiting = true;
    error = null;
    notifyListeners();
    try {
      final res = await api.chatWithTree(
        id,
        lines,
        treeName: tree.name,
        weather: _weather,
      );
      lines.add((fromTree: true, text: res.reply));
      return true;
    } on ApiException catch (e) {
      lines.removeLast();
      error = e.message;
      return false;
    } finally {
      waiting = false;
      notifyListeners();
    }
  }
}

/// The tree's newest line in a big speech bubble (dots while it thinks),
/// popping in with every new answer. Place it above the tree.
class TreeChatBubble extends StatelessWidget {
  const TreeChatBubble({super.key, required this.chat});

  final TreeChat chat;

  @override
  Widget build(BuildContext context) {
    return _HideableBubble(
      child: ListenableBuilder(
        listenable: chat,
        builder: (context, _) {
          final text = chat.waiting ? null : chat.lastReply;
          return AnimatedSwitcher(
            duration: const Duration(milliseconds: 320),
            switchInCurve: Curves.easeOutBack,
            transitionBuilder: (child, anim) => ScaleTransition(
              scale: anim,
              alignment: Alignment.bottomCenter,
              child: FadeTransition(opacity: anim, child: child),
            ),
            child: SpeechBubble(key: ValueKey(text ?? '…'), text: text),
          );
        },
      ),
    );
  }
}

/// Your last message, as a small see-through speech bubble (so you see what
/// the tree is answering).
class TreeChatQuestion extends StatelessWidget {
  const TreeChatQuestion({super.key, required this.chat});

  final TreeChat chat;

  @override
  Widget build(BuildContext context) {
    return _HideableBubble(
      child: ListenableBuilder(
        listenable: chat,
        builder: (context, _) {
          final text = chat.lastQuestion;
          return AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: text == null
                ? const SizedBox.shrink()
                : ConstrainedBox(
                    key: ValueKey(text),
                    constraints: const BoxConstraints(maxWidth: 260),
                    // Tail on the right: it comes from you, not the tree.
                    child: CustomPaint(
                      painter: const _BubblePainter(
                        tailAt: 0.85,
                        opacity: _bubbleOpacity,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          14,
                          8,
                          14,
                          8 + _BubblePainter.tail,
                        ),
                        child: Text(
                          text,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            height: 1.3,
                            color: RatschColors.ink,
                          ),
                        ),
                      ),
                    ),
                  ),
          );
        },
      ),
    );
  }
}

/// Fades [child] out (and makes it untappable) while [TreeChat.showBubbles]
/// is off.
class _HideableBubble extends StatelessWidget {
  const _HideableBubble({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: TreeChat.showBubbles,
      builder: (context, show, child) => IgnorePointer(
        ignoring: !show,
        child: AnimatedOpacity(
          opacity: show ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

/// Small round button that shows or hides the chat (bubbles and field).
class TreeChatBubbleToggle extends StatelessWidget {
  const TreeChatBubbleToggle({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: TreeChat.showBubbles,
      builder: (context, show, _) => Material(
        color: Colors.white.withValues(alpha: 0.85),
        shape: const CircleBorder(),
        child: IconButton(
          tooltip: show ? 'Hide chat' : 'Show chat',
          visualDensity: VisualDensity.compact,
          iconSize: 18,
          color: RatschColors.forest,
          onPressed: () => TreeChat.showBubbles.value = !show,
          icon: Icon(
            show
                ? Icons.chat_bubble_outline_rounded
                : Icons.speaker_notes_off_outlined,
          ),
        ),
      ),
    );
  }
}

/// Text field + send button the tree answers to.
class TreeChatInput extends StatefulWidget {
  const TreeChatInput({super.key, required this.chat, required this.api});

  final TreeChat chat;
  final ApiClient api;

  @override
  State<TreeChatInput> createState() => _TreeChatInputState();
}

class _TreeChatInputState extends State<TreeChatInput>
    with WidgetsBindingObserver {
  final _input = TextEditingController();
  late final FocusNode _focus = FocusNode()..addListener(_updateTyping);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  /// The keyboard opened or closed.
  @override
  void didChangeMetrics() => _updateTyping();

  /// Typing = the field has focus and the keyboard is on screen.
  void _updateTyping() {
    if (!mounted) return;
    widget.chat.typing.value =
        _focus.hasFocus && View.of(context).viewInsets.bottom > 0;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.chat.typing.value = false;
    _focus.dispose();
    _input.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _input.text;
    if (text.trim().isEmpty || widget.chat.waiting) return;
    _input.clear();
    final ok = await widget.chat.send(widget.api, text);
    // Put the message back so it can be sent again.
    if (!ok && mounted && _input.text.isEmpty) _input.text = text;
  }

  @override
  Widget build(BuildContext context) {
    final chat = widget.chat;
    return ListenableBuilder(
      listenable: chat,
      builder: (context, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (chat.error != null)
            Align(
              child: Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  chat.error!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: RatschColors.warn,
                  ),
                ),
              ),
            ),
          _HideableBubble(
            child: Container(
              padding: const EdgeInsets.only(left: 8, right: 2),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: _bubbleOpacity),
                borderRadius: BorderRadius.circular(26),
                border: Border.all(
                  color: RatschColors.forest.withValues(alpha: 0.35),
                  width: 1.5,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      focusNode: _focus,
                      maxLength: 500,
                      minLines: 1,
                      maxLines: 3,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      style: const TextStyle(fontSize: 15),
                      decoration: InputDecoration(
                        hintText: 'Say something to ${chat.tree.name}…',
                        counterText: '',
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Send',
                    onPressed: chat.waiting ? null : _send,
                    color: RatschColors.forest,
                    icon: const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A big comic-style speech bubble whose tail points down to the tree.
/// Shows bouncing dots while [text] is null (the tree is thinking).
class SpeechBubble extends StatelessWidget {
  const SpeechBubble({super.key, required this.text});

  final String? text;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: const _BubblePainter(opacity: _bubbleOpacity),
      child: Padding(
        // Extra bottom space for the tail.
        padding: const EdgeInsets.fromLTRB(
          18,
          14,
          18,
          14 + _BubblePainter.tail,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 150),
          child: text == null
              ? const SizedBox(height: 24, child: _TypingDots())
              : SingleChildScrollView(
                  child: Text(
                    text!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 16,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      color: RatschColors.ink,
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

class _BubblePainter extends CustomPainter {
  const _BubblePainter({this.tailAt = 0.5, this.opacity = 1});

  static const tail = 16.0;

  /// Where along the bottom edge the tail sits (0 = left, 1 = right).
  final double tailAt;

  /// Below 1 the tree shows through the bubble.
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width, size.height - tail),
      const Radius.circular(22),
    );
    final cx = size.width * tailAt;
    final tailPath = Path()
      ..moveTo(cx - 16, size.height - tail - 4)
      ..quadraticBezierTo(cx - 2, size.height - tail + 6, cx - 6, size.height)
      ..quadraticBezierTo(
        cx + 8,
        size.height - tail + 4,
        cx + 14,
        size.height - tail - 4,
      )
      ..close();
    // One outline around body and tail, without a seam between them.
    final path = Path.combine(
      PathOperation.union,
      Path()..addRRect(body),
      tailPath,
    );
    canvas.drawShadow(path, const Color(0x33000000), 4, opacity < 1);
    canvas.drawPath(
      path,
      Paint()..color = Colors.white.withValues(alpha: opacity),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = RatschColors.forest.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_BubblePainter oldDelegate) =>
      oldDelegate.tailAt != tailAt || oldDelegate.opacity != opacity;
}

class _TypingDots extends StatefulWidget {
  const _TypingDots();

  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < 3; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Transform.translate(
                offset: Offset(
                  0,
                  -5 *
                      math.max(
                        0,
                        math.sin((_c.value - i * 0.15) * 2 * math.pi),
                      ),
                ),
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: RatschColors.forest,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
