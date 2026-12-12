# Готовность мобильного production-релиза R3

Проверено 12 декабря 2026 г. Исходный `main` — `534f04c3c0584ac4693bd86f09b0b96b02078f2d`. Ветка — `codex/mobile-production-pipeline` в отдельном worktree. PR #188 и #190 влиты, PR #191 открыт на `8543eb8b91c256d83becc39495bf3e4dab56c733`.

| Платформа | Статус для store review | Блокеры |
|---|---|---|
| Android | **BLOCKED** | Новый Upload Key ожидает активации в Google Play. После активации нужны обновление pin, подписанный AAB и in-place smoke |
| iOS | **BLOCKED** | Проверка действующей Distribution identity и provisioning profile на Mac, подписанная сборка и получение App Check токена на реальном iPhone через production TestFlight |

Рабочие даты владельца — freeze 13–14 декабря, Android review с 14 декабря при готовности, iOS review 14–15 декабря, целевой релиз 21 декабря. Блокеры и сроки модерации определяют фактическую дату.

## Конфигурация

| Платформа | Flavor / scheme | Идентификатор и имя | Подпись и доставка |
|---|---|---|---|
| Android production | `production`, release | `com.prayerbook.app` · Каталіцкі малітоўнік | Production upload key, обязательный pin, Play App Signing, build-only AAB |
| Android test | штатный вариант без flavor, явный `playtest` при `MYBREV_ANDROID_STORE_FLAVORS=1` | `by.mybrev.playtest2026` · MyBrev Test | Существующие Fastlane и Alpha, прежние локальные debug-сборки |
| iOS production | `production`, `Release-production` | `com.prayerbook.app` · Каталіцкі малітоўнік | Команда `QYGFV6QH5U`, Apple Distribution, ручной профиль, build-only archive и IPA |
| iOS test | `Runner` | `by.mybrev.testflight2026` · MyBrev Test | Существующие Fastlane/Codemagic TestFlight и iOS CI |

| Регистрация | Firebase App ID | Конфигурация клиента | App Check |
|---|---|---|---|
| Android production | `1:344097781816:android:0abc7ca8ffe10c33fd8ecd` | Отдельный JSON, Dart читает native default app и сверяет ID | Play Integrity, зарегистрирован по данным владельца |
| Android test | `1:344097781816:android:92f6c24311cce114fd8ecd` | Штатный JSON и Dart options | Play Integrity |
| iOS production | `1:344097781816:ios:f87b56afc388c0e2fd8ecd` | Отдельный plist, Dart читает native default app и сверяет ID | Владелец подтвердил App Attest и DeviceCheck для `QYGFV6QH5U.com.prayerbook.app`. Flutter использует App Attest с fallback на DeviceCheck |
| iOS test | `1:344097781816:ios:e3feba9d3a782b7dfd8ecd` | Штатный plist и Dart options | Существующий App Attest / DeviceCheck |

Все четыре регистрации используют проект `ibreviaryby` (`344097781816`) и общую базу. Play Integrity связан с этим проектом. Указанная владельцем квота — 10 000 запросов в сутки. Проверка production требует физического устройства с соответствующим магазинным каналом. [Firebase App Attest](https://firebase.google.com/docs/app-check/ios/app-attest-provider) · [Firebase DeviceCheck](https://firebase.google.com/docs/app-check/ios/devicecheck-provider)

Production JSON и plist скачаны на рабочий хост через Firebase CLI в игнорируемые Git пути. Проверены project ID, project number, package или bundle ID и Firebase App ID каждого файла. Подписывающие хосты должны использовать те же регистрации.

## iOS signing

Владелец подтвердил регистрацию явного App ID `com.prayerbook.app` (`Malitounik iOS Production`) в Apple Developer команды `QYGFV6QH5U`, capability App Attest и новую запись «Каталіцкі малітоўнік» в App Store Connect. Существующая запись MyBrev Test сохранена. Apple Distribution сертификаты принадлежат команде. Действующий сертификат можно выбрать для отдельного App Store-профиля production, если настоящий сертификат действителен и на signing host доступна его пара с приватным ключом. На текущем Windows-хосте проверены конфигурации и документация. Конкретный сертификат, ключ и профиль должны пройти локальную проверку `fastlane ios check_production_signing` на подписывающем Mac. [Сертификаты Apple Developer](https://developer.apple.com/help/account/certificates/certificates-overview) · [Создание App Store-профиля](https://developer.apple.com/help/account/provisioning-profiles/create-an-app-store-provisioning-profile)

## Android signing и предупреждение Play

Проверены известные локальные Flutter и Web checkout в `Documents/GitHub`, рабочие копии проекта Codex, `StudioProjects`, известные проектные backups, ожидаемый каталог `~/.mybrev-release`, ссылки Gradle/Fastlane/Codemagic и имена GitHub Actions secrets. Репозиторий `senddownrain/ibrevapp` содержит Flutter-прототип с идентификатором `com.example.ibrevapp`. Имеющийся beta workflow относится к `by.mybrev.playtest2026`. Найден локальный стандартный debug keystore. Production keystore, доступный приватный ключ и публичный сертификат production для анализа алгоритма и срока действия на хосте отсутствовали.

Подтверждённые владельцем отпечатки из Play Console на 12 декабря 2026 г.

| Сертификат | SHA-256 | SHA-1 |
|---|---|---|
| App Signing, APK для пользователей | `4A:5B:30:48:D7:78:94:48:07:C0:B0:C1:5A:99:B5:B4:DD:0E:FA:16:C2:7B:AB:F5:A0:E4:7E:FB:BA:03:89:29` | `65:17:8B:9A:C4:18:B6:10:A2:57:CB:50:68:B3:C1:62:20:D0:D7:51` |
| Upload, AAB для Play Console | `4A:5B:30:48:D7:78:94:48:07:C0:B0:C1:5A:99:B5:B4:DD:0E:FA:16:C2:7B:AB:F5:A0:E4:7E:FB:BA:03:89:29` | `65:17:8B:9A:C4:18:B6:10:A2:57:CB:50:68:B3:C1:62:20:D0:D7:51` |

Новый Upload Key для AAB имеет SHA-256 `29:DA:49:91:1F:AE:C0:31:AD:FC:22:F0:57:51:26:94:E7:9C:EC:FD:C5:F6:4B:6A:99:AC:13:89:16:26:1D:6E` и SHA-1 `14:61:25:84:92:E3:A4:CE:14:4D:12:E7:44:00:13:6C:64:99:20:FA`. Активация запланирована на 14 декабря 2026 г. в 21:14 по времени Play Console. Сливать замену pin после подтверждения активации и сверки нового SHA-256 в Play Console.

Точный текст и срок предупреждения доступны владельцу. По отпечатку нельзя определить длину ключа, алгоритм сертификата, тип рекомендации Play или блокирует ли она именно этот релиз. Google указывает RSA ≥ 2048 для upload/custom signing key, 4096 бит для классических ключей Google и описывает отдельный переход на hybrid signing. Нужны экран предупреждения в Play Console и публичный DER/PEM текущего App Signing сертификата. Сброс Upload Key и upgrade App Signing Key — разные операции с разными последствиями для установленных приложений. [Google Play App Signing](https://support.google.com/googleplay/android-developer/answer/9842756)

**R3.2.** Владелец восстановил исходный ключ и подтвердил RSA-1024 и SHA1withRSA. Длина ключа ниже текущего требования Google Play для Upload Key и может объяснять предупреждение о стойкости. Точный текст Play Console и отпечаток публичного App Signing сертификата нужны для подтверждения. Отдельный RSA-3072 Upload Key с SHA256withRSA создан локально. Его публичный PEM сверён через keytool. Показанные в таблице отпечатки относятся к текущей конфигурации Play до активации нового ключа.

## Требования SDK

| Проверка | Состояние R3 | Срок / свидетельство |
|---|---|---|
| Android target / compile SDK | 36 / 36 из Flutter Gradle plugin 3.41.4 | Play требует target ≥ 36 для обновлений с 31 августа 2026 г. [Play target API](https://developer.android.com/google/play/requirements/target-sdk) |
| Android minSdk | 24 из Flutter 3.41.4 | Это нижняя граница установки кандидата. Сверить с опубликованной 4.5.2 и охватом API 23 и ниже в Device Catalog |
| Android 16 KB и native libraries | AGP 8.11.1, Gradle 8.14, NDK 28.2.13676358, JDK 17. Команда проверяет AAB alignment и ELF PT_LOAD всех упакованных arm64/x86_64 библиотек. Подписанный кандидат и работа устройства ещё требуют проверки | Google требует совместимость, текущая страница указывает 1 февраля 2027 г. как дату блокировки несовместимых обновлений. R3 проверяет совместимость до декабрьской поставки. [Android 16 KB guide](https://developer.android.com/guide/practices/page-sizes) |
| Xcode / iOS SDK | Подписывающий Mac должен использовать Xcode ≥ 26 и SDK ≥ 26 | Действует с 28 апреля 2026 г. С апреля 2027 г. Apple указывает SDK ≥ 27 и deployment target ≥ iOS 15. [Требования SDK](https://developer.apple.com/support/upcoming-requirements/requirement-20260428a/) · [Требования 2027](https://developer.apple.com/app-store/submitting/) |
| iOS deployment / signing | iOS 16.0 в проекте и Podfile. Production Apple Distribution, App Store provisioning, `appattest-environment=production` | Подписанный IPA и entitlements нужно проверить на Mac. [Flutter iOS release](https://docs.flutter.dev/deployment/ios) |

## Upgrade Android 4.5.2+71

Исходник, однозначно соответствующий опубликованным `com.prayerbook.app` и `4.5.2+71`, среди проверенных проектов не найден. В доступных Web-проектах встречаются `localStorage` и браузерные хранилища. Их связь с публичным APK не подтверждена. Текущий Flutter хранит пользовательские параметры и персональные данные в Hive. Имеющиеся миграции Flutter и B9 покрывают данные прежних Flutter-сборок, а соответствие ключей старого приложения остаётся неизвестным. Даже при сохранении Android sandbox при обновлении данные могут остаться в старом формате, который новый код не прочитает.

Владелец предоставляет старый исходник или точную ссылку на коммит, сведения о minSdk и способе хранения в опубликованной версии. До rollout проверить настройки, избранное, собственные молитвы, категории и другие доступные персональные функции через реальное обновление Internal Testing. Пустое состояние хотя бы одной заполненной функции требует оценки потери данных и согласования миграции либо иного решения.

## Проверки R3

- `dart format`, `flutter pub get --enforce-lockfile` и `flutter analyze --no-fatal-infos` прошли. Analyzer сообщил 34 существующих замечания уровня info. Целевые Firebase-тесты — 7, emulator App Check — 1, штатный release regression subset — 213. Все прошли.
- Gradle собрал ресурсы Google Services для штатных debug/release и явных playtest debug/release. Production отклонил отсутствующие credentials и доступный debug private key с чужим сертификатом.
- Новый GitHub workflow прошёл `actionlint`. Статически проверены Xcode project, схемы и checksum Podfile. Синтетические проверки подтвердили выбор production iOS plist, отклонение test plist и неподходящего сертификата профиля, а также различение ELF alignment 16 KB и 4 KB.
- Chrome visual smoke для R3 не требуется. Изменения касаются metadata launcher, сборки и Firebase bootstrap. Подписанные production AAB и IPA и фактический native smoke пока ожидают signing inputs. iOS provisioning, archive и export не проверялись на текущем Windows-хосте.

## Готовность инфраструктуры к merge

- Исходный R3 HEAD `67f9d407e305c29508f1b3ddc83b29e31c1e8e13` прошёл семь проверок GitHub, включая полный Flutter suite и неподписанную iOS-сборку схемы `Runner`. Его база `534f04c3c0584ac4693bd86f09b0b96b02078f2d` совпала с актуальным `main` при проверке R3.1. У B1 (#190) и C5 (#191) нет общих изменённых файлов с R3. У открытых #71 и #144 общий путь `lib/main.dart`. Если один из них войдёт первым, перепроверить startup Firebase при обновлении базы.
- Android production signing требует утверждённый Upload SHA-256 и доступный private key entry, а production Firebase подбирается по package и App ID. iOS production получает отдельный plist, сверяет App ID, использует ручную подпись и entitlement App Attest `production`. TestFlight, Android alpha и Debug остаются на своих entry points. Новый Codemagic workflow добавляет ручную сборку с проверкой SHA и существующей identity, используя тот же verifier и отдельный production profile.
- Статически проверены связь production scheme → Archive → `Release-production`, цель Runner, production bundle ID, signing settings и ресурсная фаза. Flutter 3.41.4 сопоставляет эту схему с `--flavor production`, который передаёт R3.1. Реальный `xcodebuild -showBuildSettings` и подписанный export ещё предстоят на Mac.
- Codemagic YAML проверен официальной схемой. Синтетически проверены параметры экспорта, отклонение чужого SHA и тестового plist, очистка временных файлов и команды keytool без фактической генерации. Существующие блоки Codemagic совпадают со штатными.
- В R3.2 воспроизведено единственное падение Liturgy guard на R3.1. Приглашение в тур занимало presenter после третьего нажатия стрелки. Фикстура проверяет профиль, который уже завершил тур, и требует ровно один показ после порога. Форматирование, целевой `flutter analyze` и 39 тестов календарных подсказок и тура прошли. Изменение ограничено тестом. Chrome visual smoke и native smoke для исправления фикстуры не требуются.
- Отсутствие credentials само по себе не блокирует merge инфраструктуры после обычного review. Без них production-сборка останавливается. Подписанный кандидат и store review зависят от действий владельца ниже. Первый build-only запуск с реальными credentials по-прежнему требует отдельного разрешения.

## OWNER ACTION перед review

1. **Android.** Подать в Play Console запрос на сброс Upload Key с новым PEM, дождаться активации и сверить SHA-256. Обновить pin, сверить максимальный versionCode, собрать подписанный AAB и получить разрешение на Internal Testing. Проверку миграции пользовательских данных вести в R4.
2. **iOS.** Предоставить production App Store profile для действующего Distribution сертификата команды. Проверить профиль и keychain на подписывающем Mac. Согласовать IPA и отдельно разрешить загрузку в production TestFlight новой записи. Подтвердить получение действительного App Check токена на реальном iPhone.
3. **Обе платформы.** После артефактной проверки пройти native smoke и подтвердить store readiness: заполненность существующей Android карточки и новой iOS записи на стороне владельца, возрастной рейтинг, privacy/data declarations, обязательные скриншоты, контакты review и доступ ревьюера, если он необходим. При разрешённой отправке выбирать утверждённый SHA, платформу и build number из проверенного отчёта. [App Store Connect upload](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/) · [App Review](https://developer.apple.com/app-store/review/)
