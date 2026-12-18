// SEWAAN - Emergency button (SIMULASI).
//
// IMPORTANT - this is a SIMULATION, clearly labelled as such in the app:
// the SEWAAN admin call centre DOES NOT EXIST YET. This button makes
// NO phone call and opens NO WhatsApp chat, and NO phone/WhatsApp number
// is stored or dialled anywhere. What it does: it files a real
// priority complaint (category 'lainnya', description prefixed
// "[DARURAT] ") into the complaints table, so it lands at the TOP of
// the admin queue. The in-app screen after sending says
// "Laporan darurat terkirim (SIMULASI)".
// When a real call centre exists, this page is where the real
// call/WhatsApp action will be wired - only then.

import 'package:flutter/material.dart';
import '../../app/theme.dart';

import '../../core/errors.dart';
import '../../core/result.dart';
import '../../data/models/booking.dart';
import '../../data/repositories/complaint_repository.dart';

class EmergencyPage extends StatefulWidget {
  final String? initialBookingId;
  const EmergencyPage({super.key, this.initialBookingId});

  @override
  State<EmergencyPage> createState() => _EmergencyPageState();
}

class _EmergencyPageState extends State<EmergencyPage> {
  final _repo = ComplaintRepository();
  final _description = TextEditingController();
  late Future<Result<List<Map<String, dynamic>>>> _bookings;
  String? _bookingId;
  bool _busy = false;
  String? _error;
  String? _sentId;

  @override
  void initState() {
    super.initState();
    _bookingId = widget.initialBookingId;
    _bookings = _repo.myBookings();
  }

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  static String _friendly(String message) =>
      message.contains('masuk dulu')
      ? message
      : SewaanErrorMessages.from(message);

  Future<void> _send() async {
    if (_sentId != null) return;
    if (_description.text.trim().isEmpty) {
      setState(() => _error = 'Tulis dulu apa keadaan daruratnya.');
      return;
    }
    if (_bookingId == null) {
      setState(() => _error = 'Pilih dulu pesanan terkait.');
      return;
    }
    final bookingsResult = await _bookings;
    if (!mounted) return;
    if (bookingsResult is Ok<List<Map<String, dynamic>>> &&
        !bookingsResult.value.any((b) => b['id'] == _bookingId)) {
      setState(() {
        _bookingId = null;
        _error = 'Pilih dulu pesanan terkait.';
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await _repo.fileComplaint(
      bookingId: _bookingId!,
      category: 'lainnya',
      description: _description.text,
      emergency: true,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (r is Fail<String>) {
      setState(() => _error = r.message);
      return;
    }
    setState(() => _sentId = (r as Ok<String>).value);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('DARURAT'),
        backgroundColor: Colors.red,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Card(
            color: Color(0xFFFFEBEE),
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Bila ada bahaya langsung, telepon 112 atau hubungi '
                'RT/RW terdekat dulu. Formulir ini hanya laporan '
                'ke admin SEWAAN.',
                style: TextStyle(
                  color: SewaanColors.onLight,
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Card(
            color: Color(0xFFFFEBEE),
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'SIMULASI DARURAT',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.red,
                      fontSize: 18,
                    ),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Ini SIMULASI. Call center admin SEWAAN belum ada, '
                    'jadi tombol ini TIDAK menelepon siapa pun dan TIDAK '
                    'membuka WhatsApp. Laporan darurat Anda dikirim '
                    'sebagai pengaduan prioritas DARURAT ke antrean admin '
                    '(paling atas).',
                    style: const TextStyle(color: SewaanColors.onLight),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (_sentId != null)
            Card(
              color: Colors.green.shade50,
              child: ListTile(
                textColor: SewaanColors.onLight,
                iconColor: SewaanColors.emerald,
                leading: const Icon(Icons.check_circle, color: SewaanColors.emerald),
                title: const Text('Laporan darurat terkirim (SIMULASI)', style: TextStyle(color: SewaanColors.onLight, fontWeight: FontWeight.w700)),
                subtitle: Text(
                  'ID laporan: $_sentId. Laporan ini masuk paling atas antrean admin sebagai DARURAT.',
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
                      'Anda belum punya pesanan. Laporan darurat butuh pesanan terkait - pesanan Anda akan muncul di sini.',
                    ),
                  ),
                );
              }
              return DropdownButtonFormField<String>(
                value: rows.any((b) => b['id'] == _bookingId)
                    ? _bookingId
                    : null,
                hint: const Text('Pilih pesanan terkait'),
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
          TextField(
            controller: _description,
            enabled: _sentId == null,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'Apa keadaan daruratnya?',
              hintText: 'Contoh: mitra berperilaku mengancam, minta uang di luar harga, dll.',
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: Colors.red)),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: _busy || _sentId != null ? null : _send,
            icon: const Icon(Icons.warning),
            label: _busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : Text(
                    _sentId != null
                        ? 'Laporan darurat terkirim (SIMULASI)'
                        : 'Lapor Darurat ke Admin (SIMULASI)',
                  ),
          ),
        ],
      ),
    );
  }
}
