import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../book.dart';
import '../core/qr.dart';
import '../core/theme.dart';
import '../ui/widgets/kit.dart';
import '../widgets/sections.dart';
import 'customers.dart' show waNumber;

/// The public page with the measured facts of one battery: switch it on, print its code, send its link.
class PassportPanel extends StatefulWidget {
  final String vehicle, id, phone;
  final int version;
  final Future<void> Function() onChanged;
  const PassportPanel({super.key, required this.vehicle, required this.version, required this.id, required this.phone, required this.onChanged});
  @override
  State<PassportPanel> createState() => _PassportPanelState();
}

class _PassportPanelState extends State<PassportPanel> {
  bool busy = false;

  Future<void> _set(bool on) async {
    if (!on && !await confirm(context, 'Switch the passport off?', 'The link and every printed code stop working for good.', yes: 'Switch off', danger: true)) return;
    setState(() => busy = true);
    String? e;
    try {
      await Api.I.passport(widget.vehicle, on);
      await widget.onChanged();
    } catch (x) {
      e = '$x';
    }
    if (!mounted) return;
    setState(() => busy = false);
    toast(context, e ?? (on ? 'The passport is on' : 'The passport is off'));
  }

  @override
  Widget build(BuildContext context) {
    if (widget.version < 11) return const NeedServer('The battery passport', version: 11);
    final site = Customers.I.settings.site, on = widget.id.isNotEmpty, url = '$site/passport/#${widget.id}';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('One page with the measured facts of this battery, for a buyer or a workshop. No name, no car number, no places. The customer can switch it on and off too.',
          style: tSmall),
      const SizedBox(height: 14),
      if (!on)
        FilledButton(onPressed: busy ? null : () => _set(true), child: Text(busy ? 'One moment…' : 'Switch on'))
      else ...[
        if (site.isEmpty)
          const Hint('It is on. Enter the address of your website in Settings to get its link and code.', color: C.warn, icon: Icons.link_off)
        else ...[
          Center(child: QrView(url)),
          const SizedBox(height: 6),
          Center(child: Text('Print this code and put it on the battery box', style: tSmall)),
          const SizedBox(height: 14),
        ],
        Wrap(spacing: 8, runSpacing: 4, children: [
          if (site.isNotEmpty) ...[
            FilledButton.icon(
                onPressed: () => launchUrl(
                    Uri.parse('https://wa.me/${waNumber(widget.phone)}?text=${Uri.encodeComponent('The battery of your car, measured by EcoSafar: $url')}'),
                    mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.chat_outlined, size: 18),
                label: const Text('Send')),
            OutlinedButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: url));
                  toast(context, 'Link copied');
                },
                icon: const Icon(Icons.copy, size: 18),
                label: const Text('Copy link')),
            TextButton(onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication), child: const Text('Open')),
          ],
          TextButton(style: TextButton.styleFrom(foregroundColor: C.danger), onPressed: busy ? null : () => _set(false), child: const Text('Switch off')),
        ]),
      ],
    ]);
  }
}

/// A QR code on white, with the quiet edge cameras need.
class QrView extends StatelessWidget {
  final String text;
  final double size;
  const QrView(this.text, {super.key, this.size = 190});
  @override
  Widget build(BuildContext context) => Semantics(
        image: true,
        label: 'QR code of the link',
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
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
        if (m[y][x]) canvas.drawRect(Rect.fromLTRB((x + 4) * cell, (y + 4) * cell, (x + 5) * cell, (y + 5) * cell), p);
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter o) => o.text != text;
}
