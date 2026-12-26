typedef AdmissionApprover = ({int id, String name, String role});

class AdmissionApproverOptions {
  AdmissionApproverOptions.fromJson(Map<String, dynamic> json)
    : approvers = (json['approvers'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (row) => (
              id: (row['id'] as num).toInt(),
              name: row['name']?.toString() ?? '',
              role: row['role']?.toString() ?? '',
            ),
          )
          .toList(),
      selectedIds = (json['selectedIds'] as List? ?? const [])
          .whereType<num>()
          .map((id) => id.toInt())
          .toSet(),
      reviewVersion = json['reviewVersion'] as String?;

  final List<AdmissionApprover> approvers;
  final Set<int> selectedIds;
  final String? reviewVersion;
}
