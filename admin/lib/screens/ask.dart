import 'package:flutter/material.dart';

import '../api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../store.dart';
import '../ui/widgets/kit.dart';
import '../voice.dart';
import '../widgets/allow_card.dart';

/// Opens the AI chat about one car, or about every car when [vehicle] is null.
void askAi(BuildContext context, {String? vehicle}) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => AskPage(vehicle: vehicle)));

/// Right to left for Urdu script.
TextDirection _dir(String s) => RegExp(r'^[^A-Za-z\u0600-\u06FF]*[\u0600-\u06FF]').hasMatch(s) ? TextDirection.rtl : TextDirection.ltr;

/// Today's questions. The server counts them (v9); with an older server this phone does.
class _Quota {
  static const perDay = 20;

  static Future<int> onPhone() async {
    final m = await Store.read('asks');
    return m?['day'] == dayKey(DateTime.now()) ? (perDay - (n(m!['n']) ?? 0).round()).clamp(0, perDay) : perDay;
  }

  static Future<void> save(int left) => Store.write('asks', '{"day":"${dayKey(DateTime.now())}","n":${perDay - left}}');
}

class AskPage extends StatefulWidget {
  final String? vehicle;
  const AskPage({super.key, this.vehicle});
  @override
  State<AskPage> createState() => _AskPageState();
}

class _AskPageState extends State<AskPage> {
  // kept while the app is open, one talk for each car and one for the fleet
  static final Map<String, List<({String q, String a})>> _talks = {};
  late final talk = _talks.putIfAbsent(widget.vehicle ?? '', () => []);
  final text = TextEditingController();
  final scroll = ScrollController();
  String? waiting, err;
  NetBlock? block;
  int? left;

  static const _car = [
    'Is this battery healthy?',
    'Why does 100% drop so quickly?',
    'Which cell should I check first?',
    'How can the range get better?',
    'Is ka kharcha petrol se kitna kam hai?',
  ];
  static const _fleet = [
    'Which car needs attention first?',
    'Compare the efficiency of my cars',
    'Which battery is ageing fastest?',
    'Sab gariyon ka haal batao',
  ];

  @override
  void initState() {
    super.initState();
    Voice.I.load();
    text.addListener(() => setState(() {}));
    _count();
  }

  Future<void> _count() async {
    var l = await _Quota.onPhone();
    if (mounted) setState(() => left = l);
    try {
      final a = await Api.I.aiStatus();
      l = a.left ?? l;
      // said before the first question, not after it
      if (a.ready && waiting == null) block = a.block ?? block;
    } catch (_) {
      return; // no internet: the phone's own count stays
    }
    if (mounted) setState(() => left = l);
  }

  /// Google allows the internet now: on with the question that was refused.
  void _allowed() {
    setState(() => block = null);
    toast(context, 'Google allows it now');
    _ask(text.text);
  }

  Future<void> _mic() async {
    if (Voice.I.listening.value) return Voice.I.stop();
    final before = text.text.trim();
    await Voice.I.start((s) {
      if (!mounted) return;
      final all = before.isEmpty ? s : '$before $s';
      final cut = all.length > 500 ? all.substring(0, 500) : all;
      text.value = TextEditingValue(text: cut, selection: TextSelection.collapsed(offset: cut.length));
    }, (p) {
      if (mounted) toast(context, p);
    });
  }

  @override
  void dispose() {
    Voice.I.leave();
    text.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _down() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (scroll.hasClients) scroll.animateTo(scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      });

  Future<void> _ask(String s) async {
    final q = s.trim();
    if (q.isEmpty || waiting != null || left == 0) return;
    Voice.I.leave();
    text.clear();
    setState(() {
      waiting = q;
      err = null;
      block = null;
    });
    _down();
    try {
      final a = await Api.I.ask(q, vehicle: widget.vehicle, history: talk);
      talk.add((q: q, a: a.answer));
      left = a.left ?? ((left ?? _Quota.perDay) - 1).clamp(0, _Quota.perDay);
      await _Quota.save(left!);
    } on ApiError catch (e) {
      block = e.block;
      if (block == null) err = e.oldServer ? 'Asking needs EcoSafar server version 8. Paste the new script in script.google.com and deploy a new version.' : e.message;
      if (mounted) text.text = q;
      _count();
    } catch (e) {
      err = '$e';
    }
    if (!mounted) return;
    setState(() => waiting = null);
    _down();
  }

  @override
  Widget build(BuildContext context) {
    final about = widget.vehicle ?? 'all cars';
    return Scaffold(
      appBar: AppBar(title: Text('Ask about $about'), actions: [
        if (talk.isNotEmpty)
          IconButton(onPressed: waiting != null ? null : () => setState(talk.clear), icon: const Icon(Icons.delete_sweep_outlined), tooltip: 'Clear the talk'),
      ]),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), children: [
              if (talk.isEmpty && waiting == null && block == null) ...[
                const SizedBox(height: 24),
                Center(
                  child: Container(
                    width: 76,
                    height: 76,
                    decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [C.blue, C.green], begin: Alignment.topLeft, end: Alignment.bottomRight)),
                    child: const Icon(Icons.auto_awesome, size: 34, color: Colors.black),
                  ),
                ),
                const SizedBox(height: 18),
                Text('What do you want to know?', textAlign: TextAlign.center, style: tHeader),
                const SizedBox(height: 6),
                Text('Google\'s Gemini answers from ${widget.vehicle == null ? 'your cars\'' : 'this car\'s'} battery, trip and charging figures. English, Urdu or Roman Urdu.',
                    textAlign: TextAlign.center, style: tBody.copyWith(color: C.muted)),
                const SizedBox(height: 24),
                for (final s in widget.vehicle == null ? _fleet : _car)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      color: C.card,
                      borderRadius: BorderRadius.circular(18),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () => _ask(s),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                          child: Row(children: [Expanded(child: Text(s, style: tBody)), Icon(Icons.north_east, size: 18, color: C.faint)]),
                        ),
                      ),
                    ),
                  ),
              ],
              for (final t in talk) ...[_mine(t.q), _answer(SelectableText(t.a, textDirection: _dir(t.a), style: tBody.copyWith(height: 1.45)))],
              if (waiting != null) ...[
                _mine(waiting!),
                _answer(Row(children: [
                  const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 12),
                  Expanded(child: Text('Reading the figures. This can take up to a minute.', style: tBody.copyWith(color: C.muted))),
                ])),
              ],
              if (block != null) AllowCard(block!, onAllowed: _allowed),
              if (err != null) Hint(err!, color: C.warn, icon: Icons.info_outline),
              const Hint('AI can be wrong. Check a figure before you act on it. Leave customers\' names out of your questions: a name in Urdu script is not recognised and would be sent to Google.'),
            ]),
          ),
          _input(about),
        ]),
      ),
    );
  }

  Widget _input(String about) => ListenableBuilder(
        listenable: Listenable.merge([Voice.I.listening, Voice.I.urdu]),
        builder: (context, _) {
          final on = Voice.I.listening.value, ur = Voice.I.urdu.value, none = left == 0;
          return Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                child: Row(children: [
                  Expanded(
                    child: Text(
                        on
                            ? 'Listening. Speak now, then check the text and send it.'
                            : (left == null ? '' : (none ? 'Today\'s questions are used. New ones tomorrow.' : '$left of ${_Quota.perDay} questions left today')),
                        style: tSmall.copyWith(color: on ? C.blue : (none ? C.warn : C.muted))),
                  ),
                  const SizedBox(width: 8),
                  for (final (label, v) in const [('English', false), ('Urdu', true)])
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: ChoiceChip(label: Text(label), tooltip: 'Speak in $label', selected: ur == v, onSelected: (_) => Voice.I.setUrdu(v)),
                    ),
                ]),
              ),
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  child: TextField(
                    controller: text,
                    enabled: !none,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 500,
                    textDirection: _dir(text.text),
                    textInputAction: TextInputAction.send,
                    onSubmitted: _ask,
                    decoration: InputDecoration(hintText: 'Ask about $about', counterText: ''),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: none || waiting != null ? null : _mic,
                  icon: Icon(on ? Icons.stop : Icons.mic_none),
                  tooltip: on ? 'Stop listening' : 'Speak your question',
                  style: IconButton.styleFrom(
                      backgroundColor: on ? C.danger : C.card2, foregroundColor: on ? Colors.black : C.text, fixedSize: const Size(48, 48)),
                ),
                const SizedBox(width: 6),
                IconButton.filled(
                  onPressed: none || waiting != null || text.text.trim().isEmpty ? null : () => _ask(text.text),
                  icon: const Icon(Icons.arrow_upward),
                  tooltip: 'Ask',
                  style: IconButton.styleFrom(backgroundColor: C.blue, foregroundColor: Colors.black, fixedSize: const Size(48, 48)),
                ),
              ]),
            ]),
          );
        },
      );

  Widget _mine(String s) => Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(left: 48, bottom: 10, top: 8),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(color: C.card2, borderRadius: BorderRadius.circular(20)),
          child: Text(s, textDirection: _dir(s), style: tBody),
        ),
      );

  Widget _answer(Widget child) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Padding(padding: EdgeInsets.only(top: 2, right: 12), child: Icon(Icons.auto_awesome, size: 20, color: C.blue)),
        Expanded(child: Padding(padding: const EdgeInsets.only(bottom: 14), child: child)),
      ]);
}
