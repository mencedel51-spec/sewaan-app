// SEWAAN MITRA — Jam kerja + hari libur (tugas 5 ronde 15 Des 2026).
//
// Mitra mengatur jam kerja per hari; tombol Online tetap ada dan
// terpisah. Tersimpan JSON di partner_profiles.work_hours (0062),
// tampil ke pelanggan lewat view 0063, dan dipakai server untuk
// membuktikan bentrok "di luar jam kerja" (booking_conflict_proven).
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/result.dart';
import '../../core/work_hours.dart';
import '../../data/repositories/partner_repository.dart';

class WorkHoursSection extends StatefulWidget {
  const WorkHoursSection({
    required this.partnerProfileId,
    required this.initialWorkHours,
    super.key,
  });

  final String partnerProfileId;
  final String? initialWorkHours;

  @override
  State<WorkHoursSection> createState() => _WorkHoursSectionState();
}

class _WorkHoursSectionState extends State<WorkHoursSection> {
  final _repo = PartnerRepository();
  late WorkHours _days =
      parseWorkHours(widget.initialWorkHours) ?? defaultWorkHours();
  bool _busy = false;

  Future<void> _save() async {
    setState(() => _busy = true);
    final r = await _repo.updateProfile(widget.partnerProfileId, {
      'work_hours': encodeWorkHours(_days),
    });
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(r is Fail<void> ? r.message : 'Jam kerja disimpan.'),
      ),
    );
  }

  Widget _hourDropdown(int value, ValueChanged<int> onChanged) {
    return DropdownButton<int>(
      value: value,
      items: [
        for (var h = 0; h <= 24; h++)
          DropdownMenuItem(
            value: h,
            child: Text('${h.toString().padLeft(2, '0')}.00'),
          ),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.schedule, color: SewaanColors.emerald),
                const SizedBox(width: 8),
                Text('Jam Kerja', style: theme.textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Jam Anda menerima pesanan. Pelanggan melihatnya di '
              'profil Anda. Tombol Online tetap mengatur Anda sedang '
              'siap menerima pesanan atau tidak.',
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < 7; i++)
              Row(
                children: [
                  SizedBox(width: 72, child: Text(workDayLabels[i])),
                  Switch(
                    value: _days[i] != null,
                    onChanged: (on) => setState(() {
                      _days[i] = on ? (start: 8, end: 17) : null;
                    }),
                  ),
                  if (_days[i] == null)
                    const Text('Libur')
                  else ...[
                    _hourDropdown(_days[i]!.start, (v) {
                      setState(() {
                        final end = _days[i]!.end;
                        _days[i] = (
                          start: v,
                          end: v < end
                              ? end
                              : v + 1 > 24
                              ? 24
                              : v + 1,
                        );
                      });
                    }),
                    const Text(' – '),
                    _hourDropdown(_days[i]!.end, (v) {
                      setState(() {
                        final start = _days[i]!.start;
                        _days[i] = (
                          start: v > start
                              ? start
                              : v - 1 < 0
                              ? 0
                              : v - 1,
                          end: v,
                        );
                      });
                    }),
                  ],
                ],
              ),
            const SizedBox(height: 8),
            Text(
              workHoursSummary(_days),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(_busy ? 'Menyimpan...' : 'Simpan jam kerja'),
            ),
          ],
        ),
      ),
    );
  }
}
