enum Role {
  buyer('BUYER'),
  seller('SELLER'),
  admin('ADMIN');

  const Role(this.wire);
  final String wire;

  static Role fromWire(String value) =>
      Role.values.firstWhere((r) => r.wire == value, orElse: () => Role.buyer);
}

class User {
  const User({
    required this.id,
    required this.username,
    required this.role,
    this.phone,
  });

  final int id;
  final String username;
  final Role role;
  final String? phone;

  factory User.fromJson(Map<String, dynamic> json) => User(
    id: json['id'] as int,
    username: json['username'] as String,
    role: Role.fromWire(json['role'] as String),
    phone: json['phone'] as String?,
  );
}

class AuthResult {
  const AuthResult({
    required this.accessToken,
    required this.expiresIn,
    required this.user,
  });

  final String accessToken;

  /// Token lifetime in seconds.
  final int expiresIn;
  final User user;

  factory AuthResult.fromJson(Map<String, dynamic> json) => AuthResult(
    accessToken: json['accessToken'] as String,
    expiresIn: json['expiresIn'] as int,
    user: User.fromJson(json['user'] as Map<String, dynamic>),
  );
}
