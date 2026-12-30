import 'package:flutter/material.dart';
import 'package:moonfin_design/moonfin_design.dart';

import '../../../../l10n/app_localizations.dart';
import '../widgets/active_sessions_card.dart';

/// The dialog owns its controls for the lifetime of a single playback target.
/// Never key the controls on progress, playback state or a translated label.
class TvAdminSession extends StatefulWidget {
  const TvAdminSession({
    super.key,
    required this.session,
    required this.busy,
    required this.onPlayState,
    required this.onGeneral,
    required this.onMessage,
    required this.onVolume,
    required this.onHome,
    required this.onStop,
    required this.details,
  });

  final Map<String, dynamic> session;
  final bool busy;
  final void Function(String command, {int? seekTicks}) onPlayState;
  final void Function(String command) onGeneral;
  final VoidCallback onMessage, onVolume, onHome, onStop;
  final List<Widget> details;

  @override
  State<TvAdminSession> createState() => _TvAdminSessionState();
}

class _TvAdminSessionState extends State<TvAdminSession> {
  double? _scrub;

  String _time(int ticks) {
    final d = Duration(microseconds: ticks ~/ 10);
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return d.inHours > 0 ? '${d.inHours}:$m:$s' : '$m:$s';
  }

  Widget _timeline(int position, int duration, bool enabled) {
    final fraction = (_scrub ?? position / duration).clamp(0.0, 1.0);
    return Row(
      key: const ValueKey('tv-session-position'),
      children: [
        Text(_time((fraction * duration).round())),
        Expanded(
          child: enabled
              ? Slider(
                  value: fraction,
                  onChanged: (v) => setState(() => _scrub = v),
                  onChangeEnd: (v) {
                    setState(() => _scrub = null);
                    widget.onPlayState(
                      'Seek',
                      seekTicks: (duration * v).round(),
                    );
                  },
                )
              : Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 16,
                  ),
                  child: LinearProgressIndicator(value: fraction),
                ),
        ),
        Text(_time(duration)),
      ],
    );
  }

  Widget _group(String title, List<Widget> actions) {
    final theme = Theme.of(context);
    return Expanded(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            theme.colorScheme.onSurface.withValues(alpha: .055),
            theme.colorScheme.surface,
          ),
          borderRadius: AppRadius.circular(14),
          border: Border.all(
            color: theme.colorScheme.onSurface.withValues(alpha: .1),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  title,
                  style: theme.textTheme.titleSmall,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: actions,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final s = widget.session;
    final user = s['UserName'] as String? ?? l.unknown;
    final device = [
      s['Client'],
      s['DeviceName'],
      s['ApplicationVersion'],
    ].whereType<String>().where((text) => text.isNotEmpty).join('  ·  ');
    final item = s['NowPlayingItem'] as Map?;
    final play = s['PlayState'] as Map?;
    final paused = play?['IsPaused'] == true;
    final muted = play?['IsMuted'] == true;
    final position = (play?['PositionTicks'] as num?)?.toInt();
    final duration = (item?['RunTimeTicks'] as num?)?.toInt();
    final volume = (play?['VolumeLevel'] as num?)?.round();
    final method = tvPlayMethod(s);
    final control = s['SupportsRemoteControl'] == true;
    final seekable = control && play?['CanSeek'] != false;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: c.primaryContainer,
                child: Text(
                  user.isEmpty ? '?' : user.characters.first.toUpperCase(),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      device,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: c.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (widget.busy)
                const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              IconButton(
                key: const ValueKey('tv-session-close'),
                autofocus: !control,
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          if (item != null) ...[
            const SizedBox(height: 12),
            Text(
              [
                item['SeriesName'],
                item['Name'],
              ].whereType<String>().join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            if (method != null)
              Text(
                playMethodLabel(method, l),
                style: theme.textTheme.bodyLarge?.copyWith(color: c.primary),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            if (position != null && duration != null && duration > 0)
              _timeline(position, duration, seekable),
          ],
          if (control) ...[
            const SizedBox(height: 8),
            Wrap(
              key: const ValueKey('tv-session-actions'),
              spacing: 12,
              runSpacing: 8,
              children: [
                if (item != null)
                  FilledButton.icon(
                    autofocus: true,
                    onPressed: () => widget.onPlayState('PlayPause'),
                    icon: Icon(paused ? Icons.play_arrow : Icons.pause),
                    // Keep the remaining controls still on a WebSocket update.
                    label: IndexedStack(
                      alignment: Alignment.center,
                      index: paused ? 1 : 0,
                      children: [Text(l.pause), Text(l.play)],
                    ),
                  ),
                OutlinedButton.icon(
                  key: const ValueKey('tv-session-message'),
                  autofocus: item == null,
                  onPressed: widget.onMessage,
                  icon: const Icon(Icons.chat_bubble_outline),
                  label: Text(l.adminSendMessage),
                ),
                if (item != null)
                  OutlinedButton.icon(
                    onPressed: widget.onStop,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: c.onSurface,
                      iconColor: c.error,
                      side: BorderSide(color: c.error.withValues(alpha: .58)),
                    ),
                    icon: const Icon(Icons.stop),
                    label: Text(l.stop),
                  ),
              ],
            ),
            if (item != null) ...[
              const SizedBox(height: 14),
              Row(
                key: const ValueKey('tv-session-playback'),
                children: [
                  _group(l.playback, [
                    for (final (icon, label, command) in [
                      (Icons.skip_previous, l.sessionPrev, 'PreviousTrack'),
                      (Icons.replay_10, l.sessionRewind, 'Rewind'),
                      (Icons.forward_10, l.sessionForward, 'FastForward'),
                      (Icons.skip_next, l.sessionNext, 'NextTrack'),
                    ])
                      IconButton(
                        tooltip: label,
                        icon: Icon(icon),
                        onPressed: () => widget.onPlayState(command),
                      ),
                  ]),
                  const SizedBox(width: 14),
                  _group(l.volume, [
                    IconButton(
                      icon: Icon(muted ? Icons.volume_off : Icons.volume_up),
                      tooltip: muted ? l.unmute : l.mute,
                      onPressed: () =>
                          widget.onGeneral(muted ? 'Unmute' : 'Mute'),
                    ),
                    IconButton(
                      icon: const Icon(Icons.remove),
                      tooltip: l.sessionVolumeDown,
                      onPressed: () => widget.onGeneral('VolumeDown'),
                    ),
                    TextButton(
                      onPressed: widget.onVolume,
                      child: Text(volume == null ? l.volume : '$volume %'),
                    ),
                    IconButton(
                      icon: const Icon(Icons.add),
                      tooltip: l.sessionVolumeUp,
                      onPressed: () => widget.onGeneral('VolumeUp'),
                    ),
                  ]),
                ],
              ),
            ],
            const SizedBox(height: 10),
            Align(
              key: const ValueKey('tv-session-home'),
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: widget.onHome,
                icon: const Icon(Icons.home_outlined),
                label: Text(l.tvAdminRemoteHome),
              ),
            ),
          ],
          // Give the remote a destination below the final action. Otherwise
          // the read-only transcoding details can remain below the viewport.
          if (widget.details.isNotEmpty)
            Focus(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: widget.details,
              ),
            ),
        ],
      ),
    );
  }
}
