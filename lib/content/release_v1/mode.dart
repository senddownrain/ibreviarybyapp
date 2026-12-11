import 'package:mybrev_flutter/content/content_bundle.dart';
import 'package:mybrev_flutter/content/release_v1/format.dart';
import 'package:mybrev_flutter/content/release_v1/transport.dart';

/// How the public content is delivered. Explicit build-time switch,
/// default [legacy] until the owner accepts V1:
///
/// ```text
/// flutter build … --dart-define=CONTENT_DELIVERY_MODE=release-v1
///                [--dart-define=CONTENT_RELEASE_V1_ROOT=https://…/content-release/v1/]
/// ```
///
/// * legacy: unchanged Firestore manifest/patch path for every collection
///   and the Firestore public prayer catalogue (B3 exceptions kept).
/// * releaseV1: the thirteen V1 collections and the public prayer
///   catalogue come only from the trusted CDN generation; the legacy patch
///   path serves the collections outside V1. No Firestore fallback for V1:
///   a CDN failure keeps the previous verified generation or the bundle.
///
/// Rollback is a build with the default (legacy). The V1 overlays keep
/// legacy document hashes, so the legacy patch path continues from them.
enum ContentDeliveryMode { legacy, releaseV1 }

const _modeName = String.fromEnvironment(
  'CONTENT_DELIVERY_MODE',
  defaultValue: 'legacy',
);

/// Any value other than exactly `release-v1` is legacy.
const ContentDeliveryMode kContentDeliveryMode = _modeName == 'release-v1'
    ? ContentDeliveryMode.releaseV1
    : ContentDeliveryMode.legacy;

const kContentReleaseV1Root = String.fromEnvironment(
  'CONTENT_RELEASE_V1_ROOT',
  defaultValue: kReleaseV1DefaultRoot,
);

/// Collections the legacy patch path may update in [mode].
List<String> legacyPatchCollections(ContentDeliveryMode mode) =>
    mode == ContentDeliveryMode.legacy
    ? kContentCollections
    : [
        for (final name in kContentCollections)
          if (!kReleaseV1Collections.contains(name)) name,
      ];
