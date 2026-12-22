import 'package:flutter/material.dart';
import '../core/store.dart';
import '../core/veera.dart';
import '../core/veera_chat.dart';
import 'brand.dart';
import 'theme.dart';

const double _kBall = 52;

/// Puts Veera's small floating ball over a page. Drag it anywhere along the edges; tap it to talk to Veera.
class VeeraOverlay extends StatefulWidget {
  final AppState state;
  final Widget child;
  const VeeraOverlay({super.key, required this.state, required this.child});
  @override
  State<VeeraOverlay> createState() => _VeeraOverlayState();
}

class _VeeraOverlayState extends State<VeeraOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController _breath = AnimationController(vsync: this, duration: const Duration(seconds: 6))..forward();
  Offset? _drag; // while the finger is down

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final s = widget.state;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => VeeraSheet(state: s),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    return Stack(children: [
      Positioned.fill(child: widget.child),
      Positioned.fill(
        child: LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth, h = box.maxHeight;
          final free = (h - _kBall).clamp(1.0, double.infinity);
          final home = Offset(s.veeraLeft ? 8 : w - _kBall - 8, (s.veeraY * free).clamp(0.0, free));
          final at = _drag ?? home;
          return Stack(children: [
            Positioned(
              left: at.dx.clamp(0.0, (w - _kBall).clamp(0.0, double.infinity)),
              top: at.dy.clamp(0.0, free),
              child: GestureDetector(
                onPanStart: (d) => setState(() => _drag = home),
                onPanUpdate: (d) => setState(() => _drag = (_drag ?? home) + d.delta),
                onPanEnd: (_) {
                  final d = _drag ?? home;
                  s.moveVeera(left: d.dx + _kBall / 2 < w / 2, y: d.dy / free);
                  setState(() => _drag = null);
                },
                onTap: _open,
                child: _Ball(breath: _breath),
              ),
            ),
          ]);
        }),
      ),
    ]);
  }
}

class _Ball extends StatelessWidget {
  final Animation<double> breath;
  const _Ball({required this.breath});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Veera, the helper. Tap to ask a question',
      child: AnimatedBuilder(
        animation: breath,
        builder: (context, child) {
          // three slow breaths when the page opens, then it rests
          final glow = 0.5 + 0.5 * (1 - (breath.value * 3 % 1 * 2 - 1).abs());
          final on = breath.value < 1;
          return Container(
            key: const ValueKey('veera-ball'),
            width: _kBall,
            height: _kBall,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const RadialGradient(center: Alignment(-.3, -.35), colors: [Color(0xFFFFE08A), kBrandOrangeDark, Color(0xFFE25B0B)], stops: [0, .55, 1]),
              boxShadow: [BoxShadow(color: kBrandOrangeDark.withValues(alpha: on ? .25 + .35 * glow : .28), blurRadius: on ? 8 + 14 * glow : 12, spreadRadius: on ? 1 + 3 * glow : 1)],
              border: Border.all(color: Colors.white.withValues(alpha: .55), width: 1.4),
            ),
            child: child,
          );
        },
        child: const Icon(Icons.electric_bolt, color: Colors.white, size: 28),
      ),
    );
  }
}

/// The chat itself.
class VeeraSheet extends StatefulWidget {
  final AppState state;
  const VeeraSheet({super.key, required this.state});
  @override
  State<VeeraSheet> createState() => _VeeraSheetState();
}

class _VeeraSheetState extends State<VeeraSheet> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  late final VeeraChat _chat = widget.state.veera;

  @override
  void initState() {
    super.initState();
    _chat.addListener(_changed);
  }

  @override
  void dispose() {
    _chat.removeListener(_changed);
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
    });
  }

  void _send([String? v]) {
    final t = (v ?? _text.text).trim();
    if (t.isEmpty) return;
    _text.clear();
    _chat.ask(t);
  }

  @override
  Widget build(BuildContext context) {
    final role = _chat.role;
    final customer = role == VeeraRole.customer;
    final name = widget.state.account?.name ?? '';
    final hello = VeeraBrain.greeting(role, name);
    final smart = widget.state.live && widget.state.veeraAi;
    final chips = _chat.messages.isEmpty ? _chat.starters : _chat.chips;
    final kb = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: kb),
      child: Container(
        margin: const EdgeInsets.only(top: 40),
        decoration: BoxDecoration(
          color: C.bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          border: Border(top: BorderSide(color: C.line)),
        ),
        child: Column(children: [
          // header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 6, 8),
            child: Row(children: [
              Container(
                width: 38,
                height: 38,
                decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [Color(0xFFFFC857), kBrandOrange])),
                child: const Icon(Icons.electric_bolt, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Veera', style: TextStyle(color: C.text, fontWeight: FontWeight.w800, fontSize: 17)),
                  Text(
                    '${customer ? 'Customer helper' : 'Staff helper'}${smart ? ' · smart answers on' : ''}',
                    key: const ValueKey('veera-sub'),
                    style: TextStyle(color: C.mute, fontSize: 11.5),
                  ),
                ]),
              ),
              if (_chat.messages.isNotEmpty)
                IconButton(tooltip: 'Clear the chat', onPressed: _chat.clear, icon: Icon(Icons.delete_outline, color: C.mute)),
              IconButton(tooltip: 'Close', onPressed: () => Navigator.of(context).pop(), icon: Icon(Icons.close, color: C.mute)),
            ]),
          ),
          Divider(height: 1, color: C.line),
          // messages
          Expanded(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
              children: [
                _Bubble(text: hello, mine: false),
                for (final m in _chat.messages) _Bubble(text: m.text, mine: m.fromUser),
                if (_chat.busy) const _Bubble(text: 'Veera is thinking...', mine: false, faint: true),
              ],
            ),
          ),
          // suggestions
          if (chips.isNotEmpty && !_chat.busy)
            SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                itemCount: chips.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) => ActionChip(
                  label: Text(chips[i], style: TextStyle(color: C.text, fontSize: 12.5, fontWeight: FontWeight.w600)),
                  backgroundColor: C.chip,
                  side: BorderSide(color: C.line),
                  onPressed: () => _send(chips[i]),
                ),
              ),
            ),
          // input
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 8, 10),
            child: Row(children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('veera-input'),
                  controller: _text,
                  maxLength: kVeeraMaxChars,
                  maxLines: 3,
                  minLines: 1,
                  textInputAction: TextInputAction.send,
                  onSubmitted: _send,
                  style: TextStyle(color: C.text),
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: 'Ask Veera...',
                    hintStyle: TextStyle(color: C.mute),
                    filled: true,
                    fillColor: C.card,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide(color: C.line)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide(color: C.line)),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton.filled(
                key: const ValueKey('veera-send'),
                style: IconButton.styleFrom(backgroundColor: kBrandOrange),
                onPressed: _chat.busy ? null : _send,
                icon: const Icon(Icons.send_rounded, color: Colors.white, size: 20),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  final String text;
  final bool mine, faint;
  const _Bubble({required this.text, required this.mine, this.faint = false});

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: (w * .82).clamp(200.0, 560.0)),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
        decoration: BoxDecoration(
          color: mine ? kBrandOrange : C.card2,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(mine ? 16 : 4),
            bottomRight: Radius.circular(mine ? 4 : 16),
          ),
          border: mine ? null : Border.all(color: C.line),
        ),
        child: SelectableText(
          text,
          style: TextStyle(color: mine ? Colors.white : (faint ? C.mute : C.text), fontSize: 14, height: 1.35, fontStyle: faint ? FontStyle.italic : FontStyle.normal),
        ),
      ),
    );
  }
}
