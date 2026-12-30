# BIBLE-02S · Прохождения, прогресс и дневник

Контракт — `docs/bible-plans/LOCAL.md` ревизии 01K. Вход: модель 02M и `BiblePlanPrivateStorage` 02P. Хранилище открывается при первом чтении `biblePlanStoreProvider`. После старта его также открывают ранее включённые напоминания. В общих настройках хранится только флаг их наличия, а время конкретного прохождения остаётся в закрытом хранилище.

| Получатель | API |
|---|---|
| 02A | Переопределить `biblePlanCorpusResolverProvider`: проверенный индекс по точному corpusSha256, включая прежний. Без него начатый план сообщает `corpusUnavailable`. |
| 03U | `start`, `session`, `runs`, `day`, `confirmPart`, `undoReading`, `closeDay`, `resume`, `setArchived`. `activeExists` содержит runId для «Працягнуць», повторный старт требует `confirmRestart`. |
| 03R | `confirmPart` для текущей части, `savePosition` с фактическим номером стиха. |
| 03D | `notes`, `journal`, `saveDraft`, `saveNote`, `deleteNote`, `discardDraft`. |
| 03N | `changes` содержит вид события, runId и dayId. Состояние перечитывать из store. |

На одно нажатие создать `newBiblePlanActionId()` и повторять с ним же после ошибки `write`. В `expectedRev` передать rev показанного состояния, null для новой записи. При `conflict` перечитать состояние.

Каждое действие фиксируется одной записью. После ошибки записи следующая операция сначала закрывает и заново читает файл. Незавершённый последний кадр Hive отрезается и сохраняется рядом с суффиксом `.tail`. При неверном ключе или повреждении внутри файла открытие отклоняется, байты не меняются.

Проверка с годовым планом: `BIBLE_PLAN_ANNUAL=<путь к editorial/bible-365-malitounik.json> flutter test test/bible_plans/plan_store_test.dart`.
