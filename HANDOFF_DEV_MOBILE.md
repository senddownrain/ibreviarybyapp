# DEV-3 · ibreviarybyapp

Работать от `develop`. Firebase `malitounik-dev` (1014733316034), Firestore `(default)` / nam5, Spark. Auth Anonymous + Email/Password. C6 без старых UID, Access V2 canonical, тестовые профили dev-alpha и dev-beta. Коды хранит владелец. CDN `https://malitounik-dev.web.app/content-release/v1/`, V1 seq 1. При недоступности сохранять локальное поколение. Обращения к production Firebase, CDN, аналитике и Sentry из DEV запрещены.

GitHub `development` допускает только develop. WIF уже работает при push в `.github/workflows/dev-infra.yml`. Расширять этот workflow, сохранить путь и environment. Переменные `GCP_WIF_PROVIDER`, `GCP_SERVICE_ACCOUNT`, `FIREBASE_PROJECT_ID`, `FIREBASE_PROJECT_NUMBER`, `FIREBASE_WEB_APP_ID`, `FIRESTORE_LOCATION`, `CONTENT_RELEASE_V1_ROOT`. Ключей сервисных аккаунтов нет.

| Клиент | Приложение | Firebase App ID |
|---|---|---|
| Android playtest | by.mybrev.playtest2026 | 1:1014733316034:android:e3d82eafa4759b2a2ec05b |
| iOS test | by.mybrev.testflight2026 | 1:1014733316034:ios:b7888019eeb8de6f2ec05b |
| Flutter Web smoke | malitounik-dev.web.app | 1:1014733316034:web:0870443100d3cf2b2ec05b |

- `dev-mobile@malitounik-dev.iam.gserviceaccount.com` читает регистрации. Также заданы `FIREBASE_ANDROID_APP_ID`, `FIREBASE_IOS_APP_ID`, `CONTENT_DELIVERY_MODE=release-v1`. Передать Dart defines для режима и ROOT с завершающим слешем. Для симметрии с native guard задать `MYBREV_MOBILE_TRANSPORT=release-v1`.
- SDK-конфиги проверены в игнорируемой `.dev-config/` этого checkout. В чистом checkout получить их командами ниже. Подписи и Apple Team сохранить. В Firebase совпали три SHA-256, SHA-1 на старом тестовом клиенте отсутствует. Для нового OAuth сначала проверить пару package + SHA-1. Старые регистрации сохранять.
- Для проверки Firebase секретов нет. Для подписанной тестовой Android-сборки потребуются `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`. Только для доставки нужны `GOOGLE_PLAY_SERVICE_ACCOUNT_JSON_BASE64` и на Mac `APP_STORE_CONNECT_ISSUER_ID`, `APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_PRIVATE_KEY_BASE64` с доступом только к тестовым приложениям. Текущие repo secrets не использовать в DEV автоматически.

```powershell
New-Item -ItemType Directory -Force .dev-config
firebase apps:sdkconfig ANDROID 1:1014733316034:android:e3d82eafa4759b2a2ec05b -o .dev-config/google-services.json --project malitounik-dev --non-interactive
firebase apps:sdkconfig IOS 1:1014733316034:ios:b7888019eeb8de6f2ec05b -o .dev-config/GoogleService-Info.plist --project malitounik-dev --non-interactive
```

**Осталось** подключить SDK к playtest и тестовой схеме Xcode. В main тестовые конфиги и `lib/firebase_options.dart` ещё указывают на production. Разделить bootstrap в `lib/services/firebase_bootstrap.dart`, сохранить production guard и emulator. При обновлении старого тестового приложения исключить повторное использование Auth, grant, кэшей и очередей другого проекта, сохранить пользовательские данные на устройстве. Проверить App Check отдельно для DEV.

**Приёмка** — неверные ID и ROOT останавливают запуск до сети. Проверить упакованные конфиги и подписи, native smoke Android/iOS, CDN и офлайн, активацию и отказ чужому профилю. Production остаётся com.prayerbook.app / ibreviaryby. Публикация в магазины в DEV-1 не выполнялась.

## DEV-1.1

Flutter, CDN, Auth и активация кодов работают на Spark. Переход DEV на Blaze не требует новых Dart defines, SDK-конфигов, секретов или WIF-ролей. `canonicalCatalog` нужен Web-редактору. [Биллинг DEV](https://github.com/senddownrain/mybrev/blob/develop/docs/dev-blaze.md).
