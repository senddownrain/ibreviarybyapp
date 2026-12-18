import 'package:flutter/foundation.dart';

const devMobile = !kIsWeb && bool.fromEnvironment('MYBREV_DEV_MOBILE');
const devRoot = 'https://malitounik-dev.web.app/content-release/v1/';
const projectPrefix = devMobile ? 'malitounik-dev-' : '';
