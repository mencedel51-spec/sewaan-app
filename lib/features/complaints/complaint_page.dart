// SEWAAN - Complaint form (pengaduan) + my complaints.
// Consumer reporting flow (Q1-Q6): pick one of MY bookings, pick the
// problem category, write what happened, send. Only the booking owner
// can file (enforced in ComplaintRepository). The complaint is a real
// record in the complaints table for admin: it holds the written
// decision/resolution, who resolved it and when (resolution,
// resolved_by, resolved_at) and the audit trail (created_at/updated_at).
// The admin decision and the (max 1) appeal to a different admin are
// NOT built here - this is the consumer reporting side only.
import 'package:flutter/material.dart';
import '../../app/theme.dart';
import '../../core/errors.dart';
import '../../core/result.dart';
import '../../data/models/booking.dart';
import '../../data/repositories/complaint_repository.dart';

class ComplaintPage extends StatefulWidget {
  final String? initialBookingId;
  const ComplaintPage({super.key, this.initialBookingId});
  @override
  State<ComplaintPage> createState() => _ComplaintPageState();
}

class _ComplaintPageState extends State<ComplaintPage> {
  final _repo = ComplaintRepository();
  final _description = TextEditingController();
  late Future<Result<List<Map<String, dynamic>>>> _bookings;
  late Future<Result<List<Map<String, dynamic>>>> _mine;
  String? _bookingId;
  String _category = complaintCategories.last;
  bool _busy = false;
  String? _error;
  String? _sentId;
  @override
  void initState() {
    super.initState();
    _bookingId = widget.initialBookingId;
    _bookings = _repo.myBookings();
    _mine = _repo.myComplaints();
  }
  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }
  static String _categoryLabel(String? category) => switch (category) {
    'tidak datang' => 'Mitra tidak datang',
    'hasil buruk' => 'Hasil kerja buruk',
    'pembayaran' => 'Pembayaran',
    'perilaku' => 'Perilaku mitra',
    'lainnya' => 'Lainnya',
    _ => category ?? '-',
  };

  static String _statusLabel(String? status) => switch (status) {
    'open' => 'Menunggu ditinjau',
    'in_review' => 'Sedang diproses',
    'resolved' => 'Selesai',
    'rejected' => 'Ditolak',
    _ => status ?? '-',
  };

  static String _friendly(String message) =>
      message.contains('masuk dulu')
      ? message
      : SewaanErrorMessages.from(message);

  Future<void> _submit() async {
    if (_sentId != null) return;
    if (_description.text.trim().isEmpty) {
      setState(
        () => _error = 'Ceritakan dulu masalahnya, jangan dikosongkan.',
      );
      return;
    }
    if (_bookingId == null) {
      setState(() => _error = 'Pilih dulu pesanan yang mau diadukan.');
      return;
    }
    // Pesanan awal dari tautan bisa saja tidak ada di daftar
    // (mis. bukan milik pelanggan ini): jangan kirim membabi buta.
    final bookingsResult = await _bookings;
    if (!mounted) return;
    if (bookingsResult is Ok<List<Map<String, dynamic>>> &&
        !bookingsResult.value.any((b) => b['id'] == _bookingId)) {
      setState(() {
        _bookingId = null;
        _error = 'Pilih dulu pesanan yang mau diadukan.';
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await _repo.fileComplaint(
      bookingId: _bookingId!,
      category: _category,
      description: _description.text,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (r is Fail<String>) {
      setState(() => _error = r.message);
      return;
    }
    setState(() {
      _sentId = (r as Ok<String>).value;
      _mine = _repo.myComplaints();
    });
  }
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pengaduan')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Laporkan bila hasil kerja mitra tidak sesuai. '
            'Pengaduan Anda tercatat untuk admin dan hanya '
            'pelanggan pemilik pesanan yang boleh mengadu.',
          ),
          const SizedBox(height: 16),
          if (_sentId != null)
            Card(
              color: Colors.green.shade50,
              child: ListTile(

                textColor: SewaanColors.onLight,

                iconColor: SewaanColors.emerald,

                leading: const Icon(Icons.check_circle, color: SewaanColors.emerald),

                title: const Text('Pengaduan terkirim', style: TextStyle(color: SewaanColors.onLight, fontWeight: FontWeight.w700)),
                subtitle: Text(
                  'ID pengaduan: $_sentId. Admin akan meninjau dan keputusannya akan tampil di daftar pengaduan Anda di bawah.',
                ),
              ),
            ),
          FutureBuilder<Result<List<Map<String, dynamic>>>>(
            future: _bookings,
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final result = snap.data;
              if (result is Fail<List<Map<String, dynamic>>>) {
                return Text(_friendly(result.message));
              }
              final rows = (result as Ok<List<Map<String, dynamic>>>?)?.value ?? [];
              if (rows.isEmpty) {
                return const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Anda belum punya pesanan, jadi belum ada yang bisa diadukan. Pesanan Anda akan muncul di sini.',
                    ),
                  ),
                );
              }
              return DropdownButtonFormField<String>(
                // Nilai awal yang tidak ada di daftar tidak boleh
                // membuat dropdown crash (T-12).
                value: rows.any((b) => b['id'] == _bookingId)
                    ? _bookingId
                    : null,
                hint: const Text('Pilih pesanan'),
                items: [
                  for (final b in rows)
                    DropdownMenuItem<String>(
                      value: b['id'] as String,
                      child: Text(
                        '${b['booking_code'] ?? '-'} - ${Booking.statusLabels[b['status']] ?? b['status'] ?? '-'}',
                      ),
                    ),
                ],
                onChanged: _sentId != null
                    ? null
                    : (v) => setState(() => _bookingId = v),
              );
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _category,
            decoration: const InputDecoration(labelText: 'Jenis masalah'),
            items: [
              for (final c in complaintCategories)
                DropdownMenuItem<String>(
                  value: c,
                  child: Text(_categoryLabel(c)),
                ),
            ],
            onChanged: _sentId != null
                ? null
                : (v) => setState(() => _category = v ?? 'lainnya'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _description,
            enabled: _sentId == null,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'Ceritakan masalahnya',
              hintText: 'Apa yang terjadi? Kapan? Mitra yang mana?',
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: Colors.red)),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy || _sentId != null ? null : _submit,
            child: _busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(
                    _sentId != null
                        ? 'Pengaduan terkirim'
                        : 'Kirim pengaduan',
                  ),
          ),
          const SizedBox(height: 24),
          Text('Pengaduan saya', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          FutureBuilder<Result<List<Map<String, dynamic>>>>(
            future: _mine,
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final result = snap.data;
              if (result is Fail<List<Map<String, dynamic>>>) {
                return Text(_friendly(result.message));
              }
              final rows = (result as Ok<List<Map<String, dynamic>>>?)?.value ?? [];
              if (rows.isEmpty) {
                return const Text('Belum ada pengaduan.');
              }
              return Column(
                children: [
                  for (final c in rows)
                    Card(
                      child: ListTile(
                        leading: Icon(
                          (c['description'] as String? ?? '').startsWith(emergencyPrefix) ? Icons.warning : Icons.report,
                          color: (c['description'] as String? ?? '').startsWith(emergencyPrefix) ? Colors.red : null,
                        ),
                        title: Text(
                          '${_categoryLabel(c['category'] as String?)} - ${_statusLabel(c['status'] as String?)}',
                        ),
                        subtitle: Text(
                          (c['description'] as String?) ?? '',
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
