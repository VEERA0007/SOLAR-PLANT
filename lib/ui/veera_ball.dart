import 'package:flutter/material.dart';
import '../core/calc.dart';
import '../core/connection_category.dart';
import '../core/quotation.dart';
import '../core/store.dart';
import '../core/veera.dart';
import '../core/veera_chat.dart';
import '../core/veera_quote.dart';
import '../core/veera_voice.dart';
import 'brand.dart';
import 'emp_quotation.dart';
import 'quotation_sheet.dart';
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

  /// The microphone and voice. The real one unless a test hands in a pretend one.
  final VeeraVoice? voice;
  const VeeraSheet({super.key, required this.state, this.voice});
  @override
  State<VeeraSheet> createState() => _VeeraSheetState();
}

class _VeeraSheetState extends State<VeeraSheet> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  late final VeeraChat _chat = widget.state.veera;
  late final VeeraVoice _voice = widget.voice ?? sharedVeeraVoice;
  String _voiceMsg = '';
  bool _heard = false, _sentByVoice = false;
  int _speakingIndex = -1; // the answer whose Listen button was pressed

  @override
  void initState() {
    super.initState();
    _chat.addListener(_changed);
    _chat.onReply = _onReply;
    _voice.listening.addListener(_listeningChanged);
    _jumpToEnd(); // open on the newest message, not the top of a long chat
  }

  @override
  void dispose() {
    _chat.removeListener(_changed);
    if (_chat.onReply == _onReply) _chat.onReply = null;
    _voice.listening.removeListener(_listeningChanged);
    _voice.stopListening();
    _voice.stopSpeaking();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Jumps to the newest message. A long list only knows its true length after it has been laid out, so it jumps twice.
  void _jumpToEnd([int pass = 0]) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
      if (pass < 1) _jumpToEnd(pass + 1);
    });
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
    setState(() => _voiceMsg = '');
    _chat.ask(t);
  }

  // ---- voice

  /// A new answer: read it aloud if the question was spoken, or if the person asked for every answer to be read.
  Future<void> _onReply(VeeraMsg m, {required bool spoken}) async {
    if (!mounted || !(spoken || _chat.readAloud)) return;
    final err = await _voice.speak(m.text, lang: widget.state.lang);
    if (mounted && err != null) setState(() => _voiceMsg = err);
  }

  void _listeningChanged() {
    if (!mounted) return;
    setState(() {});
    // the microphone closed and nothing was heard
    if (!_voice.listening.value && !_heard && !_sentByVoice && _voiceMsg.isEmpty) {
      setState(() => _voiceMsg = 'I did not hear anything. Tap the mic and speak again.');
    }
  }

  Future<void> _toggleMic() async {
    if (_voice.listening.value) {
      await _voice.stopListening();
      return;
    }
    _heard = false;
    _sentByVoice = false;
    setState(() => _voiceMsg = '');
    final err = await _voice.startListening(
      lang: widget.state.lang,
      onWords: (words, done) {
        if (!mounted) return;
        final w = words.trim();
        if (w.isNotEmpty) _heard = true;
        _text.value = TextEditingValue(text: w, selection: TextSelection.collapsed(offset: w.length));
        if (done && w.isNotEmpty && !_sentByVoice) {
          _sentByVoice = true;
          _text.clear();
          _chat.ask(w, spoken: true);
        }
      },
    );
    if (mounted && err != null) setState(() => _voiceMsg = err);
  }

  Future<void> _listenTo(int i, VeeraMsg m) async {
    if (_voice.speaking.value && _speakingIndex == i) {
      await _voice.stopSpeaking();
      return;
    }
    _speakingIndex = i;
    setState(() => _voiceMsg = '');
    final err = await _voice.speak(m.text, lang: widget.state.lang);
    if (mounted && err != null) setState(() => _voiceMsg = err);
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
            padding: const EdgeInsets.fromLTRB(16, 12, 2, 8),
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
                    '${customer ? 'Customer helper' : 'Staff helper'} · ${smart ? 'smart answers on' : 'basic answers'}',
                    key: const ValueKey('veera-sub'),
                    style: TextStyle(color: C.mute, fontSize: 11.5),
                  ),
                ]),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: _voice.speaking,
                builder: (_, talking, __) => talking
                    ? IconButton(key: const ValueKey('veera-stop-speaking'), tooltip: 'Stop reading', onPressed: _voice.stopSpeaking, icon: Icon(Icons.stop_circle_outlined, color: C.red))
                    : IconButton(
                        key: const ValueKey('veera-read-aloud'),
                        tooltip: _chat.readAloud ? 'Reading every answer aloud (tap to stop)' : 'Read every answer aloud',
                        onPressed: () => _chat.readAloud = !_chat.readAloud,
                        icon: Icon(_chat.readAloud ? Icons.volume_up : Icons.volume_off_outlined, color: _chat.readAloud ? kBrandOrange : C.mute),
                      ),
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
                for (var i = 0; i < _chat.messages.length; i++) ..._message(i, _chat.messages[i]),
                if (_chat.busy) const _Bubble(text: 'Veera is thinking...', mine: false, faint: true),
                if (_voice.listening.value) const _Bubble(key: ValueKey('veera-listening'), text: 'Listening... speak now', mine: false, faint: true),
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
          if (_voiceMsg.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 2),
              child: Text(_voiceMsg, key: const ValueKey('veera-voice-msg'), style: TextStyle(color: C.red, fontSize: 12)),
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
                    hintText: 'Ask Veera or tap the mic...',
                    hintStyle: TextStyle(color: C.mute),
                    filled: true,
                    fillColor: C.card,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide(color: C.line)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide(color: C.line)),
                  ),
                ),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: _voice.listening,
                builder: (_, on, __) => IconButton(
                  key: const ValueKey('veera-mic'),
                  tooltip: on ? 'Stop listening' : 'Speak your question',
                  onPressed: _chat.busy ? null : _toggleMic,
                  icon: Icon(on ? Icons.mic : Icons.mic_none, color: on ? C.red : kBrandOrange, size: 26),
                ),
              ),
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

  /// One message: the bubble, and under one of Veera's answers a Listen button and, for a quotation, its card.
  List<Widget> _message(int i, VeeraMsg m) {
    if (m.fromUser) return [_Bubble(text: m.text, mine: true)];
    return [
      _Bubble(text: m.text, mine: false),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: ValueKey('veera-listen-$i'),
          onPressed: () => _listenTo(i, m),
          style: TextButton.styleFrom(minimumSize: const Size(0, 30), padding: const EdgeInsets.symmetric(horizontal: 8), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
          icon: Icon(Icons.volume_up_outlined, size: 16, color: C.mute),
          label: Text('Listen', style: TextStyle(color: C.mute, fontSize: 12)),
        ),
      ),
      if (m.quote != null && _chat.role == VeeraRole.employee) _QuoteCard(key: ValueKey('veera-quote-${m.ms}'), state: widget.state, data: m.quote!),
    ];
  }
}

/// The quotation Veera prepared. Every figure here is worked out by the app's own quotation engine, the same one
/// behind "Give a Quotation", so a quotation made through Veera matches one made by hand.
class _QuoteCard extends StatefulWidget {
  final AppState state;
  final Map<String, dynamic> data;
  const _QuoteCard({super.key, required this.state, required this.data});
  @override
  State<_QuoteCard> createState() => _QuoteCardState();
}

class _QuoteCardState extends State<_QuoteCard> {
  late final QuotationInput? input = quotationFromVeera(
    widget.data,
    tariffFor: (cat, units) => widget.state.book != null ? widget.state.st.cat(tariffCategoryOf(cat)).marginal(units > 0 ? units : 1) : widget.state.site.tariff,
    yieldPerKwDay: widget.state.locationYield,
    monthlyYield: monthlyYieldFor(widget.state),
  );

  Widget _row(String k, String v, {bool strong = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2.5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 92, child: Text(k, style: TextStyle(color: C.mute, fontSize: 12, fontWeight: FontWeight.w600))),
          Expanded(child: Text(v, style: TextStyle(color: strong ? kBrandOrange : C.text, fontSize: strong ? 14.5 : 12.5, fontWeight: strong ? FontWeight.w800 : FontWeight.w600))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final i = input;
    if (i == null) return const SizedBox.shrink();
    final q = Quotation.build(i);
    final estimatedUnits = widget.data['monthlyUnits'] is! num;
    return Container(
      key: const ValueKey('veera-quote-card'),
      margin: const EdgeInsets.fromLTRB(0, 2, 0, 10),
      padding: const EdgeInsets.all(12),
      constraints: BoxConstraints(maxWidth: (MediaQuery.sizeOf(context).width * .9).clamp(240.0, 600.0)),
      decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: kBrandOrange.withValues(alpha: .6))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.description_outlined, color: kBrandOrange, size: 18),
          const SizedBox(width: 6),
          Text('Quotation ready', style: TextStyle(color: C.text, fontWeight: FontWeight.w800, fontSize: 14)),
        ]),
        const SizedBox(height: 6),
        _row('Customer', i.customerName + (i.customerMobile.isEmpty ? '' : ' · ${i.customerMobile}')),
        _row('Site', i.sitePlace),
        _row('System', '${trimNum(q.capacityKwp)} kWp · ${i.systemType} · ${i.moduleStandard} · ${i.phaseType}'),
        _row('Panels', '${i.panelCount} x ${i.panelWp} Wp · ${i.consumerCategory}'),
        _row('Units/month', '${trimNum(i.monthlyUnits)}${estimatedUnits ? ' (estimated from the size)' : ''}'),
        const Divider(height: 14),
        _row(i.gstOn ? 'Gross (incl. GST)' : 'Total cost', inr(q.grossCost)),
        _row('Subsidy', q.subsidy > 0 ? '- ${inr(q.subsidy)}' : 'Not applicable'),
        _row('Net payable', inr(q.netPayable), strong: true),
        _row('Saving a year', inr(q.annualSavings)),
        _row('Payback', q.payback == null ? '-' : '${fmt1(q.payback!)} years'),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              key: const ValueKey('veera-make-quote'),
              onPressed: () => showQuotationSheet(context, widget.state, i),
              icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
              label: const Text('Make PDF / Word', style: TextStyle(fontWeight: FontWeight.w800)),
              style: FilledButton.styleFrom(backgroundColor: kBrandOrange, foregroundColor: Colors.white),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            key: const ValueKey('veera-edit-quote'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => QuotationPage(state: widget.state, initial: i))),
            child: const Text('Change'),
          ),
        ]),
      ]),
    );
  }
}

/// Veera's text as styled spans: **bold** words, bullets ("- ") and any heading marks turned into plain bold lines.
List<InlineSpan> veeraSpans(String text, TextStyle base) {
  final bold = base.copyWith(fontWeight: FontWeight.w800);
  final out = <InlineSpan>[];
  final lines = text.replaceAll('\r', '').split('\n');
  for (var n = 0; n < lines.length; n++) {
    var line = lines[n];
    var allBold = false;
    final head = RegExp(r'^\s*#{1,6}\s+(.*)$').firstMatch(line);
    if (head != null) {
      line = head.group(1)!;
      allBold = true;
    } else {
      final b = RegExp(r'^(\s*)[-*\u2022]\s+(.*)$').firstMatch(line);
      if (b != null) line = '${b.group(1)}\u2022  ${b.group(2)}';
    }
    final parts = line.split('**');
    if (allBold || parts.length.isEven) {
      // a heading, or a stray "**" that never closes: show the words plainly
      out.add(TextSpan(text: parts.join(), style: allBold ? bold : base));
    } else {
      for (var k = 0; k < parts.length; k++) {
        if (parts[k].isEmpty) continue;
        out.add(TextSpan(text: parts[k], style: k.isOdd ? bold : base));
      }
    }
    if (n < lines.length - 1) out.add(TextSpan(text: '\n', style: base));
  }
  return out;
}

class _Bubble extends StatelessWidget {
  final String text;
  final bool mine, faint;
  const _Bubble({super.key, required this.text, required this.mine, this.faint = false});

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final style = TextStyle(color: mine ? Colors.white : (faint ? C.mute : C.text), fontSize: 14, height: 1.35, fontStyle: faint ? FontStyle.italic : FontStyle.normal);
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
        child: SelectableText.rich(TextSpan(style: style, children: mine ? [TextSpan(text: text)] : veeraSpans(text, style))),
      ),
    );
  }
}
