import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_state.dart';
import '../../cloud/links.dart';
import '../../core/format.dart';
import '../../core/qr.dart';
import '../../platform/native.dart';
import '../drive/design.dart';
import '../widgets/common.dart' show confirm;

/// The car for others: a live trip for the family, the battery passport for a buyer, and the car's own
/// page for an iPhone or a computer. Everything opens in any browser (server v11 and the website).
class SharePage extends StatefulWidget {
  const SharePage({super.key});
  @override
  State<SharePage> createState() => _SharePageState();
}

class _SharePageState extends State<SharePage> {
  final _name = TextEditingController();
  int hours = 3;
  String? problem;
  Timer? _tick;
  Links get links => AppState.I.links;

  @override
  void initState() {
    super.initState();
    if (links.ready) unawaited(_do(links.refresh));
    // a link that ends disappears by itself
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick?.cancel();
    _name.dispose();
    super.dispose();
  }

  Future<bool> _do(Future<String?> Function() work) async {
    final err = await work();
    if (mounted) setState(() => problem = err);
    return err == null;
  }

  Future<void> _share() async {
    if (!await _do(() => links.share(hours, _name.text)) || !mounted || links.live.isEmpty) return;
    _sheet(links.live.first);
  }

  void _sheet(LiveLink x) => showLink(context, 'Live until ${_time(x.until)}', links.liveUrl(x), 'Follow the car live until ${_time(x.until)}: ${links.liveUrl(x)}',
      'Whoever has this link sees where the car is, its speed and its battery, until the time is over or you stop it.');

  static String _time(DateTime t) => dayKey(t) == dayKey(DateTime.now()) ? hm(t) : '${dowLabel(t)} ${hm(t)}';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([links, AppState.I.cfg]),
        builder: (context, _) {
          final missing = links.missing;
          return SubPage(title: 'Share', children: [
            if (missing != null) Panel(child: Blank(Icons.link_off, missing)),
            if (missing == null && problem != null) Panel(edge: Hue.mAmber, child: Blank(Icons.cloud_off_outlined, 'EcoSafar could not be asked just now ($problem). Below is what was known last.')),
            _live(missing == null),
            _passport(missing == null),
            _browser(missing == null),
          ]);
        },
      );

  Widget _live(bool on) => Panel(
        title: 'Live trip',
        sub: 'Family sees the car on a map: where it is, how fast it drives, how full it is.',
        trailing: Icon(Icons.share_location, color: Hue.blue, size: 26),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final x in on ? links.live : const <LiveLink>[]) _LinkRow(x, 'Until ${_time(x.until)}', onSend: () => _sheet(x), onStop: () => _do(() => links.stop(x))),
          if (on) ...[
            if (links.live.isNotEmpty) const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: Choice<int>(items: const {1: '1 h', 3: '3 h', 8: '8 h', 24: '1 day'}, value: hours, onChanged: (v) => setState(() => hours = v)),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _name,
              maxLength: 30,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Name on the page, if you like', hintText: 'On the way home', counterText: ''),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: links.busy ? null : _share,
              icon: const Icon(Icons.ios_share, size: 18),
              label: Text(links.busy ? 'One moment…' : 'Share the car live'),
            ),
          ],
          const Note('It shows no name of yours and no car number, and it ends by itself.'),
        ]),
      );

  Widget _passport(bool on) {
    final has = on && links.passport.isNotEmpty;
    return Panel(
      title: 'Battery passport',
      sub: 'The measured facts of this battery on one page, for a buyer or a workshop.',
      trailing: has ? Tag('On', color: Hue.mGreen) : Icon(Icons.verified_outlined, color: Hue.blue, size: 26),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (has) ...[
          Center(child: QrView(links.passUrl)),
          const SizedBox(height: 14),
          Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
                onPressed: () => showLink(context, 'Battery passport', links.passUrl, 'The battery of this car, measured by EcoSafar: ${links.passUrl}',
                    'Real capacity, health, charge cycles and every cell, without a name, a car number or places.'),
                icon: const Icon(Icons.ios_share, size: 18),
                label: const Text('Send')),
            OutlinedButton(onPressed: () => _open(links.passUrl), child: const Text('Open')),
            OutlinedButton(
                onPressed: links.busy
                    ? null
                    : () async {
                        if (await confirm(context, 'Switch the passport off?', 'The link and every printed code stop working for good.', yes: 'Switch off')) {
                          await _do(() => links.setPassport(false));
                        }
                      },
                child: const Text('Switch off')),
          ]),
        ] else if (on)
          FilledButton.tonalIcon(
              onPressed: links.busy ? null : () => _do(() => links.setPassport(true)),
              icon: const Icon(Icons.qr_code_2, size: 19),
              label: const Text('Make the passport')),
        const Note('Real capacity, health, charge cycles and every cell, always up to date. No name, no car number, no places.'),
      ]),
    );
  }

  Widget _browser(bool on) => Panel(
        title: 'On an iPhone or a computer',
        sub: 'The same car in any browser: live map, trips, charging and battery.',
        trailing: Icon(Icons.devices_outlined, color: Hue.blue, size: 26),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (on) ...[
            Center(child: QrView(links.myUrl)),
            const SizedBox(height: 14),
            Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
              FilledButton.icon(
                  onPressed: () => showLink(context, 'My EcoSafar', links.myUrl, 'Our car in the browser: ${links.myUrl}', 'It asks for the car number and the key.'),
                  icon: const Icon(Icons.ios_share, size: 18),
                  label: const Text('Send')),
              OutlinedButton(onPressed: () => _open(links.myUrl), child: const Text('Open')),
            ]),
          ],
          Note('Sign in there with the car number ${AppState.I.cfg.vehicleId.isEmpty ? '' : '${AppState.I.cfg.vehicleId} '}and the key EcoSafar gave you. Only give the key to people who may see everything about the car.'),
        ]),
      );
}

Future<void> _open(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

class _LinkRow extends StatelessWidget {
  final LiveLink x;
  final String when;
  final VoidCallback onSend, onStop;
  const _LinkRow(this.x, this.when, {required this.onSend, required this.onStop});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
        decoration: BoxDecoration(color: Hue.well, borderRadius: BorderRadius.circular(14), border: Border.all(color: Hue.rim)),
        child: Row(children: [
          Dot(Hue.mGreen, size: 9),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(when, style: dBody.copyWith(fontWeight: FontWeight.w600)),
              Text(x.name.isEmpty ? 'Made ${ago(x.made)}' : x.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: dSub),
            ]),
          ),
          IconButton(tooltip: 'Send again', onPressed: onSend, icon: const Icon(Icons.ios_share, size: 20)),
          TextButton(onPressed: onStop, child: Text('Stop', style: TextStyle(color: Hue.red))),
        ]),
      );
}

/// A link to give away: its QR code for somebody next to you, WhatsApp and every other app for the rest.
void showLink(BuildContext context, String title, String url, String text, String what) => showModalBottomSheet<void>(
    context: context, backgroundColor: Hue.panel, isScrollControlled: true, builder: (_) => _LinkSheet(title, url, text, what));

class _LinkSheet extends StatefulWidget {
  final String title, url, text, what;
  const _LinkSheet(this.title, this.url, this.text, this.what);
  @override
  State<_LinkSheet> createState() => _LinkSheetState();
}

class _LinkSheetState extends State<_LinkSheet> {
  bool copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.url));
    if (mounted) setState(() => copied = true); // said on the button: a message at the bottom would be behind this sheet
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.title, style: dTitle.copyWith(fontSize: 20)),
            const SizedBox(height: 6),
            Text(widget.what, style: dSub.copyWith(fontSize: 14)),
            const SizedBox(height: 16),
            Center(child: QrView(widget.url, size: 208)),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => _open('https://wa.me/?text=${Uri.encodeComponent(widget.text)}'),
              icon: const Icon(Icons.chat_outlined, size: 18),
              label: const Text('Send with WhatsApp'),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                    onPressed: () => Native.share(widget.text, widget.title), icon: const Icon(Icons.ios_share, size: 18), label: const Text('Other app')),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                    onPressed: _copy, icon: Icon(copied ? Icons.check : Icons.copy, size: 18), label: Text(copied ? 'Copied' : 'Copy link')),
              ),
            ]),
          ]),
        ),
      );
}

/// A QR code on white, with the quiet edge cameras need.
class QrView extends StatelessWidget {
  final String text;
  final double size;
  const QrView(this.text, {super.key, this.size = 180});
  @override
  Widget build(BuildContext context) => Semantics(
        image: true,
        label: 'QR code of the link',
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: Hue.rim)),
          child: CustomPaint(painter: _QrPainter(text)),
        ),
      );
}

class _QrPainter extends CustomPainter {
  final String text;
  _QrPainter(this.text);
  @override
  void paint(Canvas canvas, Size size) {
    final m = qrCode(text), cell = size.width / (m.length + 8), p = Paint()
      ..color = const Color(0xFF0A1318)
      ..isAntiAlias = false;
    for (var y = 0; y < m.length; y++) {
      for (var x = 0; x < m.length; x++) {
        if (!m[y][x]) continue;
        final from = x;
        while (x + 1 < m.length && m[y][x + 1]) {
          x++; // neighbours in one piece: no fine lines between them
        }
        canvas.drawRect(Rect.fromLTRB((from + 4) * cell, (y + 4) * cell, (x + 5) * cell, (y + 5) * cell), p);
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter o) => o.text != text;
}
