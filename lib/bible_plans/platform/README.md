# BIBLE-02P · Приватное хранилище планов чтения

Контракт 01K закреплён в `senddownrain/mybrev@5c270a219f852de16b10060345d62ca76136902b`, документ `docs/bible-plans/LOCAL.md`.

## Вход для 02S

Инъецируйте `BiblePlanPrivateStorage`. На устройстве используйте
`const NativeBiblePlanPrivateStorage()`, в тестах передавайте
`FakeBiblePlanPrivateStorage` с явно заданным результатом. Вызывайте
`resolve()` до первого открытия бокса. `BiblePlanStorageReady` содержит
`path` и `encryptionCipher` для `Hive.openBox`. Используйте отдельные
имена боксов планов, явный путь, переданный шифр и `crashRecovery: false`.
Hive повторно использует открытый бокс по имени, поэтому имена принадлежат
только store планов. 02S владеет жизненным циклом боксов и сериализацией
записей.

При `BiblePlanStorageUnavailable` или ошибке Hive покажите недоступность
сохранения. Сохраните исходные файлы. Исключите сброс, открытие другой
копии, запись в Documents и переход на временный бокс. В Hive 2.2.3
неудачное открытие также завершает ошибкой внутренний future. При
интеграции обработайте оба пути ошибки без вывода пути, ключа или личных
данных в журналы. Тестовые Web-превью могут получать fake и хранить
синтетическое состояние в памяти.

## Нативный контракт

Канал `mybrev/bible-plans-private`, метод `resolve`, аргумент
`{'environment': 'default'}` или `{'environment': 'dev'}`.
Ответ содержит абсолютный `path` и 32 байта в `key`
(`Uint8List` в Dart). Ошибка `STORAGE` без деталей означает отказ
защиты. Каталоги называются `bible-plans-private-v1` и
`malitounik-dev-bible-plans-private-v1`.

Android создаёт каталог в `noBackupFilesDir`. Случайный ключ Hive
сохраняется в этом каталоге под ключом Android Keystore. При потере ключа
в каталоге с данными открытие останавливается.

Интеграция iOS ждёт принятой базы с #213. Регистрировать канал в
инициализации Flutter engine по принятому UIScene lifecycle. Использовать
отдельный каталог в Application Support. Перед возвратом пути установить
`isExcludedFromBackup` и прочитать атрибут обратно. Для ключа нужен
отдельный несинхронизируемый Keychain item с доступностью
`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` и изоляцией сред.
Привязать ключ к установке и сохранить отказ при отсутствии ключа рядом с
существующими данными.

## Нативная приёмка

Выполнять на изолированной установке через существующие GitHub Actions.
Android-проба находится в
`integration_test/bible_plan_private_storage_test.dart`. Она использует
`PRIEST_USE_EMULATORS=true` для синтетической конфигурации Firebase.
В существующем нативном окружении CI на одноразовой установке запустите
первый проход и повторите команду с
`--dart-define=BIBLE_PLAN_SMOKE_REOPEN=true`. Второй проход проверяет
маркер первого процесса. Оба APK должны иметь ту же подпись. Обычный
`flutter test -d <device>` удаляет APK при завершении.

```sh
flutter drive -d "$DEVICE_ID" --keep-app-running \
  --driver=test_driver/priest_access_driver.dart \
  --target=integration_test/bible_plan_private_storage_test.dart \
  --dart-define=PRIEST_USE_EMULATORS=true
```

На обеих ОС проверить регистрацию новых и прежних каналов, обновление
поверх прежней установки с синтетическими записями, перезапуск, раздельные
ключи и каталоги DEV, а также фактическое исключение из backup и переноса.
При исчезновении или недоступности ключа убедиться, что файлы сохраняются и
открытие не переходит на другой путь. Android-проба покрывает только
изолированную установку. Сценарий обновления и iOS требуют отдельной
приёмки.
