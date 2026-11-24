import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../app_constants.dart';
import '../constants/firestore_constants.dart';
import '../models/info_section_model.dart';
import '../services/fcm_service.dart';
import '../utils/logger.dart';

/// The cards an admin adds to the Info tab, and what is inside them.
///
/// One live listener on the cards (started at login, stopped at logout) so a
/// new card reaches every phone by itself. The entries of a card are read live
/// only while its screen is open ([entries]).
class InfoSectionsProvider with ChangeNotifier {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // A few dozen cards at most
  static const int _sectionLimit = 50;

  // How many of the newest entries the Notifications screen lists
  static const int _recentLimit = 30;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _sub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _recentSub;
  List<InfoSectionModel> _sections = [];
  List<({String sectionId, InfoEntryModel entry})> _recent = [];
  bool _isLoaded = false;
  bool _isStarted = false;
  bool _isSaving = false;

  /// Every card, oldest first (hidden ones included; the screens filter).
  List<InfoSectionModel> get sections => _sections;

  /// The newest entries of all cards, newest first, hidden ones and those of
  /// hidden or deleted cards left out. For the Notifications screen.
  List<({InfoSectionModel section, InfoEntryModel entry})> get recentEntries {
    final result = <({InfoSectionModel section, InfoEntryModel entry})>[];
    for (final item in _recent) {
      final section = sectionById(item.sectionId);
      if (section == null || !section.isActive || !item.entry.isActive) continue;
      result.add((section: section, entry: item.entry));
    }
    return result;
  }
  bool get isLoaded => _isLoaded;
  bool get isSaving => _isSaving;

  CollectionReference<Map<String, dynamic>> get _sectionItems => _firestore
      .collection(FirestoreCollections.organizationDetails)
      .doc(FirestoreDocs.infoSections)
      .collection(FirestoreSubCollections.infoSectionItems);

  CollectionReference<Map<String, dynamic>> _entryItems(String sectionId) =>
      _sectionItems
          .doc(sectionId)
          .collection(FirestoreSubCollections.infoEntries);

  void start() {
    if (_isStarted) return;
    _isStarted = true;
    _sub = _sectionItems
        .limit(_sectionLimit)
        .snapshots()
        .listen(
          (snapshot) {
            _sections = [
              for (final doc in snapshot.docs)
                InfoSectionModel.fromJson({...doc.data(), 'id': doc.id}),
            ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
            _isLoaded = true;
            notifyListeners();
          },
          onError: (Object e) {
            logDebug('Info cards listener stopped: $e');
            _isLoaded = true;
            notifyListeners();
          },
        );

    // The newest entries of every card, for the Notifications screen
    _recentSub = _firestore
        .collectionGroup(FirestoreSubCollections.infoEntries)
        .orderBy('createdAt', descending: true)
        .limit(_recentLimit)
        .snapshots()
        .listen(
          (snapshot) {
            _recent = [
              for (final doc in snapshot.docs)
                if (doc.reference.parent.parent != null)
                  (
                    sectionId: doc.reference.parent.parent!.id,
                    entry: InfoEntryModel.fromJson({...doc.data(), 'id': doc.id}),
                  ),
            ];
            notifyListeners();
          },
          onError: (Object e) {
            logDebug('Info entries listener stopped: $e');
          },
        );
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
    _recentSub?.cancel();
    _recentSub = null;
    _isStarted = false;
    _isLoaded = false;
    if (_sections.isNotEmpty || _recent.isNotEmpty) {
      _sections = [];
      _recent = [];
      notifyListeners();
    }
  }

  InfoSectionModel? sectionById(String id) {
    for (final s in _sections) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// The entries of a card, newest date first, live. Employees get the ones
  /// that are not hidden only when [includeHidden] is false.
  Stream<List<InfoEntryModel>> entries(
    String sectionId, {
    required bool includeHidden,
  }) {
    return _entryItems(sectionId).snapshots().map((snapshot) {
      final list = [
        for (final doc in snapshot.docs)
          InfoEntryModel.fromJson({...doc.data(), 'id': doc.id}),
      ].where((e) => includeHidden || e.isActive).toList();
      list.sort((a, b) => b.shownDate.compareTo(a.shownDate));
      return list;
    });
  }

  // Runs a write with the saving flag on; false when it failed
  Future<bool> _guard(Future<void> Function() action, String what) async {
    _isSaving = true;
    notifyListeners();
    try {
      await action();
      return true;
    } catch (e) {
      logDebug('Error $what: $e');
      return false;
    } finally {
      _isSaving = false;
      notifyListeners();
    }
  }

  // --- Cards ---

  Future<bool> addSection({
    required String title,
    String? description,
    required String adminId,
  }) async {
    final id = const Uuid().v4();
    final saved = await _guard(() async {
      final section = InfoSectionModel(
        id: id,
        title: title,
        description: description,
        createdById: adminId,
        createdAt: DateTime.now(),
      );
      await _sectionItems.doc(id).set({
        ...section.toJson(),
        'createdAt': FieldValue.serverTimestamp(),
      });
    }, 'adding info card');

    // A new card is pushed to everyone (not the person who made it). The push
    // never decides whether the card was saved.
    if (saved) {
      unawaited(
        FCMService()
            .sendNotificationToAll(
              title: 'New info card',
              body: description == null ? title : '$title: $description',
              data: {
                'type': AppConstants.infoUpdateNotification,
                'sectionId': id,
                'timestamp': DateTime.now().millisecondsSinceEpoch.toString(),
              },
              excludeUserId: adminId,
            )
            .catchError((Object e) {
              logDebug('Info card notification failed: $e');
              return 0;
            }),
      );
    }
    return saved;
  }

  Future<bool> updateSection(
    String id, {
    required String title,
    String? description,
  }) {
    return _guard(
      () => _sectionItems.doc(id).update({
        'title': title,
        'description': description,
      }),
      'changing info card',
    );
  }

  /// Hides a card from employees or shows it again. Nothing is deleted.
  Future<bool> setSectionActive(String id, bool isActive) {
    return _guard(
      () => _sectionItems.doc(id).update({'isActive': isActive}),
      'hiding info card',
    );
  }

  /// Deletes a card with every entry in it.
  Future<bool> deleteSection(String id) {
    return _guard(() async {
      final entries = await _entryItems(id).get();
      // A batch holds up to 500 writes
      for (var i = 0; i < entries.docs.length; i += 400) {
        final batch = _firestore.batch();
        for (final doc in entries.docs.skip(i).take(400)) {
          batch.delete(doc.reference);
        }
        await batch.commit();
      }
      await _sectionItems.doc(id).delete();
    }, 'deleting info card');
  }

  // --- Entries ---

  /// Adds an entry, or saves changes to [existing] when given.
  Future<bool> saveEntry({
    required String sectionId,
    InfoEntryModel? existing,
    required String title,
    required String bodyJson,
    DateTime? date,
    required String postedBy,
    required String adminId,
  }) async {
    final saved = await _saveEntry(
      sectionId: sectionId,
      existing: existing,
      title: title,
      bodyJson: bodyJson,
      date: date,
      postedBy: postedBy,
      adminId: adminId,
    );

    // A new entry is pushed to everyone (not the person who wrote it); editing
    // one does not. The push never decides whether the entry was saved.
    if (saved && existing == null) {
      final sectionTitle = sectionById(sectionId)?.title ?? 'Info';
      unawaited(
        FCMService()
            .sendNotificationToAll(
              title: 'New in $sectionTitle',
              body: title,
              data: {
                'type': AppConstants.infoUpdateNotification,
                'sectionId': sectionId,
                'timestamp': DateTime.now().millisecondsSinceEpoch.toString(),
              },
              excludeUserId: adminId,
            )
            .catchError((Object e) {
              logDebug('Info update notification failed: $e');
              return 0;
            }),
      );
    }
    return saved;
  }

  Future<bool> _saveEntry({
    required String sectionId,
    InfoEntryModel? existing,
    required String title,
    required String bodyJson,
    DateTime? date,
    required String postedBy,
    required String adminId,
  }) {
    return _guard(() async {
      final id = existing?.id ?? const Uuid().v4();
      final entry = InfoEntryModel(
        id: id,
        title: title,
        bodyJson: bodyJson,
        date: date,
        postedBy: existing?.postedBy ?? postedBy,
        createdById: existing?.createdById ?? adminId,
        isActive: existing?.isActive ?? true,
        createdAt: existing?.createdAt ?? DateTime.now(),
      );
      await _entryItems(sectionId).doc(id).set({
        ...entry.toJson(),
        if (existing == null) 'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }, 'saving info entry');
  }

  /// Hides an entry from employees or shows it again.
  Future<bool> setEntryActive(String sectionId, String entryId, bool active) {
    return _guard(
      () => _entryItems(sectionId).doc(entryId).update({'isActive': active}),
      'hiding info entry',
    );
  }

  Future<bool> deleteEntry(String sectionId, String entryId) {
    return _guard(
      () => _entryItems(sectionId).doc(entryId).delete(),
      'deleting info entry',
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
