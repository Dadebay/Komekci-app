import '../../../core/network/api_client.dart';

Map<String, dynamic> _object(Object? raw) =>
    raw is Map<String, dynamic> ? raw : <String, dynamic>{};

int _number(Object? raw) => switch (raw) {
  int value => value,
  num value => value.toInt(),
  String value => int.tryParse(value) ?? 0,
  _ => 0,
};

class InstructionStep {
  const InstructionStep({
    required this.id,
    required this.number,
    required this.title,
    required this.description,
    this.imageUrl,
  });
  factory InstructionStep.fromJson(Map<String, dynamic> json) =>
      InstructionStep(
        id: _number(json['id']),
        number: _number(json['step_number']),
        title: '${json['title'] ?? ''}',
        description: '${json['description'] ?? ''}',
        imageUrl: json['image_url'] as String?,
      );

  final int id;
  final int number;
  final String title;
  final String description;
  final String? imageUrl;
}

class PhotoInstruction {
  const PhotoInstruction({
    required this.id,
    required this.title,
    required this.description,
    required this.locale,
    this.steps = const [],
  });
  factory PhotoInstruction.fromJson(Map<String, dynamic> json) =>
      PhotoInstruction(
        id: _number(json['id']),
        title: '${json['title'] ?? ''}',
        description: '${json['description'] ?? ''}',
        locale: '${json['locale'] ?? ''}',
        steps: [
          for (final step
              in json['steps'] is List ? json['steps'] as List : const [])
            InstructionStep.fromJson(_object(step)),
        ]..sort((a, b) => a.number.compareTo(b.number)),
      );

  final int id;
  final String title;
  final String description;
  final String locale;
  final List<InstructionStep> steps;
}

class VideoInstruction {
  const VideoInstruction({
    required this.id,
    required this.title,
    required this.description,
    required this.locale,
    this.thumbnailUrl,
    this.videoUrl,
    this.duration,
  });
  factory VideoInstruction.fromJson(Map<String, dynamic> json) =>
      VideoInstruction(
        id: _number(json['id']),
        title: '${json['title'] ?? ''}',
        description: '${json['description'] ?? ''}',
        locale: '${json['locale'] ?? ''}',
        thumbnailUrl: json['thumbnail_url'] as String?,
        videoUrl: json['video_url'] as String?,
        duration: json['duration'] == null ? null : _number(json['duration']),
      );

  final int id;
  final String title;
  final String description;
  final String locale;
  final String? thumbnailUrl;
  final String? videoUrl;
  final int? duration;
}

class InstructionPageData<T> {
  const InstructionPageData(this.items, this.page, this.lastPage);
  final List<T> items;
  final int page;
  final int lastPage;
  bool get hasMore => page < lastPage;
}

class InstructionRepository {
  const InstructionRepository(this.api);
  final ApiClient api;

  Future<InstructionPageData<PhotoInstruction>> photos(
    String locale,
    int page,
  ) async {
    final response = _object(
      await api.get(
        '/v1/instructions/photos',
        query: {'locale': locale, 'page': page, 'per_page': 15},
        auth: false,
        offlineFallback: false,
      ),
    );
    final meta = _object(response['meta']);
    return InstructionPageData(
      [
        for (final item
            in response['data'] is List ? response['data'] as List : const [])
          PhotoInstruction.fromJson(_object(item)),
      ],
      _number(meta['current_page']) == 0 ? page : _number(meta['current_page']),
      _number(meta['last_page']),
    );
  }

  Future<PhotoInstruction> photo(int id) async => PhotoInstruction.fromJson(
    _object(
      _object(
        await api.get(
          '/v1/instructions/photos/$id',
          auth: false,
          offlineFallback: false,
        ),
      )['data'],
    ),
  );

  Future<InstructionPageData<VideoInstruction>> videos(
    String locale,
    int page,
  ) async {
    final response = _object(
      await api.get(
        '/v1/instructions/videos',
        query: {'locale': locale, 'page': page, 'per_page': 15},
        auth: false,
        offlineFallback: false,
      ),
    );
    final meta = _object(response['meta']);
    return InstructionPageData(
      [
        for (final item
            in response['data'] is List ? response['data'] as List : const [])
          VideoInstruction.fromJson(_object(item)),
      ],
      _number(meta['current_page']) == 0 ? page : _number(meta['current_page']),
      _number(meta['last_page']),
    );
  }

  Future<VideoInstruction> video(int id) async => VideoInstruction.fromJson(
    _object(
      _object(
        await api.get(
          '/v1/instructions/videos/$id',
          auth: false,
          offlineFallback: false,
        ),
      )['data'],
    ),
  );

  Uri media(String? url) => api.mediaUri(url ?? '');
}
