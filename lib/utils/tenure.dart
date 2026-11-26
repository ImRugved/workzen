/// How long someone has been with the company, from the joining date to today.
class Tenure {
  Tenure._();

  /// "2 years 3 months 5 days", counting whole calendar years, months and days
  /// from [joining] up to [today] (now when not given). "Joining today" on the
  /// day itself, and "Not joined yet" for a future date.
  static String since(DateTime joining, {DateTime? today}) {
    final now = today ?? DateTime.now();
    final start = DateTime(joining.year, joining.month, joining.day);
    final end = DateTime(now.year, now.month, now.day);
    if (start.isAfter(end)) return 'Not joined yet';

    var years = end.year - start.year;
    var months = end.month - start.month;
    var days = end.day - start.day;
    if (days < 0) {
      // Borrow the days of the month before [end]
      months -= 1;
      days += DateTime(end.year, end.month, 0).day;
    }
    if (months < 0) {
      years -= 1;
      months += 12;
    }

    final parts = [
      if (years > 0) '$years ${years == 1 ? 'year' : 'years'}',
      if (months > 0) '$months ${months == 1 ? 'month' : 'months'}',
      if (days > 0) '$days ${days == 1 ? 'day' : 'days'}',
    ];
    return parts.isEmpty ? 'Joining today' : parts.join(' ');
  }
}
