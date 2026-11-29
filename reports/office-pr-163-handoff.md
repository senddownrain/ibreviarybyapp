# Передача работы по PR 163 Літургія гадзінаў

Ветка **fix/office-cycle-rendering-2026-11-29** содержит исправления для перехода на литургический год B, оформления антифонов, отступов респонсориев и лишнего «Ойча наш.». В ветку влита `main` на `d4484ed`, включая параллельные изменения настроек, новэнн и экрана чтений. Продолжать работу в существующем черновике. [PR #163](https://github.com/senddownrain/ibreviarybyapp/pull/163)

## Исправления

- Benedictus и Magnificat выбирают вариант по метке A/А, B/В или C/С. Для I Нешпараў используется цикл наступающего дня по Ordo. Две позиции антифона используют один контроллер. Ручной выбор сохраняется при изменении настроек, а при переходе на другую дату снова применяется календарный цикл.
- Антифоны Закліку, псалмодии и евангельских песней используют цвет молитвенного текста и прежнее полужирное начертание. Коррекция красных HTML-обёрток применяется в рендерере антифонов. Литургические обозначения и знаки сохраняют цвет рубрик. Например, в собственных текстах свв. Мацвея, Вінцэнта и Тэрэзы исходная красная обёртка захватывает молитвенный текст вместе с обозначением.
- Отступ перед респонсорием зависит от предшествующего чтения и применяется также к заголовкам с библейской ссылкой. Отступ после заголовка составляет 12 dp. Реплики используют прежний межстрочный интервал без полей между абзацами.
- В просьбах удаляется только отдельная конечная формула «Ойча наш.» после выбора варианта. Составитель часа продолжает выводить канонический блок после просьб. Срабатывание есть в собственных текстах св. Андрэя и других святых, а также в общих текстах освящения храма. Исходный корпус и Firestore остались без изменений.

## Повторный запуск Flutter

Для PR используется Flutter 3.41.4 и Dart 3.11.1. В облачной среде они доступны через `source /workspace/cloud-setup/env.sh`. Flutter test и сервер Flutter Web требуют разрешения на локальные сокеты. Анализ в CI считает ошибки и предупреждения фатальными.

```bash
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed $(git diff --name-only origin/main -- '*.dart')
flutter analyze --no-pub --no-fatal-infos
flutter test --no-pub \
  test/advent_office_screen_test.dart \
  test/liturgical_alternatives_test.dart \
  test/liturgical_screen_smoke_test.dart \
  test/triduum_compline_test.dart \
  test/hours_regression_test.dart \
  test/office_responsory_formatting_test.dart \
  test/office_responsory_repeats_test.dart \
  test/office_reference_layout_test.dart \
  test/office_reading_reference_test.dart \
  test/office_collect_conclusion_test.dart \
  test/liturgical_visual_contract_test.dart \
  test/psalm_choir_html_test.dart \
  test/psalmody_html_modes_test.dart \
  test/liturgical_html_test.dart \
  test/liturgical_vespers_test.dart \
  test/content_offline_test.dart \
  test/ordo_content_update_test.dart
ADVENT_OFFICE_REPORT=/tmp/advent-office-audit.json \
  flutter test --no-pub test/advent_office_audit_test.dart
```

Аудит использует встроенные коллекции Hive, Ordo и сборщик часов. Он проходит по 11 688 сочетаниям даты и диоцезии и отдельно отмечает варианты текстов, I и II Нешпары, границы Адвента и совпадения в структуре. Наблюдения о повторениях требуют сверки с литургическим источником. Чередование К./Н., повтор антифона после песни и славословия отдельных псалмов предусмотрены чинопоследованием.

## Визуальная приёмка и выпуск

Запустить `flutter run -d chrome -t tool/advent_office_smoke.dart --web-port 5246`. Открывать `http://localhost:5246/?date=2026-11-29&hour=laudes&theme=light`. Поддерживаются параметры `theme=dark`, `theme=marian`, `scale=large` и `diocese`. В консоли Chromium `await adventOfficeScroll('РЭСПАНСОРЫЙ', 0)` прокручивает реальный экран до совпадения. Для длинных чтений выбрать оба респонсория по порядку, проверяя совпадения через `JSON.parse(adventOfficeText())`.

| Дата | Маршрут `hour` | Что фиксировать |
| --- | --- | --- |
| 28.11.2026 | `vespers` | I Нешпары Адвента, B, «Вось імя Пана прыйдзе здалёк» |
| 29.11.2026 | `laudes` | B, «Чувайце, бо не ведаеце», цвет текста и красные знаки |
| 29.11.2026 | `vespers` | II Нешпары, «Антыфона · 2 з 3» |
| 29.11.2026 | `lectionis` | Конец каждого чтения, заголовок и первые реплики обоих респонсориев |
| 30.11.2026 | `laudes`, `vespers` | Конец просьб, один «Ойча наш.», заключительная молитва |

Сохранить и просмотреть снимки в `audit-evidence/` на ширинах 360 и 390 dp, в светлой и тёмной темах, с обычным и увеличенным шрифтом. Проверить Android на устройстве или эмуляторе с близким к Samsung S23 профилем. В текущем облаке `flutter devices` показывает Chromium и Linux, Android SDK и KVM отсутствуют. Первый запуск Chromium через Flutter остановился из-за передачи размера окна двумя аргументами. Размер лучше задать после старта через DevTools.

После приёмки обновить описание PR фактическими результатами, снять Draft, дождаться зелёных GitHub Actions на текущем SHA и убедиться, что `main` актуальна. После слияния проверить `main` и запустить существующий workflow `MyBrev Android Beta Release` только с `android_track=alpha`. Версию, номер сборки и статус публикации брать из итогов шага Fastlane и сверять в Google Play Console. В этой сессии `gh api` получил `Forbidden` на `api.github.com`. Для запуска нужен доступ к Actions в GitHub или команда из другой среды с разрешённым API. [Workflow тестового выпуска](https://github.com/senddownrain/ibreviarybyapp/actions/workflows/beta-release.yml)
