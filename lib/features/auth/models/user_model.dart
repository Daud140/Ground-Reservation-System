enum UserRole {
  customer,
  owner;

  String get displayName =>
      this == UserRole.customer ? 'Customer' : 'Ground Owner';
}

/// Represents an authenticated user (Customer or Owner) in GroundZero
class UserModel {
  final String id;
  final String name;
  final String email;
  final String phone;
  final UserRole role;
  final String? avatarUrl;
  final bool needsInitialRole;

  const UserModel({
    required this.id,
    required this.name,
    required this.email,
    required this.phone,
    required this.role,
    this.avatarUrl,
    this.needsInitialRole = false,
  });

  static const demoCustomerId = '11111111-1111-1111-1111-111111111111';
  static const demoOwnerId = '22222222-2222-2222-2222-222222222222';

  bool get isDemo => switch (role) {
    UserRole.customer => id == demoCustomerId || id == 'customer_sport_demo',
    UserRole.owner => id == demoOwnerId || id == 'owner_sport_demo',
  };

  bool get isCustomer => role == UserRole.customer;
  bool get isOwner => role == UserRole.owner;

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'email': email,
      'phone': phone,
      'role': role.name,
      'avatarUrl': avatarUrl,
      'needsInitialRole': needsInitialRole,
    };
  }

  factory UserModel.fromJson(Map<String, dynamic> json) {
    return UserModel(
      id: json['id'] as String,
      name: json['name'] as String,
      email: json['email'] as String,
      phone: json['phone'] as String? ?? '+92 300 1234567',
      role: UserRole.values.firstWhere(
        (r) => r.name == json['role'],
        orElse: () => UserRole.customer,
      ),
      avatarUrl: json['avatarUrl'] as String?,
      needsInitialRole: json['needsInitialRole'] == true,
    );
  }

  UserModel copyWith({
    String? id,
    String? name,
    String? email,
    String? phone,
    UserRole? role,
    String? avatarUrl,
  }) {
    return UserModel(
      id: id ?? this.id,
      name: name ?? this.name,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      role: role ?? this.role,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      needsInitialRole: needsInitialRole,
    );
  }
}
