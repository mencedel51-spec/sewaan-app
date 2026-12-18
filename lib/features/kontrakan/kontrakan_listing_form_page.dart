// SEWAAN MITRA — Form listing kontrakan (baru + ubah, Phase 16).
//
// Isi listing (sesuai panduan mitra): foto-foto kontrakan, deskripsi
// lengkap (area + patokan, kamar, fasilitas air/listrik, parkir, aturan
// pemilik), harga sewa yang jelas (per bulan/per tahun), alamat, dan
// status siap disurvei. Foto diunggah ke bucket kontrakan_photos
// (maksimal 6 foto). Listing baru hanya bisa dibuat mitra terverifikasi
// (dicek RLS di database).
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/result.dart';
import '../../data/repositories/kontrakan_repository.dart';
import '../../data/repositories/partner_repository.dart';
import '../../widgets/loading.dart';
import '../../widgets/primary_button.dart';

class KontrakanListingFormPage extends StatefulWidget {
  const KontrakanListingFormPage({this.listingId, super.key});

  /// null = tambah baru; terisi = ubah listing yang ada.
  final String? listingId;

  @override
  State<KontrakanListingFormPage> createState() =>
      _KontrakanListingFormPageState();
}

class _KontrakanListingFormPageState extends State<KontrakanListingFormPage> {
  final _repo = KontrakanRepository();
  final _partnerRepo = PartnerRepository();
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _priceController = TextEditingController();
  final _addressController = TextEditingController();
  String _pricePeriod = 'bulan';
  bool _surveyReady = true;
  List<String> _photos = [];
  bool _loading = true;
  bool _saving = false;
  bool _uploadingPhoto = false;
  String? _partnerId;
  String? _error;
  bool _loadFailed = false;

  bool get _isEdit => widget.listingId != null;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _loadFailed = false;
        _error = null;
      });
    }
    final profile = await _partnerRepo.myProfile();
    if (!mounted) return;
    if (profile.isFail || profile.value == null) {
      setState(() {
        _loading = false;
        _loadFailed = true;
        _error = profile.message ?? 'Profil mitra tidak ditemukan.';
      });
      return;
    }
    _partnerId = profile.value!['id'] as String;
    if (_isEdit) {
      final listing = await _repo.getListing(widget.listingId!);
      if (!mounted) return;
      if (listing.isFail || listing.value == null) {
        // Muat listing gagal: tampilkan error + coba lagi, JANGAN
        // form kosong yang bisa disimpan menimpa listing.
        setState(() {
          _loading = false;
          _loadFailed = true;
          _error = listing.message ??
              'Listing belum bisa dimuat. Periksa koneksi Anda.';
        });
        return;
      }
      final value = listing.value!;
      _titleController.text = value.title;
      _descriptionController.text = value.description;
      _priceController.text = value.price.toString();
      _addressController.text = value.address;
      _pricePeriod = value.pricePeriod;
      _surveyReady = value.surveyReady;
      _photos = List.of(value.photos);
    }
    setState(() => _loading = false);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _priceController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    if (_photos.length >= 6) {
      setState(() => _error = 'Maksimal 6 foto per listing.');
      return;
    }
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1280,
      imageQuality: 80,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _uploadingPhoto = true;
      _error = null;
    });
    final uploaded = await _repo.uploadPhoto(picked);
    if (!mounted) return;
    setState(() => _uploadingPhoto = false);
    if (uploaded.isFail) {
      setState(() => _error = uploaded.message);
      return;
    }
    setState(() => _photos = [..._photos, uploaded.value!]);
  }

  Future<void> _save() async {
    if (_saving || _loadFailed) return;
    if (!_formKey.currentState!.validate()) return;
    if (_photos.isEmpty) {
      setState(
        () => _error =
            'Foto kontrakan wajib minimal 1. Tambahkan foto dulu '
            'sebelum menyimpan.',
      );
      return;
    }
    final price = int.tryParse(
      _priceController.text.trim().replaceAll(RegExp(r'[^0-9]'), ''),
    );
    if (price == null || price <= 0) {
      setState(() => _error = 'Harga sewa harus angka lebih dari 0.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final Result result;
    if (_isEdit) {
      result = await _repo.updateListing(widget.listingId!, {
        'title': _titleController.text.trim(),
        'description': _descriptionController.text.trim(),
        'price': price,
        'price_period': _pricePeriod,
        'address': _addressController.text.trim(),
        'photos': _photos,
        'survey_ready': _surveyReady,
      });
    } else {
      result = await _repo.createListing(
        partnerId: _partnerId!,
        title: _titleController.text.trim(),
        description: _descriptionController.text.trim(),
        price: price,
        pricePeriod: _pricePeriod,
        address: _addressController.text.trim(),
        photos: _photos,
        surveyReady: _surveyReady,
      );
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (result.isFail) {
      setState(() => _error = result.message);
      return;
    }
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? 'Ubah Listing Kontrakan' : 'Tambah Listing'),
      ),
      body: _loading
          ? const SewaanLoading(message: 'Memuat...')
          : _loadFailed
              ? SewaanErrorView(message: _error!, onRetry: _init)
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextFormField(
                          controller: _titleController,
                          decoration: const InputDecoration(
                            labelText: 'Judul kontrakan',
                            hintText:
                                'Kontrakan 2 kamar di Kampung Sewan, dekat jalan utama',
                            border: OutlineInputBorder(),
                          ),
                          validator: (v) =>
                              (v ?? '').trim().isEmpty ? 'Judul wajib diisi.' : null,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _descriptionController,
                          decoration: const InputDecoration(
                            labelText: 'Deskripsi lengkap',
                            hintText:
                                'Jumlah kamar, kamar mandi, dapur, air, listrik, parkir, aturan pemilik...',
                            border: OutlineInputBorder(),
                          ),
                          maxLines: 5,
                          validator: (v) => (v ?? '').trim().isEmpty
                              ? 'Deskripsi wajib diisi.'
                              : null,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _priceController,
                          decoration: const InputDecoration(
                            labelText: 'Harga sewa (Rp, angka saja)',
                            hintText: '750000',
                            border: OutlineInputBorder(),
                          ),
                          keyboardType: TextInputType.number,
                          validator: (v) {
                            final n = int.tryParse(
                              (v ?? '').replaceAll(RegExp(r'[^0-9]'), ''),
                            );
                            if (n == null || n <= 0) {
                              return 'Isi harga sewa dengan angka lebih dari 0.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),
                        DropdownButtonFormField<String>(
                          value: _pricePeriod,
                          decoration: const InputDecoration(
                            labelText: 'Periode harga',
                            border: OutlineInputBorder(),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'bulan',
                              child: Text('Per bulan'),
                            ),
                            DropdownMenuItem(
                              value: 'tahun',
                              child: Text('Per tahun'),
                            ),
                          ],
                          onChanged: (v) =>
                              setState(() => _pricePeriod = v ?? 'bulan'),
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _addressController,
                          decoration: const InputDecoration(
                            labelText: 'Alamat / area kontrakan',
                            hintText:
                                'Kampung Sewan, dekat masjid Al-Ikhlas',
                            border: OutlineInputBorder(),
                          ),
                          maxLines: 2,
                          validator: (v) => (v ?? '').trim().isEmpty
                              ? 'Alamat wajib diisi.'
                              : null,
                        ),
                        const SizedBox(height: 16),
                        SwitchListTile(
                          title: const Text('Siap disurvei'),
                          subtitle: const Text(
                            'Pelanggan boleh datang melihat kontrakan sebelum '
                            'memutuskan.',
                          ),
                          value: _surveyReady,
                          onChanged: (v) =>
                              setState(() => _surveyReady = v),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Foto kontrakan (wajib minimal 1, maksimal 6)',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const Text(
                          'Foto tampak depan, ruang utama, kamar, dapur, '
                          'kamar mandi, air/listrik, dan parkir bila ada. '
                          'Ambil di siang hari, apa adanya.',
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (var i = 0; i < _photos.length; i++)
                              Stack(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Image.network(
                                      _photos[i],
                                      width: 96,
                                      height: 96,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) => const SizedBox(
                                        width: 96,
                                        height: 96,
                                        child: Icon(Icons.home),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    top: 0,
                                    right: 0,
                                    child: InkWell(
                                      onTap: () => setState(
                                        () => _photos = List.of(_photos)
                                          ..removeAt(i),
                                      ),
                                      child: const CircleAvatar(
                                        radius: 12,
                                        child: Icon(Icons.close, size: 16),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            OutlinedButton.icon(
                              onPressed:
                                  _uploadingPhoto ? null : _pickPhoto,
                              icon: const Icon(Icons.add_a_photo),
                              label: Text(
                                _uploadingPhoto
                                    ? 'Mengunggah...'
                                    : 'Tambah foto',
                              ),
                            ),
                          ],
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        PrimaryButton(
                          label: _isEdit
                              ? 'Simpan Perubahan'
                              : 'Pasang Listing',
                          onPressed: _save,
                          isLoading: _saving,
                          icon: Icons.home,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Listing hanya bisa dipasang mitra terverifikasi. '
                          'Jangan menulis harga berbeda di luar aplikasi. '
                          'Tunai hanya boleh diterima saat serah terima '
                          'kunci setelah survei, tercatat aman di '
                          'aplikasi; jangan meminta DP atau transfer '
                          'sebelum survei.',
                          style: TextStyle(fontSize: 14),
                        ),
                      ],
                    ),
                  ),
                ),
    );
  }
}
