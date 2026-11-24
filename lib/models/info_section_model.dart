import 'package:cloud_firestore/cloud_firestore.dart';

/// A card an admin added to the Info tab
/// (organization_details/info_sections/items/{id}): a title and an optional
/// line, holding entries of its own. Hidden from employees when [isActive] is
/// false; nothing is deleted by hiding.
class InfoSectionModel {
  final String id;
  final String title;
  final String? description;
  final bool isActive;
  final String? createdById;
  final DateTime createdAt;

  const InfoSectionModel({
    required this.id,
    required this.title,
    required this.createdAt,
    this.description,
    this.isActive = true,
    this.createdById,
  });

  static String? _text(dynamic value) {
    final text = value?.toString().trim();
    return text == null || text.isEmpty ? null : text;
  }

  factory InfoSectionModel.fromJson(Map<String, dynamic> json) {
    final created = json['createdAt'];
    return InfoSectionModel(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      description: _text(json['description']),
      isActive: json['isActive'] != false,
      createdById: _text(json['createdById']),
      // A just-written document has no server time yet: treat it as now
      createdAt: created is Timestamp ? created.toDate() : DateTime.now(),
    );
  }

  /// The saved fields. createdAt is added by the writer as a server time.
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'description': description,
    'isActive': isActive,
    'createdById': createdById,
  };
}

/// One piece of information inside a card
/// (organization_details/info_sections/items/{sectionId}/entries/{id}): a
/// title, formatted text and an optional date.
class InfoEntryModel {
  final String id;
  final String title;

  /// The text as a Quill Delta in JSON.
  final String bodyJson;

  /// The date the entry is about, if the author gave one.
  final DateTime? date;
  final String postedBy;
  final String? createdById;
  final bool isActive;
  final DateTime createdAt;

  const InfoEntryModel({
    required this.id,
    required this.title,
    required this.bodyJson,
    required this.postedBy,
    required this.createdAt,
    this.date,
    this.createdById,
    this.isActive = true,
  });

  /// The date shown: the one given, else when it was added.
  DateTime get shownDate => date ?? createdAt;

  factory InfoEntryModel.fromJson(Map<String, dynamic> json) {
    final created = json['createdAt'];
    final date = json['date'];
    return InfoEntryModel(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      bodyJson: json['body']?.toString() ?? '',
      date: date is Timestamp ? date.toDate() : null,
      postedBy: json['postedBy']?.toString() ?? '',
      createdById: json['createdById']?.toString(),
      isActive: json['isActive'] != false,
      createdAt: created is Timestamp ? created.toDate() : DateTime.now(),
    );
  }

  /// The saved fields. createdAt / updatedAt are added by the writer.
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'body': bodyJson,
    'date': date == null ? null : Timestamp.fromDate(date!),
    'postedBy': postedBy,
    'createdById': createdById,
    'isActive': isActive,
  };
}
