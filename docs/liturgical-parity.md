# Литургический контракт Web ↔ Flutter

Одна и та же дата, диоцезия и выбор празднования должны давать одно и то же
содержание в Web (`mybrev`) и в приложении. Оформление не сравнивается.

## Запуск

```bash
node scripts/parity/run.mjs --web ../mybrev --flutter ~/.cache/flutter-3.41.4/bin/flutter
```

Веб-движок выполняется на документах бандла этого приложения
(`assets/content`), поэтому расхождение означает разницу кода, а не возраста
данных. Firestore и сеть не используются. Диапазон: 2025–2035, четыре диоцезии.

## Что сравнивается

| Предмет | Тест |
|---|---|
| дата, период, неделя, псалтырная неделя, цикл, цвет, степень, основное празднование и альтернативы, переносы, особенности диоцезий, тома книг, первые / вторые Нешпары, Камплета | `ordo_parity_test.dart` (18 полей) |
| карточки Гадзін, выбор Proper / Common, подписи вариантов, источник и текст каждой сборки (хэш) | `hours_parity_test.dart`, `approved_office_parity_test.dart` |
| ссылки на чтения, экран чтений, варианты и циклы Мессы | `reading_references_parity_test.dart`, `lectionary_parity_test.dart` |
| выбор из нескольких чтений Гадзіны чытанняў | `reading_choices_test.dart` |

Паритет не доказывает правильность: обе платформы могут ошибаться одинаково.
Поэтому есть независимые эталоны `test/parity/golden_cases.json`
(`golden_cases_test.dart`; копия и тест в mybrev). Они посчитаны из общих норм
календарной арифметикой, без движков. Формулировки норм по печатным томам
повторно не сверялись.

## Когда что запускается

| Уровень | Где |
|---|---|
| каждый PR | прежние проверки `flutter-pr*.yml` / `ci.yml` |
| PR с кодом или контентом | `Liturgy guard` → полный набор тестов (Web `npm test`, Flutter `flutter test`) |
| PR и раз в неделю | паритет с актуальным `main` другой платформы, 2025–2035 |
| публикация контента | после обновления бандла выполнить `run.mjs` и приложить результат к PR |

Чтобы проверки стали обязательными, их нужно отметить в branch protection
(делает владелец репозитория).

## Как читать отчёт

Каждое расхождение содержит дату, диоцезию, поле или Гадзіну, значение Web и
значение Flutter. Для эталонов — ещё ожидаемое значение и правило. Полные
отчёты: `ORDO_PARITY_REPORT=1`, `HOURS_PARITY_REPORT=1` → `reports/`.

## Допустимые различия

`test/parity/known_differences.json`. У каждой записи есть причина, источник,
условие удаления и точное число случаев. Тест падает и когда случаев стало
больше или меньше. Не добавляйте запись, чтобы заглушить необъяснённое падение.

## Как добавить регрессионный случай

1. Сначала тест, который падает на ошибке (дата, диоцезия, Гадзіна).
2. Если ожидаемое значение следует из норм или проверенного источника —
   добавьте его в `golden_cases.json` **вручную** с названием правила, в обе
   копии файла. Не копируйте ожидание из вывода движка.
3. Если ошибка в отображении — widget/unit-тест той платформы, где она была.
4. Добавьте строку в таблицу ниже.
5. Тексты молитв ради теста не меняются; без подтверждённого источника
   отмечайте неопределённость.

## Известные классы ошибок

| Ошибка | Где закреплена (Flutter / Web) |
|---|---|
| цикл A/B/C после начала Адвэнту | golden `advent-start`; `liturgical_alternatives_test` / `liturgical-alternatives.test` (в Web main — после mybrev#340) |
| неверные первые Нешпары | golden `first-vespers-of-advent`; `liturgical_vespers_test`, `ordo_parity` / `liturgical-vespers.test` |
| антифон Magnificat / Benedictus | `advent_office_audit_test`, `liturgical_resolution_test` / `advent-benedictus.test` |
| двойное «Ойча наш» | `liturgical_alternatives_test` / mybrev#340 |
| доксология: нет или двойная | `doxology_bundle_test` / `psalmody-doxology.test` |
| крестик, звёздочка | `liturgical_html_test` / `liturgical-html.test` |
| повтор первой строки псалма | `psalm_opening_test` / `psalm-opening.test` |
| структура респонсория | `office_responsory_formatting_test`, `office_responsory_repeats_test` / `office-responsory-repeats.test` |
| потерянный памятный день | `reading_references_parity`, `juan_diego_optional_memorial_test` / `juan-diego-calendar.test` |
| приоритет воскресенья | `ordo_parity` / `ordo-spec-cases.test` |
| переходы периодов | golden; `ordo_parity` / `ordo-year.test` |
| том «Літургіі гадзінаў» (III вместо IV) | golden `ordinary-time-week-18`; `ordo_parity` |
| онлайн ≠ офлайн | `content_offline_test`, `lectionary_delivery` / `content-cache.test` |

## Открытые вопросы

Источники, причины и варианты решения — `docs/liturgical-open-questions.md`.

1. Опубликовать `templates` для Беззаганнага Сэрца (в коде есть запасной вариант).
2. «Год X:» перед антифоном Benedictus — показывать или скрыть.
3. Перенос 24 июня 2033.
4. Старые копии `textVersions` у 23 молитв.
5. Полное окончание коллекты в Гадзіне чытанняў.
