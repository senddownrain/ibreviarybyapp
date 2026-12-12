# Production-сборка «Каталіцкі малітоўнік»

Состояние и допуски описаны в [MOBILE_RELEASE_READINESS.md](MOBILE_RELEASE_READINESS.md). Test-доставка описана в [RELEASE_BETA.md](../RELEASE_BETA.md).

## Утверждение сборки

Зафиксировать полный SHA согласованного коммита, marketing version, номер сборки, flavor `production`, transport `legacy` и назначение. Кандидат Android — `5.0.0+72`. Перед сборкой проверить максимальный versionCode во всех треках и App Bundle Explorer существующей записи `com.prayerbook.app`. Для iOS согласовать номер сборки после проверки новой записи App Store Connect. Для исходников после изменения транспорта повторно подтвердить, что выбран Legacy.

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

При отсутствии production-ключа владелец или администратор открывает **Play Console → App integrity / Play App Signing → Upload key** и подтверждает процедуру сброса upload key. После отдельного согласования он предоставляет Google публичный сертификат нового upload key. После подтверждения сброса сверить новый SHA-256 и обновить pin в Gradle и верификаторе артефакта одним PR. Pin относится к upload key. Сертификат APK, выдаваемого Google Play, сверяется отдельно с App Signing Key.

Прямой production APK в R3 не предусмотрен. Перед отдельной доставкой APK требуются подтверждение сертификата для обновления старой установки, совместимости канала с Play Integrity и успешный smoke обновления на реальном устройстве.

## iOS archive и IPA

1. Владелец подтвердил явный App ID `com.prayerbook.app` в команде `QYGFV6QH5U`, capability App Attest и новую запись App Store Connect. Для production App Store provisioning profile выбрать этот App ID и действующий Apple Distribution сертификат команды из текущей TestFlight-инфраструктуры. У сертификата должен быть доступный приватный ключ на подписывающем Mac. Отдельный профиль production позволяет использовать ту же подписывающую identity с другой записью. [Сертификаты Apple Developer](https://developer.apple.com/help/account/certificates/certificates-overview) · [Создание App Store-профиля](https://developer.apple.com/help/account/provisioning-profiles/create-an-app-store-provisioning-profile)
2. Использовать production plist регистрации `1:344097781816:ios:f87b56afc388c0e2fd8ecd`. Сохранить его как игнорируемый `ios/Runner/GoogleService-Info-Production.plist` либо задать `PROD_IOS_FIREBASE_PLIST` с абсолютным локальным путём. Для команды `QYGFV6QH5U` владелец подтвердил регистрацию App Attest и DeviceCheck. Flutter сохраняет App Attest с fallback на DeviceCheck.
3. На Mac задать `PROD_IOS_PROFILE_PATH` (абсолютный путь к скачанному production `.mobileprovision`), `PROD_IOS_PROFILE_NAME` и `PROD_IOS_SIGNER_SHA256` существующего одобренного сертификата. Импортировать этот профиль в Xcode. Проверить локальный профиль и наличие соответствующей пары сертификат/приватный ключ в keychain ещё до получения Firebase plist.

   ```bash
   bundle exec fastlane ios check_production_signing
   ```

   При отсутствии Bundler ту же проверку выполняет `python3 tool/release/mobile_production.py check-ios-signing`. Если identity доступна только в Codemagic, сверить её в **Team settings → Code signing identities** и подготовить отдельный production profile для этой identity. Повторно использовать существующий сертификат только после сверки отпечатка и подписывающей среды. Локальный signing lane использует уже установленную identity. [Codemagic iOS code signing](https://docs.codemagic.io/yaml-code-signing/signing-ios/)

4. Для сборки использовать Mac с Xcode 26+ и iOS SDK 26+. Создать игнорируемый `ios/Flutter/ProductionSigning.local.xcconfig` либо передать его абсолютный путь через `PROD_IOS_SIGNING_XCCONFIG`. Добавить:

   ```xcconfig
   MYBREV_PROD_PROFILE = <имя production App Store profile>
   ```

5. Задать `PROD_IOS_EXPORT_OPTIONS` с абсолютным путём к локальному ExportOptions.plist. Использовать `method=app-store-connect`, `destination=export`, `signingStyle=manual`, `teamID=QYGFV6QH5U`, `signingCertificate=Apple Distribution` и `provisioningProfiles` с отображением `com.prayerbook.app` на то же имя профиля. iOS-фаза сборки и проверка IPA проверяют provider, подпись, entitlements и identity. Сохранить `build/ios/archive/*.xcarchive` локально вместе с dSYM по правилам владельца.

   ```bash
   python3 tool/release/mobile_production.py build ios --sha "$APPROVED_SHA" \
     --flavor production --version 5.0.0 --build-number "$IOS_BUILD" \
     --transport legacy --destination app-store-connect --out "$RELEASE_OUTPUT/ios"
   ```

## Ручной workflow GitHub

После вливания PR выбрать **Build mobile production artifact** на `main`, платформу и полный утверждённый SHA из истории `main`. Назначение — `play-internal` или `app-store-connect` соответственно. Linux preflight проверяет, что замороженный коммит есть в истории `main` и содержит инструмент сборки. Подписывающая машина должна принадлежать владельцу и иметь Bash, Python, Flutter и инструменты выбранной платформы. Настроить одноимённые GitHub Environments `mobile-production-android` и `mobile-production-ios` с доступом из `main` и ручным подтверждением. Использовать одноразовый runner, допущенный только к доверенному release workflow, с меткой `mobile-production-<platform>-<run_id>`. У этого публичного репозитория не должно быть постоянно доступного signing runner с ключами. Если инфраструктура не позволяет ограничить доступ к runner, использовать локальные команды выше. [Рекомендации GitHub для self-hosted runners](https://docs.github.com/actions/hosting-your-own-runners/managing-self-hosted-runners/about-self-hosted-runners)

Задать `MOBILE_PRODUCTION_OUTPUT` и production-параметры на машине владельца. Проверенный AAB или IPA и `release-evidence.json` сохраняются в локальном каталоге запуска. GitHub получает сводку проверки. Загрузка в магазины, выбор релизной группы, review и rollout выполняются отдельными действиями после согласования.

## Перепроверка и Android Internal Testing

Проверяемый файл можно передать команде `verify` вместо `build`, сохранив параметры кандидата и заменив `--out` на `--artifact /path/to/candidate.aab` или `--artifact /path/to/candidate.ipa`. Сверить SHA-256 с `release-evidence.json`. Провайдеры подтверждаются дополнительно на реальных устройствах. Метаданные AAB и IPA подтверждают конфигурацию сборки.

После разрешения владельца использовать **Internal Testing существующей записи `com.prayerbook.app`**. На устройстве изначально установить публичную `4.5.2+71` через Google Play. Перед обновлением создать синтетические настройки, избранное, собственную молитву, категорию и данные остальных доступных персональных функций. Записать версию и состояние, проверить их после повторного запуска. Обновить через Play без удаления или очистки данных. Сверить версию, установленный сертификат App Signing с Play Console, launch/upgrade offline и online, сохранность данных, повторный запуск и токен Play Integrity. Проверить устройство с 16 KB страницами, доступ к общим данным чтением и отсутствие непредусмотренных записей. Сбой миграции блокирует rollout до решения владельца. Для исправления уже установленной версии понадобится новый повышенный versionCode. [Google Play App Signing](https://support.google.com/googleplay/android-developer/answer/9842756)

## Production TestFlight

После разрешения загрузить проверенный IPA в новую запись App Store Connect `com.prayerbook.app` и выбрать её отдельную внутреннюю группу. На реальном iPhone подтвердить версию кандидата и имя приложения, запуск offline и online и получение действительного Firebase App Check токена. Для проверки выполнить read-only запрос из приложения и зафиксировать проверенный запрос в App Check metrics для production Firebase App ID. Сохранить время, номер сборки и результат без самого токена. Если доступно устройство, где App Attest не поддерживается, повторить сценарий для DeviceCheck fallback. Подтвердить совместную установку с MyBrev Test. После успешного native smoke и остальных проверок владелец отдельно утверждает отправку на review. [Apple TestFlight](https://developer.apple.com/testflight/) · [Firebase App Check metrics](https://firebase.google.com/docs/app-check/monitor-metrics)
