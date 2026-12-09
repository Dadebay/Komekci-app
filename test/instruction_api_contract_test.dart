import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:komekci/core/network/api_client.dart';
import 'package:komekci/features/instructions/data/instruction_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('public guides send app locale, page, and open ordered photo steps', () async {
    final paths = <String>[];
    final api = ApiClient(
      baseUrl: 'https://example.test/api',
      client: MockClient((request) async {
        paths.add(request.url.toString());
        expect(request.headers.containsKey('Authorization'), false);
        if (request.url.path.endsWith('/photos') ||
            request.url.path.endsWith('/videos')) {
          expect(request.url.queryParameters, {
            'locale': 'tk',
            'page': '1',
            'per_page': '15',
          });
          if (request.url.path.endsWith('/photos')) {
            return http.Response(
              '{"success":true,"data":[{"id":1,"title":"Rehber","description":"Guide","locale":"tk"}],"meta":{"current_page":1,"last_page":2,"per_page":15,"total":16}}',
              200,
            );
          }
          return http.Response(
            '{"success":true,"data":[{"id":5,"title":"Video","video_url":"https://example.test/storage/video.mp4","duration":120}],"meta":{"current_page":1,"last_page":1,"per_page":15,"total":1}}',
            200,
          );
        }
        expect(request.url.path, '/api/v1/instructions/photos/1');
        return http.Response(
          '{"success":true,"data":{"id":1,"title":"Rehber","steps":[{"id":3,"step_number":2,"title":"Second","image_url":"/storage/2.jpg"},{"id":2,"step_number":1,"title":"First","image_url":"/storage/1.jpg"}]}}',
          200,
        );
      }),
    );
    final repository = InstructionRepository(api);
    final photos = await repository.photos('tk', 1);
    expect(photos.hasMore, true);
    expect(photos.items.single.steps, isEmpty);
    final videos = await repository.videos('tk', 1);
    expect(videos.items.single.duration, 120);
    expect(videos.hasMore, false);
    final detail = await repository.photo(1);
    expect(detail.steps.map((step) => step.number), [1, 2]);
    expect(
      repository.media(detail.steps.first.imageUrl).toString(),
      'https://example.test/storage/1.jpg',
    );
    expect(paths, hasLength(3));
  });
}
