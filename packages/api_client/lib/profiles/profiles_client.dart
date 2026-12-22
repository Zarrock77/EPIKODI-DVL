// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import '../models/avatar_list.dart';
import '../models/profile.dart';
import '../models/profile_in.dart';
import '../models/profile_list.dart';
import '../models/profile_settings.dart';
import '../models/profile_settings_change.dart';

part 'profiles_client.g.dart';

@RestApi()
abstract class ProfilesClient {
  factory ProfilesClient(Dio dio, {String? baseUrl}) = _ProfilesClient;

  /// List Profiles
  @GET('/profiles')
  Future<ProfileList> listProfiles();

  /// Create Profile
  @POST('/profiles')
  Future<Profile> createProfile({@Body() required ProfileIn body});

  /// Active Profile
  @GET('/profiles/active')
  Future<Profile> activeProfile();

  /// Activate Profile.
  ///
  /// Make a profile active for every client. Leaving a child profile needs its code.
  @POST('/profiles/{profile_id}/activate')
  Future<Profile> activateProfile({
    @Path('profile_id') required int profileId,
    @Header('X-Profile-Pin') String? xProfilePin,
  });

  /// Profile Settings
  @GET('/profiles/{profile_id}/settings')
  Future<ProfileSettings> profileSettings({
    @Path('profile_id') required int profileId,
  });

  /// Change Profile Settings
  @PATCH('/profiles/{profile_id}/settings')
  Future<ProfileSettings> changeProfileSettings({
    @Path('profile_id') required int profileId,
    @Body() required ProfileSettingsChange body,
  });

  /// Change Profile.
  ///
  /// Change a profile. Changing a child profile needs its code; `pin` in the body is a new one.
  @PATCH('/profiles/{profile_id}')
  Future<Profile> changeProfile({
    @Path('profile_id') required int profileId,
    @Body() required ProfileIn body,
    @Header('X-Profile-Pin') String? xProfilePin,
  });

  /// Delete Profile.
  ///
  /// Delete a profile and its data. Deleting a child profile needs its code.
  @DELETE('/profiles/{profile_id}')
  Future<void> deleteProfile({
    @Path('profile_id') required int profileId,
    @Header('X-Profile-Pin') String? xProfilePin,
  });

  /// List Avatars
  @GET('/avatars')
  Future<AvatarList> listAvatars();

  /// Avatar Image
  @GET('/avatars/{name}')
  Future<void> avatarImage({@Path('name') required String name});
}
