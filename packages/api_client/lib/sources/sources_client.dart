// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import '../models/folder_list.dart';
import '../models/index_progress.dart';
import '../models/source_in.dart';
import '../models/source_out.dart';

part 'sources_client.g.dart';

@RestApi()
abstract class SourcesClient {
  factory SourcesClient(Dio dio, {String? baseUrl}) = _SourcesClient;

  /// List Sources
  @GET('/sources')
  Future<List<SourceOut>> listSources();

  /// Add Source
  @POST('/sources')
  Future<SourceOut> addSource({@Body() required SourceIn body});

  /// Check Source.
  ///
  /// Check a source before saving it: `204`, or the error `POST /sources` would answer.
  @POST('/sources/check')
  Future<void> checkSource({@Body() required SourceIn body});

  /// Delete Source
  @DELETE('/sources/{source_id}')
  Future<void> deleteSource({@Path('source_id') required String sourceId});

  /// Start Index
  @POST('/sources/{source_id}/index')
  Future<IndexProgress> startIndex({
    @Path('source_id') required String sourceId,
  });

  /// Index Progress
  @GET('/sources/{source_id}/index')
  Future<IndexProgress> indexProgress({
    @Path('source_id') required String sourceId,
  });

  /// List Folders.
  ///
  /// The sub folders of `path` (an absolute folder of this machine), or the roots without `path`.
  @GET('/folders')
  Future<FolderList> listFolders({@Query('path') String? path});

  /// Stream
  @GET('/sources/{source_id}/stream')
  Future<void> stream({
    @Path('source_id') required String sourceId,
    @Query('path') required String path,
  });
}
