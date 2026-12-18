import '../../core/supabase_client.dart';
import '../../widgets/partner_avatar.dart';

import 'package:flutter/material.dart';

import '../maps/partner_location_card.dart';
import 'partner_rating_card.dart';

import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/money.dart';

import 'package:cached_network_image/cached_network_image.dart';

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
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
            children: [
              Center(
                child: PartnerAvatar(
                  name: name,
                  avatarPath: partner?.avatarUrl,
                  radius: 40,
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
                    ? 'Data mitra belum lengkap'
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
              ],
              if (partner != null) ...[
                const SizedBox(height: 12),
                PartnerRatingCard(
                  partnerId: partner.profileId,
                  partnerUserId: partner.userId,
                ),
              ],
              if (partner != null && partner.galleryUrls.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text(
                  'Galeri Hasil Kerja',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 140,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: partner.galleryUrls.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, i) => GestureDetector(
                      onTap: () => showDialog(
                        context: context,
                        builder: (_) => Dialog(
                          insetPadding: const EdgeInsets.all(16),
                          child: InteractiveViewer(
                            child: CachedNetworkImage(
                              imageUrl: partner.galleryUrls[i],
                              errorWidget: (_, _, _) => const Padding(
                                padding: EdgeInsets.all(24),
                                child: Text('Foto tidak bisa dimuat.'),
                              ),
                            ),
                          ),
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: CachedNetworkImage(
                          imageUrl: partner.galleryUrls[i],
                          width: 180,
                          height: 140,
                          fit: BoxFit.cover,
                          errorWidget: (_, _, _) => const SizedBox(
                            width: 180,
                            child: Center(child: Icon(Icons.broken_image)),
                          ),
                        ),
                      ),
                    ),
                  ),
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
                  trailing: SizedBox(
                    width: 110,
                    child: Text(
                      formatRupiah(offer.price),
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: offer.isAvailable && partner != null
                    ? () => context.push('/customer/checkout/${offer.id}')
                    : null,
                child: Text(
                  'Sewa Mitra Ini \u2014 ${formatRupiah(offer.price)}',
                ),
              ),
              _FavoriteHideButtons(partnerId: offer.partnerId),
              const SizedBox(height: 8),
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

class _FavoriteHideButtons extends StatefulWidget {
  const _FavoriteHideButtons({required this.partnerId});
  final String partnerId;
  @override
  State<_FavoriteHideButtons> createState() => _FavoriteHideButtonsState();
}

class _FavoriteHideButtonsState extends State<_FavoriteHideButtons> {
  bool _fav = false;
  bool _hidden = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  /// Muat keadaan awal favorit/sembunyi (T-06) supaya tombol
  /// menunjukkan keadaan sebenarnya, bukan selalu "Jadikan Favorit".
  Future<void> _loadInitial() async {
    final uid = SewaanSupabase.userId;
    if (uid == null) return;
    try {
      final fav = await SewaanSupabase.client
          .from('customer_favorite_partners')
          .select('partner_id')
          .eq('customer_id', uid)
          .eq('partner_id', widget.partnerId)
          .maybeSingle();
      final hidden = await SewaanSupabase.client
          .from('customer_hidden_partners')
          .select('partner_id')
          .eq('customer_id', uid)
          .eq('partner_id', widget.partnerId)
          .maybeSingle();
      if (!mounted) return;
      setState(() {
        _fav = fav != null;
        _hidden = hidden != null;
      });
    } catch (_) {
      // Gagal memuat: tombol tetap bisa dicoba; kegagalan simpan
      // dilaporkan jujur di _toggle.
    }
  }

  Future<void> _toggle(String table, bool current, String label) async {
    final uid = SewaanSupabase.userId;
    if (uid == null || _busy) return;
    setState(() => _busy = true);
    try {
      if (current) {
        await SewaanSupabase.client
            .from(table)
            .delete()
            .eq('customer_id', uid)
            .eq('partner_id', widget.partnerId);
      } else {
        await SewaanSupabase.client.from(table).insert({
          'customer_id': uid,
          'partner_id': widget.partnerId,
        });
      }
      if (!mounted) return;
      setState(() {
        if (table.contains('favorite')) _fav = !current;
        if (table.contains('hidden')) _hidden = !current;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(label)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Belum bisa disimpan. Coba lagi sebentar lagi.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            icon: Icon(_fav ? Icons.favorite : Icons.favorite_border),
            label: Text(_fav ? 'Mitra Favorit' : 'Jadikan Favorit'),
            onPressed: _busy
                ? null
                : () => _toggle(
              'customer_favorite_partners',
              _fav,
              _fav ? 'Dihapus dari favorit.' : 'Mitra favorit tersimpan.',
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            icon: const Icon(Icons.visibility_off),
            label: Text(_hidden ? 'Tampilkan Lagi' : 'Sembunyikan Mitra'),
            onPressed: _busy
                ? null
                : () => _toggle(
              'customer_hidden_partners',
              _hidden,
              _hidden
                  ? 'Mitra ditampilkan lagi.'
                  : 'Mitra disembunyikan untuk Anda.',
            ),
          ),
        ),
      ],
    );
  }
}
