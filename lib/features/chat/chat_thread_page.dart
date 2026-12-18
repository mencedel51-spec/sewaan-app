// SEWAAN - Thread chat in-app (satu percakapan).
//
// Dipakai tiga sisi:
//   * Konsumen -> Bantuan (admin): openSupport=true, senderRole='customer'.
//   * Mitra -> Bantuan (admin): openPartnerSupport=true,
//     senderRole='partner' (Phase 11, kind 'support_partner').
//   * Konsumen -> mitra: conversationId dari ChatService, senderRole='customer'.
//   * Mitra -> konsumen: conversationId, senderRole='partner'.
//   * Admin -> konsumen (Bantuan): conversationId, senderRole='admin'.
//
// Pesan diambil dengan polling (Timer 10 detik + refresh saat dibuka dan
// setelah kirim). Pesan lawan bicara ditandai dibaca (read_at) setiap kali
// daftar pesan dimuat.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'chat_service.dart';

class ChatThreadPage extends StatefulWidget {
  const ChatThreadPage({
    super.key,
    required this.senderRole,
    this.conversationId,
    this.openSupport = false,
    this.openPartnerSupport = false,
  });

  /// 'customer' | 'partner' | 'admin' (peran pengirim pesan ini).
  final String senderRole;

  /// Id percakapan yang dibuka. Diabaikan bila [openSupport] atau
  /// [openPartnerSupport] true.
  final String? conversationId;

  /// Buka (atau buat) percakapan Bantuan milik konsumen yang login.
  final bool openSupport;

  /// Buka (atau buat) percakapan Bantuan milik MITRA yang login
  /// (Phase 11, kind 'support_partner', migrasi 0019).
  final bool openPartnerSupport;

  @override
  State<ChatThreadPage> createState() => _ChatThreadPageState();
}

class _ChatThreadPageState extends State<ChatThreadPage> {
  static const _pollInterval = Duration(seconds: 10);

  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _timer;
  String? _conversationId;
  String _title = 'Chat';
  List<ChatMessage> _messages = const [];
  bool _loading = true;
  bool _sending = false;
  bool _loadingMessages = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final id = widget.openPartnerSupport
          ? await ChatService.openPartnerSupportConversation()
          : widget.openSupport
          ? await ChatService.openSupportConversation()
          : widget.conversationId!;
      final conversation = await ChatService.fetchConversation(id);
      if (!mounted) return;
      setState(() {
        _conversationId = id;
        _title = conversation.title;
      });
      await _loadMessages();
      _timer ??= Timer.periodic(_pollInterval, (_) => _loadMessages());
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error =
            'Periksa internet Anda, lalu tekan Coba lagi. '
            'Bila terus gagal, hubungi bantuan.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Future<void> _loadMessages() async {
    final id = _conversationId;
    // Penjaga tumpang tindih polling (S-15).
    if (id == null || _loadingMessages) return;
    _loadingMessages = true;
    try {
      final messages =
        await ChatService.getMessages(id, myRole: widget.senderRole);
      if (!mounted) return;
      setState(() {
        _messages = messages;
      });
      // Pesan lawan bicara yang baru dibaca di layar ini.
      await ChatService.markAsRead(id, myRole: widget.senderRole);
    } catch (_) {
      // Polling gagal (mis. jaringan putus): biarkan pesan lama tampil,
      // percobaan berikutnya 10 detik lagi.
    } finally {
      _loadingMessages = false;
    }
  }

  Future<void> _send() async {
    final id = _conversationId;
    final text = _controller.text.trim();
    if (id == null || text.isEmpty || _sending) return;
    setState(() {
      _sending = true;
    });
    try {
      await ChatService.sendMessage(
        conversationId: id,
        senderRole: widget.senderRole,
        body: text,
      );
      // Hanya kosongkan bila isinya masih pesan yang barusan
      // terkirim; ketikan berikutnya tidak boleh hilang (S-15).
      if (_controller.text.trim() == text) _controller.clear();
      await _loadMessages();
      _scrollToBottom();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Pesan gagal dikirim. Periksa internet Anda, lalu coba lagi.',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _sending = false;
        });
      }
    }
  }

  void _scrollToBottom() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  /// Nama pengirim untuk gelembung pesan lawan: nama lawan bicara di
  /// thread ini (judul percakapan), atau label peran bila nama belum
  /// termuat. Satu UID bisa memegang dua peran, jadi nama tidak bisa
  /// ditebak dari UID pengirim.
  String _senderLabelFor(ChatMessage message) {
    if (_title.isNotEmpty && _title != 'Chat') return _title;
    return switch (message.senderRole) {
      'partner' => 'Mitra',
      'admin' => 'Admin',
      _ => 'Pelanggan',
    };
  }

  @override
  Widget build(BuildContext context) {
    final timeFormat = DateFormat('HH:mm');
    return Scaffold(
      appBar: AppBar(title: Text(_title)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _errorView()
          : Column(
              children: [
                Expanded(
                  child: _messages.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              _title == 'Bantuan'
                                  ? widget.senderRole == 'partner'
                                        ? 'Halo, mitra Sewan! Ada yang bisa kami bantu?'
                                        : 'Halo, orang Sewan! Ada yang bisa kami bantu?'
                                  : 'Belum ada pesan. Tulis pesan pertama Anda di bawah.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      : ListView.builder(
                          controller: _scrollController,
                          reverse: true,
                          padding: const EdgeInsets.all(12),
                          itemCount: _messages.length,
                          itemBuilder: (context, index) {
                            final message =
                                _messages[_messages.length - 1 - index];
                            final mine = message.isMine;
                            return Align(
                              alignment: mine
                                  ? Alignment.centerRight
                                  : Alignment.centerLeft,
                              child: Container(
                                constraints: BoxConstraints(
                                  maxWidth:
                                      MediaQuery.of(context).size.width * 0.78,
                                ),
                                margin: const EdgeInsets.symmetric(vertical: 4),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: mine
                                      ? Theme.of(context).colorScheme.primary
                                      : Theme.of(context)
                                            .colorScheme
                                            .surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Column(
    crossAxisAlignment:
        mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                                  children: [
      if (!mine)
        Text(
          _senderLabelFor(message),
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
                                    Text(
                                      message.body,
                                      style: TextStyle(
                                        color: mine
                                            ? Theme.of(context)
                                                  .colorScheme
                                                  .onPrimary
                                            : null,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      timeFormat.format(
                                        message.createdAt.toLocal(),
                                      ),
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: mine
                                            ? Theme.of(context)
                                                  .colorScheme
                                                  .onPrimary
                                                  .withValues(alpha: 0.8)
                                            : Theme.of(context)
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
                if (widget.senderRole == 'partner')
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                    child: Wrap(
                      spacing: 8,
                      children: [
                        for (final quick in [
                          'Saya berangkat',
                          '5 menit lagi sampai',
                          'Saya sudah sampai',
                        ])
                          ActionChip(
                            label: Text(quick),
                            onPressed: () {
                              _controller.text = quick;
                              _send();
                            },
                          ),
                      ],
                    ),
                  ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _controller,
                            maxLines: 4,
                            minLines: 1,
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => _send(),
                            decoration: const InputDecoration(
                              hintText: 'Tulis pesan...',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filled(
                          icon: _sending
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.send),
                          onPressed: _sending ? null : _send,
                          tooltip: 'Kirim',
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _errorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.chat_bubble_outline, size: 48),
            const SizedBox(height: 12),
            const Text(
              'Chat belum bisa dibuka.',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text('$_error', textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(onPressed: _init, child: const Text('Coba lagi')),
          ],
        ),
      ),
    );
  }
}
