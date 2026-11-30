enum AppRole { customer, technician, admin }

class Profile {
  final String id, name, mobile;
  final AppRole role;
  final bool suspended;
  Profile(Map<String, dynamic> row)
    : id = row['id'] as String,
      name = row['full_name'] as String,
      mobile = row['mobile'] as String,
      role = AppRole.values.byName(row['role'] as String),
      suspended = row['suspended'] as bool;
}
