# MyBrev Test · DEV

GitHub Actions → DEV infrastructure, ветка `develop`, environment `development`. WIF принимает только push из этого репозитория через `.github/workflows/dev-infra.yml`. Изменения приложения запускают Codemagic для iOS и, если включена доставка Android, сборку Android. Очереди платформ независимы. Номер выбирается выше доступных номеров магазина с учётом времени UTC и pubspec. При конфликте перед отправкой сборка останавливается.

Для доставки только iOS включите workflow командой `gh workflow enable dev-infra.yml`. В актуальном чистом `develop` создайте пустой коммит `git commit --allow-empty -m dev-ios` и отправьте его через `git push origin develop`. Для проверки упаковки Runner без подписи, ключей и загрузки используйте сообщение `dev-ios-check`.

Пока Google не активировал новый upload key, оставьте переменную `DEV_ANDROID_DELIVERY_ENABLED` в environment `development` равной `false` или незаданной. Для первой доставки Android после активации установите переменную в `true` и отправьте новый пустой коммит с сообщением `dev-android`. Для обеих платформ используйте `dev-mobile`. После изменения переменной используйте новый push. Старые запуски могут использовать прежний workflow или ранее выбранные задания.

Если Codemagic закончил сборку, а Actions не получил IPA, задайте в `development` переменную `DEV_CODEMAGIC_RESUME_BUILD` в формате `build_id:commit_sha:build_number`. Отправьте пустой коммит `dev-ios-resume` и удалите переменную после завершения доставки. Actions сверяет исходный коммит, номер сборки и подпись готового IPA.

## Однократная настройка владельцем

Добавить только в [development](https://github.com/senddownrain/ibreviarybyapp/settings/environments) следующие secrets. Имена DEV_ не дублировать на уровне repository или organization. Файлы кодировать base64 без переноса строк.

- Существующий upload key by.mybrev.playtest2026 — `DEV_ANDROID_KEYSTORE_BASE64`, `DEV_ANDROID_KEYSTORE_PASSWORD`, `DEV_ANDROID_KEY_ALIAS`, `DEV_ANDROID_KEY_PASSWORD`. Для Google Play alpha — `DEV_GOOGLE_PLAY_SERVICE_ACCOUNT_JSON_BASE64` с правами на тестовые релизы только MyBrev Test.
- GitHub Actions использует `DEV_CODEMAGIC_API_TOKEN` для запуска `ios-dev` на точном коммите `develop`. Codemagic подписывает IPA сохранёнными `mybrev-existing-distribution` и `malitounik-dev-app-store`. В Codemagic передаются только команды запуска и параметры сборки, включая публичный Firebase SDK plist. Подписанный IPA возвращается в Actions для проверки подписи, Bundle ID, номера сборки и Firebase SDK plist.
- Для загрузки в App Store Connect используются `DEV_APP_STORE_CONNECT_ISSUER_ID`, `DEV_APP_STORE_CONNECT_KEY_ID` и `DEV_APP_STORE_CONNECT_PRIVATE_KEY_BASE64`. IPA экспортируется для внутреннего TestFlight. В App Store Connect включите автоматическое распространение для существующей внутренней группы MyBrev Test.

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
