import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// What can be wrong around a tree.
enum ProblemKind {
  branch('Broken or hanging branch', Icons.call_split),
  sick('Looks sick or damaged', Icons.healing_outlined),
  water('Needs water', Icons.water_drop_outlined),
  litter('Litter or dumping', Icons.delete_outline),
  grate('Damaged tree grate or pit', Icons.grid_on),
  vandalism('Vandalism', Icons.format_paint_outlined),
  blocking('Blocks a path or a sign', Icons.signpost_outlined),
  other('Something else', Icons.more_horiz);

  const ProblemKind(this.label, this.icon);
  final String label;
  final IconData icon;

  String get hint => switch (this) {
    branch => 'Which branch, how big, how high up?',
    sick => 'Fungus, peeling bark, bare crown, leaves turning early…',
    water => 'Dry soil, drooping leaves…',
    litter => 'What is lying there, and how much?',
    grate => 'Loose, broken, sticking out…',
    vandalism => 'Carved bark, paint, nails…',
    blocking => 'What does it block, and for whom?',
    other => 'What did you notice?',
  };
}

/// Report a problem at a tree to the city's tree care (Baureferat –
/// Gartenbau). A mockup: nothing is sent, the report only looks like it went
/// out, with a reference number and its next steps.
class ReportProblemScreen extends StatefulWidget {
  const ReportProblemScreen({super.key, required this.treeId});
  final String treeId;

  @override
  State<ReportProblemScreen> createState() => _ReportProblemScreenState();
}

class _ReportProblemScreenState extends State<ReportProblemScreen> {
  static const _department = 'Baureferat – Gartenbau';
  static const _maxPhotos = 3;

  final _text = TextEditingController();
  ProblemKind? _kind;
  bool _danger = false;
  bool _updates = true;
  int _photos = 0;
  bool _sending = false;
  String? _reference;
  DateTime? _sentAt;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send(RatschStore store, RatschTree t) async {
    setState(() => _sending = true);
    // Looks like a round trip to the city
    await Future<void>.delayed(const Duration(milliseconds: 1400));
    if (!mounted) return;
    final now = store.now;
    final number =
        ((t.backendId ?? 0) * 7919 + now.millisecondsSinceEpoch ~/ 1000) %
        100000;
    setState(() {
      _sending = false;
      _sentAt = now;
      _reference = 'MUC-GB-${now.year}-${number.toString().padLeft(5, '0')}';
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = RatschScope.of(context);
    final t = store.tree(widget.treeId);
    final sent = _reference != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(sent ? 'Report sent' : 'Report a problem'),
        leading: IconButton(
          tooltip: sent ? 'Done' : 'Cancel',
          icon: Icon(sent ? Icons.close : Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(child: sent ? _done(t) : _form(store, t)),
    );
  }

  Widget _form(RatschStore store, RatschTree t) {
    final kind = _kind;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              _TreeCard(tree: t),
              const SizedBox(height: 18),
              const SectionHeader('What’s wrong?'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final k in ProblemKind.values)
                    ChoiceChip(
                      avatar: Icon(
                        k.icon,
                        size: 18,
                        color: _kind == k ? Colors.white : RatschColors.forest,
                      ),
                      label: Text(k.label),
                      selected: _kind == k,
                      showCheckmark: false,
                      selectedColor: RatschColors.forest,
                      backgroundColor: RatschColors.card,
                      side: BorderSide(color: RatschColors.line),
                      labelStyle: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: _kind == k ? Colors.white : RatschColors.ink,
                      ),
                      onSelected: (_) => setState(() => _kind = k),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Material(
                color: RatschColors.card,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: RatschColors.line),
                ),
                clipBehavior: Clip.antiAlias,
                child: SwitchListTile(
                  contentPadding: const EdgeInsets.fromLTRB(12, 0, 8, 0),
                  value: _danger,
                  onChanged: (v) => setState(() => _danger = v),
                  title: const Text(
                    'It could hurt someone',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'Falling branches, a leaning tree, a trip hazard',
                    style: TextStyle(fontSize: 14, color: RatschColors.muted),
                  ),
                ),
              ),
              if (_danger) ...[
                const SizedBox(height: 8),
                Panel(
                  color: RatschColors.soft(const Color(0xFFFBE9E7)),
                  borderColor: const Color(0xFFE0A49A),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        color: RatschColors.warn,
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Marked as urgent: the tree care team gets it first. '
                          'If someone is in danger right now, call 112.',
                          style: TextStyle(fontSize: 14, height: 1.35),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 18),
              const SectionHeader('Describe it'),
              const SizedBox(height: 8),
              TextField(
                controller: _text,
                minLines: 3,
                maxLines: 6,
                maxLength: 500,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: kind?.hint ?? 'What did you notice?',
                  filled: true,
                  fillColor: RatschColors.card,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: RatschColors.line),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: RatschColors.line),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SectionHeader('Photos', action: '$_photos / $_maxPhotos'),
              const SizedBox(height: 8),
              SizedBox(
                height: 78,
                child: Row(
                  children: [
                    for (var i = 0; i < _photos; i++) ...[
                      _Photo(
                        index: i,
                        onRemove: () => setState(() => _photos--),
                      ),
                      const SizedBox(width: 8),
                    ],
                    if (_photos < _maxPhotos)
                      _AddPhoto(onTap: () => setState(() => _photos++)),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              const SectionHeader('Location'),
              const SizedBox(height: 8),
              Panel(
                child: Row(
                  children: [
                    Icon(Icons.place_outlined, color: RatschColors.forest),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            t.place ?? t.district,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            '${t.lat.toStringAsFixed(5)}, '
                            '${t.lon.toStringAsFixed(5)} · '
                            'tree ${t.label} in the city’s tree register',
                            style: TextStyle(
                              fontSize: 14,
                              color: RatschColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.check_circle,
                      size: 18,
                      color: RatschColors.leaf,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _updates,
                onChanged: (v) => setState(() => _updates = v),
                title: const Text('Keep me posted'),
                subtitle: Text(
                  'Get a notification when the city updates your report',
                  style: TextStyle(fontSize: 14, color: RatschColors.muted),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                kind == null
                    ? 'Choose what’s wrong to send the report'
                    : 'Goes to $_department, City of Munich',
                style: TextStyle(fontSize: 14, color: RatschColors.muted),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: kind == null || _sending
                      ? null
                      : () => _send(store, t),
                  style: pillButton(),
                  icon: _sending
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.send_outlined, size: 18),
                  label: Text(_sending ? 'Sending…' : 'Send report'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _done(RatschTree t) {
    final sentAt = _sentAt!;
    String two(int n) => n.toString().padLeft(2, '0');
    final time = '${two(sentAt.hour)}:${two(sentAt.minute)}';
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
      children: [
        CircleAvatar(
          radius: 36,
          backgroundColor: RatschColors.mint,
          child: Icon(
            Icons.check_rounded,
            size: 40,
            color: RatschColors.forest,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Thank you for looking after ${t.name}!',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          'Your report went to $_department. A tree care team will '
          'take a look.',
          textAlign: TextAlign.center,
          style: TextStyle(color: RatschColors.muted, height: 1.35),
        ),
        const SizedBox(height: 20),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Row('Reference', _reference!, bold: true),
              _Row('Problem', _kind!.label),
              _Row('Tree', '${t.title} (${t.label})'),
              if (_danger) const _Row('Priority', 'Urgent'),
              if (_photos > 0) _Row('Photos', '$_photos attached'),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const SectionHeader('What happens next'),
        const SizedBox(height: 8),
        _Step(done: true, title: 'Received', detail: 'Today, $time'),
        _Step(
          title: 'Checked by a tree care team',
          detail: _danger
              ? 'Urgent reports: usually within 24 hours'
              : 'Usually within 5 working days',
        ),
        const _Step(
          title: 'Fixed',
          detail: 'You’ll see it here and on the tree',
          last: true,
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          style: pillButton(),
          child: Text('Back to ${t.name}'),
        ),
      ],
    );
  }
}

/// The tree being reported, as the header of the form.
class _TreeCard extends StatelessWidget {
  const _TreeCard({required this.tree});
  final RatschTree tree;

  @override
  Widget build(BuildContext context) {
    return Panel(
      color: RatschColors.soft(RatschColors.mint),
      child: Row(
        children: [
          PhotoPlaceholder(
            colors: [RatschColors.leaf, RatschColors.forest],
            width: 52,
            height: 52,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tree.title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${tree.latin} · tree ${tree.label}',
                  style: TextStyle(fontSize: 14, color: RatschColors.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AddPhoto extends StatelessWidget {
  const _AddPhoto({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: RatschColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: RatschColors.line),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 78,
          height: 78,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.add_a_photo_outlined, color: RatschColors.forest),
              const SizedBox(height: 4),
              Text(
                'Add',
                style: TextStyle(fontSize: 14, color: RatschColors.forest),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A "taken" photo (a coloured placeholder) with a remove button.
class _Photo extends StatelessWidget {
  const _Photo({required this.index, required this.onRemove});
  final int index;
  final VoidCallback onRemove;

  static const _looks = [
    [Color(0xFF7FA36A), Color(0xFF3E5E33)],
    [Color(0xFF9C8A6A), Color(0xFF5B4B33)],
    [Color(0xFF8DB3C7), Color(0xFF4E6E59)],
  ];

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        PhotoPlaceholder(
          colors: _looks[index % _looks.length],
          icon: Icons.photo_camera_outlined,
          width: 78,
          height: 78,
        ),
        Positioned(
          top: 2,
          right: 2,
          child: InkWell(
            onTap: onRemove,
            customBorder: const CircleBorder(),
            child: const CircleAvatar(
              radius: 11,
              backgroundColor: Color(0x99000000),
              child: Icon(Icons.close, size: 14, color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value, {this.bold = false});
  final String label;
  final String value;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 90,
            child: Text(
              label,
              style: TextStyle(fontSize: 14, color: RatschColors.muted),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 14,
                fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One step of the report's way through the city, on a vertical line.
class _Step extends StatelessWidget {
  const _Step({
    required this.title,
    required this.detail,
    this.done = false,
    this.last = false,
  });

  final String title;
  final String detail;
  final bool done;
  final bool last;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            children: [
              Icon(
                done ? Icons.check_circle : Icons.radio_button_unchecked,
                size: 20,
                color: done ? RatschColors.leaf : RatschColors.muted,
              ),
              if (!last)
                Expanded(child: Container(width: 2, color: RatschColors.line)),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: done ? RatschColors.ink : RatschColors.muted,
                    ),
                  ),
                  Text(
                    detail,
                    style: TextStyle(fontSize: 14, color: RatschColors.muted),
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
