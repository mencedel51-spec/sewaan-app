// SEWAAN Admin — Pembaruan Aplikasi (0043).
//
// Admin menetapkan build terbaru per aplikasi + wajib/tidak +
// pesan pengingat. Warga melihat pengingat di aplikasi mereka
// tanpa Riki mengumumkan satu-satu.
import 'package:flutter/material.dart';

import '../../core/app_update.dart';
import 'admin_service.dart';

class AdminAppUpdatePage extends StatefulWidget {
  const AdminAppUpdatePage({super.key});

  @override
  State<AdminAppUpdatePage> createState() => _AdminAppUpdatePageState();
}

class _AdminAppUpdatePageState extends State<AdminAppUpdatePage> {
  final _consumer = TextEditingController();
  final _partner = TextEditingController();
  final _message = TextEditingController();
  bool _mandatory = false;
  bool _loaded = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _consumer.dispose();
    _partner.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final consumer = await AdminApi.loadSetting(
      'app_update_consumer_build',
    );
    final partner = await AdminApi.loadSetting(
      'app_update_partner_build',
    );
    final mandatory = await AdminApi.loadSetting('app_update_mandatory');
    final message = await AdminApi.loadSetting('app_update_message');
    if (!mounted) return;
    setState(() {
      _consumer.text = consumer ?? '$appBuildNumber';
      _partner.text = partner ?? '$appBuildNumber';
      _mandatory = mandatory == '1';
      _message.text = message ?? '';
      _loaded = true;
    });
  }

  Future<void> _save() async {
    final consumer = int.tryParse(_consumer.text.trim());
    final partner = int.tryParse(_partner.text.trim());
    if (consumer == null || partner == null || consumer < 1 || partner < 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Build harus angka positif.')),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await AdminApi.saveSetting(
        'app_update_consumer_build',
        '$consumer',
      );
      await AdminApi.saveSetting('app_update_partner_build', '$partner');
      await AdminApi.saveSetting(
        'app_update_mandatory',
        _mandatory ? '1' : '0',
      );
      await AdminApi.saveSetting('app_update_message', _message.text.trim());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pengaturan pembaruan disimpan.')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pengaturan gagal disimpan.')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pembaruan Aplikasi')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Build aplikasi ini: $appBuildNumber. Naikkan angka di '
            'bawah HANYA setelah APK baru terbit di Uptodown dan '
            'lolos uji HP; warga dengan build lebih lama melihat '
            'pengingat "Ada pembaruan SEWAAN" + tombol unduh ke '
            'Uptodown.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _consumer,
            enabled: _loaded && !_busy,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Build terbaru SEWAAN (konsumen)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _partner,
            enabled: _loaded && !_busy,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Build terbaru SEWAAN MITRA',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _message,
            enabled: _loaded && !_busy,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Pesan pengingat',
              border: OutlineInputBorder(),
            ),
          ),
          SwitchListTile(
            title: const Text('Pembaruan wajib'),
            subtitle: const Text(
              'Pengingat tidak bisa ditutup sampai warga update. '
              'Hanya untuk perubahan kritis.',
            ),
            value: _mandatory,
            onChanged: _loaded && !_busy
                ? (value) => setState(() => _mandatory = value)
                : null,
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _loaded && !_busy ? _save : null,
            child: const Text('Simpan pengaturan pembaruan'),
          ),
        ],
      ),
    );
  }
}
