// SEWAAN — Bagian jadwal survei di kartu pesanan kontrakan.
//
// Dipakai kedua sisi: penyewa (Pesanan Kontrakan Saya) dan pemilik
// (Pesanan Kontrakan). Menampilkan keadaan jadwal (belum ada usulan /
// menunggu pihak lain / menunggu saya / disepakati) dan tombol
// Usulkan / Setujui / Usulkan jadwal lain. Warna dari tema (kontras
// aman mode terang + gelap).

import 'package:flutter/material.dart';

import '../../core/supabase_client.dart';
import '../../data/models/kontrakan_order.dart';
import '../../data/repositories/kontrakan_repository.dart';
import 'kontrakan_survey.dart';
import 'survey_reminder.dart';

/// Pemilih tanggal + jam survei: tanggal besok s.d. +14 hari, jam
/// 08.00–17.00 (chip). Mengembalikan pilihan atau null bila batal.
Future<DateTime?> pickSurveySchedule(BuildContext context) async {
  final now = DateTime.now();
  final window = surveyDateWindow(now);
  final date = await showDatePicker(
    context: context,
    initialDate: window.first,
    firstDate: window.first,
    lastDate: window.last,
    helpText: 'Pilih tanggal survei',
  );
  if (date == null || !context.mounted) return null;
  final hour = await showDialog<int>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Pilih jam survei'),
      content: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final h in surveyHourChoices)
            ChoiceChip(
              label: Text('${h.toString().padLeft(2, '0')}.00'),
              selected: false,
              onSelected: (_) => Navigator.of(dialogContext).pop(h),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Batal'),
        ),
      ],
    ),
  );
  if (hour == null) return null;
  return DateTime(date.year, date.month, date.day, hour);
}

class SurveyScheduleSection extends StatefulWidget {
  const SurveyScheduleSection({
    required this.order,
    required this.isRenter,
    required this.onChanged,
    super.key,
  });

  final KontrakanOrder order;

  /// true di sisi penyewa, false di sisi pemilik (untuk kata-kata).
  final bool isRenter;

  /// Dipanggil sesudah usulan/persetujuan tersimpan (muat ulang daftar).
  final VoidCallback onChanged;

  @override
  State<SurveyScheduleSection> createState() => _SurveyScheduleSectionState();
}

class _SurveyScheduleSectionState extends State<SurveyScheduleSection> {
  final _repo = KontrakanRepository();
  bool _busy = false;

  String get _otherName => widget.isRenter ? 'pemilik' : 'penyewa';

  @override
  void initState() {
    super.initState();
    // Jadwal sudah disepakati dan terlihat di HP ini: pastikan
    // pengingat 2 jam sebelum survei terjadwal di HP ini juga.
    final agreedAt = widget.order.surveyAgreedAt;
    if (agreedAt != null) {
      SurveyReminder.instance.scheduleForAgreedSurvey(
        orderId: widget.order.id,
        orderCode: widget.order.orderCode,
        agreedAt: agreedAt,
      );
    }
  }

  Future<void> _propose() async {
    final choice = await pickSurveySchedule(context);
    if (choice == null || !mounted) return;
    final error = validateSurveyChoice(choice, DateTime.now());
    if (error != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    setState(() => _busy = true);
    final result = await _repo.proposeSurveySchedule(
      orderId: widget.order.id,
      at: choice,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (result.isFail) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(result.message ?? 'Gagal menyimpan jadwal survei.')));
      return;
    }
    // Usulan baru membatalkan kesepakatan lama + pengingatnya.
    await SurveyReminder.instance.cancelForOrder(widget.order.id);
    widget.onChanged();
  }

  Future<void> _approve() async {
    setState(() => _busy = true);
    final result = await _repo.approveSurveySchedule(
      orderId: widget.order.id,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (result.isFail) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(result.message ?? 'Gagal menyimpan jadwal survei.')));
      return;
    }
    final agreedAt = widget.order.surveyProposedAt;
    if (agreedAt != null) {
      await SurveyReminder.instance.scheduleForAgreedSurvey(
        orderId: widget.order.id,
        orderCode: widget.order.orderCode,
        agreedAt: agreedAt,
      );
    }
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    if (order.flow != 'survey') return const SizedBox.shrink();
    final state = surveyScheduleState(
      proposedAt: order.surveyProposedAt,
      proposedBy: order.surveyProposedBy,
      agreedAt: order.surveyAgreedAt,
      myUserId: SewaanSupabase.userId,
    );
    final editable = canEditSurveySchedule(
      flow: order.flow,
      status: order.status,
    );
    final theme = Theme.of(context);
    final String text = switch (state) {
      SurveyScheduleState.agreed =>
        'Jadwal survei disepakati: '
            '${surveyScheduleLabel(order.surveyAgreedAt!)}. '
            'Pengingat berbunyi 2 jam sebelumnya.',
      SurveyScheduleState.waitingOther =>
        'Usulan jadwal survei Anda: '
            '${surveyScheduleLabel(order.surveyProposedAt!)}. '
            'Menunggu persetujuan $_otherName.',
      SurveyScheduleState.waitingMe =>
        '$_otherName mengusulkan survei: '
            '${surveyScheduleLabel(order.surveyProposedAt!)}. '
            'Setujui atau usulkan jadwal lain.',
      SurveyScheduleState.none =>
        editable
            ? 'Belum ada jadwal survei. Usulkan tanggal dan jamnya.'
            : 'Belum ada jadwal survei yang disepakati.',
    };
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            text,
            style: TextStyle(
              fontWeight: state == SurveyScheduleState.agreed
                  ? FontWeight.w700
                  : FontWeight.w600,
              color: state == SurveyScheduleState.agreed
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurface,
            ),
          ),
          if (editable) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                if (state == SurveyScheduleState.waitingMe)
                  FilledButton.icon(
                    onPressed: _busy ? null : _approve,
                    icon: const Icon(Icons.check),
                    label: const Text('Setujui jadwal'),
                  ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _propose,
                  icon: const Icon(Icons.schedule),
                  label: Text(
                    switch (state) {
                      SurveyScheduleState.none => 'Usulkan jadwal survei',
                      SurveyScheduleState.agreed => 'Ubah jadwal survei',
                      _ => 'Usulkan jadwal lain',
                    },
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
