# Глебу · выпуск «Каталіцкі малітоўнік» с Mac

Результат сборки — один проверенный IPA и файл `release-evidence.json`. Этим же IPA сначала пользуется внутренний TestFlight, затем та же обработанная сборка выбирается для App Review. Сценарий использует схему `production`, конфигурацию `Release-production`, iOS 16+ и постоянный CDN V1 принятого Android 5.0.0+72. Для номера **iOS** ориентируйся на новую запись в App Store Connect.

## Что получить перед началом

| Где | Что нужно Глебу |
| --- | --- |
| У Жени | Утверждённый полный SHA из main **с этой инструкцией**, версия (предложена 5.0.0), свободный номер сборки. Отдельно согласовать загрузку в TestFlight и отправку на review. |
| Apple Developer | Команда `QYGFV6QH5U`, Identifiers → явный `com.prayerbook.app` с App Attest. В Profiles скачай действующий профиль для этой записи. Если профиля ещё нет, Account Holder или Admin создаёт App Store Connect distribution profile, выбирает этот App ID и **действующий** сертификат Apple Distribution. Дай профилю простое имя латиницей, например `Malitounik Production App Store`, скачай .mobileprovision. [Создание профиля](https://developer.apple.com/help/account/provisioning-profiles/create-an-app-store-provisioning-profile/) |
| Связка ключей Mac | В Keychain Access → My Certificates раскрой Apple Distribution команды. Под ним должен быть приватный ключ. При необходимости импортируй защищённый .p12 существующей identity из резервной копии владельца. SHA-256 виден в сведениях сертификата → Fingerprints. Если ключ остался только на другом signing host, владелец должен предоставить доступ к существующей identity. Один скачанный .cer для подписи недостаточен. |
| Firebase | В настройках проекта `ibreviaryby` → Your apps → iOS `com.prayerbook.app` скачать GoogleService-Info.plist. App ID `1:344097781816:ios:f87b56afc388c0e2fd8ecd`. Владелец также может передать проверенный plist защищённым каналом. Для просмотра App Check нужны права чтения. App Attest и DeviceCheck уже настроены по подтверждению владельца. |
| App Store Connect | Доступ к **«Каталіцкі малітоўнік»**. Developer с доступом к приложению может загрузить сборку. Для финальной отправки нужен App Manager, Admin или Account Holder. Женя готовит карточку и подтверждает момент публикации. [Загрузка сборок](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/) |

Храни .p12, профиль и plist вне checkout. Авторизация для Transporter выполняется на Mac. Пароль, токены и приватный ключ в переписку и Git не передавай.

## 1. Подготовить Mac и чистую копию

Установи полный Xcode 26 или новее с iOS SDK 26+, открой один раз и заверши установку компонентов. При нескольких Xcode выбери нужный в Xcode → Settings → Locations → Command Line Tools. Нужны Flutter **3.41.4**, Python **3.11+**, CocoaPods (в Podfile.lock записан 1.17.0), Git и Transporter из Mac App Store. Для Flutter можно скачать соответствующий stable SDK для архитектуры Mac и добавить его bin в PATH. [Flutter SDK archive](https://docs.flutter.dev/install/archive) · [Требования Apple](https://developer.apple.com/app-store/submitting/)

```bash
flutter --version
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version
python3 --version
pod --version
security find-identity -v -p codesigning
```

В Terminal выполни команды ниже из каталога, где ещё нет папки malitounik-ios-release. Они сохранят другие рабочие копии.

```bash
git clone --branch main https://github.com/senddownrain/ibreviarybyapp.git malitounik-ios-release
cd malitounik-ios-release
printf 'Полный SHA от Жени: '
read -r RELEASE_SHA
git merge-base --is-ancestor "$RELEASE_SHA" origin/main && git switch --detach "$RELEASE_SHA" && python3 -B tool/release/ios_mac.py
```

## 2. Собрать и проверить

Вставь в сценарий согласованный SHA, версию, свободный номер сборки, затем полные пути к plist и .mobileprovision (можно скопировать путь из Finder с Option–Command–C). Сценарий читает имя и сертификат профиля, проверяет срок, команду, App Attest, наличие приватного ключа в Keychain и Firebase ID. Сверь показанный SHA-256 с сертификатом в Keychain и введи `IPA`. При запросе macOS разреши codesign использовать существующий ключ.

Сценарий установит проверенный профиль для Xcode, получит зафиксированные зависимости, соберёт архив и экспортирует IPA локально. Проверка откроет **готовый IPA** и сверит подпись, entitlements, вложенный профиль, версию, bundle ID, Firebase, App Check, SHA исходников и режим доставки. При успехе последняя строка укажет на `build/production-ios-<версия>-<номер>-<SHA8>/`. Работай только с IPA **из этого каталога**. Для контрольной сверки выполни `shasum -a 256 "/полный/путь/к/файлу.ipa"` и сравни с `artifactSha256` в отчёте. Передай Жене отчёт, версию и номер сборки.

Если программа остановилась, воспользуйся сообщением в Terminal:

- **HEAD / checkout** — повтори шаг 1 в новом каталоге с согласованным SHA. Сохрани предыдущий checkout и результаты.
- **Firebase plist** — скачай plist именно по App ID из таблицы.
- **Certificate / private key / profile** — разблокируй login keychain, проверь пару ключа, срок профиля, команду, App ID и App Attest. Если профиль устарел, администратор создаёт отдельный профиль для production с тем же сертификатом.
- **SDK / Flutter / Pods** — сверь версии из шага 1. При первой установке CocoaPods с ошибкой устаревших индексов выполни `pod repo update` и повтори в чистой копии. При ошибке export сохрани журнал Xcode и последнюю ошибку. Для отправки требуется итоговый отчёт успешной проверки.

## 3. TestFlight и приёмка на настоящем iPhone

1. Получи разрешение Жени на загрузку. Открой **Transporter**, войди в команду приложения, добавь проверенный IPA, нажми **Deliver**. Дождись обработки в App Store Connect → «Каталіцкі малітоўнік» → TestFlight. Сверь версию и номер. При вопросах по шифрованию используй согласованную декларацию приложения. Если Apple уже приняла этот номер и требуется пересборка, согласуй следующий.
2. В **Internal Testing** добавь обработанную сборку в группу и пригласи пользователя App Store Connect с доступом к приложению. На физическом iPhone установи её через TestFlight. Под иконкой должно быть **«Малітоўнік»**, в карточке App Store — **«Каталіцкі малітоўнік»**. Проверь номер сборки и одновременную установку с MyBrev Test.
3. Открой приложение онлайн. Проверь календарь и переход на другую дату, чтения, молитву и поиск. Проверь, что тур и контекстные подсказки скрыты, а в настройках отсутствует ручной запуск тура. Добавь личную закладку и измени размер шрифта. Подключи iPhone к Mac, открой Console.app → iPhone → Start, включи информационные сообщения, затем перезапусти приложение. Ищи `[ContentReleaseV1] activated` при первом обновлении и `[AppCheck] iOS production token available: true` при запуске. Зафиксируй модель, iOS, время, версию, результат и активированное поколение. Сообщение о токене выводит только результат проверки. Если проверка офлайн вернула false, повтори запуск с сетью.
4. Включи авиарежим, полностью закрой и открой приложение. Проверь загруженные тексты, календарь, закладку и шрифт. Верни сеть, перезапусти и повтори чтение. В Firebase → App Check → APIs проверь verified requests к используемому Firebase API за время прогона. Публичный CDN обслуживается отдельно. При общем трафике доказательством получения токена на этом устройстве служит его запись в Console. Если токен или поколение подтвердить не удалось, зафиксируй, какой шаг не прошёл, и отложи отправку на review. [Метрики Firebase](https://firebase.google.com/docs/app-check/monitor-metrics)

## 4. Отправить проверенный build в App Review

После приёмки и разрешения Жени открой **Apps → Каталіцкі малітоўнік → App Store → iOS App → версия 5.0.0** (создай версию, если её ещё нет). В разделе **Build** выбери тот же номер из TestFlight. Сверь с Женей обязательные скриншоты, описание, возрастной рейтинг, App Privacy, URL поддержки и privacy policy, export compliance, контакты и инструкции для review. Если Connect показывает предупреждение о privacy manifest или SDK, передай Жене точный код и текст. В **Version Release** выбери ручной выпуск. Нажми **Add for Review**, проверь состав отправки и затем **Submit for Review**. После одобрения владелец отдельно подтверждает **Release This Version**. [Отправка на App Review](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-app/)
