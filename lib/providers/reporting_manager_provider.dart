import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../constants/firestore_constants.dart';
import '../models/reporting_manager_model.dart';
import '../utils/logger.dart';

/// The reporting manager(s) every dashboard shows: the admins and sub admins
/// whose user document has isManager true. One live query, started at login
/// and stopped at logout, so a change by an admin reaches every phone by
/// itself. Also what an admin uses to choose who the manager is.
class ReportingManagerProvider with ChangeNotifier {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // A handful at most: the dashboards show names, nothing more
  static const int _limit = 5;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _sub;
  List<ReportingManagerModel> _managers = [];
  bool _isStarted = false;

  List<ReportingManagerModel> get managers => _managers;

  void start() {
    if (_isStarted) return;
    _isStarted = true;
    _sub = _firestore
        .collection(FirestoreCollections.users)
        .where('isManager', isEqualTo: true)
        .limit(_limit)
        .snapshots()
        .listen(
          (snapshot) {
            // Only an admin or a sub admin can be a reporting manager: a
            // person who was moved back to employee no longer shows
            _managers = [
              for (final doc in snapshot.docs)
                if (doc.data()['isAdmin'] == true ||
                    doc.data()['isSubAdmin'] == true)
                  ReportingManagerModel.fromJson({...doc.data(), 'id': doc.id}),
            ]..sort((a, b) => a.name.compareTo(b.name));
            notifyListeners();
          },
          onError: (Object e) {
            logDebug('Reporting manager listener stopped: $e');
          },
        );
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
    _isStarted = false;
    if (_managers.isNotEmpty) {
      _managers = [];
      notifyListeners();
    }
  }

  /// Every admin and sub admin, with whether they are a manager now. For the
  /// admin's picker. Empty when it could not be read.
  Future<List<({ReportingManagerModel person, bool isManager})>>
  loadCandidates() async {
    try {
      final users = _firestore.collection(FirestoreCollections.users);
      final results = await Future.wait([
        users.where('isAdmin', isEqualTo: true).get(),
        users.where('isSubAdmin', isEqualTo: true).get(),
      ]);
      final byId = <String, ({ReportingManagerModel person, bool isManager})>{};
      for (final snapshot in results) {
        for (final doc in snapshot.docs) {
          final data = {...doc.data(), 'id': doc.id};
          byId[doc.id] = (
            person: ReportingManagerModel.fromJson(data),
            isManager: data['isManager'] == true,
          );
        }
      }
      return byId.values.toList()
        ..sort((a, b) => a.person.name.compareTo(b.person.name));
    } catch (e) {
      logDebug('Could not load the managers to pick from: $e');
      return [];
    }
  }

  /// Makes [userId] (an admin or sub admin) the reporting manager and takes it
  /// off everyone else, in one write, so the new name shows and the old one no
  /// longer does. A null [userId] leaves no reporting manager. Only an admin
  /// can do this (see firestore.rules). False when it failed.
  Future<bool> changeManager(String? userId) async {
    try {
      final users = _firestore.collection(FirestoreCollections.users);
      final current = await users.where('isManager', isEqualTo: true).get();

      final batch = _firestore.batch();
      for (final doc in current.docs) {
        if (doc.id != userId) batch.update(doc.reference, {'isManager': false});
      }
      if (userId != null) {
        batch.update(users.doc(userId), {'isManager': true});
      }
      await batch.commit();
      return true;
    } catch (e) {
      logDebug('Could not change the reporting manager: $e');
      return false;
    }
  }

  /// Takes the reporting manager role off [userId] only.
  Future<bool> removeManager(String userId) async {
    try {
      await _firestore
          .collection(FirestoreCollections.users)
          .doc(userId)
          .update({'isManager': false});
      return true;
    } catch (e) {
      logDebug('Could not remove the reporting manager: $e');
      return false;
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
