import 'package:flutter/material.dart';

import '../analysis.dart';
import '../api.dart';
import '../core/theme.dart';
import '../ui/widgets/kit.dart';
import '../core/format.dart';

/// The same battery is in the fleet twice: copies the history of the entry that stopped into the
/// one that still gets data. First only a count, then the owner confirms.
class CopyPanel extends StatefulWidget {
  final Car from, to;
  final VoidCallback onDone;
  const CopyPanel({super.key, required this.from, required this.to, required this.onDone});
  @override
  State<CopyPanel> createState() => _CopyPanelState();
}

class _CopyPanelState extends State<CopyPanel> {
  CopyCount? count;
  bool busy = false;
  String? err;

  Future<void> _run(bool confirm) async {
    setState(() {
      busy = true;
      err = null;
    });
    try {
      final r = await Api.I.copyCar(widget.from.id, widget.to.id, confirm: confirm);
      if (!mounted) return;
      setState(() => count = r);
      if (r.done) widget.onDone();
    } catch (e) {
      if (mounted) {
        setState(() => err = e is ApiError && e.oldServer
            ? 'This needs the newest server script. Paste it in script.google.com and deploy a new version.'
            : '$e${confirm ? ' You can safely try again: nothing is copied twice.' : ''}');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final from = widget.from, to = widget.to, c = count;
    Widget entry(String label, Car x, Color col) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: tLabel),
          Text(x.id, style: tTitle.copyWith(fontSize: 15)),
          Text(x.seen == null ? 'no data yet' : 'last data ${ago(x.seen)}', style: tSmall.copyWith(color: col)),
        ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: entry('COPY FROM', from, C.muted)),
        Padding(padding: const EdgeInsets.fromLTRB(8, 14, 8, 0), child: Icon(Icons.arrow_forward, color: C.blue)),
        Expanded(child: entry('INTO (GETS NEW DATA)', to, C.green)),
      ]),
      const SizedBox(height: 10),
      if (c == null)
        Text('${from.id} is not changed, and nothing is copied twice.', style: tSmall)
      else if (c.done)
        Text('Done. ${c.total == 0 ? 'Nothing was left to copy.' : 'Copied ${c.text}.'} ${to.id} works through the old days the next few times you open it.',
            style: tBody)
      else if (c.total == 0)
        Text('Everything from ${from.id} is already in ${to.id}.', style: tBody)
      else
        Text('${c.text} will be copied into ${to.id}.${c.already > 0 ? ' ${c.already} are there already.' : ''}', style: tBody),
      if (err != null) Hint(err!, color: C.warn, icon: Icons.error_outline),
      const SizedBox(height: 10),
      if (c == null)
        OutlinedButton.icon(
          onPressed: busy ? null : () => _run(false),
          icon: const Icon(Icons.content_copy, size: 18),
          label: Text(busy ? 'Counting…' : 'Copy history from ${from.id}'),
        )
      else if (!c.done && c.total > 0)
        Row(children: [
          FilledButton(onPressed: busy ? null : () => _run(true), child: Text(busy ? 'Copying…' : 'Copy into ${to.id}')),
          TextButton(onPressed: busy ? null : () => setState(() => count = null), child: const Text('Cancel')),
        ]),
    ]);
  }
}

/// Before a car is deleted: warns when its history is not in the other entry of the same battery.
class NotCopiedWarning extends StatefulWidget {
  final String vehicle;
  final List<Car> fleet;
  const NotCopiedWarning(this.vehicle, this.fleet, {super.key});
  @override
  State<NotCopiedWarning> createState() => _NotCopiedWarningState();
}

class _NotCopiedWarningState extends State<NotCopiedWarning> {
  String? text;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final car = widget.fleet.where((c) => normVid(c.id) == normVid(widget.vehicle)).firstOrNull;
    if (car == null) return;
    for (final other in sameBattery(car, widget.fleet)) {
      String? t;
      try {
        final r = await Api.I.copyCar(car.id, other);
        if (r.total > 0) {
          t = 'This is the same battery as $other, and ${r.text} from here are not copied there yet. '
              'Open the car in the Fleet tab and copy the history first.';
        }
      } catch (_) {
        t = 'This is the same battery as $other. It could not be checked if its history is copied there.';
      }
      if (!mounted) return;
      if (t != null) {
        setState(() => text = t);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) =>
      text == null ? const SizedBox() : Hint(text!, color: C.danger, icon: Icons.warning_amber_rounded);
}
