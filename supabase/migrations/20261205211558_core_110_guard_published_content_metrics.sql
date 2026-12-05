CREATE OR REPLACE FUNCTION kadr_private.record_content_metrics(p_request uuid, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare actor uuid; replay jsonb; v kadr_private.content_metrics%rowtype; k text; n numeric;
begin
 actor:=kadr_private.require_actor(true);replay:=kadr_private.begin_request(p_request,actor,'record_content_metrics',p);if replay is not null then return replay;end if;
 perform kadr_private.check_keys(p,array['content_id','measured_on','views','reactions','comments','reposts','leads','source']);
 perform 1 from kadr_private.content_records where id=kadr_private.require_text(p,'content_id') for share;
 if not found then raise exception 'unknown content';end if;
 if not exists (select 1 from kadr_private.content_records where id=p->>'content_id' and status='опубликовано' and effective_date<=(p->>'measured_on')::date) then raise exception 'metrics require published content and valid observation date';end if;
 if kadr_private.require_text(p,'measured_on')::date>(now() at time zone 'Asia/Tbilisi')::date
 then raise exception 'future metrics date invalid';end if;
 perform kadr_private.require_text(p,'source');
 if not (p?'views' or p?'reactions' or p?'comments' or p?'reposts' or p?'leads') then raise exception 'no metrics supplied';end if;
 foreach k in array array['views','reactions','comments','reposts','leads'] loop
  if p?k then
    if jsonb_typeof(p->k)<>'number' then raise exception 'metric must be numeric';end if;
    n:=(p->>k)::numeric;
    if n<0 or n>1000000000 or n<>trunc(n) then raise exception 'metric must be nonnegative integer';end if;
  end if;
 end loop;
 insert into kadr_private.content_metrics(content_id,measured_on,views,reactions,comments,reposts,leads,source)
 values(p->>'content_id',(p->>'measured_on')::date,nullif(p->>'views','')::bigint,
 nullif(p->>'reactions','')::bigint,nullif(p->>'comments','')::bigint,
 nullif(p->>'reposts','')::bigint,nullif(p->>'leads','')::bigint,p->>'source') returning * into v;
 return kadr_private.finish_request(p_request,actor,'record_content_metrics','content_metric',v.id::text,null,to_jsonb(v));
end $function$
;
revoke all on function kadr_private.record_content_metrics(uuid,jsonb) from public,anon,authenticated;
