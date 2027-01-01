import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/house/illustration_stats.dart';
import 'package:steriaf/bloc/map/research_trace.dart';

import 'research_trace_page.dart';

/// No local "admin" flag. Verify the current session with the same read-only
/// owner endpoint before offering the button, including on an empty journal.
class OwnerResearchTraceButton extends StatefulWidget {
  const OwnerResearchTraceButton({
    super.key,
    required this.city,
    required this.feature,
    required this.title,
  });
  final String city, feature, title;

  @override
  State<OwnerResearchTraceButton> createState() =>
      _OwnerResearchTraceButtonState();
}

class _OwnerResearchTraceButtonState extends State<OwnerResearchTraceButton> {
  int _request = 0;
  String? _authorizedSession;

  @override
  void initState() {
    super.initState();
    _check();
  }

  @override
  void didUpdateWidget(OwnerResearchTraceButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.city != widget.city || oldWidget.feature != widget.feature) {
      _check();
    }
  }

  Future<void> _check() async {
    final request = ++_request;
    final session = context.read<AccountCubit>().state.session;
    setState(() => _authorizedSession = null);
    if (session == null) return;
    bool allowed = false;
    try {
      final page = await const ResearchTraceRepository().list(
        city: widget.city,
        feature: widget.feature,
        session: session,
        limit: 1,
      );
      if (page != null) {
        allowed = true;
      } else {
        // Older server or missing trace: a 404 alone is not authorization.
        // Reuse the established private owner statistics check, never a
        // cached local role, and let the full page report "no trace".
        final stats = await IllustrationStats.fetch(session: session);
        allowed = stats?.costs != null;
      }
    } on ResearchTraceDenied {
      // Explicit denial must never fall back to another endpoint.
    } catch (_) {
      // A failed check never grants access.
    }
    if (!mounted ||
        request != _request ||
        context.read<AccountCubit>().state.session != session)
      return;
    if (allowed) setState(() => _authorizedSession = session);
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<AccountCubit>().state.session;
    void open() async {
      await ResearchTracePage.open(
        context,
        city: widget.city,
        feature: widget.feature,
        title: widget.title,
      );
      // A denied/revoked session is rechecked when returning.
      if (mounted) _check();
    }

    return BlocListener<AccountCubit, AccountState>(
      listenWhen: (old, now) => old.session != now.session,
      listener: (_, __) => _check(),
      child: session == null || session != _authorizedSession
          ? const SizedBox.shrink()
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Divider(height: 1),
              TextButton(
                key: const ValueKey('owner-research-trace'),
                onPressed: open,
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  // Desktop adaptive compact density would otherwise shrink
                  // the actual semantic/hit target to 36 logical pixels.
                  visualDensity: VisualDensity.standard,
                  tapTargetSize: MaterialTapTargetSize.padded,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
                child: const Row(children: [
                  Expanded(child: Text('Ход поиска')),
                  Icon(Icons.chevron_right, size: 22),
                ]),
              ),
            ]),

    );
  }
}
