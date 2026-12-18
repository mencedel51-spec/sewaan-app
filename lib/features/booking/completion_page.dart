// SEWAAN MITRA — Bukti penyelesaian (tugas 3 ronde 15 Des 2026).
//
// Sebelum pesanan bisa Selesai, mitra wajib melampirkan foto
// sebelum, foto sesudah, tanda tangan mitra, dan tanda tangan
// pelanggan — atau alasan pelanggan tidak bersedia tanda tangan
// (pesanan ditandai untuk ditinjau admin). Gerbang yang sama
// ditegakkan server di transition_booking (migrasi 0063), jadi
// halaman ini bukan satu-satunya penjaga.
//
// File di bucket PRIVAT booking_photos, folder = booking_id; hanya
// pihak pesanan + admin yang bisa membaca (policy 0063).
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:image_picker/image_picker.dart';

import '../../app/theme.dart';
import '../../core/result.dart';
import '../../core/supabase_client.dart';
import '../../data/repositories/partner_repository.dart';
import 'house_photo.dart';

const bookingPhotosBucket = 'booking_photos';

/// Path bukti di bucket privat (murni, teruji).
String completionPhotoPath({
  required String bookingId,
  required String kind,
  required int timestampMs,
  required String ext,
}) => '$bookingId/${kind}_$timestampMs.$ext';

/// Kelengkapan bukti sebelum tombol Selesai aktif (murni, teruji).
bool completionReady({
  required bool hasBefore,
  required bool hasAfter,
  required bool hasPartnerSignature,
  required bool hasCustomerSignature,
  required String refusalReason,
}) =>
    hasBefore &&
    hasAfter &&
    hasPartnerSignature &&
    (hasCustomerSignature || refusalReason.trim().isNotEmpty);

class CompletionPage extends StatefulWidget {
  const CompletionPage({
    required this.bookingId,
    this.attachOnly = false,
    super.key,
  });

  final String bookingId;

  /// Mode lampirkan-saja (build 68): pesanan sudah `completed`,
  /// bukti dilampirkan tanpa mentransisi status lagi (migrasi 0073
  /// mengizinkan attach untuk pesanan completed).
  final bool attachOnly;

  @override
  State<CompletionPage> createState() => _CompletionPageState();
}

class _CompletionPageState extends State<CompletionPage> {
  final _repo = PartnerRepository();
  XFile? _before;
  XFile? _after;
  final _customerSig = GlobalKey<_SignaturePadState>();
  final _partnerSig = GlobalKey<_SignaturePadState>();
  bool _customerSigned = false;
  bool _partnerSigned = false;
  bool _refused = false;
  final _refusal = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _refusal.dispose();
    super.dispose();
  }

  bool get _ready => completionReady(
    hasBefore: _before != null,
    hasAfter: _after != null,
    hasPartnerSignature: _partnerSigned,
    hasCustomerSignature: _customerSigned,
    refusalReason: _refused ? _refusal.text : '',
  );

  Future<void> _pick(bool before) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera),
              title: const Text('Ambil foto'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('Pilih dari galeri'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted || _busy) return;
    final picked = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1280,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (before) {
        _before = picked;
      } else {
        _after = picked;
      }
    });
  }

  Future<String> _uploadPhoto(String kind, XFile file) async {
    final path = completionPhotoPath(
      bookingId: widget.bookingId,
      kind: kind,
      timestampMs: DateTime.now().millisecondsSinceEpoch,
      ext: safeHousePhotoExtension(file.path),
    );
    await SewaanSupabase.client.storage
        .from(bookingPhotosBucket)
        .upload(path, File(file.path));
    return path;
  }

  Future<String> _uploadSignature(String kind, Uint8List png) async {
    final path = completionPhotoPath(
      bookingId: widget.bookingId,
      kind: kind,
      timestampMs: DateTime.now().millisecondsSinceEpoch,
      ext: 'png',
    );
    await SewaanSupabase.client.storage
        .from(bookingPhotosBucket)
        .uploadBinary(path, png);
    return path;
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final beforePath = await _uploadPhoto('sebelum', _before!);
      final afterPath = await _uploadPhoto('sesudah', _after!);
      final partnerPng = await _partnerSig.currentState!.toPng();
      final partnerSigPath = await _uploadSignature('ttd_mitra', partnerPng);
      String? customerSigPath;
      if (!_refused) {
        final customerPng = await _customerSig.currentState!.toPng();
        customerSigPath = await _uploadSignature('ttd_pelanggan', customerPng);
      }
      await SewaanSupabase.client.rpc(
        'attach_booking_completion',
        params: {
          'p_booking_id': widget.bookingId,
          'p_before_photo_path': beforePath,
          'p_after_photo_path': afterPath,
          'p_customer_signature_path': customerSigPath,
          'p_partner_signature_path': partnerSigPath,
          'p_signature_refusal_reason': _refused ? _refusal.text.trim() : null,
        },
      );
      if (widget.attachOnly) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Bukti penyelesaian tersimpan.')),
        );
        Navigator.of(context).pop(true);
        return;
      }
      final r = await _repo.transitionBooking(
        bookingId: widget.bookingId,
        toStatus: 'completed',
        note: 'Mitra: completed',
      );
      if (!mounted) return;
      if (r is Fail<void>) {
        // Bukti SUDAH tersimpan; yang gagal hanya perubahan status.
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Bukti tersimpan, tetapi status pesanan belum berubah: '
              '${r.message}',
            ),
          ),
        );
        return;
      }
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Bukti penyelesaian gagal disimpan. Periksa koneksi lalu coba lagi.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _photoTile(String label, XFile? file, bool before) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          GestureDetector(
            onTap: _busy ? null : () => _pick(before),
            child: Container(
              height: 140,
              decoration: BoxDecoration(
                color: SewaanColors.mintLight,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: SewaanColors.emerald),
              ),
              child: file == null
                  ? const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.add_a_photo,
                          color: SewaanColors.emerald,
                          size: 36,
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Ketuk untuk foto',
                          style: TextStyle(color: SewaanColors.onLight),
                        ),
                      ],
                    )
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.file(File(file.path), fit: BoxFit.cover),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.attachOnly
              ? 'Lampirkan Bukti Penyelesaian'
              : 'Selesaikan Pesanan',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Foto sebelum & sesudah serta tanda tangan serah terima '
            'wajib dilengkapi. Bukti ini hanya dilihat Anda, '
            'pelanggan pesanan ini, dan admin.',
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _photoTile('Foto sebelum', _before, true),
              const SizedBox(width: 12),
              _photoTile('Foto sesudah', _after, false),
            ],
          ),
          const SizedBox(height: 20),
          const Text(
            'Tanda tangan pelanggan',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          if (!_refused)
            SignaturePad(
              key: _customerSig,
              enabled: !_busy,
              onChanged: (signed) => setState(() => _customerSigned = signed),
            ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _refused,
            onChanged: _busy
                ? null
                : (v) => setState(() => _refused = v ?? false),
            title: const Text('Pelanggan tidak bersedia tanda tangan'),
            subtitle: const Text('Pesanan ditandai untuk ditinjau admin.'),
          ),
          if (_refused)
            TextField(
              controller: _refusal,
              enabled: !_busy,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Alasan pelanggan tidak bersedia (wajib)',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
          const SizedBox(height: 20),
          const Text(
            'Tanda tangan mitra (Anda)',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          SignaturePad(
            key: _partnerSig,
            enabled: !_busy,
            onChanged: (signed) => setState(() => _partnerSigned = signed),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: (_ready && !_busy) ? _submit : null,
            child: Text(
              _busy
                  ? 'Menyimpan...'
                  : widget.attachOnly
                      ? 'Simpan Bukti Penyelesaian'
                      : 'Selesai — Kirim Bukti',
            ),
          ),
          if (!_ready) ...[
            const SizedBox(height: 8),
            const Text(
              'Lengkapi foto sebelum, foto sesudah, dan tanda tangan '
              'untuk menyelesaikan pesanan.',
            ),
          ],
        ],
      ),
    );
  }
}

/// Papan tanda tangan sederhana (tanpa paket tambahan): goresan
/// jari -> PNG. Latar putih + tinta charcoal di kedua mode tema
/// supaya tanda tangan selalu terbaca.
class SignaturePad extends StatefulWidget {
  const SignaturePad({
    required this.onChanged,
    this.enabled = true,
    super.key,
  });

  final ValueChanged<bool> onChanged;

  /// false saat unggahan berjalan: papan dikunci supaya tanda
  /// tangan tidak berubah di tengah proses simpan.
  final bool enabled;

  @override
  State<SignaturePad> createState() => _SignaturePadState();
}

class _SignaturePadState extends State<SignaturePad> {
  final _boundaryKey = GlobalKey();
  final List<List<Offset>> _strokes = [];

  bool get isSigned => _strokes.any((s) => s.length > 1);

  Future<Uint8List> toPng() async {
    final boundary =
        _boundaryKey.currentContext!.findRenderObject()
            as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  }

  void _clear() {
    setState(_strokes.clear);
    widget.onChanged(false);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RepaintBoundary(
          key: _boundaryKey,
          child: Container(
            height: 160,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: SewaanColors.charcoalSoft),
            ),
            child: GestureDetector(
              onPanStart: widget.enabled
                  ? (d) => setState(() {
                      _strokes.add([d.localPosition]);
                    })
                  : null,
              onPanUpdate: widget.enabled
                  ? (d) => setState(() {
                      if (_strokes.isEmpty) return;
                      _strokes.last.add(d.localPosition);
                      widget.onChanged(isSigned);
                    })
                  : null,
              child: CustomPaint(
                painter: _SignaturePainter(_strokes),
                size: const Size(double.infinity, 160),
              ),
            ),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: (_strokes.isEmpty || !widget.enabled) ? null : _clear,
            icon: const Icon(Icons.refresh),
            label: const Text('Ulangi tanda tangan'),
          ),
        ),
      ],
    );
  }
}

class _SignaturePainter extends CustomPainter {
  _SignaturePainter(this.strokes);

  final List<List<Offset>> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = SewaanColors.charcoal
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (final stroke in strokes) {
      for (var i = 1; i < stroke.length; i++) {
        canvas.drawLine(stroke[i - 1], stroke[i], paint);
      }
    }
  }

  @override
  bool shouldRepaint(_SignaturePainter old) => true;
}
