# BIBLE-02M

Основа Flutter — develop c4fe1fdb6fa38bf2910ef14feda210fdf28adddc. Контракт mybrev — 5c270a219f852de16b10060345d62ca76136902b. Скрипт verify-01K.py подтвердил пять из пяти зафиксированных документов.

## Интерфейсы

| Получатель | Вход и API |
|---|---|
| 02C | BibleRepository.ensureEdition(versionId, seedSha256), loadedSeedSha256(versionId), getChapter(versionId, bookId, chapter, seedSha256: expected). Отпечаток — SHA-256 исходных gzip-байтов одного перевода. Строгое чтение запрашивает только один перевод. Принятая новая версия должна возвращать прежнее или новое издание по точному отпечатку. При недоступной редакции результат пуст, а openBiblePlanPart возвращает диагностику. |
| 02A, 04N | loadBiblePlanCorpusIndex(canonicalIndexBytes, expectedCorpusSha256: digest), затем loadBiblePlanCatalog(catalogBytes, corpus: index, expectedCorpusSha256: digest). Каталог открывается целиком. Встроенный пустой каталог запрещён. Режим approvedArchive предназначен для уже подтверждённого пустого выпуска. Проверка дескриптора, внешнего хеша каталога и согласованной активации остаётся у вызывающей стороны. |
| 02S | ValidatedBiblePlan содержит canonicalBytes, planSha256, schemaVersion, locale, bookIdScheme, bookIdsByVersion и corpusSha256. restoreBiblePlanSnapshot проверяет сохранённые байты, два закреплённых отпечатка и ссылки. Для позиции используйте planId, revision, dayId, readingIndex, version и partIndex. Индексы чтения и части с нуля. |
| 03R | ValidatedBiblePlan.partsFor(dayId, readingIndex, version) возвращает упорядоченные BiblePlanPart с фактическими номерами. openBiblePlanPart(part) проверяет редакцию и диапазон через BibleRepository.getChapter и возвращает точные BibleVerse. |
| 04V | BiblePlanIssue.toJson() выдаёт code, path, severity и известные координаты planId, dayId, readingIndex, version, partIndex, bookId, chapter, firstVerse, lastVerse. Порядок ссылок соответствует входу, bel перед ru. Тестовые векторы в test/bible_plans/catalog_test.dart. |

Разрешённые 16 пропусков ККББ и блокирующая диагностика полноты в прежних Дан 3 и Пс 119 привязаны к SHA индекса 01K. При новом SHA 02C добавляет отдельные результаты сверки разрывов. Старый индекс сохраняется для снимков с прежним корпусом. Пустое место ru Пс 114,9 диагностируется по фактическому номеру.

## Воспроизведение индекса

```powershell
dart run tool/bible_plans/build_index.dart assets/bible_seed_bel.json.gz assets/bible_seed_ru.json.gz tool/bible_plans/reference-01k.json.gz
```

| Значение | Байты | SHA-256 |
|---|---:|---|
| Логический индекс JCS | 257 592 | a78e56f9baf1f819775ad350821879b582111ecf45c84adcf7ccbed3b4b8af00 |
| Файл reference-01k.json.gz | 6 615 | 280cbf427f209b882883a12089e4f9291a906e5e5538ad3af0de279a8efae6ea |
| bookIdsByVersion JCS | 237 | 68429b1179268303f638f51d6f20d29d5733c2e46e06222581f26db685ccb06b |

Индекс содержит только seedSha256, идентификаторы книг и последовательности глав с массивами numbers и empty. SHA корпуса относится к декодированному JCS. В Flutter assets индекс подключает 02A при упаковке принятого выпуска.

## Проверки

- C01–C16 прошли на обоих seed. Синтетический каталог — 510 байт и SHA-256 c018169aa8e3c152d56cea2d8fc13ec885e442a5933c2322e1be2fe71ee8ae36. Разрешённый архив — 322 байта и SHA-256 3fd04715b5a402eb60b06b98e67df744e5a7125bf933d3a66e2b42ea0a2837ff.
- Для прогона V3 задайте BIBLE_PLAN_V3 как путь к неизменённому bible_plans_v3_draft.json и выполните flutter test test/bible_plans/catalog_test.dart. BIBLE_PLAN_V3_REPORT задаёт необязательный путь машинного отчёта. Исходный SHA 326959fe66c2a19aad7db182a064a7866c95da852c7f0a822091b1ec906987d5, JCS SHA 6aeed1789b52f1c866f449f30a3ff14662fb28a005493435e7a7d5216fd671d6.
- V3 проверен целиком. 7 планов, 856 дней, 2 106 исходных чтений, 2 106 частей bel и 2 108 ru. 51 вхождение NUMBER_GAP, 4 блокировки. Каталог отклонён целиком. JavaScript-проверка по gzip из mybrev и его JCS воспроизвела индекс побайтно и все координаты диагностик V3. Собственная реализация 04V проверяется в её отдельной ветке.

| Код | План | День | Часть |
|---|---|---|---|
| EDITORIAL_HOLD | bible-365-malitounik | d267 | bel dn 3 |
| EMPTY_VERSE | bible-365-malitounik | d283 | ru ps 114,9 |
| EDITORIAL_HOLD | bible-365-malitounik | d291 | bel ps 119 |
| EDITORIAL_HOLD | legacy-beginners-52-weeks | d345 | bel dn 3 |

Согласование редакции, атрибуции и выпуск требуют отдельного решения. V3 использовался локально.

## Корпус после 02C

Планы собраны на исправленных текстах. Индекс `reference-02c.json.gz` — corpusSha256 bedd0b35dc24870f460e324844778d1b0a8b840491eb73bf18caaa0530492d06, 257 881 байт JCS. От индекса 01K отличаются только bel Пс 119, bel Дан 3 и ru Пс 114. Прежний индекс остаётся эталоном диагностик V3. Каталог содержит «З Марыяй да Езуса» и «Біблія за год», SHA-256 936a71efa56776902071a99be0a5225d4299388cb4ac7988fd761072f4167297.
