// SEWAAN - Daftar percakapan chat in-app.
//
// Dua pemakaian (satu halaman, satu sistem):
//   * Mitra (forAdmin=false): chat mitra dari pelanggan, judul = nama
//     konsumen. Dibuka dari Beranda Mitra -> menu Chat.
//   * Admin (forAdmin=true): chat Bantuan dari konsumen, judul = nama
//     konsumen. Dibuka dari Admin Dashboard -> Chat Bantuan.
//
// Badge merah = jumlah pesan lawan bicara yang belum dibaca (read_at
// NULL). Daftar dimuat ulang saat dibuka dan saat kembali dari thread.
import '../../widgets/partner_avatar.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'chat_service.dart';

class ChatListPage extends StatefulWidget {
  const ChatListPage({
    super.key,
    required this.forAdmin,
    this.forCustomer = false,
  });

  /// true = daftar Chat Bantuan (admin), false = daftar Chat pelanggan (mitra).
  final bool forAdmin;

  /// true = daftar chat mitra milik pelanggan (build 68, T-07).
  final bool forCustomer;

  @override
  State<ChatListPage> createState() => _ChatListPageState();
}

class _ChatListPageState extends State<ChatListPage> {
  Future<List<ChatConversation>>? _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    setState(() {
      _future = ChatService.listConversations(
        forAdmin: widget.forAdmin,
        forCustomer: widget.forCustomer,
      );
    });
  }

  void _open(ChatConversation conversation) {
    final route = widget.forAdmin
        ? '/admin/chat-bantuan/${conversation.id}'
        : widget.forCustomer
        ? '/customer/chat/mitra/${conversation.id}'
        : '/partner/chat/${conversation.id}';
    context.push(route).then((_) => _reload());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.forAdmin
              ? 'Chat Bantuan'
              : widget.forCustomer
              ? 'Chat Mitra'
              : 'Chat Pelanggan',
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _reload,
            tooltip: 'Muat ulang',
          ),
        ],
      ),
      body: FutureBuilder<List<ChatConversation>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return _errorView(snap.error);
          }
          final conversations = snap.data ?? const [];
          if (conversations.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  widget.forAdmin
                      ? 'Belum ada percakapan Bantuan.\nPercakapan dari pelanggan yang menekan tombol Bantuan akan muncul di sini.'
                      : widget.forCustomer
                      ? 'Belum ada percakapan dengan mitra.\nChat dengan mitra dari halaman mitra atau detail pesanan akan muncul di sini.'
                      : 'Belum ada percakapan.\nPesan dari pelanggan akan muncul di sini. Anda juga bisa memulai chat dari tombol Chat Pelanggan di detail pesanan.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: conversations.length,
            itemBuilder: (context, index) {
              final conversation = conversations[index];
              final lastAt = conversation.lastMessageAt;
              final timeLabel = lastAt == null
                  ? ''
                  : DateFormat('HH:mm').format(lastAt.toLocal());
              return Card(
                child: ListTile(
                  leading: PartnerAvatar(
                    name: conversation.title,
                    avatarPath: conversation.avatarPath,
                  ),
                  title: Text(
                    conversation.title,
                    style: TextStyle(
                      fontWeight: conversation.unreadCount > 0
                          ? FontWeight.bold
                          : null,
                    ),
                  ),
                  subtitle: Text(
                    conversation.lastMessageBody ?? 'Belum ada pesan.',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(timeLabel, style: const TextStyle(fontSize: 12)),
                      const SizedBox(height: 4),
                      if (conversation.unreadCount > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.error,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '${conversation.unreadCount}',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.onError,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                    ],
                  ),
                  onTap: () => _open(conversation),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _errorView(Object? error) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.chat_bubble_outline, size: 48),
            const SizedBox(height: 12),
            const Text(
              'Daftar chat belum bisa dimuat.',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'Periksa internet Anda, lalu coba lagi. Bila tetap '
              'gagal, hubungi admin SEWAAN.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _reload, child: const Text('Coba lagi')),
          ],
        ),
      ),
    );
  }
}
