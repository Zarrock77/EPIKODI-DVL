import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/subtitle_style.dart';

/// Answers every request with [answer] instead of reaching the network.
class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.answer);

  final ResponseBody Function(RequestOptions options) answer;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    await requestStream?.drain<void>(); // closes the file of an upload
    return answer(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody reply(Object? body, int status) => ResponseBody.fromString(
  body is String ? body : jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

/// The progress of a media the active profile never played (`progress` of a movie or an episode).
const unwatched = {
  'watched': false,
  'resume_position_ms': null,
  'duration_ms': null,
};

void main() {
  test('every call carries the local token, and the pairing code is read from the answer', () async {
    final seen = <String, String?>{};
    final client = HttpDaemonClient(
      'http://d',
      token: 'abc',
      adapter: FakeAdapter((request) {
        seen['${request.method} ${request.path}'] =
            request.headers['Authorization'];
        if (request.path == '/pairing') {
          return reply({
            'code': '123456',
            'expires_in': 120,
            'pairing_uri':
                'mediad://pair?v=1&host=192.168.1.10&port=8000&code=123456',
          }, 200);
        }
        if (request.path == '/sources' && request.method == 'POST') {
          return reply({
            'id': '1',
            'kind': 'webdav',
            'url': 'http://nas',
            'name': 'nas',
            'content': 'mixed',
            'last_scan_at': null,
          }, 201);
        }
        return reply('[]', 200);
      }),
    );

    await client.sources();
    await client.addSource('http://nas', name: 'nas');
    final code = await client.createPairingCode();

    expect(seen.values, everyElement('Bearer abc'));
    expect(
      seen.keys,
      containsAll(['GET /sources', 'POST /sources', 'POST /pairing']),
    );
    expect(code.code, '123456');
    expect(code.expiresIn, const Duration(seconds: 120));
    expect(
      code.pairingUri,
      'mediad://pair?v=1&host=192.168.1.10&port=8000&code=123456',
    );

    client.token = 'new'; // the daemon was started again
    await client.sources();

    expect(seen['GET /sources'], 'Bearer new');
    expect(client.authHeaders, {'Authorization': 'Bearer new'});
  });

  test('the stream URL targets the daemon route with the path encoded, and the headers carry the token', () {
    final client = HttpDaemonClient('http://d:8000', token: 'abc');

    final uri = Uri.parse(client.streamUrl('s1', '/Films/Big Buck Bunny.mkv'));

    expect(uri.path, '/sources/s1/stream');
    expect(uri.queryParameters['path'], '/Films/Big Buck Bunny.mkv');
    expect(uri.host, 'd');
    expect(client.authHeaders, {'Authorization': 'Bearer abc'});
    expect(HttpDaemonClient('http://d').authHeaders, isEmpty);
  });

  test('the movies and the series are read one page at a time, with the stream URL made absolute', () async {
    final asked = <String>[];
    final client = HttpDaemonClient(
      'http://d:8000',
      token: 'abc',
      adapter: FakeAdapter((request) {
        asked.add('${request.path}?${request.uri.query}');
        return switch (request.path) {
          '/movies' => reply({
            'items': [
              {
                'id': 4,
                'title': 'Spring',
                'year': null,
                'media_id': 12,
                'stream_url': '/sources/1/stream?path=/Films/Spring.mp4',
                'added_at': '2026-11-20T10:00:00Z',
                'progress': unwatched,
                'poster': '/images/3?size=thumb',
              },
            ],
            'total': 120,
            'limit': 50,
            'offset': 50,
            'attribution': 'The TMDB notice.',
          }, 200),
          _ => reply({
            'items': [
              {
                'id': 7,
                'title': 'Demo Show',
                'year': 2019,
                'season_count': 2,
                'episode_count': 9,
                'added_at': '2026-11-21T08:30:00Z',
              },
            ],
            'total': 1,
            'limit': 50,
            'offset': 0,
          }, 200),
        };
      }),
    );

    final movies = await client.movies(offset: 50, limit: 50);
    final movie = movies.items.single;
    expect(movies.total, 120);
    expect(
      (movie.id, movie.title, movie.year, movie.mediaId),
      (4, 'Spring', null, 12),
    );
    expect(
      movie.streamUrl,
      'http://d:8000/sources/1/stream?path=/Films/Spring.mp4',
    );

    expect(movie.poster, 'http://d:8000/images/3?size=thumb');
    expect(movies.attribution, 'The TMDB notice.');

    final allSeries = await client.series(offset: 0, limit: 50);
    final series = allSeries.items.single;
    expect((series.poster, allSeries.attribution), (null, null));
    expect(
      (series.id, series.title, series.year, series.mediaId),
      (7, 'Demo Show', 2019, null),
    );
    expect(asked, [
      '/movies?limit=50&offset=50&sort=title&order=asc',
      '/series?limit=50&offset=0&sort=title&order=asc',
    ]);
  });

  test('a movie comes with its TMDB data, its runtime, its progress and absolute image URLs', () async {
    final client = HttpDaemonClient(
      'http://d:8000',
      adapter: FakeAdapter(
        (request) => reply({
          'id': 4,
          'title': 'Spring',
          'year': 2019,
          'media_id': 12,
          'stream_url': '/sources/1/stream?path=/Films/Spring.mp4',
          'added_at': '2026-11-20T10:00:00Z',
          'progress': {
            'watched': false,
            'resume_position_ms': 120000,
            'duration_ms': 660000,
          },
          'poster': '/images/3?size=thumb',
          'overview': 'A shepherd girl.',
          'age_rating': 12,
          'rating': 7,
          'genres': ['Animation', 'Fantasy'],
          'cast': [
            {'name': 'Ada Lune', 'character': 'Spring'},
            {'name': 'Noé Brun', 'character': null},
          ],
          'match': 'auto',
          'attribution': 'TMDB notice',
          'poster_large': '/images/3?size=large',
          'backdrop': null,
          'runtime_ms': 464000,
        }, 200),
      ),
    );

    final movie = await client.movieDetail(4);

    expect((movie.id, movie.title, movie.year), (4, 'Spring', 2019));
    expect(
      movie.streamUrl,
      'http://d:8000/sources/1/stream?path=/Films/Spring.mp4',
    );
    expect(
      (movie.overview, movie.ageRating, movie.rating),
      ('A shepherd girl.', 12, 7.0),
    );
    expect(movie.genres, ['Animation', 'Fantasy']);
    expect(
      [for (final c in movie.cast) (c.name, c.character)],
      [('Ada Lune', 'Spring'), ('Noé Brun', null)],
    );
    expect(movie.poster, 'http://d:8000/images/3?size=large');
    expect(movie.backdrop, isNull);
    expect(movie.attribution, 'TMDB notice');
    expect(movie.runtime, const Duration(seconds: 464));
    expect(movie.progress.resumeAt, const Duration(minutes: 2));
    expect(movie.progress.timeLeft, const Duration(minutes: 9));
    expect((movie.progress.inProgress, movie.progress.watched), (true, false));
  });

  test(
    'the progress of a movie or an episode: never played, in progress, watched',
    () {
      final never = WatchProgress.none;
      expect(
        (never.inProgress, never.watched, never.part, never.timeLeft),
        (false, false, null, null),
      );
      const started = WatchProgress(
        resumeAt: Duration(minutes: 1),
        duration: Duration(minutes: 4),
      );
      expect(
        (started.inProgress, started.part, started.timeLeft),
        (true, 0.25, const Duration(minutes: 3)),
      );
      // A resume point without a duration: in progress, without a bar or a time left.
      const unknown = WatchProgress(resumeAt: Duration(minutes: 1));
      expect(
        (unknown.inProgress, unknown.part, unknown.timeLeft),
        (true, null, null),
      );
      // Watched, then started again: in progress wins.
      const again = WatchProgress(
        resumeAt: Duration(minutes: 1),
        duration: Duration(minutes: 4),
        watched: true,
      );
      expect(again.inProgress, isTrue);
    },
  );

  test('the newest first are asked sorted by the date they were added, which is read', () async {
    final asked = <String>[];
    final client = HttpDaemonClient(
      'http://d:8000',
      adapter: FakeAdapter((request) {
        asked.add('${request.path}?${request.uri.query}');
        return reply({
          'items': [
            if (request.path == '/movies')
              {
                'id': 4,
                'title': 'Spring',
                'year': 2019,
                'media_id': 12,
                'stream_url': '/sources/1/stream?path=/Spring.mp4',
                'progress': unwatched,
                'added_at': '2026-11-20T10:00:00Z',
              }
            else
              {
                'id': 7,
                'title': 'Demo Show',
                'year': 2019,
                'season_count': 1,
                'episode_count': 1,
                'added_at': '2026-11-21T08:30:00+00:00',
              },
          ],
          'total': 1,
          'limit': 20,
          'offset': 0,
        }, 200);
      }),
    );

    final movie = (await client.movies(
      offset: 0,
      limit: 20,
      newestFirst: true,
    )).items.single;
    final series = (await client.series(
      offset: 0,
      limit: 20,
      newestFirst: true,
    )).items.single;

    expect(movie.addedAt, DateTime.utc(2026, 11, 20, 10));
    expect(series.addedAt, DateTime.utc(2026, 11, 21, 8, 30));
    expect(asked, [
      '/movies?limit=20&offset=0&sort=added_at&order=desc',
      '/series?limit=20&offset=0&sort=added_at&order=desc',
    ]);
  });

  test('continue watching gives movies and episodes with their resume point, and says when no profile is active', () async {
    var active = true;
    final client = HttpDaemonClient(
      'http://d:8000',
      adapter: FakeAdapter((request) {
        if (!active) {
          return reply({
            'detail': 'no active profile: choose one first',
            'code': 'no_active_profile',
          }, 409);
        }
        expect(request.uri.query, 'limit=20&offset=0');
        return reply({
          'items': [
            {
              'kind': 'episode',
              'id': 3,
              'title': 'Demo Show',
              'year': 2019,
              'series_id': 1,
              'season_number': 1,
              'episode_number': 2,
              'episode_title': 'Pilot',
              'media_id': 202,
              'stream_url': '/sources/1/stream?path=/S/2.mkv',
              'progress': {
                'resume_position_ms': 60000,
                'duration_ms': 600000,
                'watched': false,
              },
              'updated_at': '2026-11-26T20:00:00Z',
            },
            {
              'kind': 'movie',
              'id': 4,
              'title': 'Spring',
              'year': null,
              'series_id': null,
              'season_number': null,
              'episode_number': null,
              'episode_title': null,
              'media_id': 12,
              'stream_url': '/sources/1/stream?path=/Spring.mp4',
              'progress': {
                'resume_position_ms': 45000,
                'duration_ms': null,
                'watched': false,
              },
              'updated_at': '2026-11-25T20:00:00Z',
              'poster': '/images/7?size=thumb',
            },
          ],
          'total': 2,
          'limit': 20,
          'offset': 0,
          'attribution': 'The TMDB notice.',
        }, 200);
      }),
    );

    final resume = await client.continueWatching(limit: 20);
    final [episode, movie] = resume.items;
    expect(resume.attribution, 'The TMDB notice.');
    expect(
      (episode.poster, movie.poster),
      (null, 'http://d:8000/images/7?size=thumb'),
    );

    expect(
      (episode.isEpisode, episode.title, episode.season, episode.episode),
      (true, 'Demo Show', 1, 2),
    );
    expect((episode.episodeTitle, episode.mediaId), ('Pilot', 202));
    expect(episode.streamUrl, 'http://d:8000/sources/1/stream?path=/S/2.mkv');
    expect(episode.resumeAt, const Duration(minutes: 1));
    expect(episode.timeLeft, const Duration(minutes: 9));
    expect(episode.progress, 0.1);
    expect((movie.isEpisode, movie.title, movie.year), (false, 'Spring', null));
    expect(movie.resumeAt, const Duration(seconds: 45));
    expect((movie.timeLeft, movie.progress), (null, null)); // no duration

    active = false;
    await expectLater(
      client.continueWatching(limit: 20),
      throwsA(
        isA<DaemonException>().having(
          (e) => e.code,
          'code',
          'no_active_profile',
        ),
      ),
    );
  });

  test('a series comes with its seasons, and a season with all its episodes, page after page', () async {
    final asked = <String>[];
    Map<String, Object?> episode(int id) => {
      'id': id,
      'number': id,
      'title': id == 1 ? 'Pilot' : null,
      'overview': null,
      'air_date': null,
      'media_id': 100 + id,
      'stream_url': '/sources/1/stream?path=/S/$id.mkv',
      'progress': unwatched,
    };
    final client = HttpDaemonClient(
      'http://d:8000',
      adapter: FakeAdapter((request) {
        asked.add('${request.path}?${request.uri.query}');
        final offset = request.queryParameters['offset'];
        return switch (request.path) {
          '/series/7' => reply({
            'id': 7,
            'title': 'Demo Show',
            'year': 2019,
            'overview': 'Two friends.',
            'age_rating': null,
            'rating': null,
            'genres': <String>[],
            'cast': <Object>[],
            'match': null,
            'attribution': 'TMDB notice',
            'seasons': [
              {
                'id': 30,
                'number': 0,
                'title': 'Specials',
                'overview': null,
                'episode_count': 1,
              },
            ],
          }, 200),
          // The daemon gives fewer than asked: the client asks again from where it is.
          _ when offset == 0 => reply({
            'items': [episode(1), episode(2)],
            'total': 3,
            'limit': 200,
            'offset': 0,
            'attribution': 'TMDB notice',
          }, 200),
          _ => reply({
            'items': [episode(3)],
            'total': 3,
            'limit': 200,
            'offset': 2,
            'attribution': null,
          }, 200),
        };
      }),
    );

    final series = await client.seriesDetail(7);
    final season = series.seasons.single;
    expect(
      (series.title, series.year, series.overview, series.attribution),
      ('Demo Show', 2019, 'Two friends.', 'TMDB notice'),
    );
    expect(
      (season.id, season.number, season.title, season.episodeCount),
      (30, 0, 'Specials', 1),
    );

    final episodes = await client.episodes(30);
    expect([for (final e in episodes.items) e.number], [1, 2, 3]);
    expect(episodes.items.first.title, 'Pilot');
    expect(episodes.items.first.mediaId, 101);
    expect(
      episodes.items.last.streamUrl,
      'http://d:8000/sources/1/stream?path=/S/3.mkv',
    );
    expect(episodes.attribution, 'TMDB notice');
    expect(asked, [
      '/series/7?',
      '/seasons/30/episodes?limit=200&offset=0&order=asc',
      '/seasons/30/episodes?limit=200&offset=2&order=asc',
    ]);
  });

  test('an empty page ends the episodes of a season that lost files', () async {
    var calls = 0;
    final client = HttpDaemonClient(
      'http://d',
      adapter: FakeAdapter((request) {
        calls++;
        return reply({
          'items': calls == 1
              ? [
                  {
                    'id': 1,
                    'number': 1,
                    'title': null,
                    'overview': null,
                    'air_date': null,
                    'media_id': 9,
                    'stream_url': '/sources/1/stream?path=/a.mkv',
                    'progress': unwatched,
                  },
                ]
              : <Object>[],
          'total': 5, // read before two files went missing
          'limit': 200,
          'offset': 0,
          'attribution': null,
        }, 200);
      }),
    );

    expect((await client.episodes(1)).items, hasLength(1));
    expect(calls, 2);
  });

  test('the cards of the extensions are read with absolute image URLs, and an action is posted', () async {
    final calls = <String>[];
    final client = HttpDaemonClient(
      'http://d:8000',
      token: 'abc',
      adapter: FakeAdapter((request) {
        calls.add('${request.method} ${request.path}');
        if (request.method == 'POST') return reply('', 204);
        final none = {
          'style': null,
          'text': null,
          'name': null,
          'label': null,
          'url': null,
          'value': null,
          'unit': null,
          'id': null,
        };
        return reply({
          'items': [
            {
              'extension_id': 'org.dvl.weather',
              'name': 'Weather',
              'updated_at': '2026-12-17T10:00:00+00:00',
              'stale': true,
              'blocks': [
                {...none, 'type': 'text', 'style': 'title', 'text': 'Lyon'},
                {
                  ...none,
                  'type': 'image',
                  'label': 'Sky',
                  'url': '/extensions/org.dvl.weather/assets/sky.png',
                },
                {...none, 'type': 'action', 'label': 'Next', 'id': 'next'},
              ],
            },
          ],
        }, 200);
      }),
    );

    final card = (await client.widgets()).single;
    await client.runWidgetAction('org.dvl.weather', 'next');

    expect(
      (card.extensionId, card.name, card.stale),
      ('org.dvl.weather', 'Weather', true),
    );
    final [title, image, action] = card.blocks;
    expect((title.type, title.style, title.text), ('text', 'title', 'Lyon'));
    expect(
      image.imageUrl,
      'http://d:8000/extensions/org.dvl.weather/assets/sky.png',
    );
    expect((action.actionId, action.label), ('next', 'Next'));
    expect(calls, [
      'GET /widgets',
      'POST /widgets/org.dvl.weather/actions/next',
    ]);
  });

  test('extensions are listed, their settings read as numbers and choices, and one changed with PATCH', () async {
    final calls = <String>[];
    final client = HttpDaemonClient(
      'http://d',
      token: 'abc',
      adapter: FakeAdapter((request) {
        calls.add('${request.method} ${request.path} ${request.data}');
        if (request.method == 'PATCH') return reply({'items': []}, 200);
        if (request.path == '/extensions') {
          return reply({
            'items': [
              {
                'id': 'org.dvl.weather',
                'name': 'Weather',
                'version': '1.2.0',
                'type': 'widget',
                'state': 'failed',
                'permissions': <String>[],
                'failure': {
                  'reason': 'no_answer',
                  'detail': 'widget.render: no answer within 10 s',
                  'at': '2026-12-22T10:00:00+00:00',
                },
              },
            ],
          }, 200);
        }
        return reply({
          'items': [
            {
              'id': 'refresh',
              'type': 'number',
              'label': 'Refresh',
              'value': 15, // JSON has no « 15.0 »: still a double here
              'default': 30,
              'min': 5,
              'max': 60,
            },
            {
              'id': 'units',
              'type': 'choice',
              'label': 'Units',
              'value': 'metric',
              'default': 'metric',
              'choices': [
                {'value': 'metric', 'label': 'Metric'},
                {'value': 'imperial', 'label': 'Imperial'},
              ],
            },
          ],
        }, 200);
      }),
    );

    final weather = (await client.extensions()).single;
    final [refresh, units] = await client.extensionSettings(weather.id);
    await client.changeExtensionSetting(weather.id, 'units', 'imperial');

    expect(
      (weather.name, weather.version, weather.state),
      ('Weather', '1.2.0', 'failed'),
    );
    expect(weather.failure, (
      reason: 'no_answer',
      at: DateTime.utc(2026, 12, 22, 10),
    ));
    expect((refresh.value, refresh.min, refresh.max), (15.0, 5.0, 60.0));
    expect(refresh.value, isA<double>());
    expect(units.choices, [('metric', 'Metric'), ('imperial', 'Imperial')]);
    expect(calls, [
      'GET /extensions null',
      'GET /extensions/org.dvl.weather/settings null',
      'PATCH /extensions/org.dvl.weather/settings {units: imperial}',
    ]);
  });

  test(
    'a refused setting reports the reason the daemon gives for it',
    () async {
      final client = HttpDaemonClient(
        'http://d',
        adapter: FakeAdapter(
          (_) => reply({
            'detail': [
              {
                'type': 'setting',
                'loc': ['body', 'refresh'],
                'msg': 'must be at most 120',
              },
            ],
            'code': 'invalid_body',
          }, 422),
        ),
      );

      await expectLater(
        client.changeExtensionSetting('org.dvl.weather', 'refresh', 500.0),
        throwsA(
          isA<DaemonException>()
              .having((e) => e.message, 'message', 'must be at most 120')
              .having((e) => e.code, 'code', 'invalid_body'),
        ),
      );
    },
  );

  group('extension packages', () {
    late Directory folder;
    late String package;
    setUp(() {
      folder = Directory.systemTemp.createTempSync('dvl-package-');
      package = '${folder.path}${Platform.pathSeparator}weather.dvlx';
      File(package).writeAsBytesSync([80, 75, 3, 4]);
    });
    tearDown(() => folder.deleteSync(recursive: true));

    test('a package is read, then installed with the permissions the user accepted', () async {
      final calls = <(String, List<(String, String)>, String)>[];
      final client = HttpDaemonClient(
        'http://d',
        token: 'abc',
        adapter: FakeAdapter((request) {
          final form = request.data as FormData;
          calls.add((
            '${request.method} ${request.path}',
            [for (final f in form.fields) (f.key, f.value)],
            form.files.single.value.filename!,
          ));
          final read = {
            'id': 'org.dvl.weather',
            'name': 'Weather',
            'version': '1.2.0',
            'type': 'widget',
            'permissions': ['widget', 'network:api.example.org'],
          };
          return request.path == '/extensions'
              ? reply({...read, 'state': 'running'}, 201)
              : reply({
                  ...read,
                  'author': 'DVL team',
                  'description': 'Shows the weather of a city.',
                  'installed_version': '1.1.0',
                  'sha256': 'a1b2',
                }, 200);
        }),
      );

      final read = await client.inspectExtension(package);
      await client.installExtension(package, read);

      expect(
        (read.name, read.version, read.author, read.description),
        ('Weather', '1.2.0', 'DVL team', 'Shows the weather of a city.'),
      );
      expect(read.permissions, ['widget', 'network:api.example.org']);
      expect(read.installedVersion, '1.1.0');
      final [inspected, installed] = calls;
      expect(
        (inspected.$1, inspected.$3),
        ('POST /extensions/inspect', 'weather.dvlx'),
      );
      expect(inspected.$2, isEmpty);
      expect(
        (installed.$1, installed.$3),
        ('POST /extensions', 'weather.dvlx'),
      );
      expect(installed.$2, [
        ('sha256', 'a1b2'),
        ('permissions', 'widget'),
        ('permissions', 'network:api.example.org'),
      ]);
    });

    test(
      'an invalid package gives its first problem, with its place',
      () async {
        for (final (loc, message) in [
          ('version', 'version: must be a semantic version'),
          ('package', 'the package must be a semantic version'),
        ]) {
          final client = HttpDaemonClient(
            'http://d',
            adapter: FakeAdapter(
              (_) => reply({
                'code': 'invalid_package',
                'detail': [
                  {'loc': loc, 'msg': 'must be a semantic version'},
                  {'loc': 'name', 'msg': 'is missing'},
                ],
              }, 422),
            ),
          );
          await expectLater(
            client.inspectExtension(package),
            throwsA(
              isA<DaemonException>().having(
                (e) => e.message,
                'message',
                message,
              ),
            ),
          );
        }
      },
    );

    test('a file that is gone is a message, not a crash', () async {
      final client = HttpDaemonClient(
        'http://d',
        adapter: FakeAdapter((_) => reply({}, 200)),
      );
      final gone = throwsA(
        isA<DaemonException>().having(
          (e) => e.message,
          'message',
          startsWith('The file cannot be read'),
        ),
      );
      await expectLater(
        client.inspectExtension('${folder.path}/no.dvlx'),
        gone,
      );
      await expectLater(
        client.installExtension(
          '${folder.path}/no.dvlx',
          const ExtensionPackage(
            name: 'Gone',
            version: '1.0.0',
            author: 'DVL team',
            description: 'Gone.',
            permissions: [],
            sha256: 'a1b2',
          ),
        ),
        gone,
      );
    });
  });

  test('devices are listed and revoked with DELETE /devices/{id}', () async {
    final calls = <String>[];
    final client = HttpDaemonClient(
      'http://d',
      token: 'abc',
      adapter: FakeAdapter((request) {
        calls.add(
          '${request.method} ${request.path} ${request.headers['Authorization']}',
        );
        if (request.method == 'DELETE') return reply('', 204);
        return reply([
          {'id': 'd1', 'name': 'Pixel 8'},
        ], 200);
      }),
    );

    final devices = await client.devices();
    await client.revokeDevice('d1');

    expect(devices.single.name, 'Pixel 8');
    expect(calls, ['GET /devices Bearer abc', 'DELETE /devices/d1 Bearer abc']);
  });

  test(
    'the subtitle files of a media are listed with their URL made absolute',
    () async {
      final calls = <String>[];
      final client = HttpDaemonClient(
        'http://d:8000',
        token: 'abc',
        adapter: FakeAdapter((request) {
          calls.add('${request.method} ${request.path}');
          return reply([
            {
              'id': 7,
              'language': 'fr',
              'forced': true,
              'hearing_impaired': false,
              'format': 'srt',
              'file_name': 'Film.fr.forced.srt',
              'url': '/sources/s1/stream?path=Film.fr.forced.srt',
            },
          ], 200);
        }),
      );

      final file = (await client.subtitles(12)).single;

      expect(calls, ['GET /media/12/subtitles']);
      expect(
        [
          file.id,
          file.language,
          file.forced,
          file.hearingImpaired,
          file.fileName,
        ],
        [7, 'fr', true, false, 'Film.fr.forced.srt'],
      );
      expect(
        file.url,
        'http://d:8000/sources/s1/stream?path=Film.fr.forced.srt',
      );
    },
  );

  test('a refused revocation reports the daemon reason', () async {
    final client = HttpDaemonClient(
      'http://d',
      adapter: FakeAdapter((_) => reply({'detail': 'unknown device'}, 404)),
    );

    await expectLater(
      client.revokeDevice('x'),
      throwsA(
        isA<DaemonException>().having(
          (e) => e.message,
          'message',
          'unknown device',
        ),
      ),
    );
  });

  test('sources, folders and index progress are read, a source is removed with DELETE', () async {
    final calls = <String>[];
    final client = HttpDaemonClient(
      'http://d',
      adapter: FakeAdapter((request) {
        calls.add('${request.method} ${request.uri}');
        if (request.method == 'DELETE') return reply('', 204);
        if (request.path == '/folders') {
          return reply({
            'path': r'C:\',
            'parent': null,
            'folders': [
              {'name': 'Films', 'path': r'C:\Films'},
            ],
          }, 200);
        }
        if (request.path.endsWith('/index')) {
          return reply({
            'state': request.method == 'POST' ? 'running' : 'done',
            'found': 4,
            'enrichment': {'state': 'no_token', 'left': 3},
          }, 200);
        }
        return reply([
          {
            'id': '1',
            'kind': 'local',
            'url': r'C:\Films',
            'name': 'Films',
            'content': 'movies',
            'last_scan_at': '2026-11-19T10:00:00Z',
          },
        ], 200);
      }),
    );

    final source = (await client.sources()).single;
    final list = await client.folders(r'C:\');
    final started = await client.startIndex('1');
    final startCall = calls.last;
    final progress = await client.indexProgress('1');
    await client.removeSource('1');

    expect(
      (source.name, source.kind, source.content, source.lastScanAt),
      ('Films', 'local', 'movies', DateTime.utc(2026, 11, 19, 10)),
    );
    expect(
      (list.path, list.parent, list.folders.single.path),
      (r'C:\', null, r'C:\Films'),
    );
    expect(startCall, 'POST http://d/sources/1/index');
    expect((started.state, started.indexing), ('running', true));
    expect((progress.state, progress.found), ('done', 4));
    expect(
      (progress.enrichment.state, progress.enrichment.left),
      ('no_token', 3),
    );
    expect(calls.last, 'DELETE http://d/sources/1');
    expect(calls[1], contains('path=C%3A%5C'));
  });

  test(
    'a body refused with 422 reports the first reason of the list',
    () async {
      final client = HttpDaemonClient(
        'http://d',
        adapter: FakeAdapter(
          (_) => reply({
            'detail': [
              {
                'type': 'value_error',
                'msg':
                    'Value error, this folder does not exist or cannot be read',
              },
            ],
          }, 422),
        ),
      );

      await expectLater(
        client.addSource(r'C:\Nope', name: 'Nope', kind: 'local'),
        throwsA(
          isA<DaemonException>().having(
            (e) => e.message,
            'message',
            'this folder does not exist or cannot be read',
          ),
        ),
      );
    },
  );

  test(
    'a share is checked with POST /sources/check, and a refusal keeps its code',
    () async {
      final calls = <(String, Object?)>[];
      var refuse = false;
      final client = HttpDaemonClient(
        'http://d',
        adapter: FakeAdapter((options) {
          calls.add(('${options.method} ${options.uri}', options.data));
          return refuse
              ? reply({
                  'detail': 'http://nas/m refused the login (401)',
                  'code': 'share_login_refused',
                }, 502)
              : ResponseBody.fromString('', 204);
        }),
      );

      await client.checkSource(
        'http://nas/m',
        name: 'NAS',
        username: 'u',
        password: 'p',
      );
      expect(calls.single.$1, 'POST http://d/sources/check');
      expect(jsonDecode(jsonEncode(calls.single.$2)), {
        'kind': 'webdav',
        'url': 'http://nas/m',
        'name': 'NAS',
        'content': 'mixed',
        'username': 'u',
        'password': 'p',
      });

      refuse = true;
      await expectLater(
        client.checkSource('http://nas/m', name: 'NAS'),
        throwsA(
          isA<DaemonException>().having(
            (e) => e.code,
            'code',
            'share_login_refused',
          ),
        ),
      );
    },
  );

  test('without a token no Authorization header is sent, and a 401 says what to do', () async {
    String? header = 'unset';
    final client = HttpDaemonClient(
      'http://d',
      adapter: FakeAdapter((request) {
        header = request.headers['Authorization'];
        return reply({'detail': 'Unauthorized'}, 401);
      }),
    );

    await expectLater(
      client.sources(),
      throwsA(
        isA<DaemonException>().having(
          (e) => e.message,
          'message',
          contains('MEDIAD_LOCAL_TOKEN'),
        ),
      ),
    );
    expect(header, isNull);
  });

  test('profiles: list, the active one (none at first), activate, create, change, delete, avatars', () async {
    final seen = <String>[];
    Object? body;
    var active = false;
    const sam = {
      'id': 2,
      'name': 'Sam',
      'avatar': 'fox',
      'avatar_url': '/avatars/fox',
      'created_at': '2026-11-25T10:00:00+00:00',
    };
    final client = HttpDaemonClient(
      'http://d',
      token: 'abc',
      adapter: FakeAdapter((request) {
        seen.add('${request.method} ${request.path}');
        body = request.data;
        return switch ((request.method, request.path)) {
          ('GET', '/profiles') => reply({
            'items': [sam],
          }, 200),
          ('GET', '/profiles/active') when !active => reply({
            'detail': 'no profile is active yet: choose one on the TV',
            'code': 'no_active_profile',
          }, 409),
          ('GET', '/profiles/active') => reply(sam, 200),
          ('POST', '/profiles/2/activate') => (() {
            active = true;
            return reply(sam, 200);
          })(),
          ('POST', '/profiles') => reply({
            'detail': 'another profile already has this name',
            'code': 'name_taken',
          }, 409),
          ('PATCH', '/profiles/2') => reply({
            ...sam,
            'avatar': null,
            'avatar_url': null,
          }, 200),
          ('DELETE', '/profiles/2') => ResponseBody.fromString('', 204),
          ('GET', '/avatars') => reply({
            'items': [
              {'name': 'fox', 'label': 'Fox', 'url': '/avatars/fox'},
            ],
          }, 200),
          _ => reply({'detail': 'Not Found', 'code': 'not_found'}, 404),
        };
      }),
    );

    final profile = (await client.profiles()).single;
    expect(
      [profile.id, profile.name, profile.avatar, profile.avatarUrl],
      [2, 'Sam', 'fox', '/avatars/fox'],
    );
    expect(await client.activeProfile(), isNull);
    expect((await client.activateProfile(2)).name, 'Sam');
    expect((await client.activeProfile())!.id, 2);

    await expectLater(
      client.createProfile('Sam', avatar: 'fox'),
      throwsA(
        isA<DaemonException>()
            .having((e) => e.code, 'code', 'name_taken')
            .having(
              (e) => e.message,
              'message',
              'another profile already has this name',
            ),
      ),
    );
    const adult = {'is_child': false, 'max_age_rating': null, 'pin': null};
    expect(body, {'name': 'Sam', 'avatar': 'fox', ...adult});

    // A change sends both fields: a null avatar goes back to the initial.
    expect((await client.changeProfile(2, name: 'Sam')).avatarUrl, isNull);
    expect(body, {'name': 'Sam', 'avatar': null, ...adult});

    await client.deleteProfile(2);
    final avatar = (await client.avatars()).single;
    expect(
      [avatar.name, avatar.label, avatar.url],
      ['fox', 'Fox', '/avatars/fox'],
    );
    expect(seen, contains('DELETE /profiles/2'));
  });

  test('leaving a child profile: the code goes in its header, a refusal gives its code and the time to wait', () async {
    final pins = <Object?>[];
    final client = HttpDaemonClient(
      'http://d',
      token: 'abc',
      adapter: FakeAdapter((request) {
        if (request.method == 'GET') {
          return reply({
            'items': [
              {
                'id': 3,
                'name': 'Léa',
                'avatar': null,
                'avatar_url': null,
                'is_child': true,
                'max_age_rating': 12,
                'created_at': '2026-12-14T10:00:00+00:00',
              },
            ],
          }, 200);
        }
        pins.add(request.headers['X-Profile-Pin']);
        if (pins.length == 1) {
          return reply({
            'detail': 'the code of this child profile is needed',
            'code': 'pin_required',
          }, 403);
        }
        return ResponseBody.fromString(
          '{"detail": "too many attempts", "code": "too_many_attempts"}',
          429,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
            'retry-after': ['300'],
          },
        );
      }),
    );
    Matcher refusal(String code, Duration? wait) => throwsA(
      isA<DaemonException>()
          .having((e) => e.code, 'code', code)
          .having((e) => e.retryAfter, 'retryAfter', wait),
    );

    expect((await client.profiles()).single.isChild, isTrue);
    await expectLater(client.activateProfile(1), refusal('pin_required', null));
    await expectLater(
      client.activateProfile(1, code: '0258'),
      refusal('too_many_attempts', const Duration(minutes: 5)),
    );
    expect(pins, [null, '0258']);
  });

  test('a child profile is saved with its rating and its new code, and changed or deleted with the present one', () async {
    final sent = <(String, Object?, Object?)>[];
    final client = HttpDaemonClient(
      'http://d',
      token: 'abc',
      adapter: FakeAdapter((request) {
        sent.add((
          request.method,
          request.headers['X-Profile-Pin'],
          request.data,
        ));
        if (request.method == 'DELETE') return ResponseBody.fromString('', 204);
        return reply({
          'id': 3,
          'name': 'Léa',
          'avatar': null,
          'avatar_url': null,
          'is_child': true,
          'max_age_rating': 12,
          'created_at': '2026-12-14T10:00:00+00:00',
        }, 200);
      }),
    );

    final created = await client.createProfile(
      'Léa',
      isChild: true,
      maxAgeRating: 12,
      newCode: '0258',
    );
    expect([created.maxAgeRating, created.role], [12, 'Child, up to 12']);
    await client.changeProfile(
      3,
      name: 'Léa',
      isChild: true,
      maxAgeRating: 0,
      code: '0258',
    );
    await client.deleteProfile(3, code: '0258');

    Map<String, Object?> child(int rating, String? pin) => {
      'name': 'Léa',
      'avatar': null,
      'is_child': true,
      'max_age_rating': rating,
      'pin': pin,
    };
    expect(sent.map((request) => request.$1), ['POST', 'PATCH', 'DELETE']);
    expect(sent.map((request) => request.$2), [null, '0258', '0258']);
    expect(sent[0].$3, child(12, '0258'));
    expect(sent[1].$3, child(0, null)); // null keeps the present code
  });

  test(
    'saving a theme sends the theme only, so the other settings keep theirs',
    () async {
      final sent = <String>[];
      final client = HttpDaemonClient(
        'http://d',
        adapter: FakeAdapter((request) {
          sent.add(
            '${request.method} ${request.path} ${jsonEncode(request.data)}',
          );
          return reply({}, 200);
        }),
      );
      await client.saveProfileTheme(2, 'repere');
      expect(sent, ['PATCH /profiles/2/settings {"theme":"repere"}']);
    },
  );

  test('the subtitle style is read from the settings of the profile, and saved with its four keys only', () async {
    final sent = <String>[];
    final client = HttpDaemonClient(
      'http://d',
      adapter: FakeAdapter((request) {
        sent.add(
          '${request.method} ${request.path} ${jsonEncode(request.data)}',
        );
        return reply({
          'theme': 'veillee',
          'subtitle_size': 125,
          'subtitle_color': '#FFD60A',
          'subtitle_background': '#000000',
          'subtitle_delay_ms': -300,
        }, 200);
      }),
    );

    expect(
      await client.subtitleStyle(2),
      const SubtitleStyle(
        size: 125,
        color: SubtitleColor.yellow,
        background: SubtitleBackground.opaque,
        delay: Duration(milliseconds: -300),
      ),
    );

    await client.saveSubtitleStyle(
      2,
      const SubtitleStyle(
        size: 75,
        color: SubtitleColor.amber,
        background: SubtitleBackground.none,
        delay: Duration(milliseconds: 1200),
      ),
    );
    expect(
      sent.last,
      'PATCH /profiles/2/settings {"subtitle_size":75,"subtitle_color":"#F2B544",'
      '"subtitle_background":"#00000000","subtitle_delay_ms":1200}',
    );
  });
}
