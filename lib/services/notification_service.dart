import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/notification_model.dart';

class NotificationService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  CollectionReference get _notificationsCollection => _firestore.collection('notifications');

  /// Get stream of notifications for a specific user
  Stream<List<NotificationModel>> getUserNotifications(String userId) {
    return _notificationsCollection
        .where('userId', isEqualTo: userId)
        .snapshots()
        .map((snapshot) {
      final list = snapshot.docs
          .map((doc) => NotificationModel.fromMap(doc.data() as Map<String, dynamic>, doc.id))
          .toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  /// Mark a single notification as read
  Future<void> markAsRead(String notificationId) async {
    await _notificationsCollection.doc(notificationId).update({'isRead': true});
  }

  /// Mark all notifications as read for a user (chunked at 400 to respect Firestore 500-op batch limit)
  Future<void> markAllAsRead(String userId) async {
    final snapshot = await _notificationsCollection
        .where('userId', isEqualTo: userId)
        .where('isRead', isEqualTo: false)
        .get();

    final targetRefs = snapshot.docs.map((doc) => doc.reference).toList();

    if (targetRefs.isEmpty) return;

    const int batchLimit = 400;
    for (var i = 0; i < targetRefs.length; i += batchLimit) {
      final batch = _firestore.batch();
      final chunk = targetRefs.skip(i).take(batchLimit);
      for (final ref in chunk) {
        batch.update(ref, {'isRead': true});
      }
      await batch.commit();
    }
  }

  /// Mark all notifications for a specific chat as read for a user
  Future<void> markChatNotificationsAsRead(String userId, String chatId) async {
    final snapshot = await _notificationsCollection
        .where('userId', isEqualTo: userId)
        .where('relatedTaskId', isEqualTo: chatId)
        .where('isRead', isEqualTo: false)
        .get();

    if (snapshot.docs.isEmpty) return;

    const int batchLimit = 400;
    for (var i = 0; i < snapshot.docs.length; i += batchLimit) {
      final batch = _firestore.batch();
      for (final doc in snapshot.docs.skip(i).take(batchLimit)) {
        batch.update(doc.reference, {'isRead': true});
      }
      await batch.commit();
    }
  }

  /// Send a notification to a specific user
  Future<void> sendNotification({
    required String userId,
    String? senderId,
    required String title,
    required String message,
    String? relatedTaskId,
  }) async {
    final effectiveSenderId = senderId ?? FirebaseAuth.instance.currentUser?.uid;
    // Never notify the user if they triggered the action themselves
    if (effectiveSenderId != null && effectiveSenderId == userId) return;

    final notification = NotificationModel(
      id: '',
      userId: userId,
      senderId: effectiveSenderId,
      title: title,
      message: message,
      createdAt: DateTime.now(),
      relatedTaskId: relatedTaskId,
    );
    await _notificationsCollection.add(notification.toMap());
  }

  /// Send a broadcast notification to all tenants (optionally filtered by building)
  Future<void> sendBroadcastToTenants(String title, String message, {String? buildingId}) async {
    final currentUid = FirebaseAuth.instance.currentUser?.uid;
    final snapshot = await _firestore
        .collection('users')
        .where('role', isEqualTo: 'tenant')
        .get();

    final targetDocs = snapshot.docs.where((doc) {
      final data = doc.data();
      if (buildingId == null || buildingId.isEmpty || buildingId == 'All Buildings') {
        return true;
      }
      if (data['buildingId'] == buildingId) return true;
      final props = data['properties'];
      if (props is List) {
        return props.any((p) => p is Map && p['buildingName'] == buildingId);
      }
      return false;
    }).toList();

    const int batchLimit = 400;
    for (var i = 0; i < targetDocs.length; i += batchLimit) {
      final batch = _firestore.batch();
      final chunk = targetDocs.skip(i).take(batchLimit);
      for (var doc in chunk) {
        final docRef = _notificationsCollection.doc();
        batch.set(docRef, {
          'userId': doc.id,
          'senderId': ?currentUid,
          'title': title,
          'message': message,
          'isRead': false,
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();
    }
  }

  Future<void> notifyAdmins({
    String? senderId,
    required String title,
    required String message,
    String? relatedTaskId,
  }) async {
    try {
      final effectiveSenderId = senderId ?? FirebaseAuth.instance.currentUser?.uid;
      final adminsSnapshot = await _firestore
          .collection('users')
          .where('role', isEqualTo: 'admin')
          .get();
      if (adminsSnapshot.docs.isEmpty) {
        return;
      }

      final targetAdminDocs = adminsSnapshot.docs;
      const int batchLimit = 400;
      for (var i = 0; i < targetAdminDocs.length; i += batchLimit) {
        final batch = _firestore.batch();
        for (var doc in targetAdminDocs.skip(i).take(batchLimit)) {
          // Never send an admin notification to the admin who triggered the action
          if (effectiveSenderId != null && doc.id == effectiveSenderId) continue;

          final docRef = _notificationsCollection.doc();
          batch.set(docRef, {
            'userId': doc.id,
            'senderId': ?effectiveSenderId,
            'title': title,
            'message': message,
            'isRead': false,
            'createdAt': FieldValue.serverTimestamp(),
            'relatedTaskId': relatedTaskId,
          });
        }
        await batch.commit();
      }
    } catch (e) {
      debugPrint('Error notifying admins: $e');
    }
  }

  /// Send contract expiry reminder
  Future<void> sendContractExpiryReminder(String tenantId) async {
    await sendNotification(
      userId: tenantId,
      title: 'Contract Expiring Soon ⚠️',
      message: 'Your lease contract is expiring soon. Please contact management to renew.',
    );
  }
}
