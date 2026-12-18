# MyBrev Test · DEV

GitHub Actions → DEV infrastructure, ветка `develop`, environment `development`. WIF принимает только push из этого репозитория через `.github/workflows/dev-infra.yml`. Изменения приложения запускают оба задания. Очереди платформ независимы. Номер выбирается выше доступных номеров магазина с учётом времени UTC и pubspec. При конфликте перед отправкой сборка останавливается.

Для повтора одного задания выберите Re-run job в исходном push (SDK artifact хранится 7 дней) или из чистого актуального develop выполните `git commit --allow-empty -m dev-android` и `git push origin develop`. Для iOS укажите `dev-ios`, для обоих — `dev-mobile`. Ручное подтверждение не требуется. Для проверки упаковки Runner без подписи, ключей и загрузки используйте пустой коммит с сообщением `dev-ios-check`.

## Однократная настройка владельцем

Добавить только в [development](https://github.com/senddownrain/ibreviarybyapp/settings/environments) следующие secrets. Имена DEV_ не дублировать на уровне repository или organization. Файлы кодировать base64 без переноса строк.

- Существующий upload key by.mybrev.playtest2026 — `DEV_ANDROID_KEYSTORE_BASE64`, `DEV_ANDROID_KEYSTORE_PASSWORD`, `DEV_ANDROID_KEY_ALIAS`, `DEV_ANDROID_KEY_PASSWORD`. Для Google Play alpha — `DEV_GOOGLE_PLAY_SERVICE_ACCOUNT_JSON_BASE64` с правами на тестовые релизы только MyBrev Test.
- App Store Connect для by.mybrev.testflight2026 — `DEV_APP_STORE_CONNECT_ISSUER_ID`, `DEV_APP_STORE_CONNECT_KEY_ID`, `DEV_APP_STORE_CONNECT_PRIVATE_KEY_BASE64` (p8). Для чистого macOS runner экспортировать существующий Apple Distribution с приватным ключом команды QYGFV6QH5U в `DEV_IOS_DISTRIBUTION_P12_BASE64`, пароль в `DEV_IOS_DISTRIBUTION_PASSWORD`, действующий App Store profile MyBrev Test с App Attest в `DEV_IOS_PROFILE_BASE64`. Проверить автоматическую раздачу внутренней группе TestFlight. Экспорт IPA использует testFlightInternalTestingOnly. Внешние группы и App Store Review не используются.

## Проверка

Получить оба файла в .dev-config по HANDOFF_DEV_MOBILE.md. Запустить `python tool/release/dev_mobile.py validate`. В PowerShell для Android задать `$env:MYBREV_ANDROID_STORE_FLAVORS='1'` и выполнить

```
flutter run --flavor playtest --dart-define=MYBREV_DEV_MOBILE=true --dart-define=MYBREV_MOBILE_TRANSPORT=release-v1 --dart-define=CONTENT_DELIVERY_MODE=release-v1 --dart-define=CONTENT_RELEASE_V1_ROOT=https://malitounik-dev.web.app/content-release/v1/
```

На Mac использовать Runner с теми же defines без `--flavor playtest`. Обычный запуск без defines не проверяет DEV. Для тестов выполнить

```
flutter test --dart-define=MYBREV_DEV_MOBILE=true test/services/dev_mobile_test.dart
flutter test test/services/firebase_bootstrap_test.dart test/services/firebase_app_check_test.dart test/content_release_v1_updater_test.dart test/content_offline_test.dart test/priest_access_test.dart
```

1. На прежней установке сохранить молитву, заметку и закладку. Обновить без удаления через Play alpha или TestFlight. APK из Actions подписан upload key и может не совпадать с Play App Signing. Не удалять данные для обхода несовпадения.
2. Проверить личные данные, отсутствие прежнего сеанса и защищённых текстов. Активировать dev-alpha, проверить отказ для чужого профиля dev-beta. Сверить строки `[AppCheck] DEV` в логах устройства и метрики App Check в malitounik-dev для Play Integrity и App Attest. Не ослаблять enforcement.
3. Проверить трафик Firebase только malitounik-dev, CDN https://malitounik-dev.web.app/content-release/v1/ и отсутствие production, аналитики и Sentry. Отключить сеть, перезапустить и прочитать сохранённое поколение. При первой установке офлайн доступен встроенный контент. После восстановления сети проверить обновление.
