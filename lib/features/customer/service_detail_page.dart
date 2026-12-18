import '../../widgets/panduan_layanan.dart';
import '../../core/service_icon.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sewaan/widgets/guarantee_banner.dart';

import 'partner_rating_card.dart';

import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/gender_match.dart';
import '../../core/money.dart';
import '../../core/partner_radius.dart';
import '../../core/partner_sort.dart';
import '../../core/result.dart';
import '../../core/supabase_client.dart';
import '../../core/sewa_label.dart';
import '../../data/models/partner.dart';
import '../../data/models/service.dart';
import '../../data/repositories/service_repository.dart';
import '../../widgets/loading.dart';
import '../../widgets/partner_avatar.dart';
import '../maps/live_location_service.dart';
import 'gender_sections.dart';
import 'partner_sort_control.dart';

/// Phase 5: service detail — the service itself plus every available
/// partner offer for it. Tapping a partner opens the partner detail;
/// "Sewa Mitra Ini" goes straight to checkout for that offer.
class ServiceDetailPage extends StatefulWidget {
  const ServiceDetailPage({required this.serviceId, super.key});

  final String serviceId;

  @override
  State<ServiceDetailPage> createState() => _ServiceDetailPageState();
}

class _ServiceDetailPageState extends State<ServiceDetailPage> {
  final _services = ServiceRepository();
  late Future<_Loaded> _future;

  /// Phase 33 (Urutkan Mitra): default Termurah — sama dengan urutan
  /// database selama ini, jadi pelanggan yang tidak menyentuh kontrol
  /// tidak merasakan perubahan.
  PartnerSort _sort = PartnerSort.cheapest;

  /// Jarak mitra dari pelanggan (km), dari RPC nearest_partners.
  /// null = belum pernah dihitung (Terdekat belum dipilih dan posisi
  /// terakhir belum diketahui).
  Map<String, double>? _distances;

  /// true bila [_distances] berasal dari posisi SAAT INI (Terdekat);
  /// false bila dari posisi TERAKHIR yang diketahui (filter radius,
  /// Phase 34). Terdekat tidak boleh memakai ulang jarak dari posisi
  /// terakhir — harus posisi saat ini.
  bool _distancesAreCurrent = false;
  bool _distanceBusy = false;
  String? _distanceError;

  @override
  void initState() {
    super.initState();
    _future = _load();
    // Phase 34: coba hitung jarak dari posisi TERAKHIR yang diketahui
    // (tanpa prompt izin — getLastKnownPosition tidak meminta izin,
    // mengembalikan null bila tidak ada). Dipakai untuk menyaring
    // penawaran menurut radius layanan mitra. Gagal / tidak ada
    // posisi -> tidak ada penyaringan (daftar tampil semua).
    _initRadiusDistances();
  }

  Future<void> _initRadiusDistances() async {
    try {
      final pos = await Geolocator.getLastKnownPosition();
      if (pos == null || !mounted || _distancesAreCurrent) return;
      final result = await _services.nearestDistances(
        latitude: pos.latitude,
        longitude: pos.longitude,
      );
      if (!mounted || _distancesAreCurrent) return;
      if (result is Ok<Map<String, double>>) {
        setState(() {
          _distances = result.value;
        });
      }
    } catch (_) {
      // Best-effort: tanpa jarak, daftar tampil tanpa penyaringan.
    }
  }

  /// Memilih urutan. Terdekat butuh lokasi pelanggan + RPC — baru
  /// dihitung saat pertama kali dipilih (bukan saat halaman dibuka,
  /// supaya tidak ada prompt lokasi tanpa diminta). Gagal (GPS mati /
  /// izin ditolak / RPC gagal) -> urutan TETAP di pilihan lama dan
  /// kesalahan ditampilkan jujur, bukan daftar yang salah urut.
  Future<void> _onSortSelected(PartnerSort sort) async {
    if (sort != PartnerSort.nearest) {
      setState(() {
        _sort = sort;
        _distanceError = null;
      });
      return;
    }
    if (_distances != null && _distancesAreCurrent) {
      setState(() {
        _sort = sort;
        _distanceError = null;
      });
      return;
    }
    setState(() {
      _distanceBusy = true;
      _distanceError = null;
    });
    try {
      final position = await LiveLocationService().currentPosition();
      final result = await _services.nearestDistances(
        latitude: position.latitude,
        longitude: position.longitude,
      );
      if (!mounted) return;
      switch (result) {
        case Ok(:final value):
          setState(() {
            _distances = value;
            _distancesAreCurrent = true;
            _sort = sort;
            _distanceBusy = false;
          });
        case Fail(:final message):
          setState(() {
            _distanceError = message;
            _distanceBusy = false;
          });
      }
    } on LocationPermissionException catch (e) {
      if (!mounted) return;
      setState(() {
        _distanceError = e.message;
        _distanceBusy = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _distanceError =
            'Tidak dapat mengambil lokasi Anda. Periksa GPS lalu coba lagi.';
        _distanceBusy = false;
      });
    }
  }

  Future<_Loaded> _load() async {
    final serviceResult = await _services.serviceById(widget.serviceId);
    final Service service;
    switch (serviceResult) {
      case Ok(:final value):
        service = value;
      case Fail(:final message):
        throw Exception(message);
    }
    final offersResult = await _services.partnerServicesForService(service.id);
    final gender = service.genderMatchRequired
        ? (await GenderRepository().myGender()).value
        : null;
    // Mitra yang disembunyikan pelanggan tidak ditampilkan (T-06).
    var hiddenPartnerIds = const <String>{};
    final uid = SewaanSupabase.userId;
    if (uid != null) {
      try {
        final rows = await SewaanSupabase.client
            .from('customer_hidden_partners')
            .select('partner_id')
            .eq('customer_id', uid);
        hiddenPartnerIds = {
          for (final row in rows as List)
            (row as Map<String, dynamic>)['partner_id'] as String,
        };
      } catch (_) {
        // Gagal memuat daftar sembunyi tidak boleh mengosongkan
        // daftar mitra; penawaran tetap tampil.
      }
    }
    switch (offersResult) {
      case Ok(:final value):
        return _Loaded(
          service: service,
          offers: value,
          myGender: gender,
          hiddenPartnerIds: hiddenPartnerIds,
        );
      case Fail(:final message):
        throw Exception(message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Detail Layanan')),
      body: FutureBuilder<_Loaded>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SewaanLoading(message: 'Memuat layanan...');
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return SewaanErrorView(
              message:
                  'Tidak bisa memuat layanan. Periksa internet Anda, lalu coba lagi.',
              onRetry: () {
                final future = _load();
                setState(() {
                  _future = future;
                });
              },
            );
          }
          final loaded = snapshot.data!;
          final service = loaded.service;
          // Phase 34: saring dulu menurut radius layanan mitra
          // (penawaran di luar radius tidak tampil), lalu urutkan
          // yang tampil (Phase 33).
          // 0044: Urut/Pijit hanya menampilkan mitra yang
          // menerima gender pelanggan ini.
          final notHidden = loaded.offers
              .where((o) => !loaded.hiddenPartnerIds.contains(o.partnerId))
              .toList();
          final genderFiltered = service.genderMatchRequired
              ? notHidden
                    .where(
                      (o) => genderMatches(
                        customerGender: loaded.myGender,
                        accepted: o.partner?.acceptedCustomerGender,
                      ),
                    )
                    .toList()
              : notHidden;
          final radiusFiltered = filterOffersByRadius(
            genderFiltered,
            distancesKm: _distances,
          );
          final sorted = sortPartnerOffers(
            radiusFiltered.visible,
            _sort,
            distancesKm: _distances,
          );
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
            children: [
              Icon(
                sewaanServiceIcon(service.name),
                size: 56,
                color: SewaanColors.emerald,
              ),
              const SizedBox(height: 12),
              Text(
                sewaLabel(service.name),
                style: Theme.of(context).textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              if (service.description != null) ...[
                const SizedBox(height: 8),
                Text(service.description!, textAlign: TextAlign.center),
              ],
              const SizedBox(height: 8),
              Text(
                'Harga acuan ${formatRupiah(service.basePrice)}${service.unitText != null ? ' ${service.unitText}' : ''} \u2014 harga akhir mengikuti penawaran mitra.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              PanduanLayanan(serviceName: service.name, mitra: false),
              const SizedBox(height: 8),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 4),
                child: const GuaranteeBanner(),
              ),

              Text(
                'Pilih Mitra',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              // Phase 33: kontrol urutan (Termurah / Terdekat /
              // Rating Tertinggi).
              PartnerSortControl(
                sort: _sort,
                onChanged: _onSortSelected,
                busy: _distanceBusy,
              ),
              if (_distanceBusy) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(),
              ],
              if (_distanceError != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  child: Text(
                    _distanceError!,
                    style: TextStyle(
                      color:
                          Theme.of(context).colorScheme.onErrorContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              // Phase 34: beri tahu bila ada mitra yang disembunyikan
              // karena di luar radius layanannya.
              if (radiusFiltered.hiddenCount > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    '${radiusFiltered.hiddenCount} mitra di luar radius layanan tidak ditampilkan.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context)
                              .colorScheme
                              .onSurfaceVariant,
                        ),
                  ),
                ),
              if (service.genderMatchRequired &&
                  loaded.myGender == null) ...[
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(12),
                    child: Text(
                      'Demi kenyamanan dan keamanan bersama, '
                      'mitra Urut/Pijit menerima pelanggan '
                      'sesuai jenis kelamin. Isi dulu jenis '
                      'kelamin Anda di bawah ini supaya daftar '
                      'mitra yang cocok tampil.',
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                MyGenderSection(
                  onSaved: () {
                    final future = _load();
                    setState(() => _future = future);
                  },
                ),
                const SizedBox(height: 12),
              ],
              if (loaded.offers.isEmpty)
                const SewaanEmptyState(
                  icon: Icons.person_off_outlined,
                  title: 'Belum ada mitra',
                  subtitle: 'Belum ada mitra yang menawarkan layanan ini. Coba lagi nanti.',
                )
              else if (sorted.isEmpty)
                SewaanEmptyState(
                  icon: Icons.person_off_outlined,
                  title: 'Mitra tidak tampil',
                  subtitle: notHidden.isEmpty
                      ? 'Mitra untuk layanan ini sedang Anda sembunyikan.'
                      : service.genderMatchRequired &&
                            loaded.myGender == null
                      ? 'Isi jenis kelamin Anda di atas supaya mitra yang cocok tampil.'
                      : genderFiltered.isEmpty
                      ? 'Belum ada mitra yang menerima jenis kelamin Anda untuk layanan ini.'
                      : 'Mitra yang ada berada di luar radius layanannya dari lokasi Anda.',
                )
              else ...[
                const Text('Geser untuk melihat mitra lain →'),
                const SizedBox(height: 8),
                SizedBox(
                  height: 560,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    itemCount: sorted.length,
                    itemBuilder: (context, index) {
                      final offer = sorted[index];
                      return SizedBox(
                        width: 300,
                        child: _OfferCard(
                          offer: offer,
                          distanceKm: _sort == PartnerSort.nearest &&
                                  _distances != null
                              ? _distances![offer.partnerId]
                              : null,
                          onTap: () =>
                              context.push('/customer/mitra/${offer.id}'),
                          onBook: () =>
                              context.push('/customer/checkout/${offer.id}'),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Loaded {
  const _Loaded({
    required this.service,
    required this.offers,
    this.myGender,
    this.hiddenPartnerIds = const {},
  });
  final Service service;
  final List<PartnerService> offers;
  final String? myGender;
  final Set<String> hiddenPartnerIds;
}

class _OfferCard extends StatelessWidget {
  const _OfferCard({
    required this.offer,
    required this.onTap,
    required this.onBook,
    this.distanceKm,
  });

  final PartnerService offer;
  final VoidCallback onTap;
  final VoidCallback onBook;

  /// Jarak mitra dari pelanggan (km) — hanya terisi saat urutan
  /// Terdekat aktif dan jarak mitra ini diketahui.
  final double? distanceKm;

  @override
  Widget build(BuildContext context) {
    final Partner? partner = offer.partner;
    final name = partner?.displayName ?? 'Mitra SEWAAN';
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  PartnerAvatar(
                    name: name,
                    avatarPath: partner?.avatarUrl,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          '${partner == null
                              ? 'Data mitra belum lengkap'
                              : partner.verificationStatus == 'verified'
                              ? 'Mitra terverifikasi'
                              : 'Mitra'} \u00b7 \u2605 ${partner?.ratingAvg.toStringAsFixed(1) ?? '-'} (${partner?.ratingCount ?? 0} ulasan) \u00b7 ${partner?.totalJobs ?? 0} pekerjaan',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: Text(
                      formatRupiah(offer.price),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              if (acceptedGenderLabel(
                    partner?.acceptedCustomerGender,
                  ) !=
                  null) ...[
                const SizedBox(height: 8),
                Chip(
                  avatar: const Icon(Icons.verified_user, size: 18),
                  label: Text(
                    acceptedGenderLabel(
                      partner?.acceptedCustomerGender,
                    )!,
                  ),
                ),
              ],
              if (offer.description != null &&
                  offer.description!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  offer.description!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              // Phase 33: jarak (perkiraan) saat urutan Terdekat aktif.
              if (distanceKm != null) ...[
                const SizedBox(height: 8),
                PartnerDistanceLabel(distanceKm: distanceKm!),
              ],
              const SizedBox(height: 8),
              if (partner != null)
                PartnerRatingCard(
                  partnerId: partner.profileId,
                  partnerUserId: partner.userId,
                ),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: onBook,
                  child: const Text('Sewa Mitra Ini'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
