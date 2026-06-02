import 'package:equatable/equatable.dart';

class UserPersona extends Equatable {
  final String id;
  final String name;
  final String description;
  final String? avatarPath;
  final bool isBuiltIn;

  const UserPersona({
    required this.id,
    required this.name,
    this.description = '',
    this.avatarPath,
    this.isBuiltIn = false,
  });

  UserPersona copyWith({
    String? id,
    String? name,
    String? description,
    String? avatarPath,
    bool? isBuiltIn,
    bool clearAvatarPath = false,
  }) {
    return UserPersona(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      avatarPath: clearAvatarPath ? null : avatarPath ?? this.avatarPath,
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'avatar_path': avatarPath,
      'is_built_in': isBuiltIn,
    };
  }

  static UserPersona fromJson(Map<String, dynamic> json) {
    return UserPersona(
      id: json['id'] as String? ?? defaultPersonaId,
      name: json['name'] as String? ?? 'User',
      description: json['description'] as String? ?? '',
      avatarPath: json['avatar_path'] as String?,
      isBuiltIn: json['is_built_in'] as bool? ?? false,
    );
  }

  static const String defaultPersonaId = 'default_user';

  @override
  List<Object?> get props => [id, name, description, avatarPath, isBuiltIn];
}
