-- Disposable database only. No external requests, accounts or money.
-- Run after the staged provider-exclusive checkout bridge is installed.
begin;
do $test$
declare p uuid:=gen_random_uuid(); q uuid:=gen_random_uuid(); r jsonb; req text:='pr-'||gen_random_uuid()::text; other text:='pr-'||gen_random_uuid()::text;
begin
 r:=public.xendit_claim_checkout(p,20000);
 if r->>'new' is distinct from 'true' then raise exception 'First claim missing';end if;
 r:=public.xendit_claim_checkout(p,20000);
 if r->>'new' is distinct from 'false' or r->>'checkout_url' is not null then raise exception 'Uncertain creation not held';end if;
 begin perform public.paymongo_claim_checkout(p,20000,false);raise exception 'TEST FAIL provider switch';exception when others then if sqlerrm like 'TEST FAIL%' then raise;end if;end;
 begin perform public.xendit_claim_checkout(p,20001);raise exception 'TEST FAIL amount change';exception when others then if sqlerrm like 'TEST FAIL%' then raise;end if;end;
 if not public.xendit_bind_checkout(p,req,'https://checkout.xendit.co/fixture') then raise exception 'Binding failed';end if;
 if public.xendit_bind_checkout(p,other,'https://checkout.xendit.co/fixture2') then raise exception 'Binding replaced';end if;
 if not public.xendit_matches_checkout(p,req,20000) or public.xendit_matches_checkout(p,req,20001) or public.xendit_matches_checkout(p,other,20000) then raise exception 'Exact binding failed';end if;
 if public.paymongo_matches_checkout(p,req,false) or public.paymongo_bind_checkout(p,'cs_fixture','https://checkout.paymongo.com/fixture') then raise exception 'PayMongo matched Xendit';end if;
 perform public.paymongo_claim_checkout(q,20000,false);
 begin perform public.xendit_claim_checkout(q,20000);raise exception 'TEST FAIL existing PayMongo claim replaced';exception when others then if sqlerrm like 'TEST FAIL%' then raise;end if;end;
 if not public.paymongo_bind_checkout(q,'cs_fixture','https://checkout.paymongo.com/fixture') then raise exception 'Existing PayMongo bind regression';end if;
 if not public.paymongo_matches_checkout(q,'cs_fixture',false) then raise exception 'Existing PayMongo match regression';end if;
 if has_function_privilege('anon','public.xendit_claim_checkout(uuid,bigint)','EXECUTE') or has_function_privilege('authenticated','public.xendit_bind_checkout(uuid,text,text)','EXECUTE') or has_function_privilege('authenticated','public.xendit_matches_checkout(uuid,text,bigint)','EXECUTE') then raise exception 'Browser access';end if;
end $test$;
rollback;
