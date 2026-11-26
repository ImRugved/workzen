import 'package:cloud_firestore/cloud_firestore.dart';

/// One person's work anniversary: how many whole years since their joining
/// date, and on which day they completed them. The day's lists are kept in
/// organization_details/anniversaries/days/{yyyy-MM-dd}.
class AnniversaryModel {
  final String userId;
  final String name;

  /// Whole years completed (1 or more).
  final int years;

  /// The day those years were completed (today for a current anniversary).
  final DateTime? date;

  const AnniversaryModel({
    required this.userId,
    required this.name,
    required this.years,
    this.date,
  });

  /// "1 year", "3 years".
  String get yearsText => '$years ${years == 1 ? 'year' : 'years'}';

  /// The day in [year] that is the anniversary of [joining]. Someone who joined
  /// on 29 Feb has it on 28 Feb in a year without 29 Feb.
  static DateTime occurrenceIn(int year, DateTime joining) {
    final isLeapYear = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0;
    final day = (joining.month == 2 && joining.day == 29 && !isLeapYear)
        ? 28
        : joining.day;
    return DateTime(year, joining.month, day);
  }

  /// The latest anniversary of [joining] on or before [today], with the years
  /// it completes, or null while the person has not yet completed a year.
  static AnniversaryModel? latest({
    required String userId,
    required String name,
    required DateTime joining,
    required DateTime today,
  }) {
    final day = DateTime(today.year, today.month, today.day);
    var date = occurrenceIn(day.year, joining);
    if (date.isAfter(day)) date = occurrenceIn(day.year - 1, joining);
    final years = date.year - joining.year;
    if (years < 1) return null;
    return AnniversaryModel(
      userId: userId,
      name: name,
      years: years,
      date: date,
    );
  }

  factory AnniversaryModel.fromJson(Map<String, dynamic> json) {
    final date = json['date'];
    return AnniversaryModel(
      userId: json['userId']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      years: (json['years'] as num?)?.toInt() ?? 1,
      date: date is Timestamp ? date.toDate() : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'userId': userId,
    'name': name,
    'years': years,
    if (date != null) 'date': Timestamp.fromDate(date!),
  };
}

/// What one day's anniversary document holds: who completes a year today, and
/// everyone who completed one earlier (latest first).
class AnniversaryDay {
  final List<AnniversaryModel> today;
  final List<AnniversaryModel> past;

  const AnniversaryDay({this.today = const [], this.past = const []});
}
