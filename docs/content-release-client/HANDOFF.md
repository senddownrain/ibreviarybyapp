# G3 · Flutter Content Release V1 · HANDOFF для G7

Draft PR [#191](https://github.com/senddownrain/ibreviarybyapp/pull/191), ветка
`architecture/flutter-content-release-client`. База Flutter main
`7c3333d5e36fcee0d68e42f7a1cc90997292633a` включает #192. Содержимое файлов
подготовки мобильного релиза совпадает с #192. Режим по умолчанию — `legacy`.
Для V1 используются `--dart-define=CONTENT_DELIVERY_MODE=release-v1` и
`CONTENT_RELEASE_V1_ROOT`.

| Пин | Значение |
| --- | --- |
| Publisher Web #370 | `9c7174b73eb9b75c6535eb9766376b035ff31390` |
| C2 | `c2.1-4` |
| G1 #367 | `b854969020e4ec9ede24a744969974cae282aac3` |
| Fixture import, общий с G2 | `163fc9b470af1ca09628929c8559aaf4fc199351` |
| SHA-256 `SHA256SUMS` | `485b13c2008668f66fbdd7d570cdd5cc2d694349706fc1cfc4b0069970f1e5fd` |
| Профиль | A, schema 1, Codec 1, liturgy data 1 |

[CLIENT_CONTRACT G1](https://github.com/senddownrain/mybrev/blob/b854969020e4ec9ede24a744969974cae282aac3/docs/content-release-client-fixtures/CLIENT_CONTRACT.md) ·
[HANDOFF G1](https://github.com/senddownrain/mybrev/blob/b854969020e4ec9ede24a744969974cae282aac3/docs/content-release-client-fixtures/HANDOFF.md)

## Клиент

- Перед активацией Dart проверяет полный инвентарь слотов period day.
  Пары строк и чисел сохраняются в исходном виде. Канонический ID известного
  периода занимает слот и без period-селектора. Конфликт слотов, другой слот
  в period-селекторе канонической записи и retired canonical ID отклоняются.
  Остальные retired days и Proper доступны по ID и исключены из lookup.
- Реестр публичных полей сгенерирован из `schema.mjs` финального #370.
  `positive-v1` устанавливается с production guard. Проверены 20 запросов
  lookup, ссылки чтений на days и Proper, отсутствие недели, явная неделя
  `null`, nullable-поля плоских и структурированных чтений и их альтернатив.
  Штатные адаптеры продолжают выбирать даты, ранги, тексты и чтения.
- После проверки совместимости manifest клиент получает объекты, повторно
  проверяет длину и SHA даже для сохранённых объектов и сверяет lookup и
  `contentVersion`. B9 staging/READY/commit переключает поколение атомарно.
  Компенсация с новым seq переиспользует объекты по SHA. При отказе читается
  предыдущее полное поколение или встроенный пакет.
- V1 обновляет 13 публичных коллекций через HTTP. Публичный каталог и ревизия
  тегов читаются из одной V1-генерации, без Firestore list, marker get и
  обмена App Check в этом пути. Отдельные сервисы Firebase, защищённый доступ
  и legacy-обновления остальных коллекций сохраняют штатные пути.
- Flutter не запрашивает ни один молитвенный alias. Три alias-вектора
  проверяют формат и проекцию отдельно от обновления Flutter. Корневой
  legacy URL и V1 URL проверяются на стороне Hosting в G7.

## Проверенный корпус

Локальный вход `verified-public-projection.json` имеет SHA-256
`1b9267917bda36d5d02b2d3f8b27c5618cb6293db0a5375f95e5347b5c0105e3`.
Проверенные данные, оба полных алиаса и заново упакованные объекты
хранятся вне Git. Локальный loopback-сервер использовал 150 шардов и один
объект lookup. Dart VM прочитал их через production HTTP transport и записал
через Hive. Сверены число записей и digest всех 13 коллекций.

| Артефакт | SHA-256 / digest | Размер / состав |
| --- | --- | --- |
| Manifest A | `d014907c0af3e86a710a40d66c2fee9186acdcd92746d4858aac37dc7df4a989` | 150 шардов |
| `contentVersion` A | `11d53edc48759ca00a57d76652ececc670c68c7bf15f3ffaba4c4de9cc971ac8` | 267 Proper, 821 чтение |
| Lookup | `eca63e7943de0826569fcc8e5e2671121d18394378f4d4aaad35462273ddbb92` | 1 824 селектора, 2 663 связи, 360 period slots |
| `/content-release/v1/public-prayers-v1.json` | `809eb7867387764a7ca15e1e38d172614e103bef2f36acfbbb0168b50d04c418` | 3 520 876 Б, 433 молитвы, 31 категория |
| `/public-prayers-v1.json` локального baseline | `8aea09f2a7f4fbd6b6a8a457aaa124933d96d750547756d35d085e33ac37def5` | 3 558 239 Б, 436 молитв, 31 категория |

1 480 сравнений охватили каждый день 2026 года и пять выборочных дат
2024–2050 в четырёх диоцезиях. Для каждой пары сверены ранги, порядок
вариантов Office и чтений со штатными адаптерами Web. Сборка текста
Hours и Common-варианты сверены с прямым локальным импортом той же
проекции в Dart. Утверждённые исключения подтверждены для 24 Proper,
лагишинского чтения и трёх молитв. У чтения Баболі проверены сохранённая
ссылка и её действующая витебская пара.

Для воспроизведения подставить локальный Web checkout на #370 с
установленными зависимостями и путь закрытого файла корпуса.

```powershell
$env:G3_VERIFIED_PROJECTION = '<outside-Git>/verified-public-projection.json'
node tool/content_release_v1/pack_verified_corpus.mjs '<web-370-checkout>' $env:G3_VERIFIED_PROJECTION
flutter test --no-pub -j 1 test/content_release_v1_verified_corpus_test.dart
```

## Проверки

- `dart format` применён к изменённым файлам. `flutter analyze --no-fatal-infos`
  завершился без ошибок и предупреждений. 34 сообщения уровня info находятся
  в файлах вне изменений G3.
- Целевые наборы V1 — 116/116. Проверены 371 SHA-256 и 54 overlay-вектора.
  Через VM HTTP прошли обе цепочки N → N+1 → N+2, `positive-v1`, оба
  начальных состояния `lookup-missing` и сценарии gzip, redirect, HTML,
  truncation и лимита ответа. Целевые наборы V1
  добавлены в штатный [Flutter PR checks](../../.github/workflows/flutter-pr-ci.yml).
- Регрессии — 118/118. Пройдены B9 и офлайн-кэш, ограничения Firestore
  и выбор App Check, bootstrap #192, выбор чтений и обновление Ordo,
  контракт «Налады», Prayer Formatting, Reader и защищённый доступ.
- Chrome visual smoke на `http://localhost:5237/` через штатный
  `tool/prayer_formatting_smoke.dart`. Проверены светлая и тёмная темы,
  панель шириной 320 px, шрифт 180%, прокрутка и переход по внутренней ссылке.
  Снимки просмотрены и сохранены в [audit-evidence/g3-final](../../audit-evidence/g3-final).
- Chrome 158.0.8127.108, V1 HTTP и IndexedDB на синтетическом profile A —
  17/17. В 16 прерываниях браузер восстановил 11 целых поколений N
  и 5 целых N+1, смешанных поколений 0. Повтор завершился в каждом
  случае. Восстановление READY и отбрасывание незавершённого staging
  проверены отдельно. Компенсация установилась с 0 загрузок объектов.
  Квитанция в [chrome-acceptance.json](chrome-acceptance.json).
- **Native device acceptance — NOT TESTED.** Android/iOS-эмуляторы,
  устройства и store builds остаются за пределами этого прогона.
  Перед мобильным релизом нужен отдельный native smoke с реальным устройством.
- Production reads/writes 0/0. Deploy 0. PR остаётся Draft.

## G7

Закрепить точный HEAD Draft PR #191 и проверку CI этого SHA. Зафиксировать
readback одной версии Hosting для pointer, manifest, immutable-объектов и
обоих URL каталога. Сверить V1 alias с проекцией, а корневой legacy alias и
ранее опубликованные immutable-объекты — с baseline выбранной версии
Hosting. Квитанция корпуса выше относится к защищённому локальному снимку.
