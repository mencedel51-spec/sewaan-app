// SEWAAN — Pilihan gender (0044): jenis kelamin pelanggan di
// Profil + pilihan mitra menerima pelanggan Urut/Pijit.
import 'package:flutter/material.dart';

import '../../core/gender_match.dart';
import '../../core/result.dart';

/// Jenis kelamin pelanggan (hanya untuk pencocokan Urut/Pijit,
/// tidak ditampilkan ke publik).
class MyGenderSection extends StatefulWidget {
  const MyGenderSection({super.key, this.onSaved});

  /// Dipanggil setelah jenis kelamin tersimpan, supaya halaman
  /// pemanggil bisa memuat ulang daftar mitra (T-09).
  final VoidCallback? onSaved;

  @override
  State<MyGenderSection> createState() => _MyGenderSectionState();
}

class _MyGenderSectionState extends State<MyGenderSection> {
  final _repo = GenderRepository();
  String? _gender;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _repo.myGender().then((result) {
      if (mounted) setState(() => _gender = result.value);
    });
  }

  Future<void> _save(String gender) async {
    setState(() => _busy = true);
    final result = await _repo.saveMyGender(gender);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (result is Ok<void>) _gender = gender;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result is Fail<void>
              ? result.message
              : 'Jenis kelamin disimpan.',
        ),
      ),
    );
    if (result is Ok<void>) widget.onSaved?.call();
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Jenis kelamin',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            const Text(
              'Hanya untuk pencocokan Urut/Pijit demi kenyamanan '
              'dan keamanan bersama. Tidak ditampilkan ke publik.',
            ),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'male', label: Text('Laki-laki')),
                ButtonSegment(value: 'female', label: Text('Perempuan')),
              ],
              selected: _gender == null ? <String>{} : {_gender!},
              emptySelectionAllowed: true,
              onSelectionChanged: _busy
                  ? null
                  : (selection) {
                      if (selection.isNotEmpty) _save(selection.first);
                    },
            ),
          ],
        ),
      ),
    );
  }
}

/// Pilihan mitra: menerima pelanggan Urut/Pijit.
class AcceptedGenderControl extends StatelessWidget {
  const AcceptedGenderControl({
    required this.value,
    required this.onChanged,
    super.key,
  });

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Menerima pelanggan Urut/Pijit',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        const Text(
          'Demi kenyamanan dan keamanan bersama. Pelanggan yang '
          'tidak sesuai tidak melihat penawaran Urut/Pijit Anda '
          'dan server menolak pesanannya.',
        ),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'male', label: Text('Laki-laki saja')),
            ButtonSegment(value: 'female', label: Text('Perempuan saja')),
            ButtonSegment(value: 'all', label: Text('Semua')),
          ],
          selected: {value},
          onSelectionChanged: (selection) => onChanged(selection.first),
        ),
      ],
    );
  }
}
