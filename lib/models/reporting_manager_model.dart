/// An admin or sub admin an admin marked as a reporting manager
/// (users/{uid} with isManager true). Only what the dashboards show.
class ReportingManagerModel {
  final String id;
  final String name;
  final String email;

  /// True for an admin, false for a sub admin.
  final bool isAdmin;

  const ReportingManagerModel({
    required this.id,
    required this.name,
    required this.email,
    this.isAdmin = false,
  });

  factory ReportingManagerModel.fromJson(Map<String, dynamic> json) {
    return ReportingManagerModel(
      id: (json['id'] ?? json['userId'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      isAdmin: json['isAdmin'] == true,
    );
  }
}
