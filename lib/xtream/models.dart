// Xtream servers disagree about types: numbers arrive as text, lists arrive as
// objects, and fields go missing. These helpers accept all of that.
String? readText(Object? v) {
  if (v is List) v = v.isEmpty ? null : v.first;
  if (v == null || v is Map) return null;
  final text = '$v'.trim();
  return text.isEmpty || text == 'null' || text == 'N/A' ? null : text;
}

int? readInt(Object? v) =>
    v is int ? v : double.tryParse(readText(v) ?? '')?.toIntSafe();

double? readRating(Object? v) {
  final n = double.tryParse(readText(v) ?? '');
  return n == null || !n.isFinite || n <= 0 || n > 10 ? null : n;
}

/// Only web addresses are allowed for pictures.
String? readImageUrl(Object? v) {
  final uri = Uri.tryParse(readText(v) ?? '');
  final ok = uri != null &&
      (uri.isScheme('http') || uri.isScheme('https')) &&
      uri.host.isNotEmpty;
  return ok ? uri.toString() : null;
}

extension on double {
  int? toIntSafe() => isFinite ? toInt() : null;
}

class Account {
  const Account({required this.status, this.expires, this.active, this.limit});

  factory Account.fromJson(Map<String, Object?> user) {
    final seconds = readInt(user['exp_date']);
    return Account(
      status: readText(user['status']) ?? 'Unknown',
      expires: seconds == null || seconds <= 0 || seconds > 32503680000
          ? null
          : DateTime.fromMillisecondsSinceEpoch(seconds * 1000),
      active: readInt(user['active_cons']),
      limit: readInt(user['max_connections']),
    );
  }

  final String status;
  final DateTime? expires;
  final int? active;
  final int? limit;

  bool get atLimit =>
      active != null && limit != null && limit! > 0 && active! >= limit!;
}

class Category {
  const Category(this.id, this.name);
  final String id;
  final String name;

  static Category? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = readText(json['category_id']);
    return id == null
        ? null
        : Category(id, readText(json['category_name']) ?? 'Unnamed folder');
  }
}

class Movie {
  Movie({
    required this.id,
    required this.name,
    required this.extension,
    this.poster,
    this.rating,
    this.added = 0,
    this.number,
  });

  final int id;
  final String name;
  final String extension;
  final String? poster;
  final double? rating;
  final int added;

  /// Place in the provider's original list. Movies saved before 0.1.1 have none.
  final int? number;
  String get title => number == null ? name : '$number. $name';
  late final String searchName = name.toLowerCase();

  static final _extension = RegExp(r'^[A-Za-z0-9]{1,8}$');

  static Movie? tryParse(Object? json, {int? position}) {
    if (json is! Map) return null;
    final id = readInt(json['stream_id']);
    if (id == null) return null;
    final ext = readText(json['container_extension']) ?? '';
    return Movie(
      id: id,
      name: readText(json['name']) ?? 'Untitled',
      extension: _extension.hasMatch(ext) ? ext : 'mp4',
      poster: readImageUrl(json['stream_icon']),
      rating: readRating(json['rating']),
      added: readInt(json['added']) ?? 0,
      number: readInt(json['num']) ?? position,
    );
  }

  Map<String, Object?> toJson() => {
    'stream_id': id,
    'name': name,
    'container_extension': extension,
    'stream_icon': poster,
    'rating': rating,
    'added': added,
    'num': number,
  };
}

class MovieInfo {
  const MovieInfo({this.backdrop, this.poster, this.plot, this.cast,
    this.director, this.genre, this.released, this.runtime, this.rating});

  factory MovieInfo.fromJson(Object? json) {
    final raw = json is Map ? json['info'] : null;
    final info = raw is Map ? raw : const <String, Object?>{};
    final seconds = readInt(info['duration_secs']);
    return MovieInfo(
      backdrop: readImageUrl(info['backdrop_path']),
      poster: readImageUrl(info['cover_big']) ?? readImageUrl(info['movie_image']),
      plot: readText(info['plot']) ?? readText(info['description']),
      cast: readText(info['cast']) ?? readText(info['actors']),
      director: readText(info['director']),
      genre: readText(info['genre']),
      released: readText(info['releasedate']) ?? readText(info['release_date']),
      runtime: seconds == null || seconds <= 0 ? null : Duration(seconds: seconds),
      rating: readRating(info['rating']),
    );
  }

  final String? backdrop, poster, plot, cast, director, genre, released;
  final Duration? runtime;
  final double? rating;

  bool get isThin => plot == null && cast == null && genre == null;
}
