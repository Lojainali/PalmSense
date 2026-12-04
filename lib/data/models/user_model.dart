class UserModel {
  final String fullName;
  final String email;
  final String farmName;
  final String location;
  final int totalScans;
  final int diseasesFound;
  final int farmBlocks;

  /// Saved palm count from the server; null when it has not been loaded.
  final int? totalPalmCount;

  /// Local file path to the user's custom profile picture (null = show initials)
  final String? avatarPath;

  const UserModel({
    required this.fullName,
    required this.email,
    required this.farmName,
    this.location = 'Riyadh',
    required this.totalScans,
    required this.diseasesFound,
    required this.farmBlocks,
    this.totalPalmCount,
    this.avatarPath,
  });

  UserModel copyWith({
    String? fullName,
    String? email,
    String? farmName,
    String? location,
    int? totalScans,
    int? diseasesFound,
    int? farmBlocks,
    int? totalPalmCount,
    String? avatarPath,
    bool clearAvatar = false,
  }) {
    return UserModel(
      fullName: fullName ?? this.fullName,
      email: email ?? this.email,
      farmName: farmName ?? this.farmName,
      location: location ?? this.location,
      totalScans: totalScans ?? this.totalScans,
      diseasesFound: diseasesFound ?? this.diseasesFound,
      farmBlocks: farmBlocks ?? this.farmBlocks,
      totalPalmCount: totalPalmCount ?? this.totalPalmCount,
      avatarPath: clearAvatar ? null : (avatarPath ?? this.avatarPath),
    );
  }

  /// The most blocks the scan sheet offers, so a mistyped block count in Farm
  /// Details cannot build a huge list.
  static const maxBlockChoices = 100;

  /// The names a scan can be saved under, one per farm block: Block A,
  /// Block B, ... Block Z, Block AA, and so on.
  List<String> get blockLabels => [
        for (var i = 0; i < farmBlocks.clamp(1, maxBlockChoices); i++)
          'Block ${_blockLetters(i)}',
      ];

  static String _blockLetters(int index) {
    var letters = '';
    for (var n = index + 1; n > 0; n = (n - 1) ~/ 26) {
      letters = String.fromCharCode(0x41 + (n - 1) % 26) + letters;
    }
    return letters;
  }

  String get initials {
    final parts = fullName.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
        .toUpperCase();
  }
}
