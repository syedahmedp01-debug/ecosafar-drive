import 'package:flutter/material.dart';

import '../api.dart';
import '../core/theme.dart';
import '../ui/widgets/kit.dart';

/// Opens the AI chat about one car, or about every car when [vehicle] is null.
void askAi(BuildContext context, {String? vehicle}) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => AskPage(vehicle: vehicle)));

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
  void dispose() {
    text.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _down() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (scroll.hasClients) scroll.animateTo(scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      });

  Future<void> _ask(String s) async {
    final q = s.trim();
    if (q.isEmpty || waiting != null) return;
    text.clear();
    setState(() {
      waiting = q;
      err = null;
    });
    _down();
    try {
      final a = await Api.I.ask(q, vehicle: widget.vehicle, history: talk);
      talk.add((q: q, a: a));
    } on ApiError catch (e) {
      err = e.oldServer ? 'Asking needs EcoSafar server version 8. Paste the new script in script.google.com and deploy a new version.' : e.message;
      if (mounted) text.text = q;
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
              if (talk.isEmpty && waiting == null) ...[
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
              for (final t in talk) ...[_mine(t.q), _answer(SelectableText(t.a, style: tBody.copyWith(height: 1.45)))],
              if (waiting != null) ...[
                _mine(waiting!),
                _answer(Row(children: [
                  const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 12),
                  Expanded(child: Text('Reading the figures. This can take up to a minute.', style: tBody.copyWith(color: C.muted))),
                ])),
              ],
              if (err != null) Hint(err!, color: C.warn, icon: Icons.info_outline),
              if (talk.isNotEmpty) const Hint('AI can be wrong. Check a figure before you act on it.'),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: TextField(
                  controller: text,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 500,
                  textInputAction: TextInputAction.send,
                  onSubmitted: _ask,
                  decoration: InputDecoration(hintText: 'Ask about $about', counterText: ''),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: waiting != null ? null : () => _ask(text.text),
                icon: const Icon(Icons.arrow_upward),
                tooltip: 'Ask',
                style: IconButton.styleFrom(backgroundColor: C.blue, foregroundColor: Colors.black, fixedSize: const Size(48, 48)),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _mine(String s) => Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(left: 48, bottom: 10, top: 8),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(color: C.card2, borderRadius: BorderRadius.circular(20)),
          child: Text(s, style: tBody),
        ),
      );

  Widget _answer(Widget child) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Padding(padding: EdgeInsets.only(top: 2, right: 12), child: Icon(Icons.auto_awesome, size: 20, color: C.blue)),
        Expanded(child: Padding(padding: const EdgeInsets.only(bottom: 14), child: child)),
      ]);
}
