enum AuthStatus {
  unauthenticated,
  otpSent,
  authenticated,
}

class AuthUser {
  final String id;
  final String identifier; // email, username, or phone
  final bool isPhone;
  final String? fullName;
  final String? username;
  final String? email;
  final bool isEmailVerified;

  const AuthUser({
    required this.id,
    required this.identifier,
    this.isPhone = true,
    this.fullName,
    this.username,
    this.email,
    this.isEmailVerified = true,
  });

  factory AuthUser.fromApiJson(Map<String, dynamic> json) {
    final email = json['email']?.toString();
    final username = json['username']?.toString();
    return AuthUser(
      id: json['id']?.toString() ?? '',
      identifier: email ?? username ?? '',
      isPhone: false,
      fullName: json['fullName']?.toString(),
      username: username,
      email: email,
      isEmailVerified: json['isEmailVerified'] == true,
    );
  }
}
