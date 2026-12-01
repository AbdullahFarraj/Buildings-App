import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import '../../core/theme/app_colors.dart';
import '../../services/firestore_service.dart';
import '../shared/chat_sheet.dart';

class AdminInboxView extends StatefulWidget {
  const AdminInboxView({super.key});

  @override
  State<AdminInboxView> createState() => _AdminInboxViewState();
}

class _AdminInboxViewState extends State<AdminInboxView> {
  static const int _chatsLimit = 100;
  late final bool _isDemo;
  late final Stream<QuerySnapshot>? _chatsStream;

  @override
  void initState() {
    super.initState();
    final user = FirebaseAuth.instance.currentUser;
    _isDemo = FirestoreService().isCurrentSessionDemo;
    if (user != null) {
      _chatsStream = _isDemo
          ? FirebaseFirestore.instance
              .collection('direct_chats')
              .where('isDemo', isEqualTo: true)
              .limit(_chatsLimit)
              .snapshots()
          : FirebaseFirestore.instance
              .collection('direct_chats')
              .orderBy('lastMessageAt', descending: true)
              .limit(_chatsLimit)
              .snapshots();
    } else {
      _chatsStream = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || _chatsStream == null) {
      return const Center(child: Text('Not logged in'));
    }

    final isDemo = _isDemo;
    return StreamBuilder<QuerySnapshot>(
      stream: _chatsStream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return Center(child: Text('Error: ${snapshot.error}'));
        }

        var docs = List<QueryDocumentSnapshot>.from(snapshot.data?.docs ?? []);
        if (isDemo) {
          docs.sort((a, b) {
            final tsA = (a.data() as Map<String, dynamic>)['lastMessageAt'] as Timestamp?;
            final tsB = (b.data() as Map<String, dynamic>)['lastMessageAt'] as Timestamp?;
            final msA = tsA?.millisecondsSinceEpoch ?? 0;
            final msB = tsB?.millisecondsSinceEpoch ?? 0;
            return msB.compareTo(msA);
          });
        } else {
          docs = docs
              .where((d) => (d.data() as Map<String, dynamic>)['isDemo'] != true)
              .toList();
        }

        if (docs.isEmpty) {
          return const Center(
            child: Text(
              'No messages yet',
              style: TextStyle(color: AppColors.textHint, fontSize: 16),
            ),
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: docs.length,
          separatorBuilder: (context, index) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            final data = docs[index].data() as Map<String, dynamic>;
            final chatId = docs[index].id;

            final lastMessage = data['lastMessage'] as String? ?? 'New Message';
            final lastSenderName = data['lastSenderName'] as String? ?? 'User';
            final lastMessageAt = data['lastMessageAt'] as Timestamp?;
            final dateStr = lastMessageAt != null
                ? DateFormat('MMM d, h:mm a').format(lastMessageAt.toDate())
                : '';

            return InkWell(
              onTap: () {
                final userName = user.displayName ?? 'Admin';

                ChatSheet.show(
                  context: context,
                  chatId: chatId,
                  chatTitle: 'Chat with $lastSenderName',
                  currentUserId: user.uid,
                  currentUserName: userName,
                  isDirectChat: true,
                  receiverIds: [chatId], // chatId is the tenant ID
                );
              },
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.02),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: AppColors.primaryLight,
                      child: Text(
                        lastSenderName.isNotEmpty ? lastSenderName[0].toUpperCase() : 'U',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  lastSenderName,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (dateStr.isNotEmpty)
                                Text(
                                  dateStr,
                                  style: const TextStyle(
                                    color: AppColors.textHint,
                                    fontSize: 12,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            lastMessage,
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 14,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
