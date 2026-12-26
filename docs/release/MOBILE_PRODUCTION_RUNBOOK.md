# Production-сборка «Каталіцкі малітоўнік»

Состояние и допуски описаны в [MOBILE_RELEASE_READINESS.md](MOBILE_RELEASE_READINESS.md). Test-доставка описана в [RELEASE_BETA.md](../RELEASE_BETA.md).

Для выпуска из GitHub Actions см. [Production Release V2](#production-release-v2). Ручные процедуры ниже используются для проверки подписи, build-only и восстановления.

## Утверждение сборки

Зафиксировать полный SHA согласованного коммита, marketing version, номер сборки, flavor `production`, transport `legacy` и назначение. Кандидат Android — `5.0.0+72`. Перед сборкой проверить максимальный versionCode во всех треках и App Bundle Explorer существующей записи `com.prayerbook.app`. Для iOS согласовать номер сборки после проверки новой записи App Store Connect.

Использовать чистый checkout согласованного коммита, Flutter 3.41.4 и Python 3.11+. Параметры подписи настроить в локальном окружении владельца. Путь вывода должен указывать на новый каталог вне checkout. Lockfiles сохраняют версии зависимостей. Flutter может регенерировать отслеживаемые registrant-файлы платформ из этих lockfiles.

## Android AAB

1. Установить JDK 17, Android SDK 36, NDK 28.2.13676358 и актуальный [bundletool](https://github.com/google/bundletool/releases). Задать абсолютный путь к его JAR в `BUNDLETOOL_JAR`.
2. Сохранить production `google-services.json` в игнорируемом `android/app/src/production/google-services.json` либо задать `PROD_ANDROID_FIREBASE_JSON` с абсолютным локальным путём. Gradle выбирает клиента по `com.prayerbook.app` и сверяет project ID, project number и Firebase App ID.
3. Предоставить локальные `PROD_ANDROID_KEYSTORE_PATH`, `PROD_ANDROID_KEYSTORE_PASSWORD`, `PROD_ANDROID_KEY_ALIAS`, `PROD_ANDROID_KEY_PASSWORD`. Проверить ключ с JDK keytool на signing host. Следующая команда запрашивает пароль интерактивно.

   ```bash
   keytool -list -v -keystore "$PROD_ANDROID_KEYSTORE_PATH" -alias "$PROD_ANDROID_KEY_ALIAS"
   ```

   Зафиксировать alias, тип `PrivateKeyEntry`, срок действия, алгоритм и длину ключа. Сверить SHA-1 и SHA-256 с Play Console. Gradle дополнительно проверяет доступность приватного ключа по паролю, срок, RSA ≥ 2048 и утверждённый SHA-256. Успешная подпись и проверка AAB подтверждают пригодность ключа.

   ```bash
   python3 tool/release/mobile_production.py build android --sha "$APPROVED_SHA" \
     --flavor production --version 5.0.0 --build-number "$ANDROID_BUILD" \
     --transport legacy --destination play-internal --out "$RELEASE_OUTPUT/android"
   ```

### Кандидат Android V1 и Internal Testing

G7 подтвердил постоянный CDN `https://malitounik.by/content-release/v1/` для Android V1. Для SEQ 1 проверен SHA-256 манифеста `8476925833a818021dad7cd634689bc6eadd4b9b5a66af0690e293fe980a2c21`. Preview для alpha исключён из production allowlist. После review и merge согласованных изменений закрепить точный SHA из истории `main`. Отдельно подтвердить действующий Upload Key из #193 в Play Console, публичный SHA-256 `29:DA:49:91:1F:AE:C0:31:AD:FC:22:F0:57:51:26:94:E7:9C:EC:FD:C5:F6:4B:6A:99:AC:13:89:16:26:1D:6E` и доступность private key на signing host. Перед сборкой проверить, что предлагаемый versionCode выше установленной версии и всех уже использованных кодов в Play.

```bash
python3 tool/release/mobile_production.py build android --sha "$APPROVED_SHA" \
  --flavor production --version 5.0.0 --build-number "$ANDROID_BUILD" \
  --transport release-v1 --content-release-v1-root https://malitounik.by/content-release/v1/ \
  --destination play-internal --out "$RELEASE_OUTPUT/android-v1"
```

Сверить `release-evidence.json` (SHA исходников и AAB, package, версия, транспорт, CDN, signer и Play Integrity). После допуска загрузить именно этот AAB в **Internal Testing** существующего `com.prayerbook.app`. Этот build-only workflow проверяет AAB и записывает назначение. Для резервного AAB использовать `--transport legacy` без CDN root и новый свободный versionCode, если предыдущий код уже принят Play.

#### Проверка обновления с Android 4.5.2+71

Источник проверен по архиву `49767f13bf096835b871589eb8032744b8a171d0` и исходному Play AAB с SHA-256 `aa9ba586cf748084f4bf6ec8069b9505ee6f8389e9f73a24aaae4057e9e4beb6`. В нём minSdk 21. Для кандидата с minSdk 24 проверить потерю охвата API 21–23 в Device Catalog перед публичным выпуском.

1. На тестовой установке из Play сохранить локально резервную копию штатным экспортом старого приложения, если доступен. Создать две личные молитвы с разными заголовками, одна с переносом строки. Записать число, названия и категории, если они есть. В Синодальном переводе поставить закладки на Ин 3:16 и Ион 1:2, добавить личную заметку и пять выделений разного цвета на разных стихах. Перезапустить старую версию и сверить записи. Не передавать личные тексты или базы в отчётах.
2. Только после допуска обновить существующую установку через Play Internal Testing без удаления или очистки данных. Перед первым открытием включить авиарежим. Сравнить молитвы, категории, тексты, закладки, привязки заметок, даты и цвета. Снова открыть офлайн и проверить отсутствие дублей. Пустое состояние заполненного раздела блокирует выпуск. Сохранить установку для диагностики.
3. Вернуть сеть, проверить загрузку SEQ 1, особый доступ и App Check. Перезапустить без сети и повторить сверку. Для отдельной проверки прерывания использовать вторую тестовую установку с подготовленными данными и завершить процесс на первом запуске. После возобновления проверить все записи.

До первого экрана production Android читает `getDatabasePath("prayer.db")` и `getDatabasePath("prayer.bible.db")` без изменения SQLite. Флаги `android71.prayers.done` и `android71.bible.done` независимы. Ошибка чтения или записи оставляет соответствующий импорт для повтора. У личной молитвы `added=1`, служебный `added_one` не создаёт категорию. Для других непустых тегов сохраняются категория и ручная связь. В исходниках 71 редактор записывает только `added_one`. Избранное общих молитв и встроенное поле `bible_v_b_comment` исключены. Красный маркер заметки не создаёт выделение. Для заголовка Пс 121 заметки и закладки привязаны к главе, выделение к первому стиху. Пс 114:8 соответствует стихам 8–9, Плач 5:23–94 перенесён в Вар 6:1–72.

Для V1 считать доказательством активации запись `[ContentReleaseV1] activated <seq>` после commit и совпадение seq с G7. На повторном запуске проверить сохранённое поколение. На отдельном прогоне измерить объём и длительность первоначальной загрузки по запросам CDN и прервать загрузку до commit. После возобновления проверить целостность поколения и сохранность личных данных. Для сетевой проверки различать публичные V1-коллекции и штатные Firebase-пути вне V1. Проверить App Check/Play Integrity на устройстве с установкой через Play и зафиксировать результат отдельно от alpha smoke.

### Восстановление Android Upload Key

1. После согласования на локальной машине владельца запустить следующую команду. Указать новый каталог в уже существующей приватной папке вне checkout, сетевой папки и облачной синхронизации. На Windows использовать папку с доступом только владельца. Сценарий требует терминал и ввод `com.prayerbook.app` для подтверждения. JDK keytool интерактивно запрашивает пароль PKCS12. Он же используется для private key entry.

   ```bash
   python3 tool/release/mobile_production.py generate-android-upload "/private/local/path/malitounik-upload"
   ```

   Сценарий создаёт RSA-3072 `upload-keystore.p12` с alias `upload`, экспортирует `upload-certificate.pem` и показывает отпечатки сертификата. Сохранить keystore и пароль в резервном хранилище владельца. Если экспорт прервётся после создания keystore, повторить только экспорт:

   ```bash
   keytool -exportcert -rfc -storetype PKCS12 -keystore /private/path/upload-keystore.p12 \
     -alias upload -file /private/path/upload-certificate.pem
   ```

2. Администратор открывает запись `com.prayerbook.app` → **Play App Signing → Upload key certificate → Request upload key reset**. Указать фактическую причину: восстановленный legacy ключ использует RSA-1024 и SHA1withRSA, для загрузки подготовлен отдельный RSA-3072 ключ. Приложить только `upload-certificate.pem`. Дождаться подтверждения Google и даты активации. **App signing key certificate** остаётся привязкой для APK, которые Play отдаёт пользователям. [Play App Signing и сброс Upload Key](https://support.google.com/googleplay/android-developer/answer/9842756)
3. Скачать публичный сертификат из секции **App signing key certificate** и получить точный текст предупреждения и дату, если она указана. Для PEM или DER подходит `keytool -printcert -v -file app-signing-certificate.der`. Сверить SHA-1/SHA-256 с [отчётом](MOBILE_RELEASE_READINESS.md), записать алгоритм подписи сертификата, алгоритм и длину публичного ключа и срок действия. Возможную причину предупреждения оценить по этим данным и тексту Play Console.
4. Когда новый Upload Key активен, сверить опубликованный Google SHA-256 с локальным PEM. В одном изменении обновить `productionUploadSha256` в `android/app/build.gradle.kts`, `UPLOAD_SHA256` в `tool/release/mobile_production.py` и строку Upload SHA-256 в отчёте. Хранить App Signing fingerprints отдельно. Повторить проверку fail-closed со старым или неподходящим ключом и проверку подписи нового AAB. Для команд сборки указать `PROD_ANDROID_KEY_ALIAS=upload` и заполнить обе переменные паролей из локального хранилища.

Прямой production APK в R3 не предусмотрен. Перед отдельной доставкой APK требуются подтверждение сертификата для обновления старой установки, совместимости канала с Play Integrity и успешный smoke обновления на реальном устройстве.

## iOS archive и IPA

Для выпуска с Mac следуйте [пошаговой инструкции Глебу](R3-iOS-Gleb.md). Кандидат iOS использует постоянный CDN release-v1.

1. Владелец подтвердил явный App ID `com.prayerbook.app` в команде `QYGFV6QH5U`, capability App Attest и новую запись App Store Connect. Для production App Store provisioning profile выбрать этот App ID и действующий Apple Distribution сертификат команды из текущей TestFlight-инфраструктуры. У сертификата должен быть доступный приватный ключ на подписывающем Mac. Отдельный профиль production позволяет использовать ту же подписывающую identity с другой записью. [Сертификаты Apple Developer](https://developer.apple.com/help/account/certificates/certificates-overview) · [Создание App Store-профиля](https://developer.apple.com/help/account/provisioning-profiles/create-an-app-store-provisioning-profile)
2. Использовать production plist регистрации `1:344097781816:ios:f87b56afc388c0e2fd8ecd`. Сохранить его как игнорируемый `ios/Runner/GoogleService-Info-Production.plist` либо задать `PROD_IOS_FIREBASE_PLIST` с абсолютным локальным путём. Для команды `QYGFV6QH5U` владелец подтвердил регистрацию App Attest и DeviceCheck. Flutter сохраняет App Attest с fallback на DeviceCheck.
3. На Mac задать `PROD_IOS_PROFILE_PATH` (абсолютный путь к скачанному production `.mobileprovision`), `PROD_IOS_PROFILE_NAME` и `PROD_IOS_SIGNER_SHA256` существующего одобренного сертификата. Импортировать этот профиль в Xcode. Проверить локальный профиль и наличие соответствующей пары сертификат/приватный ключ в keychain ещё до получения Firebase plist.

   ```bash
   bundle exec fastlane ios check_production_signing
   ```

   При отсутствии Bundler ту же проверку выполняет `python3 tool/release/mobile_production.py check-ios-signing`. Локальный signing lane использует установленную identity. Для проверки выбора схемы на Mac с установленными Pod dependencies выполнить `xcodebuild -list -workspace ios/Runner.xcworkspace`, затем `xcodebuild -showBuildSettings -workspace ios/Runner.xcworkspace -scheme production -configuration Release-production -sdk iphoneos`. Для цели Runner сверить `PRODUCT_BUNDLE_IDENTIFIER`, `DEVELOPMENT_TEAM`, `CODE_SIGN_STYLE`, `CODE_SIGN_ENTITLEMENTS` и имя профиля.

4. Для сборки использовать Mac с Xcode 26+ и iOS SDK 26+. Создать игнорируемый `ios/Flutter/ProductionSigning.local.xcconfig` либо передать его абсолютный путь через `PROD_IOS_SIGNING_XCCONFIG`. Добавить:

   ```xcconfig
   MYBREV_PROD_PROFILE = <имя production App Store profile>
   ```

5. Задать `PROD_IOS_EXPORT_OPTIONS` с абсолютным путём к локальному ExportOptions.plist. Использовать `method=app-store-connect`, `destination=export`, `signingStyle=manual`, `teamID=QYGFV6QH5U`, `signingCertificate=Apple Distribution` и `provisioningProfiles` с отображением `com.prayerbook.app` на то же имя профиля. iOS-фаза сборки и проверка IPA проверяют provider, подпись, entitlements и identity. Сохранить `build/ios/archive/*.xcarchive` локально вместе с dSYM по правилам владельца.

   ```bash
   python3 tool/release/mobile_production.py build ios --sha "$APPROVED_SHA" \
     --flavor production --version 5.0.0 --build-number "$IOS_BUILD" \
     --transport release-v1 --content-release-v1-root https://malitounik.by/content-release/v1/ --destination app-store-connect --out "$RELEASE_OUTPUT/ios"
   ```

## Ручная iOS-сборка в Codemagic

Если действующий Apple Distribution сертификат с приватным ключом уже доступен в Codemagic, используйте его из **Team settings → Code signing identities**. В Apple Developer **Profiles → App Store Connect** создать отдельный профиль для явного `com.prayerbook.app` команды `QYGFV6QH5U`, выбрав этот сертификат. Загрузить или получить этот готовый профиль в Codemagic. Если для получения профиля нужна интеграция, использовать существующую **MyBrev App Store Connect** после проверки доступа к новой записи. Локальный экспорт IPA использует signing identity и профиль. API-ключ в production build workflow не передаётся.

В настройках signing identities сопоставить существующему сертификату reference `mybrev-existing-distribution` и production-профилю reference `malitounik-ios-production-app-store`. Если существующую identity нельзя переименовать без последствий, подставить её текущий reference в YAML, сохранив настройки MyBrev Test. В группе `mybrev-ios-production` задать `APPROVED_SHA`, `PROD_IOS_VERSION`, `PROD_IOS_BUILD`, `PROD_IOS_PROFILE_NAME` (внутреннее имя из Apple, допустимы латиница, цифры, пробелы, точка, дефис и подчёркивание), `PROD_IOS_SIGNER_SHA256` и `PROD_IOS_FIREBASE_PLIST_BASE64` как Secret. Последний параметр содержит base64 production plist без переносов строк.

После отдельного разрешения запустить **iOS production IPA (build only)** вручную для утверждённого коммита. Скрипт проверяет SHA, команду, App Store profile, сертификат в keychain и production plist, затем вызывает штатную команду R3 с `--flavor production`. Сохранить прошедшие проверку IPA и `release-evidence.json` из артефактов сборки. Решение о доставке в TestFlight принять отдельно. Если действующая identity с приватным ключом есть только на Mac, локальная команда выше является самым коротким путём. [Codemagic iOS signing](https://docs.codemagic.io/yaml-code-signing/signing-ios/) · [Профиль App Store Connect](https://developer.apple.com/help/account/provisioning-profiles/create-an-app-store-provisioning-profile)

## Ручной workflow GitHub

После вливания PR выбрать **Build mobile production artifact** на `main`, платформу и полный утверждённый SHA из истории `main`. Назначение — `play-internal` или `app-store-connect` соответственно. Linux preflight проверяет, что замороженный коммит есть в истории `main` и содержит инструмент сборки. Подписывающая машина должна принадлежать владельцу и иметь Bash, Python, Flutter и инструменты выбранной платформы. Настроить одноимённые GitHub Environments `mobile-production-android` и `mobile-production-ios` с доступом из `main` и ручным подтверждением. Использовать одноразовый runner, допущенный только к доверенному release workflow, с меткой `mobile-production-<platform>-<run_id>`. У этого публичного репозитория не должно быть постоянно доступного signing runner с ключами. Если инфраструктура не позволяет ограничить доступ к runner, использовать локальные команды выше. [Рекомендации GitHub для self-hosted runners](https://docs.github.com/actions/hosting-your-own-runners/managing-self-hosted-runners/about-self-hosted-runners)

Задать `MOBILE_PRODUCTION_OUTPUT` и production-параметры на машине владельца. Проверенный AAB или IPA и `release-evidence.json` сохраняются в локальном каталоге запуска. GitHub получает сводку проверки. Загрузка в магазины, выбор релизной группы, review и rollout выполняются отдельными действиями после согласования.

## Перепроверка и Android Internal Testing

Проверяемый файл можно передать команде `verify` вместо `build`, сохранив параметры кандидата и заменив `--out` на `--artifact /path/to/candidate.aab` или `--artifact /path/to/candidate.ipa`. Сверить SHA-256 с `release-evidence.json`. Провайдеры подтверждаются дополнительно на реальных устройствах. Метаданные AAB и IPA подтверждают конфигурацию сборки.

- [ ] До обновления установить публичную `4.5.2+71` из Play на тестовое устройство. Для полученного из этой установки базового APK выполнить `apkanalyzer manifest application-id old-base.apk`, `apkanalyzer manifest version-code old-base.apk` и `apkanalyzer manifest min-sdk old-base.apk`. Для кандидата взять `minSdkVersion` из `java -jar "$BUNDLETOOL_JAR" dump manifest --bundle=candidate.aab`. Записать оба значения и изменение охвата в Device Catalog, если старый минимум ниже 24. [apkanalyzer](https://developer.android.com/tools/apkanalyzer)
- [ ] Подготовить на `4.5.2+71` данные по сценарию обновления выше. Записать ожидаемое состояние после перезапуска.
- [ ] После разрешения обновить через **Internal Testing существующей записи `com.prayerbook.app`** до `5.0.0+72` или выше без удаления приложения или очистки данных. Сверить фактическую версию и сертификат Play App Signing установленного APK. [Google Play App Signing](https://support.google.com/googleplay/android-developer/answer/9842756)
- [ ] Первый запуск после обновления проверить offline, затем online и после перезапуска. Сверить каждую подготовленную запись и настройки. Проверить чтение общих данных и валидный токен Play Integrity по App Check metrics для production-регистрации. Повторить smoke на устройстве с размером страниц 16 KB. Сбой сохранения данных блокирует rollout до решения владельца. Для исправления установленной версии потребуется больший versionCode.

## Production TestFlight

- [ ] После разрешения загрузить проверенный IPA в новую запись App Store Connect `com.prayerbook.app` и выбрать её отдельную внутреннюю группу.
- [ ] Установить кандидат через TestFlight на реальный iPhone. Сверить имя и сборку. Проверить совместную установку с MyBrev Test, холодный запуск offline и запуск online.
- [ ] Выполнить read-only запрос из приложения. Подтвердить действительный App Check токен по проверенному запросу для production Firebase App ID и сохранить время, номер сборки и результат без самого токена. При наличии подходящего устройства проверить DeviceCheck fallback. После native smoke отдельно согласовать отправку на review. [Apple TestFlight](https://developer.apple.com/testflight/) · [Firebase App Check metrics](https://firebase.google.com/docs/app-check/monitor-metrics)
## Production Release V2

Для нового выпуска Android или iOS используется [Production Release V2](https://github.com/senddownrain/mybrev/actions/workflows/deploy-firebase-hosting.yml) из `mybrev/main`. Workflow фиксирует SHA защищённой `ibreviarybyapp/main`, версию `${PROD_VERSION_LINE:-5.0}.<номер запуска>` и номер сборки (UTC Unix seconds − 1700000000). Сверить маркетинговую версию с текущей записью магазина, а номер сборки с уже загруженными версиями, включая все треки и App Bundle Explorer в Play. Для Apple проверить сборки выбранной маркетинговой версии и состояние App Store version.

1. После завершения Android DEV-3 продвинуть #201 в `develop`, затем проверенный коммит в `main` через PR с Flutter Settings contract. Изменения `tool/release` запускают DEV CI при push в `develop`. До активации DEV upload key сохранять `DEV_ANDROID_DELIVERY_ENABLED=false`.
2. Запустить `dry_run=true` с Android или iOS и без Web. Проверить SHA и результаты тестов в Summary. Этот режим обходится без подписания, GCS, Codemagic, секретов магазина и approval. Выполнить native smoke перед включением доставки.
3. После продвижения PR с раздельными переключателями включить в `mybrev` только готовую платформу через `PROD_ANDROID_ENABLED=true` или `PROD_IOS_ENABLED=true`. Отсутствие переменной закрывает платформу, а запуск с обеими платформами требует оба переключателя. Выпуск начинает с подписания и создания `v2/RUN_ID/store.tar` в закрытом бакете. Android проверяет пакет, signer, версию, содержимое и SHA-256 AAB. iOS использует `ios-production-build`, сверяет SHA сборки, IPA, App Store profile, сертификат и App Attest. Перед подтверждением сверить в Summary выбранные платформы, SHA, номера и хеш архива.
4. Один из двух release managers подтверждает job `deliver` в `mybrev/production`. Он повторно проверяет защищённые refs, хеш архива, evidence и подпись IPA. Только здесь доступны credentials магазина. Play отправляет AAB в production и сверяет трек. Apple загружает IPA, ждёт обработку, сверяет номер и отправляет версию на review. У обоих магазинов остаётся внешняя модерация. При частичном успехе сверить статус магазинов и запускать только оставшуюся платформу с новым номером. Re-run закрыт.

### Настройка credentials

| Где | Что готовить |
|---|---|
| Secret Manager проекта `ibreviaryby` | `PROD_ANDROID_KEYSTORE_BASE64`, `PROD_ANDROID_KEYSTORE_PASSWORD`, `PROD_ANDROID_FIREBASE_JSON_BASE64`, `PROD_CODEMAGIC_API_TOKEN`. Использовать действующий production PKCS#12 с alias `upload` и одним паролем для key/store. SDK config сверять с `com.prayerbook.app` и production Firebase. |
| [mybrev / production](https://github.com/senddownrain/mybrev/settings/environments/24742952230/edit) | `PROD_PLAY_JSON_BASE64`, `PROD_ASC_ISSUER_ID`, `PROD_ASC_KEY_ID`, `PROD_ASC_PRIVATE_KEY_BASE64`. |
| [mybrev / Actions variables](https://github.com/senddownrain/mybrev/settings/variables/actions) | `PROD_CODEMAGIC_APP_ID`, `PROD_IOS_PROFILE_NAME`, `PROD_IOS_SIGNER_SHA256`. |
| [ibreviarybyapp / production](https://github.com/senddownrain/ibreviarybyapp/settings/environments/31283259862/edit) | Для сохранения Android Cloud Build скопировать три `PROD_ANDROID_*` из исходных материалов с теми же именами. Если нужны старый beta release или APK, разместить здесь их четыре `ANDROID_*` и `GOOGLE_PLAY_SERVICE_ACCOUNT_JSON_BASE64` с прежними значениями для тестового приложения. |

- Secret Manager API включён в `ibreviaryby`. Точный principal подписания — `principal://iam.googleapis.com/projects/344097781816/locations/global/workloadIdentityPools/prod-release/subject/mobile-sign`. У него есть `roles/secretmanager.secretAccessor` на три Android-секрета по отдельности, чтение metadata существующего `PROD_BUCKET` и создание объектов только с префиксом `v2/` и суффиксом `/store.tar`. Прямой запрос вставки использует `ifGenerationMatch=0`. Для чтения архива job доставки переиспользует право `prod-publisher` на `v2/`.
- Android Firebase config получен из Firebase API, проверен по App ID и ограничен записью `com.prayerbook.app`. Секреты keystore и пароля пока без версий. До заполнения открыть PKCS#12 с исходным паролем, сверить alias `upload`, наличие приватного ключа и SHA-256 сертификата с пином в коде. Передать base64 PKCS#12 и пароль как отдельные версии через CLI/API без вывода значений. После изоляции Codemagic создать `PROD_CODEMAGIC_API_TOKEN` и назначить тому же WIF subject доступ только к этому секрету. Проверить реальные права подписания в build-only запуске до включения доставки.
- Для доставки Play использовать аккаунт с доступом к `com.prayerbook.app` и разрешением выпуска в production. В Play Console сверить production upload certificate с SHA-256 в `mobile_production.py`. Сертификат Play App Signing относится к распространяемым APK. Для Apple использовать права App Manager, достаточные для загрузки, изменения версии и отправки на review. Проверить авторизованное чтение треков и builds, а права записи сверить в консолях. Проверка записи реальной публикацией в этот этап не входит.
- Codemagic должен исполнять build-only production с существующим Apple Distribution и отдельным production App Store profile. Проверить срок профиля, App ID `QYGFV6QH5U.com.prayerbook.app`, App Attest и пару сертификат/приватный ключ. Установить доступ к группе и signing identities так, чтобы DEV token, DEV app и сборка произвольной ветки не могли получить production материалы или использовать интеграцию с правами на production App Store Connect. Проверки в YAML и Python действуют для доверенного кода. Если доступ через изменяемый DEV YAML или общий API token нельзя исключить на стороне Codemagic, iOS V2 остаётся выключенным. Секреты отправки в магазин не передаются в build-only job.
- DEV Team API Key имеет доступ по роли ко всем приложениям команды. Для DEV TestFlight использовать Individual API Key пользователя с доступом только к `by.mybrev.testflight2026` и правом загрузки сборок. Codemagic продолжает подписывать IPA существующим профилем. В DEV Fastlane и проверке готовности разрешить отсутствие issuer ID для Individual API Key. До замены подтвердить с новым ключом доступ к DEV и отказ к production по известному App Store Connect ID, затем снять Team API Key из DEV окружения и проверить legacy-интеграцию Codemagic `MyBrev App Store Connect`. Старый ключ хранить вне DEV. Production-ключ доступен только в `mybrev/production`. Дополнительный CI approval не требуется. [Apple API keys](https://developer.apple.com/help/app-store-connect/get-started/app-store-connect-api/) · [Fastlane API key](https://docs.fastlane.tools/actions/app_store_connect_api_key/)
- Перенос выполнять из исходных файлов или защищённого хранилища через stdin команды `gh secret set NAME -R OWNER/REPO --env production`. GitHub API выдаёт имена и даты, payload не возвращает. Три старых `APP_STORE_CONNECT_*` сейчас не читаются Actions в мобильном репозитории. Для V2 установить `PROD_ASC_*` в `mybrev/production` из подтверждённого production ключа. Проверить, что тестовые Play и ASC credentials не дают production прав.
- Перед согласованием удаления восьми repository secrets подтвердить потребителей на `main`, проверку подписи и авторизованное чтение магазинов с заменой. Сверить секреты legacy Cloud Build после смены его environment и сохранить исходные данные для восстановления. Пока repository secrets сохранены, разработчик с Write может использовать их из изменённого workflow. Production V2 держать выключенным до завершения переноса и проверки изоляции.

### Проверки перед включением платформы

- **Android** — проверить, что production PKCS#12 открывается с исходным паролем, alias `upload` содержит приватный ключ, а сертификат совпадает с текущим production upload certificate Play. Сохранить соответствующие версии в Secret Manager. Из `mybrev/production` нужен только `PROD_PLAY_JSON_BASE64`. Сверить production-права аккаунта и границы доступа legacy/DEV Play credentials. Проверить новый AAB, GCS и native smoke. Apple и Codemagic в Android-only запуске не участвуют.
- **iOS** — проверить build-only профиль и credentials Codemagic, запрет доступа к production из DEV и live readback с заменой ключа TestFlight. Из `mybrev/production` нужны `PROD_ASC_ISSUER_ID`, `PROD_ASC_KEY_ID` и `PROD_ASC_PRIVATE_KEY_BASE64`. Сверить права и native smoke. Android keystore и Play API в iOS-only запуске не участвуют.
