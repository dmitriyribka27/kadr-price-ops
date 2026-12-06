# CORE 1.1.0 · резервное восстановление (операционный runbook)

## Граница и статус (06.12.2026)

На Google Drive владельца хранится **закрытый** файл «КАДР OPS · приватный снимок Supabase CORE 1.1.0 · 2026-12-06». Прямой URL и IDs намеренно не помещены в публичный GitHub. Файл имеет owner-only permission, shared=false.

Снимок содержит 37 таблиц схемы kadr_private, **1 510 JSON-строк**, включая нулевую order_items, 1 012 импортированных строк, 8 инвентаризаций и исторические реестры. Это операционный DATA BACKUP, НЕ полный физический `pg_dump`/PITR. **Не входит:** auth.users, пароли, MFA, Auth configuration, Storage objects, роли Postgres, полные системные права, фоновые сервисы. Миграции и исходный код хранятся отдельно в GitHub.

Проверено дважды:
- полный read-back всех 1 510 ячеек JSON из Google Sheets, 37/37 совпадений MD5 по сортированным строкам `to_jsonb(table_row)::text`;
- `jsonb_populate_record` в изолированных временных PostgreSQL-таблицах с проверкой MD5 для 36 небольших/пустых таблиц и всех 1 012 строк `import_rows` порциями по 100 (11 порций). Итого **37/37 таблиц, 1 510/1 510 записей**, типизированные временные таблицы автоматически удалены, реальный операционный учёт не затронут.

Это надёжная проверка доступности данных и их типизированной реконструкции, **но НЕ полноценный disaster-recovery test в отдельной чистой базе со всеми FK/Auth/Storage**. Нельзя выдавать его за успешно завершённое полное восстановление сервиса.

## Устройство резервного файла

Лист `BACKUP_DATA`, строка 1: `table`, `ordinal`, `record_json`, `record_bytes`. Строки отсортированы по имени таблицы и строковому представлению полного JSON. Каждая `record_json` - результат PostgreSQL `to_jsonb(t)::text`, хранится как текст, типы null/numeric/date сохранены в JSON.

Лист `MANIFEST`: таблица, количество строк, MD5 от строк `record_json`, склеенных `E'\\n'` и отсортированных `ORDER BY record_json`, максимальная длина записи и отметка проверки. По каждой таблице должен совпадать **и count, и MD5**.

Не перемещать эту копию в публичный репозиторий, не делиться ссылкой, не отправлять CSV в общие чаты. Сделать дополнительную закрытую копию после завершённого переключения и регулярно обновлять снимки.

## Восстановление при аварии

1. **Изолировать аварию:** при наличии старой среды закрыть API write gate, остановить источники записи, оставить резервный файл read-only. Установить точную точку восстановления и выяснить, какие операции произошли после снимка. Снимок 06.12 не содержит будущие операции.
2. **Подготовить новую среду:** чистый Supabase/PostgreSQL, включить закрытую Auth signup, применить миграции из `supabase/migrations/` в порядке возрастающих версий. Проверить ошибки и наличие private schema, функций, ограничений и FK. Не применять импорт поверх рабочего проекта. Не переиспользовать случайные старые ключи, восстановить URL Configuration и настройки безопасности.
3. **Auth отдельно:** создать реальную учётную запись владельца через Supabase Auth admin flow; убедиться в подтверждённом email и новых Auth UUID. Исторический `app_users.auth_id` из снимка может не существовать в новой `auth.users`. Обязательно подготовить **явно подтверждённую** карту старого и нового UUID для `app_users`, `operation_requests.actor_id` и аудита. Никогда не вставлять пользователей и хеши паролей напрямую в `auth.users`. Не назначать админские права наугад.
4. **Экспорт закрытого файла:** получить приватный CSV листа `BACKUP_DATA` (без изменения значений), импортировать во временную staging таблицу `recovery_lines(table_name text, ordinal int, record_json jsonb, record_bytes int)`. CSV должен читаться строго с двойными кавычками по CSV-правилам, чтобы внутренний JSON не повредился. Проверить count=1510, JSON корректен, `length(record_json::text)` при необходимости учитывать допустимые PostgreSQL пробелы/форматирование.
5. **Восстановление бизнеса:** родительские таблицы перед дочерними по FK, не отключать ограничения. Основные зависимости:
   - `price_versions`, `catalog_skus`, `cost_rates`, `material_skus`, `clients`, `import_batches` до зависимых;
   - `orders` после `clients` и `price_versions`; `payments` после `orders`, собственные сторно после исходных платежей;
   - `material_packages` после `material_skus`, `technical_cards` после `material_packages` и `ink_profiles`;
   - `expenses`, `stock_receipts`, `stock_writeoffs`, `production_batches`, связи `production_expenses` и `production_writeoffs` в зависимости от FK;
   - `content_records` после `orders`, `content_metrics` после `content_records`;
   - `import_rows` после `import_batches`;
   - `operation_requests` после подтверждённого `app_users`, `audit_log` после `operation_requests`.
   - для таблицы `x`: `INSERT INTO kadr_private.x OVERRIDING SYSTEM VALUE SELECT (jsonb_populate_record(NULL::kadr_private.x, record_json)).* FROM recovery_lines WHERE table_name='x' ORDER BY ordinal`. Точную схему колонок, идентичности, исключения, ссылки на Auth и специальные триггеры проверить заранее. Не обходить RLS/FK или mutable guards без обоснованной процедуры восстановления.
6. **Проверить до открытия записи:** сравнить по всем 37 таблицам row counts и MD5; проверить суммы заказов/платежей/чаевых, FK, 9 SKU, реальные инвентаризации, audit, operation_requests и роли. Восстановить последовательности ID (для заказов, платежей, расходов, партий, дизайна, приходов, списаний, контента, решений) не ниже исторических максимумов. `core_state.writes_enabled=false` до ручного разрешения.
7. **Проверить HTTP login и RPC** на новой среде, внешние ссылки, домены и redirects, PWA deployment, приватность резервной копии, автоматизации. Только после согласованного теста переключить приложение и источники записи. Не удалять старые данные до успешной приёмки и периода отката.

## Эталонный безопасный тест (без постоянной записи)

```sql
-- выполняется в отдельной транзакции и не модифицирует реальные таблицы
CREATE TEMP TABLE restored (LIKE kadr_private.clients INCLUDING ALL) ON COMMIT DROP;
INSERT INTO restored OVERRIDING SYSTEM VALUE
SELECT (jsonb_populate_record(NULL::kadr_private.clients, record_json)).*
FROM recovery_lines WHERE table_name = 'clients';
-- сверка:
SELECT count(*) AS rows,
       md5(coalesce(string_agg(to_jsonb(t)::text, E'\n' ORDER BY to_jsonb(t)::text),'')) AS md5
FROM restored t;
-- сравни результат с MANIFEST, после COMMIT временная таблица удаляется
```

**Оставшееся требование до окончательной приёмки:** отдельная чистая среда с восстановлением схемы, настоящими FK, новой Auth identity и с запуском приложения. В текущем проекте тестировались только безопасные временные таблицы и полный снимок данных, без создания дополнительных Supabase проектов и расходов.
