# Одноразовый перенос production Android signing

Перенос завершён. Оба целевых секрета получили включённую версию `1`. Временный доступ закрыт. Команды ниже сохранены для истории операции. [Проверка PKCS#12](https://github.com/senddownrain/ibreviarybyapp/actions/runs/50505054818) · [Перенос](https://github.com/senddownrain/ibreviarybyapp/actions/runs/50505466477)

Источник — environment `mobile-production-android-cloud` репозитория `senddownrain/ibreviarybyapp`. Назначение — две существующие записи Secret Manager в `ibreviaryby`, `PROD_ANDROID_KEYSTORE_BASE64` и `PROD_ANDROID_KEYSTORE_PASSWORD`. Проверяется действующая пара приватного ключа и сертификата alias `upload` для `com.prayerbook.app`. SHA-256 закреплён в Gradle и в release tooling.

## Проверка на защищённой main

После review и merge workflow в `main` зафиксировать актуальный SHA. GitHub API показывает метаданные секретов. Проверка содержимого выполняется на runner в режиме `transfer=false`.

```bash
set -euo pipefail
repo=senddownrain/ibreviarybyapp
workflow=android-credential-transfer.yml
sha=$(gh api "repos/$repo/branches/main" --jq 'select(.protected == true) | .commit.sha')
[[ "$sha" =~ ^[0-9a-f]{40}$ ]]
gh workflow run "$workflow" -R "$repo" --ref main -f expected_sha="$sha" -f transfer=false
```

Дождаться успешной проверки PKCS#12. Убедиться, что шаги федерации и записи пропущены. Сверить закреплённый отпечаток с Play Console и проверить, что тегов в deployment branch policies этого environment нет. Для временного доступа подготовить следующий номер запуска этого workflow. Если PR или `main` изменились, повторить проверку с новым SHA.

## Короткое окно записи

В той же Bash-сессии проверить последний успешный запуск и пустые целевые записи. Скрипт предназначен для одного сеанса. Если временный pool уже существует, проверить его состояние и удалить закончившуюся конфигурацию перед подготовкой нового окна.

```bash
last=$(gh run list -R "$repo" --workflow "$workflow" -L 1 --json number,headSha,conclusion)
next=$(jq -er --arg sha "$sha" '.[0] | select(.headSha == $sha and .conclusion == "success") | .number + 1' <<< "$last")
[[ "$next" =~ ^[1-9][0-9]*$ ]]

project=ibreviaryby
pool=prod-android-transfer
principal=principal://iam.googleapis.com/projects/344097781816/locations/global/workloadIdentityPools/$pool/subject/android-credential-transfer
targets=(PROD_ANDROID_KEYSTORE_BASE64 PROD_ANDROID_KEYSTORE_PASSWORD)
for secret in "${targets[@]}"; do
  versions=$(gcloud secrets versions list "$secret" --project="$project" --format='value(name)')
  [[ -z "$versions" ]]
done

gcloud iam workload-identity-pools create "$pool" --project="$project" --location=global \
  --display-name='Android credential transfer'
condition="assertion.repository_id == '690581669' && assertion.repository_owner_id == '8506065' && assertion.ref == 'refs/heads/main' && assertion.ref_protected == 'true' && assertion.workflow_ref == '$repo/.github/workflows/$workflow@refs/heads/main' && assertion.workflow_sha == '$sha' && assertion.sha == '$sha' && assertion.event_name == 'workflow_dispatch' && assertion.actor_id in ['8506065', '65718268'] && assertion.runner_environment == 'github-hosted' && assertion.run_attempt == '1' && assertion.run_number == '$next' && assertion.sub == 'repo:$repo:environment:mobile-production-android-cloud'"
gcloud iam workload-identity-pools providers create-oidc github --project="$project" \
  --location=global --workload-identity-pool="$pool" --display-name='Single signed Android transfer' \
  --issuer-uri=https://token.actions.githubusercontent.com \
  --attribute-mapping="google.subject='android-credential-transfer'" --attribute-condition="$condition"

expires=$(date -u -d '+30 minutes' +%Y-%m-%dT%H:%M:%SZ)
grant="expression=request.time < timestamp('$expires'),title=android-transfer-$next"
for secret in "${targets[@]}"; do
  gcloud secrets add-iam-policy-binding "$secret" --project="$project" --member="$principal" \
    --role=roles/secretmanager.secretVersionAdder --condition="$grant"
done
```

Дождаться распространения IAM перед единственным запуском. WIF привязан к номеру следующего запуска, защищённой ветке, SHA, workflow, actor и source Environment. Проектный IAM и pool `prod-release` в операции не участвуют.

```bash
gh workflow run "$workflow" -R "$repo" --ref main -f expected_sha="$sha" -f transfer=true
```

Сверить номер и дождаться результата. Если произошёл сбой, проверить метаданные обеих целей. Записи в две цели выполняются последовательно. При частичном переносе закрыть временный доступ и установить по метаданным, какая запись создана. Существующую версию не дополнять автоматически. Для завершения подготовить новый точечный запуск только для оставшейся цели после проверки первой.

## Проверка и закрытие доступа

В той же сессии сверить, что у каждой цели появилась одна включённая версия. Затем снять обе временные привязки и удалить временный pool. При ошибке подготовки закрыть уже назначенные привязки и удалить созданный pool той же командой.

```bash
for secret in "${targets[@]}"; do
  gcloud secrets versions list "$secret" --project="$project" --format='table(name,state,createTime)'
done
for secret in "${targets[@]}"; do
  gcloud secrets remove-iam-policy-binding "$secret" --project="$project" --member="$principal" \
    --role=roles/secretmanager.secretVersionAdder --condition="$grant"
done
gcloud iam workload-identity-pools delete "$pool" --project="$project" --location=global --quiet
```

Сохранить исходные GitHub secrets для Android Cloud Build. Фактическое чтение новой пары через `mobile-sign` проверяется на build-only кандидате перед включением Android V2. Убрать временный workflow из `main` обычным PR после успешной проверки переноса.
