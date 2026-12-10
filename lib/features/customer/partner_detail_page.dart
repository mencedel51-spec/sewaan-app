import 'package:flutter/material.dart';

import '../maps/partner_location_card.dart';
import 'partner_rating_card.dart';

import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/money.dart';
import '../../core/result.dart';
import '../../core/sewa_label.dart';
import '../../data/models/service.dart';
import '../../data/repositories/service_repository.dart';
import '../../widgets/loading.dart';

/// Phase 5: partner detail for one partner offer — the partner's public
/// profile (from the `partner_profiles_public` view), the service offered
/// and its price. "Sewa Mitra Ini" goes to checkout for this offer.
class PartnerDetailPage extends StatefulWidget {
  const PartnerDetailPage({required this.partnerServiceId, super.key});

  final String partnerServiceId;

  @override
  State<PartnerDetailPage> createState() => _PartnerDetailPageState();
}

class _PartnerDetailPageState extends State<PartnerDetailPage> {
  final _services = ServiceRepository();
  late Future<PartnerService> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<PartnerService> _load() async {
    final result = await _services.partnerServiceById(widget.partnerServiceId);
    switch (result) {
      case Ok(:final value):
        return value;
      case Fail(:final message):
        throw Exception(message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Detail Mitra')),
      body: FutureBuilder<PartnerService>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SewaanLoading(message: 'Memuat mitra...');
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return SewaanErrorView(
              message: 'Tidak bisa memuat mitra. Periksa internet Anda.',
              onRetry: () {
                final future = _load();
                setState(() {
                  _future = future;
                });
              },
            );
          }
          final offer = snapshot.data!;
          final partner = offer.partner;
          final name = partner?.displayName ?? 'Mitra SEWAAN';
          final serviceName = offer.service == null
              ? 'Layanan'
              : sewaLabel(offer.service!.name);
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              CircleAvatar(
                radius: 40,
                backgroundColor: SewaanColors.mint,
                child: Text(
                  name.isNotEmpty ? name[0].toUpperCase() : '?',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                name,
                style: Theme.of(context).textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              Text(
                '${partner == null
                    ? 'Mitra terverifikasi'
                    : partner.verificationStatus == 'verified'
                    ? 'Mitra terverifikasi'
                    : 'Mitra'} \u00b7 \u2605 ${partner?.ratingAvg.toStringAsFixed(1) ?? '-'} (${partner?.ratingCount ?? 0} ulasan) \u00b7 ${partner?.totalJobs ?? 0} pekerjaan selesai',
                textAlign: TextAlign.center,
              ),
              if (partner?.isOnline == true) ...[
                const SizedBox(height: 4),
                const Text(
                  'Sedang online',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: SewaanColors.emerald),
                ),
              ],
              if (partner?.bio != null && partner!.bio!.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(partner.bio!),
                PartnerRatingCard(
                  partnerId: partner.profileId,
                  partnerUserId: partner.userId,
                ),
              ],
              const SizedBox(height: 20),
              Text(
                'Layanan yang ditawarkan',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Card(
                child: ListTile(
                  title: Text(serviceName),
                  subtitle:
                      offer.description != null && offer.description!.isNotEmpty
                      ? Text(
                          offer.description!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        )
                      : null,
                  trailing: Text(
                    formatRupiah(offer.price),
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: offer.isAvailable
                    ? () => context.push('/customer/checkout/${offer.id}')
                    : null,
                child: Text(
                  'Sewa Mitra Ini \u2014 ${formatRupiah(offer.price)}',
                ),
              ),
              PartnerLocationCard(
                name: partner?.displayName ?? 'Mitra SEWAAN',
                lat: partner?.latPublic,
                lng: partner?.lngPublic,
              ),
              if (!offer.isAvailable)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Penawaran ini sedang tidak tersedia.',
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
