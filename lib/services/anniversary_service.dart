import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import '../app_constants.dart';
import '../constants/firestore_constants.dart';
import '../models/anniversary_model.dart';
import '../models/user_model.dart';
import '../utils/logger.dart';
import 'fcm_service.dart';

/// Work anniversaries: who completes a year (or more) with the company today,
/// and who completed one earlier.
///
/// There is no server, so the first phone that opens the app on a day does the
/// work, once for the whole company: it reads the users, writes the day's lists
/// to organization_details/anniversaries/days/{yyyy-MM-dd} and, when someone
/// has an anniversary today, pushes it to everyone. Every phone then only
/// listens to that one small document. The document is created in a
/// transaction, so even when two phones start at the same moment only one of
/// them sends the push.
class AnniversaryService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // The day this phone already checked (it never repeats the work in a day)
  static String? _checkedDay;

  // How many earlier anniversaries are kept in the day's document
  static const int _pastLimit = 50;

  static String dayKey(DateTime date) => DateFormat('yyyy-MM-dd').format(date);

  DocumentReference<Map<String, dynamic>> _dayRef(String key) => _firestore
      .collection(FirestoreCollections.organizationDetails)
      .doc(FirestoreDocs.anniversaries)
      .collection(FirestoreSubCollections.anniversaryDays)
      .doc(key);

  List<AnniversaryModel> _read(dynamic value) {
    if (value is! List) return const [];
    return value
        .whereType<Map>()
        .map((p) => AnniversaryModel.fromJson(Map<String, dynamic>.from(p)))
        .toList();
  }

  /// Live lists for today (empty until the day's document exists).
  Stream<AnniversaryDay> todaysStream() {
    return _dayRef(dayKey(DateTime.now())).snapshots().map((doc) {
      final data = doc.data();
      return AnniversaryDay(
        today: _read(data?['people']),
        past: _read(data?['past']),
      );
    });
  }

  /// Makes sure today's document exists, creating it and sending the push when
  /// this phone is the first. Safe to call often: it does nothing after the
  /// first check of the day.
  Future<void> ensureToday() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final key = dayKey(today);
    if (_checkedDay == key) return;

    try {
      final ref = _dayRef(key);
      if ((await ref.get()).exists) {
        _checkedDay = key;
        return;
      }

      // Everyone with a joining date who has completed at least a year: those
      // whose anniversary is today, and the others by how recently it was
      final users = await _firestore
          .collection(FirestoreCollections.users)
          .get();
      final people = <AnniversaryModel>[];
      final past = <AnniversaryModel>[];
      for (final doc in users.docs) {
        final user = UserModel.fromJson(doc.data());
        final joined = user.joiningDate;
        if (joined == null) continue;
        final latest = AnniversaryModel.latest(
          userId: doc.id,
          name: user.name,
          joining: joined,
          today: today,
        );
        if (latest == null) continue;
        (latest.date == today ? people : past).add(latest);
      }
      people.sort((a, b) => a.name.compareTo(b.name));
      past.sort((a, b) => b.date!.compareTo(a.date!));

      // Created only when nobody else has: that phone also sends the push
      final won = await _firestore.runTransaction<bool>((tx) async {
        if ((await tx.get(ref)).exists) return false;
        tx.set(ref, {
          'day': key,
          'people': people.map((p) => p.toJson()).toList(),
          'past': past.take(_pastLimit).map((p) => p.toJson()).toList(),
          'createdAt': Timestamp.now(),
        });
        return true;
      });
      _checkedDay = key;

      if (won && people.isNotEmpty) {
        await FCMService().sendNotificationToAll(
          title: 'Work Anniversary',
          body: _pushBody(people),
          data: {'type': AppConstants.anniversaryNotification},
        );
      }
    } catch (e) {
      // Another phone may have created it first (a denied write), or there is no
      // network: try again the next time the app opens
      logDebug('Anniversary check did not finish: $e');
    }
  }

  String _pushBody(List<AnniversaryModel> people) {
    if (people.length == 1) {
      final p = people.first;
      return '${p.name} completes ${p.yearsText} with us today. '
          'Congratulate them!';
    }
    final names = people.map((p) => '${p.name} (${p.yearsText})').toList();
    return '${names.sublist(0, names.length - 1).join(', ')} and '
        '${names.last} complete their work anniversaries today. '
        'Congratulate them!';
  }
}
