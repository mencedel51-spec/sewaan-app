// SEWAAN — Detail kontrakan + pilih alur sewa (Phase 16 + 0037).
//
// Menampilkan foto, deskripsi lengkap, harga, alamat, status siap
// disurvei. Penyewa memilih alur: "Survei dulu — gratis" (pesanan
// langsung menunggu survei, usul jadwal, tanpa bayar) atau "Bayar
// langsung" (ke halaman bayar QRIS). Uang QRIS ditahan
// SEWAAN sampai serah terima kunci.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/money.dart';
import '../../core/result.dart';
import '../../data/models/kontrakan_listing.dart';
import '../../data/repositories/kontrakan_repository.dart';
import '../../widgets/loading.dart';
import '../../widgets/primary_button.dart';
import 'kontrakan_fee.dart';
import 'kontrakan_status.dart';
import 'kontrakan_survey.dart';
import '../partner/accept_gate_check.dart';
import 'survey_schedule_section.dart';

class KontrakanDetailPage extends StatefulWidget {
  const KontrakanDetailPage({required this.listingId, super.key});

  final String listingId;

  @override
  State<KontrakanDetailPage> createState() => _KontrakanDetailPageState();
}

class _KontrakanDetailPageState extends State<KontrakanDetailPage> {
  final _repo = KontrakanRepository();
  late Future<Result<KontrakanListing>> _future;
  String _flow = 'survey';
  bool _busy = false;
  String? _error;

  /// Usulan jadwal survei awal (Phase 37): dipilih saat alur survei,
  /// disimpan ke pesanan sesudah order dibuat. Boleh dikosongkan —
  /// usulan juga bisa dibuat dari kartu pesanan.
  DateTime? _surveyProposal;

  @override
  void initState() {
    super.initState();
    _future = _repo.getListing(widget.listingId);
  }

  Future<void> _createOrder(KontrakanListing listing, String flow) async {
    if (_busy) return;
    // Gerbang nomor HP sebelum buat pesanan (build 68).
    if (!await ensureCustomerPhone(context)) return;
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await _repo.createOrder(listing: listing, flow: flow);
    if (!mounted) return;
    setState(() => _busy = false);
    if (result.isFail) {
      setState(() => _error = result.message);
      return;
    }
    final order = result.value!;
    // Usulan jadwal survei awal (Phase 37): simpan sesudah order
    // dibuat. Bila gagal (mis. migrasi 0035 belum di-push), pesanan
    // tetap jadi — usulan bisa dibuat dari kartu pesanan nanti.
    if (flow == 'survey' && _surveyProposal != null) {
      final proposed = await _repo.proposeSurveySchedule(
        orderId: order.id,
        at: _surveyProposal!,
      );
      if (!mounted) return;
      if (proposed.isFail) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Pesanan dibuat. Usulan jadwal survei belum tersimpan — '
              'usulkan lagi dari Pesanan Kontrakan Saya.',
            ),
          ),
        );
      }
    }
    if (!mounted) return;
    // Alur 0037: survei gratis -> langsung ke pesanan saya (atur
    // jadwal + chat pemilik); bayar langsung -> halaman bayar.
    if (flow == 'survey') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Pesanan survei dibuat — gratis, belum perlu bayar. '
            'Sepakati jadwal survei dengan pemilik.',
          ),
        ),
      );
      context.push('/customer/kontrakan/pesanan');
    } else {
      context.push('/customer/kontrakan/bayar/${order.id}');
    }
  }

  Future<void> _pickSurveyProposal() async {
    final choice = await pickSurveySchedule(context);
    if (choice == null || !mounted) return;
    final error = validateSurveyChoice(choice, DateTime.now());
    if (error != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    setState(() => _surveyProposal = choice);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Detail Kontrakan')),
      body: FutureBuilder<Result<KontrakanListing>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const SewaanLoading(message: 'Memuat kontrakan...');
          }
          final result = snapshot.data;
          if (result is Fail<KontrakanListing>) {
            return SewaanErrorView(
              message: result.message,
              onRetry: () =>
                  setState(() => _future = _repo.getListing(widget.listingId)),
            );
          }
          final listing =
              (result as Ok<KontrakanListing>?)?.value;
          if (listing == null) {
            return const SewaanEmptyState(
              icon: Icons.home,
              title: 'Kontrakan tidak ditemukan',
              subtitle: 'Mungkin listing sudah dihapus pemiliknya.',
            );
          }
          // Listing tidak siap survei: alur survei tidak bisa
          // dipilih, default bayar langsung (build 68).
          final flow = listing.surveyReady ? _flow : 'direct';
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (listing.photos.isNotEmpty)
                SizedBox(
                  height: 220,
                  child: PageView.builder(
                    itemCount: listing.photos.length,
                    itemBuilder: (context, index) => ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.network(
                        listing.photos[index],
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const Center(
                          child: Icon(Icons.home, size: 48),
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              Text(
                listing.title,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              Text(
                '${formatRupiah(listing.price)} ${listing.pricePeriodLabel}',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                listing.surveyReady
                    ? 'Siap disurvei'
                    : 'Tidak disurvei dulu — langsung bayar',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Alamat',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              Text(listing.address),
              const SizedBox(height: 12),
              const Text(
                'Deskripsi',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              Text(listing.description),
              const SizedBox(height: 16),
              const Text(
                'Pilih alur sewa',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              RadioGroup<String>(
                groupValue: flow,
                onChanged: (v) {
                  if (!listing.surveyReady) return;
                  setState(() => _flow = v ?? 'survey');
                },
                child: Column(
                  children: [
                    RadioListTile<String>(
                      enabled: listing.surveyReady,
                      title: Text(
                        listing.surveyReady
                            ? 'Survei dulu — gratis'
                            : 'Survei dulu — gratis (tidak tersedia '
                                  'untuk kontrakan ini)',
                      ),
                      subtitle: const Text(
                        'Datang melihat kontrakan dulu, TANPA bayar apa '
                        'pun. Kalau cocok, baru bayar: QRIS ditahan '
                        'SEWAAN sampai serah terima kunci, atau tunai '
                        'langsung ke pemilik saat serah terima kunci. '
                        'Tidak cocok = selesai, tidak ada uang '
                        'bergerak.',
                      ),
                      value: 'survey',
                    ),
                    RadioListTile<String>(
                      title: const Text('Bayar langsung'),
                      subtitle: const Text(
                        'Sudah yakin dari foto dan deskripsi — langsung '
                        'bayar tanpa survei via QRIS. Uang ditahan '
                        'SEWAAN sampai serah terima kunci.',
                      ),
                      value: 'direct',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Anda membayar ${formatRupiah(listing.price)}. Biaya layanan '
                'SEWAAN (${formatRupiah(kontrakanServiceFee(listing.price))}) '
                'dipotong dari pemilik, bukan dari Anda.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Text(
                'Alur: ${kontrakanFlowLabel(flow)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (flow == 'survey') ...[
                const SizedBox(height: 12),
                const Text(
                  'Usulan jadwal survei',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  _surveyProposal == null
                      ? 'Pilih tanggal dan jam survei yang Anda inginkan. '
                            'Pemilik menyetujui atau mengusulkan jadwal lain.'
                      : 'Usulan Anda: '
                            '${surveyScheduleLabel(_surveyProposal!)}. '
                            'Pemilik menyetujui atau mengusulkan jadwal lain.',
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _pickSurveyProposal,
                  icon: const Icon(Icons.schedule),
                  label: Text(
                    _surveyProposal == null
                        ? 'Pilih jadwal survei'
                        : 'Ganti jadwal survei',
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              PrimaryButton(
                label: 'Sewa Kontrakan',
                onPressed: () => _createOrder(listing, flow),
                isLoading: _busy,
                icon: Icons.home,
              ),
              const SizedBox(height: 8),
              const Text(
                'Pemilik kontrakan terverifikasi KTP oleh SEWAAN. '
                'Bayar hanya dua jalur resmi: QRIS ditahan SEWAAN, '
                'atau tunai ke pemilik saat serah terima kunci '
                'setelah survei. Jangan transfer DP sebelum survei.',
                style: TextStyle(fontSize: 14),
              ),
            ],
          );
        },
      ),
    );
  }
}
