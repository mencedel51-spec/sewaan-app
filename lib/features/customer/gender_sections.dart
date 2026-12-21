// SEWAAN — Jenis kelamin sendiri (pelanggan & mitra) untuk
// pencocokan otomatis Urut/Pijit (21 Des 2026). Pilihan mitra
// "menerima pelanggan ..." DIHAPUS atas perintah Riki.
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
              'Sistem SEWAAN mencocokkan mitra dan pelanggan '
              'Urut/Pijit secara otomatis sesuai jenis kelamin, '
              'demi kenyamanan dan keamanan bersama.',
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
