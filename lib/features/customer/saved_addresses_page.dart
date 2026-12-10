import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../core/result.dart';
import '../../core/supabase_client.dart';
import '../../data/models/saved_address.dart';
import '../../data/repositories/address_repository.dart';
import '../maps/service_location_picker.dart';

/// The customer's saved addresses, managed from their profile.
///
/// An address is saved once here (text + an optional map pin) and can
/// then be picked at checkout instead of being typed again. Only the
/// owner's rows are ever loaded: the repository scopes every query to
/// the signed-in user's id, and the table's RLS policy allows only
/// the owner to read them. All colours come from the app theme, so the
/// text keeps its contrast in both light and dark mode.
class SavedAddressesPage extends StatefulWidget {
  const SavedAddressesPage({super.key, this.repository});

  final AddressRepository? repository;

  @override
  State<SavedAddressesPage> createState() => _SavedAddressesPageState();
}

class _SavedAddressesPageState extends State<SavedAddressesPage> {
  late final AddressRepository _repository =
      widget.repository ?? AddressRepository();
  List<SavedAddress> _addresses = <SavedAddress>[];
  bool _loading = true;

  String? get _userId => SewaanSupabase.userId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final userId = _userId;
    if (userId == null) {
      setState(() => _loading = false);
      return;
    }
    final result = await _repository.listForUser(userId);
    if (!mounted) {
      return;
    }
    switch (result) {
      case Ok(:final value):
        setState(() {
          _addresses = value;
          _loading = false;
        });
      case Fail(:final message):
        setState(() => _loading = false);
        _showMessage(message);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _openForm({SavedAddress? existing}) async {
    final userId = _userId;
    if (userId == null) {
      _showMessage('Masuk dulu untuk menyimpan alamat.');
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => _AddressFormDialog(
        userId: userId,
        existing: existing,
        repository: _repository,
      ),
    );
    if (saved == true) {
      await _load();
    }
  }

  Future<void> _setDefault(SavedAddress address) async {
    final result = await _repository.setDefault(address.id, address.userId);
    if (!mounted) {
      return;
    }
    switch (result) {
      case Ok():
        _showMessage('Alamat utama diubah.');
        await _load();
      case Fail(:final message):
        _showMessage(message);
    }
  }

  Future<void> _delete(SavedAddress address) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus alamat?'),
        content: Text('Alamat "${address.label}" akan dihapus.'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    final result = await _repository.delete(address.id, address.userId);
    if (!mounted) {
      return;
    }
    switch (result) {
      case Ok():
        _showMessage('Alamat dihapus.');
        await _load();
      case Fail(:final message):
        _showMessage(message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Alamat Tersimpan')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add),
        label: const Text('Tambah alamat'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _addresses.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Belum ada alamat tersimpan. Simpan alamat rumah '
                      'sekali di sini, lalu pilih saja saat checkout.',
                      textAlign: TextAlign.center,
                      style: textTheme.bodyLarge,
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                  itemCount: _addresses.length,
                  itemBuilder: (context, index) {
                    final address = _addresses[index];
                    return Card(
                      child: ListTile(
                        leading: Icon(
                          Icons.location_on,
                          color: colorScheme.primary,
                        ),
                        title: Row(
                          children: <Widget>[
                            Expanded(child: Text(address.label)),
                            if (address.isDefault)
                              Chip(
                                label: const Text('Utama'),
                                backgroundColor:
                                    colorScheme.primaryContainer,
                                labelStyle: TextStyle(
                                  color: colorScheme.onPrimaryContainer,
                                ),
                              ),
                          ],
                        ),
                        subtitle: Text(
                          <String>[
                            address.address,
                            if (address.landmark != null &&
                                address.landmark!.trim().isNotEmpty)
                              'Patokan: ${address.landmark!.trim()}',
                            if (address.hasPin)
                              'Pin: ${address.lat}, ${address.lng}',
                          ].join('\n'),
                        ),
                        isThreeLine: true,
                        trailing: PopupMenuButton<String>(
                          onSelected: (value) {
                            switch (value) {
                              case 'edit':
                                _openForm(existing: address);
                              case 'default':
                                _setDefault(address);
                              case 'delete':
                                _delete(address);
                            }
                          },
                          itemBuilder: (context) => <PopupMenuEntry<String>>[
                            const PopupMenuItem<String>(
                              value: 'edit',
                              child: Text('Ubah'),
                            ),
                            if (!address.isDefault)
                              const PopupMenuItem<String>(
                                value: 'default',
                                child: Text('Jadikan alamat utama'),
                              ),
                            const PopupMenuItem<String>(
                              value: 'delete',
                              child: Text('Hapus'),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}

class _AddressFormDialog extends StatefulWidget {
  const _AddressFormDialog({
    required this.userId,
    required this.repository,
    this.existing,
  });

  final String userId;
  final AddressRepository repository;
  final SavedAddress? existing;

  @override
  State<_AddressFormDialog> createState() => _AddressFormDialogState();
}

class _AddressFormDialogState extends State<_AddressFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _addressController =
      TextEditingController(text: widget.existing?.address ?? '');
  late final TextEditingController _landmarkController =
      TextEditingController(text: widget.existing?.landmark ?? '');
  late String _label = widget.existing?.label ?? savedAddressLabels.first;
  late double? _lat = widget.existing?.lat;
  late double? _lng = widget.existing?.lng;
  bool _saving = false;

  @override
  void dispose() {
    _addressController.dispose();
    _landmarkController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }
    setState(() => _saving = true);
    final address = SavedAddress(
      id: widget.existing?.id ?? '',
      userId: widget.userId,
      label: _label,
      address: _addressController.text.trim(),
      landmark: _landmarkController.text.trim().isEmpty
          ? null
          : _landmarkController.text.trim(),
      lat: _lat,
      lng: _lng,
      isDefault: widget.existing?.isDefault ?? false,
    );
    final result = widget.existing == null
        ? await widget.repository.create(address)
        : await widget.repository.update(address);
    if (!mounted) {
      return;
    }
    setState(() => _saving = false);
    switch (result) {
      case Ok():
        Navigator.of(context).pop(true);
      case Fail(:final message):
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AlertDialog(
      title: Text(widget.existing == null ? 'Tambah alamat' : 'Ubah alamat'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              DropdownButtonFormField<String>(
                initialValue: _label,
                decoration: const InputDecoration(labelText: 'Label'),
                items: savedAddressLabels
                    .map(
                      (label) => DropdownMenuItem<String>(
                        value: label,
                        child: Text(label),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _label = value);
                  }
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _addressController,
                decoration: const InputDecoration(
                  labelText: 'Alamat rumah',
                  hintText: 'Jalan, nomor rumah, RT/RW, kelurahan',
                ),
                maxLines: 3,
                validator: (value) {
                  if (value == null || value.trim().length < 10) {
                    return 'Isi alamat lengkap (minimal 10 karakter).';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _landmarkController,
                decoration: const InputDecoration(
                  labelText: 'Patokan (opsional)',
                  hintText: 'Contoh: sebelah masjid',
                ),
              ),
              const SizedBox(height: 16),
              Text('Pin di peta', style: textTheme.titleSmall),
              const SizedBox(height: 8),
              ServiceLocationPicker(
                initialLat: _lat,
                initialLng: _lng,
                onChanged: (LatLng point) {
                  setState(() {
                    _lat = point.latitude;
                    _lng = point.longitude;
                  });
                },
              ),
              const SizedBox(height: 8),
              Text(
                _lat == null || _lng == null
                    ? 'Belum ada pin. Ketuk peta atau pakai tombol GPS di peta.'
                    : 'Pin: $_lat, $_lng',
                style: textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Simpan'),
        ),
      ],
    );
  }
}
