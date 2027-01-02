import 'package:flutter/material.dart';
import '../data/headmaster_term_closure_api_client.dart';

/// The server determines eligibility and records the authenticated signer.
class TermSignOffAction extends StatefulWidget {
  const TermSignOffAction({
    super.key,
    required this.client,
    required this.schoolId,
    required this.area,
    this.onSigned,
  });

  final HeadmasterTermClosureApiClient client;
  final String schoolId;
  final SignOffArea area;
  final VoidCallback? onSigned;

  @override
  State<TermSignOffAction> createState() => _TermSignOffActionState();
}

class _TermSignOffActionState extends State<TermSignOffAction> {
  late Future<SignOffStatus> _status;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() {
    _status = widget.client.signOffStatus(widget.schoolId, widget.area);
  }

  Future<void> _confirm(SignOffStatus status) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Close term for ${widget.area.label}?'),
        content: Text(
          'Confirm that the reconciliation is complete. SMA will record your name and the time, '
          'and tick the headmaster’s checklist. Later transactions will count towards the next term. '
          'This sign-off is permanent.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Close term'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => _saving = true);
    try {
      final signed = await _saveOrVerify(status.termId);
      if (!mounted) return;
      setState(() {
        _status = Future.value(signed);
      });
      if (signed.signed) widget.onSigned?.call();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
      setState(_refresh);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<SignOffStatus> _saveOrVerify(int termId) async {
    try {
      return await widget.client.signOff(widget.schoolId, widget.area, termId);
    } catch (_) {
      // A lost response can follow a successful, permanent sign-off.
      final current = await widget.client.signOffStatus(
        widget.schoolId,
        widget.area,
      );
      if (current.termId == termId && current.signed) return current;
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<SignOffStatus>(
    future: _status,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return TextButton.icon(
          onPressed: () => setState(_refresh),
          icon: const Icon(Icons.refresh),
          label: const Text('Retry loading term sign-off'),
        );
      }
      final status = snapshot.data;
      if (status == null || !status.applicable) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final summary = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${widget.area.label} · Term sign-off',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    Text(status.detail),
                  ],
                );
                final actions = status.signed
                    ? const Icon(Icons.check_circle, color: Colors.teal)
                    : Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          IconButton(
                            tooltip: 'Refresh sign-off status',
                            onPressed: _saving
                                ? null
                                : () => setState(_refresh),
                            icon: const Icon(Icons.refresh),
                          ),
                          FilledButton.icon(
                            onPressed:
                                status.canSign &&
                                    !_saving &&
                                    snapshot.connectionState ==
                                        ConnectionState.done
                                ? () => _confirm(status)
                                : null,
                            icon: const Icon(Icons.task_alt),
                            label: Text(_saving ? 'Saving…' : 'Close term'),
                          ),
                        ],
                      );
                if (constraints.maxWidth < 480) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [summary, const SizedBox(height: 10), actions],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: summary),
                    const SizedBox(width: 16),
                    actions,
                  ],
                );
              },
            ),
          ),
        ),
      );
    },
  );
}
