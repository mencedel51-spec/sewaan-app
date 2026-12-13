// SEWAAN — Ikon khas per layanan/kategori (Riki 13 Des 2026).
// Semua layanan beda ikon, tidak ada ikon tas default tersisa.
import 'package:flutter/material.dart';

IconData sewaanServiceIcon(String name) {
  final n = name.toLowerCase();
  if (n.contains('mekanik') && n.contains('mobil')) {
    return Icons.car_repair;
  }
  if (n.contains('mekanik') || n.contains('servis motor')) {
    return Icons.two_wheeler;
  }
  if (n.contains('cuci motor')) return Icons.two_wheeler;
  if (n.contains('cuci mobil')) return Icons.local_car_wash;
  if (n.contains('kontrakan')) return Icons.key;
  if (n.contains('ngantri obat') || n.contains('antar obat')) {
    return Icons.medication;
  }
  if (n.contains('disuruh')) return Icons.directions_run;
  if (n.contains('jaga lansia')) return Icons.elderly;
  if (n.contains('bekam')) return Icons.spa;
  if (n.contains('urut') || n.contains('pijit')) return Icons.self_improvement;
  if (n.contains('pangkas')) return Icons.content_cut;
  if (n.contains('laundry')) return Icons.local_laundry_service;
  if (n.contains('kurir')) return Icons.delivery_dining;
  if (n.contains('mc acara') || n.contains('pembawa acara')) {
    return Icons.mic;
  }
  if (n.contains('les privat') || n.contains('mengaji')) {
    return Icons.menu_book;
  }
  if (n.contains('pengasuh anak')) return Icons.child_care;
  if (n.contains('art') || n.contains('asisten rumah')) {
    return Icons.cleaning_services;
  }
  if (n.contains('bersih rumah') || n.contains('cleaning')) {
    return Icons.cleaning_services;
  }
  if (n.contains('cuci ac') || n.contains('ac ')) return Icons.ac_unit;
  if (n.contains('halaman') || n.contains('pekarangan')) {
    return Icons.yard;
  }
  if (n.contains('sofa') || n.contains('karpet')) return Icons.chair;
  if (n.contains('listrik')) return Icons.electrical_services;
  if (n.contains('elektronik')) return Icons.devices;
  if (n.contains('ledeng') || n.contains('pipa')) return Icons.plumbing;
  if (n.contains('kuli') || n.contains('bangunan')) {
    return Icons.construction;
  }
  if (n.contains('tebang pohon')) return Icons.park;
  if (n.contains('jahit') || n.contains('permak')) {
    return Icons.checkroom;
  }
  if (n.contains('antar jemput')) return Icons.directions_bike;
  if (n.contains('kebutuhan harian')) return Icons.shopping_basket;
  if (n.contains('rumah tangga')) return Icons.cleaning_services;
  if (n.contains('teknisi') || n.contains('perbaikan')) {
    return Icons.build;
  }
  if (n.contains('otomotif')) return Icons.directions_car;
  if (n.contains('kesehatan') || n.contains('kecantikan')) {
    return Icons.spa;
  }
  if (n.contains('pendidikan') || n.contains('belajar')) {
    return Icons.menu_book;
  }
  if (n.contains('angkut')) return Icons.local_shipping;
  if (n.contains('pengiriman') || n.contains('kirim')) {
    return Icons.inventory_2;
  }
  if (n.contains('profesional')) return Icons.photo_camera;
  if (n.contains('lainnya')) return Icons.apps;
  if (n.contains('makanan') || n.contains('kuliner')) {
    return Icons.restaurant;
  }
  if (n.contains('acara') || n.contains('hiburan')) {
    return Icons.celebration;
  }
  return Icons.apps;
}
