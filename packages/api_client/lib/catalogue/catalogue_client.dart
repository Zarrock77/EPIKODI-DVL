// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import '../models/episode_page.dart';
import '../models/external_subtitle.dart';
import '../models/media_page.dart';
import '../models/movie_detail.dart';
import '../models/movie_page.dart';
import '../models/order.dart';
import '../models/resume_page.dart';
import '../models/series_detail.dart';
import '../models/series_page.dart';
import '../models/size.dart';
import '../models/sort.dart';

part 'catalogue_client.g.dart';

@RestApi()
abstract class CatalogueClient {
  factory CatalogueClient(Dio dio, {String? baseUrl}) = _CatalogueClient;

  /// List Movies
  @GET('/movies')
  Future<MoviePage> listMovies({
    @Query('limit') int? limit = 50,
    @Query('offset') int? offset = 0,
    @Query('sort') Sort? sort = Sort.title,
    @Query('order') Order? order = Order.asc,
  });

  /// Get Movie
  @GET('/movies/{movie_id}')
  Future<MovieDetail> getMovie({@Path('movie_id') required int movieId});

  /// List Series
  @GET('/series')
  Future<SeriesPage> listSeries({
    @Query('limit') int? limit = 50,
    @Query('offset') int? offset = 0,
    @Query('sort') Sort? sort = Sort.title,
    @Query('order') Order? order = Order.asc,
  });

  /// Get Series
  @GET('/series/{series_id}')
  Future<SeriesDetail> getSeries({@Path('series_id') required int seriesId});

  /// List Episodes
  @GET('/seasons/{season_id}/episodes')
  Future<EpisodePage> listEpisodes({
    @Path('season_id') required int seasonId,
    @Query('limit') int? limit = 50,
    @Query('offset') int? offset = 0,
    @Query('order') Order? order = Order.asc,
  });

  /// Get Image.
  ///
  /// One cached image; 404 when it was never downloaded or was evicted (the UI shows a placeholder).
  @GET('/images/{image_id}')
  Future<void> getImage({
    @Path('image_id') required int imageId,
    @Query('size') required Size size,
  });

  /// List Media.
  ///
  /// The present files; `to_review=true` keeps the ones no recognition rule knew (#104).
  @GET('/media')
  Future<MediaPage> listMedia({
    @Query('limit') int? limit = 50,
    @Query('offset') int? offset = 0,
    @Query('order') Order? order = Order.asc,
    @Query('to_review') bool? toReview,
  });

  /// List Subtitles.
  ///
  /// The subtitle files next to a present video, by language (none last), then by file name.
  @GET('/media/{media_id}/subtitles')
  Future<List<ExternalSubtitle>> listSubtitles({
    @Path('media_id') required int mediaId,
  });

  /// Continue Watching.
  ///
  /// What the active profile stopped in the middle of, last saved first; `409` without an active profile.
  @GET('/continue-watching')
  Future<ResumePage> continueWatching({
    @Query('limit') int? limit = 50,
    @Query('offset') int? offset = 0,
  });
}
