# «Мая Біблія» V1 — реальные скриншоты для визуальной приёмки

Все снимки сделаны с работающего Flutter-приложения (debug-сборка ветки
`feat/bible-personal-v1`) на iOS Simulator командой
`xcrun simctl io … screenshot` в момент, когда integration test держит кадр.
Ничего не ретушировано и не обрезано: видны системная строка, шапка и нижняя
навигация.

- Harness: [`integration_test/bible_personal_screens_test.dart`](../../integration_test/bible_personal_screens_test.dart)
- Запуск: [`scripts/bible_personal_capture.sh`](../../scripts/bible_personal_capture.sh)
  (сервер снимков [`scripts/bible_personal_capture_server.py`](../../scripts/bible_personal_capture_server.py))
- Код: коммит, к которому приложен этот README (см. PR); дата съёмки 2026-12-04.
- Окружение: Xcode 26.4, iOS 18.6 Simulator, Flutter 3.41.4.

**Данные.** Fixture вымышленный и существует только в harness: перед съёмкой
он очищает личные данные Бібліі и вылучэнні *тестового simulator*, затем
добавляет придуманные закладки (раздзел, верш, дыяпазон, несумежны набор),
три нататкі, вылучэнні всех четырёх цветов и историю за разные дни. Тексты
вершей — из встроенного корпуса Бібліі. Реальных личных данных нет.

```bash
# iPhone 16, светлая тема, 100 %
scripts/bible_personal_capture.sh ios <udid> main audit-evidence/bible-personal-v1/ios
# тёмная тема / 200 % (accessibility-large ≈ 1,95×) / узкий iPhone SE
xcrun simctl ui <udid> appearance dark
scripts/bible_personal_capture.sh ios <udid> dark audit-evidence/bible-personal-v1/ios-extra
xcrun simctl ui <udid> content_size accessibility-large
scripts/bible_personal_capture.sh ios <udid> large audit-evidence/bible-personal-v1/ios-extra
scripts/bible_personal_capture.sh ios <se-udid> narrow audit-evidence/bible-personal-v1/ios-extra
```

## Ключевые кадры для быстрой приёмки

| Что | Файл |
|---|---|
| Вход в reader | [ios/02-reader-entry-full.png](ios/02-reader-entry-full.png) |
| Overflow: вход, закладка и нататка раздзела | [ios/03-reader-overflow.png](ios/03-reader-overflow.png) |
| Selection toolbar | [ios/05-selection-multiple.png](ios/05-selection-multiple.png) |
| Главная «Мая Біблія» | [ios/08-personal-home.png](ios/08-personal-home.png) |
| Закладкі (раздзел, верш, дыяпазон, набор) | [ios/10-bookmarks-all.png](ios/10-bookmarks-all.png) |
| Редактор нататкі с клавиатурой | [ios/15-note-editor-keyboard.png](ios/15-note-editor-keyboard.png) |
| Вылучаныя вершы | [ios/19-highlights-all.png](ios/19-highlights-all.png) |
| Гісторыя | [ios/21-history.png](ios/21-history.png) |
| Тёмная тема | [ios-extra/dark-03-selection.png](ios-extra/dark-03-selection.png) |
| 200 % текста | [ios-extra/large-03-selection.png](ios-extra/large-03-selection.png) |

## Базовый комплект — iOS, iPhone 16 (393×852 pt, 1179×2556 px), светлая, 100 %

| № | Сценарий | Маршрут / действие | Файл |
|---|---|---|---|
| 01 | Reader после прокрутки: compact-dock, иконка «Мая Біблія» в шапке | `/bible?version=bel&book=jn&chapter=15`, прокрутка | [01](ios/01-reader-entry-compact.png) |
| 02 | Reader Full: шапка раздзела, вход и обычная навигация | тот же route, начало | [02](ios/02-reader-entry-full.png) |
| 03 | Overflow reader: «Мая Біблія», закладка и нататка раздзела | «⋯» | [03](ios/03-reader-overflow.png) |
| 04 | Выбран один верш: ссылка, 4 цвета, ластик, ×, 4 действия | нажатие на верш 11 | [04](ios/04-selection-single.png) |
| 05 | Выбраны вершы 14–16 | нажатия на 14, 15, 16 | [05](ios/05-selection-multiple.png) |
| 06 | Раздзел добавлен в закладкі, подтверждение с «Адмяніць» | «⋯» → «Дадаць раздзел у закладкі» | [06](ios/06-chapter-bookmarked.png) |
| 07 | Reader с сохранениями: вылучэнні, метки закладкі (12) и нататкі (9) | `…&verse=9` | [07](ios/07-reader-annotations.png) |
| 08 | Главная с данными: счётчики, последние закладкі, последняя нататка | иконка «Мая Біблія» | [08](ios/08-personal-home.png) |
| 09 | Главная без данных (чистая установка) | `/bible/personal` | [09](ios/09-personal-home-empty.png) |
| 10 | Закладкі всех видов | «Закладкі» | [10](ios/10-bookmarks-all.png) |
| 11 | Фильтр «Раздзелы» | сегмент «Раздзелы» | [11](ios/11-bookmarks-chapters.png) |
| 12 | Меню закладкі | «⋮» у Мацвея 5, 3.5.9 | [12](ios/12-bookmark-actions.png) |
| 12b | Змяніць назву | меню → «Змяніць назву» | [12b](ios/12b-bookmark-rename.png) |
| 13 | Новая нататка к вершам 4–5 | выбор 4, 5 → «Нататка» | [13](ios/13-note-create-verses.png) |
| 14 | Новая нататка ко всему раздзелу | «⋯» → «Дадаць нататку да раздзела» | [14](ios/14-note-create-chapter.png) |
| 15 | Редактор с открытой клавиатурой, «Захаваць» доступна | ввод текста | [15](ios/15-note-editor-keyboard.png) |
| 16 | Список нататак: ссылка, цитата, назва, превью | `/bible/personal/notes` | [16](ios/16-notes-list.png) |
| 17 | Нататка целиком с действиями | нажатие на нататку | [17](ios/17-note-detail.png) |
| 18 | Рэдагаванне существующей нататкі | «Рэдагаваць» | [18](ios/18-note-edit.png) |
| 19 | Вылучаныя вершы всех четырёх цветов, диапазоны сгруппированы | `/bible/personal/highlights` | [19](ios/19-highlights-all.png) |
| 20 | Фильтр по цвету (бурштынавы), группа 9–10 | кружок цвета | [20](ios/20-highlights-filter.png) |
| 21 | Гісторыя за разные дни и последнее место | `/bible/personal/history` | [21](ios/21-history.png) |
| 22 | Меню истории: переключатель и «Ачысціць гісторыю» | «⋮» | [22](ios/22-history-settings.png) |
| 22b | История выключена | снять «Захоўваць гісторыю чытання» | [22b](ios/22b-history-disabled.png) |
| 23 | Открыт сохранённый дыяпазон Рым 8, 38–39 (позиция 38) | нажатие на закладку | [23](ios/23-open-saved-verse.png) |
| 24 | Открыт сохранённый раздзел Псальмаў 23 (начало, метки раздзела) | нажатие на закладку | [24](ios/24-open-saved-chapter.png) |
| 25 | Закладкі БЕЛ и РУС с метками перевода, порядок кніг | сортировка «Па парадку кніг Бібліі» | [25](ios/25-mixed-translations.png) |
| 26 | Поиск в нататках («псальм») | поле поиска | [26](ios/26-personal-search.png) |
| 27 | Пустые закладкі | — | [27](ios/27-empty-bookmarks.png) |
| 28 | Пустые нататкі | — | [28](ios/28-empty-notes.png) |
| 29 | Пустые вылучэнні | — | [29](ios/29-empty-highlights.png) |
| 30 | Пустая история (последнее место остаётся) | — | [30](ios/30-empty-history.png) |

## Дополнительный комплект — `ios-extra/`

| Набор | Устройство | Файлы |
|---|---|---|
| Тёмная тема, 100 % | iPhone 16 | `dark-01…09`: reader, overflow, selection, главная, закладкі, нататкі, редактор с клавиатурой, вылучэнні, история |
| 200 % (`accessibility-large`, ≈ 1,95×) | iPhone 16 | `large-01…09` (в `large-03` видны все действия toolbar), плюс `large-04b` (главная после прокрутки) |
| Узкий экран 375 pt | iPhone SE (3rd gen.), 750×1334 px | `narrow-01…09`, плюс `narrow-04b` |

## Android — `android/` и `android-extra/`

Android emulator `cd_s1_api34` (Android 14, arm64, 1080×2400 px, 420 dpi →
411×914 dp), 2026-12-05. Тот же harness и тот же fixture, что на iOS; кадры
снимаются `adb exec-out screencap` без обработки.

- `android/01…30` + `12b`, `22b` — тот же основной набор, что `ios/` (имена
  совпадают).
- `android-extra/dark-01…09` — тёмная тема.
- `android-extra/large-01…09` + `large-04b` — `font_scale 2.0` (200 %).
- `android-extra/narrow-01…09` + `narrow-04b` — `wm density 540` → 320 dp.

Настройки эмулятора после съёмки возвращены (`font_scale 1.0`, `wm density
reset`).

## Не снято / ограничения

- **320 dp** на iOS недоступен (самый узкий simulator — 375 pt); 320 dp
  снят на Android (`android-extra/narrow-*`, density 540 → 320 dp) и покрыт
  widget-тестами.
- Landscape и планшет не снимались.
- Известное общее поведение приложения (не этой фичи): при 200 % заголовки
  `AdaptiveAppBar` обрезаются в одну строку, нижний dock переносит
  «Малітоўнік»; при прокрутке содержимое уходит под прозрачную шапку (как в
  «Абраным» и «Маіх малітвах»).

## Web (Chrome smoke, AGENTS.md)

`tool/bible_personal_smoke.dart` — реальные reader и экраны «Мая Біблія» на
встроенном тексте Бібліі, без Firebase; fixture вымышленный, в памяти.
Built-in browser (Chromium) desktop-app, 800×600, 2026-12-05. Скриншоты из
browser pane без обработки (JPEG, как их отдаёт pane).

| Файл | Что проверено |
|---|---|
| `web/01-reader.jpg` | reader, иконка «Мая Біблія» в шапке, вылучаны верш 5 |
| `web/02-selection-toolbar.jpg` | выбор верша 4 → toolbar: ссылка, 4 цвета, ластик, действия |
| `web/03-home-after-bookmark.jpg` | «Закладка» → snackbar с «Адмяніць»; главная: счётчики, новая закладка первой |
| `web/04-bookmarks.jpg` | список закладак, поиск, фильтр, переводы БЕЛ/РУС |
| `web/05-notes.jpg` | список нататак |
| `web/06-highlights.jpg` | вылучаныя вершы, группа 9–10, фильтр по цвету |
| `web/07-history.jpg` | гісторыя: Сёння / Учора / дата |
| `web/08-dark-reader.jpg`, `web/09-dark-home.jpg` | тёмная тема (`?theme=dark`) |

Ошибок в консоли приложения нет (только dev-server WebSocket при перезапуске).

```bash
flutter run -d web-server -t tool/bible_personal_smoke.dart --web-port 5241
# http://localhost:5241/#/bible/personal   (…/?theme=dark#/… — тёмная тема)
```
