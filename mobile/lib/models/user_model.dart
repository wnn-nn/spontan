class UserModel {
  final int idUser;
  final String nama;
  final String email;
  final String? nim;
  final String? programStudi;
  final String? fotoProfil;

  const UserModel({
    required this.idUser,
    required this.nama,
    required this.email,
    this.nim,
    this.programStudi,
    this.fotoProfil,
  });

  static String? _cleanOptional(dynamic raw) {
    if (raw == null) return null;
    final trimmed = raw.toString().trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  factory UserModel.fromJson(Map<String, dynamic> json) {
    return UserModel(
      idUser: json['id_user'] is int
          ? json['id_user'] as int
          : int.tryParse(json['id_user']?.toString() ?? '') ?? 0,
      nama: (json['nama'] ?? '').toString().trim(),
      email: (json['email'] ?? '').toString().trim(),
      nim: _cleanOptional(json['nim']),
      programStudi: _cleanOptional(json['program_studi'] ?? json['programStudi']),
      fotoProfil: _cleanOptional(json['foto_profil'] ?? json['fotoProfil']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id_user': idUser,
      'nama': nama,
      'email': email,
      'nim': nim,
      'program_studi': programStudi,
      'foto_profil': fotoProfil,
    };
  }
}
