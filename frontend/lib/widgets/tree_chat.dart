import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/models.dart';
import '../data/weather.dart';
import '../theme.dart';

typedef ChatLine = ({bool fromTree, String text});

/// How opaque the bubbles and the chat field are (the tree shows through).
const _bubbleOpacity = 0.55;

/// The conversation with one tree (`POST /trees/<id>/chat`). Kept per tree
/// while the app runs, so it survives closing and reopening the tree.
class TreeChat extends ChangeNotifier {
  TreeChat._(this.tree) {
    lines.add((fromTree: true, text: _greeting(tree)));
  }

  static final Map<String, TreeChat> _chats = {};

  /// Whether the chat over the tree (speech bubbles and chat field) is shown,
  /// for all trees; the toggle in the tree view switches it. Sending a message
  /// shows it again, so you never miss the answer.
  static final showBubbles = ValueNotifier<bool>(true);

  static TreeChat of(RatschTree tree) =>
      _chats.putIfAbsent(tree.id, () => TreeChat._(tree));

  /// Forgets every conversation (and what the trees suggested), when someone
  /// else signs in: chats are per user.
  static void forgetAll() => _chats.clear();

  final RatschTree tree;
  final List<ChatLine> lines = [];

  /// Whether you're typing in the chat field with the keyboard open (the tree
  /// view hides its details then, to make room).
  final typing = ValueNotifier<bool>(false);

  /// Waiting for the tree's answer.
  bool waiting = false;

  /// Why the last message could not be sent, if it failed.
  String? error;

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

  /// The current weather for the tree to mention, e.g. "0° · Overcast"; the
  /// chat works without it.
  static Future<String?> _weatherLabel(ApiClient api) async {
    try {
      final w = await WeatherService.current(api);
      return '${w.temperatureC.round()}° · ${w.label}';
    } catch (_) {
      return null;
    }
  }

  /// Fellow adopters the tree suggests writing to (see [loadNudges]).
  List<Nudge> nudges = const [];

  /// The neighbour the tree suggests, picked at random among [nudges] and
  /// kept while it is still open (so the bubble doesn't jump around).
  Nudge? _picked;

  /// What the tree suggests right now, before you start chatting: one of the
  /// neighbours who told it something in the last day, at random.
  Nudge? get nudge => lines.length <= 1 ? _picked : null;

  void _pick() {
    final kept = nudges.where((n) => n.memoryId == _picked?.memoryId);
    _picked = kept.isNotEmpty
        ? kept.first
        : nudges.isEmpty
        ? null
        : nudges[math.Random().nextInt(nudges.length)];
  }

  /// The neighbour the tree just named in its answer (it knows whom to
  /// suggest, e.g. when you ask whether anyone could use kind words).
  Nudge? get mentionedNudge {
    if (waiting || lines.length <= 1 || !lines.last.fromTree) return null;
    final reply = lines.last.text.toLowerCase();
    for (final n in nudges) {
      final name = RegExp.escape(n.name.toLowerCase());
      if (RegExp('\\b$name\\b').hasMatch(reply)) return n;
    }
    return null;
  }

  /// What the tree says to suggest [n].
  static String nudgeText(Nudge n) => n.positive
      ? 'Guess what, ${n.name} has good news! '
            'Send a quick "well done"?'
      : 'Psst… ${n.name} is having a rough time. '
            'Send a few kind words?';

  /// Asks the backend whom the tree should suggest (errors are ignored: no
  /// suggestion then).
  Future<void> loadNudges(ApiClient api) async {
    final id = tree.backendId;
    if (id == null) return;
    try {
      nudges = [for (final j in await api.treeNudges(id)) Nudge.fromJson(j)];
    } catch (_) {
      return;
    }
    _pick();
    notifyListeners();
  }

  /// "Not now": the tree moves on to the next suggestion, if any.
  Future<void> dismissNudge(ApiClient api, Nudge n) async {
    nudges = [
      for (final m in nudges)
        if (m.memoryId != n.memoryId) m,
    ];
    _pick();
    notifyListeners();
    try {
      await api.dismissNudge(n.memoryId);
    } catch (_) {
      // offline: it may come back next time
    }
  }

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
        weather: await _weatherLabel(api),
      );
      lines.add((fromTree: true, text: res.reply));
      // It may have named a neighbour to write to: know who it means
      loadNudges(api);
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
///
/// Before you start chatting it may instead suggest writing to a neighbour
/// ([TreeChat.nudge]), with a button for that ([onWrite]) and "Not now".
/// Only those buttons can be tapped; the rest lets touches through to the
/// tree.
class TreeChatBubble extends StatefulWidget {
  const TreeChatBubble({super.key, required this.chat, this.api, this.onWrite});

  final TreeChat chat;

  /// For loading suggestions and "Not now"; without it (or [onWrite]) the
  /// tree suggests nothing.
  final ApiClient? api;
  final ValueChanged<Nudge>? onWrite;

  @override
  State<TreeChatBubble> createState() => _TreeChatBubbleState();
}

class _TreeChatBubbleState extends State<TreeChatBubble> {
  bool? _onScreen;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Ask whom to suggest whenever the tree comes on screen (also when its
    // tab is opened again).
    final onScreen = TickerMode.valuesOf(context).enabled;
    if (onScreen == _onScreen) return;
    _onScreen = onScreen;
    final api = widget.api;
    if (onScreen && api != null && widget.onWrite != null) {
      widget.chat.loadNudges(api);
    }
  }

  @override
  Widget build(BuildContext context) {
    final chat = widget.chat;
    final api = widget.api;
    final onWrite = widget.onWrite;
    return _HideableBubble(
      child: ListenableBuilder(
        listenable: chat,
        builder: (context, _) {
          final suggests = onWrite != null && api != null;
          // Its own suggestion before you chat, or a neighbour it named
          final opening = suggests ? chat.nudge : null;
          final nudge = opening ?? (suggests ? chat.mentionedNudge : null);
          final text = opening != null
              ? TreeChat.nudgeText(opening)
              : chat.waiting
              ? null
              : chat.lastReply;
          return AnimatedSwitcher(
            duration: const Duration(milliseconds: 320),
            switchInCurve: Curves.easeOutBack,
            transitionBuilder: (child, anim) => ScaleTransition(
              scale: anim,
              alignment: Alignment.bottomCenter,
              child: FadeTransition(opacity: anim, child: child),
            ),
            child: nudge == null
                ? IgnorePointer(
                    key: ValueKey(text ?? '…'),
                    child: SpeechBubble(text: text),
                  )
                : SpeechBubble(
                    key: ValueKey('nudge-${nudge.memoryId}-$text'),
                    text: text,
                    footer: _NudgeActions(
                      nudge: nudge,
                      onWrite: () => onWrite!(nudge),
                      onNotNow: () => chat.dismissNudge(api!, nudge),
                    ),
                  ),
          );
        },
      ),
    );
  }
}

/// "Write to Alice" / "Not now" under the tree's suggestion.
class _NudgeActions extends StatelessWidget {
  const _NudgeActions({
    required this.nudge,
    required this.onWrite,
    required this.onNotNow,
  });

  final Nudge nudge;
  final VoidCallback onWrite;
  final VoidCallback onNotNow;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: [
        FilledButton.icon(
          onPressed: onWrite,
          icon: Icon(
            nudge.positive ? Icons.celebration_outlined : Icons.favorite_border,
            size: 18,
          ),
          label: Text('Write to ${nudge.name}'),
          style: FilledButton.styleFrom(
            backgroundColor: RatschColors.forest,
            foregroundColor: Colors.white,
            visualDensity: VisualDensity.compact,
          ),
        ),
        TextButton(
          onPressed: onNotNow,
          style: TextButton.styleFrom(
            foregroundColor: RatschColors.muted,
            visualDensity: VisualDensity.compact,
          ),
          child: const Text('Not now'),
        ),
      ],
    );
  }
}

/// Your last message, in a small see-through bubble (so you see what the tree
/// is answering).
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
                : Container(
                    key: ValueKey(text),
                    constraints: const BoxConstraints(maxWidth: 220),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    // Same see-through white as the speech bubbles, no tail.
                    decoration: BoxDecoration(
                      color: RatschColors.card.withValues(
                        alpha: _bubbleOpacity,
                      ),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: RatschColors.forest.withValues(alpha: 0.2),
                        width: 1,
                      ),
                    ),
                    child: Text(
                      text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.3,
                        color: RatschColors.ink,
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
        color: RatschColors.card.withValues(alpha: 0.85),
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
                  color: RatschColors.card.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  chat.error!,
                  style: TextStyle(fontSize: 12, color: RatschColors.warn),
                ),
              ),
            ),
          _HideableBubble(
            child: Container(
              padding: const EdgeInsets.only(left: 8, right: 2),
              decoration: BoxDecoration(
                color: RatschColors.card.withValues(alpha: _bubbleOpacity),
                borderRadius: BorderRadius.circular(26),
                border: Border.all(
                  color: RatschColors.forest.withValues(alpha: 0.2),
                  width: 1,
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
                      style: const TextStyle(fontSize: 14),
                      decoration: InputDecoration(
                        hintText: 'Say something to ${chat.tree.name}…',
                        counterText: '',
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Send',
                    onPressed: chat.waiting ? null : _send,
                    color: RatschColors.forest,
                    iconSize: 20,
                    visualDensity: VisualDensity.compact,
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

/// A comic-style speech bubble whose tail points down to the tree, as wide
/// as its text needs (up to [maxWidth]).
/// Shows bouncing dots while [text] is null (the tree is thinking).
class SpeechBubble extends StatelessWidget {
  const SpeechBubble({super.key, required this.text, this.footer});

  final String? text;

  /// Shown under the text, e.g. buttons.
  final Widget? footer;

  static const maxWidth = 280.0;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: maxWidth),
        child: _bubble(),
      ),
    );
  }

  Widget _bubble() {
    return CustomPaint(
      painter: _BubblePainter(opacity: _bubbleOpacity),
      child: Padding(
        // Extra bottom space for the tail.
        padding: const EdgeInsets.fromLTRB(
          14,
          10,
          14,
          10 + _BubblePainter.tail,
        ),
        child: ConstrainedBox(
          // Room for the buttons too, so they are never scrolled away
          constraints: BoxConstraints(maxHeight: footer == null ? 130 : 260),
          child: text == null
              ? const SizedBox(height: 18, child: _TypingDots())
              : SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        text!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.3,
                          fontWeight: FontWeight.w500,
                          color: RatschColors.ink,
                        ),
                      ),
                      if (footer != null) ...[
                        const SizedBox(height: 10),
                        footer!,
                      ],
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

class _BubblePainter extends CustomPainter {
  _BubblePainter({this.opacity = 1}) : dark = RatschColors.dark;

  static const tail = 12.0;

  /// Below 1 the tree shows through the bubble.
  final double opacity;

  /// Painted in the dark look.
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width, size.height - tail),
      const Radius.circular(18),
    );
    final cx = size.width / 2; // the tail points down at the crown
    final tailPath = Path()
      ..moveTo(cx - 12, size.height - tail - 4)
      ..quadraticBezierTo(cx - 2, size.height - tail + 5, cx - 5, size.height)
      ..quadraticBezierTo(
        cx + 6,
        size.height - tail + 3,
        cx + 11,
        size.height - tail - 4,
      )
      ..close();
    // One outline around body and tail, without a seam between them.
    final path = Path.combine(
      PathOperation.union,
      Path()..addRRect(body),
      tailPath,
    );
    canvas.drawShadow(path, const Color(0x1F000000), 2, opacity < 1);
    canvas.drawPath(
      path,
      Paint()..color = RatschColors.card.withValues(alpha: opacity),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = RatschColors.forest.withValues(alpha: 0.2)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_BubblePainter oldDelegate) =>
      oldDelegate.opacity != opacity || oldDelegate.dark != dark;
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
        mainAxisSize: MainAxisSize.min,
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
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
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
