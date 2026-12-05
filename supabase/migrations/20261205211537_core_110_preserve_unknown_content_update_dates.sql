-- Do not assign a fake "last updated" timestamp to 30 imported historical content rows.
alter table kadr_private.content_records alter column updated_at drop not null;
update kadr_private.content_records set updated_at=null
where id in (
 select source_key from kadr_private.import_rows
 where batch_id='e7fdf4cc-74b8-4e1b-bfb6-253602516eb2' and sheet='Контент' and row_number>1 and source_key is not null
);
-- Newly created rows still receive default now(); subsequent approved updates set the real time.
