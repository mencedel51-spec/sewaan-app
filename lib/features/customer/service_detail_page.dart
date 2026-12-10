import 'package:flutter/material.dart';
import 'package:sewaan/widgets/guarantee_banner.dart';

import 'partner_rating_card.dart';

import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/money.dart';
import '../../core/result.dart';
import '../../core/sewa_label.dart';
import '../../data/models/partner.dart';
import '../../data/models/service.dart';
import '../../data/repositories/service_repository.dart';
import '../../widgets/loading.dart';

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

  @override
  void initState() {
    super.initState();
    _future = _load();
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
    switch (offersResult) {
      case Ok(:final value):
        return _Loaded(service: service, offers: value);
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
              message: 'Ilok ga ada internet, cek dulu aya.',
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
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Icon(
                Icons.home_repair_service,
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
              const SizedBox(height: 20),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 4),
                child: const GuaranteeBanner(),
              ),

              Text(
                'Pilih Mitra',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              if (loaded.offers.isEmpty)
                const SewaanEmptyState(
                  icon: Icons.person_off_outlined,
                  title: 'Belum ada mitra',
                  subtitle: 'Belum ada mitra yang menawarkan layanan ini. Coba lagi nanti.',
                )
              else
                for (final offer in loaded.offers)
                  _OfferCard(
                    offer: offer,
                    onTap: () => context.push('/customer/mitra/${offer.id}'),
                    onBook: () =>
                        context.push('/customer/checkout/${offer.id}'),
                  ),
            ],
          );
        },
      ),
    );
  }
}

class _Loaded {
  const _Loaded({required this.service, required this.offers});
  final Service service;
  final List<PartnerService> offers;
}

class _OfferCard extends StatelessWidget {
  const _OfferCard({
    required this.offer,
    required this.onTap,
    required this.onBook,
  });

  final PartnerService offer;
  final VoidCallback onTap;
  final VoidCallback onBook;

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
                  CircleAvatar(
                    backgroundColor: SewaanColors.mint,
                    child: Text(name.isNotEmpty ? name[0].toUpperCase() : '?'),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          '${partner == null
                              ? 'Mitra terverifikasi'
                              : partner.verificationStatus == 'verified'
                              ? 'Mitra terverifikasi'
                              : 'Mitra'} \u00b7 \u2605 ${partner?.ratingAvg.toStringAsFixed(1) ?? '-'} (${partner?.ratingCount ?? 0} ulasan) \u00b7 ${partner?.totalJobs ?? 0} pekerjaan',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Text(
                    formatRupiah(offer.price),
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              if (offer.description != null &&
                  offer.description!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  offer.description!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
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
