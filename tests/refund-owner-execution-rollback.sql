-- Slice 13F-B: DISPOSABLE OFFLINE TEST DATABASE ONLY, all migrations installed. This test replaces the verifier with an ephemeral key in a rollback transaction. Never execute against a live project.
-- Run after migration in an isolated transaction; never persist fixtures.
begin;
do $test$
<<fixture>>
declare supplier uuid:=gen_random_uuid(); maker uuid:=gen_random_uuid(); checker uuid:=gen_random_uuid(); app uuid:=gen_random_uuid(); qual uuid:=gen_random_uuid(); item uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); prev uuid:=gen_random_uuid(); next_id uuid:=gen_random_uuid(); d uuid:=gen_random_uuid(); nd uuid:=gen_random_uuid(); stamp timestamptz; k text:='rollback-'||gen_random_uuid()::text; day date:=(now() at time zone 'Asia/Manila')::date; terms jsonb; next_terms jsonb; old_end timestamptz; result jsonb; key_value text; digest_value text; assessment uuid; owner_assessment uuid; owner_proposal uuid; packet jsonb; exact_amount bigint; owner_key text; claimed jsonb; confirm_stamp timestamptz; provider_ref_value text; charge_key text; provider_value text; test_keys pgsodium.crypto_sign_keypair; envelope jsonb; signed_at timestamptz; expires_epoch bigint; signature text; command_body jsonb; delivered jsonb; receipt_body jsonb; submission_digest text; command_id uuid; owner_id uuid:=gen_random_uuid(); test_project constant text:='tfxsrvmawifmymdhxltw';  other uuid:=gen_random_uuid(); paid_at timestamptz:=now(); buyer uuid:=gen_random_uuid(); rate uuid:=gen_random_uuid(); quote uuid:=gen_random_uuid(); ord uuid:=gen_random_uuid(); line uuid:=gen_random_uuid(); alloc uuid:=gen_random_uuid(); req uuid; listing uuid:=gen_random_uuid(); at_time timestamptz:=now()-interval '2 hours';
begin
 insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data,raw_app_meta_data) values(supplier,k||'s@example.invalid',now(),'{}','{}'),(maker,k||'m@example.invalid',now(),'{}','{}'),(checker,k||'c@example.invalid',now(),'{}','{}');
 insert into public.staff_roles(user_id,role) values(maker,'dept_admin'),(checker,'dept_admin');
 insert into public.portal_accounts(user_id,account_type,display_name,status) values(supplier,'wholesaler','Rollback fixture','active') on conflict(user_id) do update set account_type='wholesaler',status='active';
 insert into public.supplier_relationships(user_id,supplier_type,invited_email,status) values(supplier,'wholesaler',k||'s@example.invalid','completed');
 insert into public.supplier_applications(id,user_id,legal_name,contact_email,capability_statement,affirmed,status,reviewed_at) values(app,supplier,'Rollback fixture',k||'s@example.invalid','Temporary test fixture only',true,'verified',now()) returning updated_at into stamp;
 insert into supply_work.qualifications(id,application_id,owner_id,supplier_role,application_revision,reviewer_id,evidence_ref,assessment) values(qual,app,supplier,'wholesaler',stamp,checker,'test evidence','Rollback qualification');
 insert into supply_work.items(id,owner_id,application_id,supplier_role,head,external_key) values(item,supplier,app,'wholesaler',1,k);
 terms:=jsonb_build_object('namespace',k,'external_id','title1','season','s1','episodes','e1','language','Japanese','territories','PH','platform','Web','valid_from',(day-60)::text,'valid_until',(day+10)::text,'price_centavos',1000,'manifest','episode','authority_claim','test');
 insert into supply_work.revisions(item_id,revision,state,title,fields,application_revision,qualification_id) values(item,1,'submitted','Rollback title',terms,stamp,qual);
 insert into commercial_work.budget(id,related_ref,label,ceiling,owner_evidence,valid_until) values(b,k,'Rollback budget',5000,'test',now()+interval '30 days');
 insert into commercial_work.request(id,item_id,revision,stage,budget_id,amount,quantity,exclusive,scope,requested_by,expires_at) values(prev,item,1,'wholesale',b,1000,2,false,'test',maker,now()+interval '2 days');
 insert into commercial_work.review(request_id,kind,actor,evidence) values(prev,'routine',checker,'test prior approval');
 insert into commercial_work.contract(request_id,contract_ref,notice_ref,recorded_by) values(prev,k,'test',maker);
 insert into commercial_work.delivery(id,request_id,subject_ref,quantity,delivery_ref,submitted_by) values(d,prev,k,2,k,supplier);
 insert into commercial_work.acceptance(delivery_id,accepted_units,payable,acceptance_ref,invoice_ref,actor) values(d,2,1000,k,k,checker);


 insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data,raw_app_meta_data) values(buyer,k||'buyer@example.invalid',now(),'{}','{}');
 insert into public.portal_accounts(user_id,account_type,display_name,status) values(buyer,'buyer','Rollback buyer','active') on conflict(user_id) do update set account_type='buyer',status='active';
 insert into merch_stock.lots(lot_id,sku,warehouse,acquisition,contract_ref,inspection_line_ref,ownership_ref,eligibility_ref,accepted,quarantined,accepted_at) values(k,k,k,'wholesale',k,k,k,k,2,0,at_time);
 insert into merch_orders.shipping_rates(id,postal_code,municipality,warehouse,carrier,provider,approval_ref,fee_centavos,max_units,valid_from,valid_until) values(rate,'5800','Test',k,'test','paymongo',k,10000,10,at_time-interval '1 day',now()+interval '1 day');
 insert into merch_orders.quotes(id,buyer,cart_revision,rate,warehouse,carrier,provider,fee,amount,expires_at,terms) values(quote,buyer,1,rate,k,'test','paymongo',10000,210000,at_time+interval '15 minutes','{}');
 insert into merch_orders.orders(id,quote_id,buyer,created_at,expires_at,state,provider,warehouse,carrier,amount,fee,payment_ref,paid_at) values(ord,quote,buyer,at_time,at_time+interval '15 minutes','paid','paymongo',k,'test',210000,10000,k,at_time);
 insert into merch_orders.order_lines(id,order_id,listing_id,sku,title,quantity,price,net_price) values(line,ord,listing,k,'Rollback order line',2,100000,100000);
 insert into merch_orders.allocations(id,line_id,lot_id,units,unit_cost,state) values(alloc,line,k,2,500,'paid');
 insert into merch_orders.payment_events values('paymongo',k,k,ord,210000,'PHP',at_time,'paid'),('paymongo',k||'extra',k||'extra',ord,210000,'PHP',at_time,'overcharge_refund_due');
 insert into commercial_work.delegation(user_id,scope,authority_ref,valid_from,valid_until) values(maker,'payment',k,at_time,now()+interval '1 day'),(maker,'finance',k,at_time,now()+interval '1 day'),(checker,'finance',k,at_time,now()+interval '1 day');
 key_value:=jsonb_build_array('paymongo',k||'extra')::text;

 perform set_config('request.jwt.claim.sub',buyer::text,true);
 begin perform public.commercial_refund_exception_workspace('open',1);raise exception 'TEST FAIL customer queue';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',maker::text,true);
 select commercial_work.refund_exception_digest(snapshot) into strict digest_value from commercial_work.refund_exception_source where source_key=key_value;
 result:=public.commercial_refund_exception_workspace('open',1);
 if not exists(select 1 from jsonb_array_elements(result->'rows') x where x->>'key'=key_value and x->>'status'='unassessed' and x->>'can_assess'='true') then raise exception 'Exception queue missing %',result;end if;
 begin perform public.commercial_assess_refund_exception(key_value,'wrong','reconcile',k);raise exception 'TEST FAIL stale digest';exception when others then if sqlerrm like 'TEST FAIL%' then raise;end if;end;
 
 assessment:=public.commercial_assess_refund_exception(key_value,digest_value,'owner_review',k);
 begin perform public.commercial_review_refund_exception(assessment,true,k);raise exception 'TEST FAIL self review';exception when others then if sqlerrm like 'TEST FAIL%' then raise;end if;end;
 perform set_config('request.jwt.claim.sub',checker::text,true);
 perform public.commercial_review_refund_exception(assessment,true,k);
 result:=public.commercial_refund_exception_workspace('open',1);
 if not exists(select 1 from jsonb_array_elements(result->'rows') x where x->>'assessment_id'=assessment::text and x->>'status'='ready_for_owner_intake') then raise exception 'Assessment status missing %',result;end if;
 if exists(select 1 from merch_orders.cash_refunds where order_id=ord) then raise exception 'Assessment created refund';end if;


 owner_key:=key_value;
 perform set_config('request.jwt.claim.sub',maker::text,true);
 if commercial_work.refund_owner_amount('{"currency":"USD","recorded_refunded":"0","amount":"1000","reason":"refund_due"}'::jsonb) is not null then raise exception 'Foreign currency accepted';end if;
 if commercial_work.refund_owner_amount('{"currency":"PHP","recorded_refunded":"1","amount":"1000","reason":"refund_due"}'::jsonb) is not null then raise exception 'Prior refund accepted';end if;
 if commercial_work.refund_owner_amount('{"currency":"PHP","recorded_refunded":"0","amount":"1000","reason":"wrong_amount"}'::jsonb) is not null then raise exception 'Uncertain payment accepted';end if;
 select commercial_work.refund_exception_digest(snapshot),commercial_work.refund_owner_amount(snapshot)
 into strict digest_value,exact_amount from commercial_work.refund_exception_source where source_key=owner_key;
 if exact_amount is null or exact_amount<=0 then raise exception 'Fixture missing exact eligible amount';end if;
 owner_assessment:=assessment;
 perform set_config('request.jwt.claim.sub',buyer::text,true);
 begin perform public.commercial_owner_refund_proposals(owner_assessment);raise exception 'TEST FAIL customer access';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',maker::text,true);
 begin perform public.commercial_propose_owner_refund(owner_assessment,exact_amount+1,k);raise exception 'TEST FAIL wrong amount';exception when others then if sqlerrm like 'TEST FAIL%' then raise;end if;end;
 owner_proposal:=public.commercial_propose_owner_refund(owner_assessment,exact_amount,k);
 if commercial_work.refund_owner_packet(owner_proposal) is not null then raise exception 'Packet before exact review';end if;
 begin perform public.commercial_propose_owner_refund(owner_assessment,exact_amount,k);raise exception 'TEST FAIL duplicate proposal';exception when others then if sqlerrm like 'TEST FAIL%' then raise;end if;end;
 begin perform public.commercial_review_owner_refund(owner_proposal,true,k);raise exception 'TEST FAIL self review';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',checker::text,true);
 perform public.commercial_review_owner_refund(owner_proposal,true,k);
 packet:=commercial_work.refund_owner_packet(owner_proposal);
 if packet is null or packet->>'amount_centavos' is distinct from exact_amount::text or packet->>'source_digest' is distinct from digest_value
 or packet->>'department'<>'merch' or packet ?| array['order_id','charge','provider','source_key','evidence_ref','email'] then raise exception 'Incorrect minimized packet';end if;
 if packet::text like '%'||k||'%' then raise exception 'Raw fixture reference leaked';end if;
 if not commercial_work.refund_owner_current(owner_proposal) then raise exception 'Reviewed proposal not current';end if;
 if exists(select 1 from merch_orders.cash_refunds where order_id=ord) then raise exception 'Proposal changed cash ledger';end if;

 -- Explicit finance disclosure, independent from the payment proposer.
 submission_digest:=commercial_work.refund_exception_digest(packet);
 if commercial_work.refund_owner_directory() @> jsonb_build_array(jsonb_build_object('id',owner_proposal)) then raise exception 'Packet disclosed prematurely';end if;
 perform set_config('request.jwt.claim.sub',maker::text,true);
 begin perform public.commercial_submit_refund_owner(owner_proposal,submission_digest,k);raise exception 'TEST FAIL proposer disclosure';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',checker::text,true);
 begin perform public.commercial_submit_refund_owner(owner_proposal,repeat('f',64),k);raise exception 'TEST FAIL wrong disclosure digest';exception when others then if sqlerrm like 'TEST FAIL%' then raise;end if;end;
 perform public.commercial_submit_refund_owner(owner_proposal,submission_digest,k);
 perform public.commercial_submit_refund_owner(owner_proposal,submission_digest,k);
 if not commercial_work.refund_owner_directory() @> jsonb_build_array(jsonb_build_object('id',owner_proposal,'digest',submission_digest,'packet',packet)) then raise exception 'Exact directory missing';end if;

 -- Only ephemeral fixture key, never real signing material or external HTTP.
 test_keys:=pgsodium.crypto_sign_new_keypair();
 insert into department_transport.hq_verifier(project_ref,verify_key) values(test_project,test_keys.public)
 on conflict(project_ref) do update set verify_key=excluded.verify_key;
 signed_at:=clock_timestamp();expires_epoch:=floor(extract(epoch from signed_at+interval '90 seconds'))::bigint;
 envelope:=jsonb_build_object('version',1,'checked_at',signed_at,'command',null);
 signature:=encode(pgsodium.crypto_sign_detached(convert_to(concat_ws('|','loxada-owner-refund-v1',test_project,commercial_work.refund_exception_digest(envelope),expires_epoch),'UTF8'),test_keys.secret),'hex');
 if public.department_refund_owner_exchange(test_project,envelope,expires_epoch,repeat('0',128)) is not null then raise exception 'Invalid signature accepted';end if;
 if public.department_refund_owner_exchange('wrong-project',envelope,expires_epoch,signature) is not null then raise exception 'Wrong project accepted';end if;
 if public.department_refund_owner_exchange(test_project,envelope,expires_epoch-120,signature) is not null then raise exception 'Expired envelope accepted';end if;
 if public.department_refund_owner_exchange(test_project,envelope||jsonb_build_object('version',2),expires_epoch,signature) is not null then raise exception 'Tampered payload accepted';end if;
 if public.department_refund_owner_exchange(test_project,envelope,expires_epoch,
 encode(pgsodium.crypto_sign_detached(convert_to(concat_ws('|','loxada-owner-finance-v1',test_project,commercial_work.refund_exception_digest(envelope),expires_epoch),'UTF8'),test_keys.secret),'hex')) is not null then raise exception 'Procurement domain accepted';end if;
 delivered:=public.department_refund_owner_exchange(test_project,envelope,expires_epoch,signature);
 if delivered is null or not (delivered->'refunds' @> jsonb_build_array(jsonb_build_object('id',owner_proposal,'digest',submission_digest,'packet',packet))) then raise exception 'Signed directory missing';end if;
 -- Test malformed exact command via private applicator (trusted boundary simulation).
 command_body:=jsonb_build_object('version',1,'kind','exceptional_refund','department','merch','id',gen_random_uuid(),
 'proposal_id',owner_proposal,'submission_digest',submission_digest,'source_digest',packet->>'source_digest',
 'amount_centavos',(exact_amount+1)::text,'owner_id',owner_id,'owner_email_digest',repeat('f',64),
 'decision_ref',repeat('a',64),'evidence_review_digest',repeat('b',64),'approved',true,
 'apply_by',clock_timestamp()+interval '5 minutes','valid_until',clock_timestamp()+interval '1 hour');
 receipt_body:=commercial_work.apply_refund_owner_decision(command_body);
 if receipt_body->>'result'<>'rejected' then raise exception 'Wrong amount accepted';end if;
 command_body:=command_body||jsonb_build_object('id',gen_random_uuid(),'amount_centavos',exact_amount::text,'owner_email_digest',packet->>'requester');
 receipt_body:=commercial_work.apply_refund_owner_decision(command_body);
 if receipt_body->>'result'<>'rejected' then raise exception 'Conflicting Owner accepted';end if;
 command_id:=gen_random_uuid();
 command_body:=command_body||jsonb_build_object('id',command_id,'owner_email_digest',repeat('f',64));
 signed_at:=clock_timestamp();expires_epoch:=floor(extract(epoch from signed_at+interval '90 seconds'))::bigint;
 envelope:=jsonb_build_object('version',1,'checked_at',signed_at,'command',command_body);
 signature:=encode(pgsodium.crypto_sign_detached(convert_to(concat_ws('|','loxada-owner-refund-v1',test_project,commercial_work.refund_exception_digest(envelope),expires_epoch),'UTF8'),test_keys.secret),'hex');
 delivered:=public.department_refund_owner_exchange(test_project,envelope,expires_epoch,signature);
 receipt_body:=delivered->'receipt';
 if receipt_body->>'result' is distinct from 'applied' or receipt_body->>'id' is distinct from command_id::text then raise exception 'Decision receipt missing';end if;
 if (public.department_refund_owner_exchange(test_project,envelope,expires_epoch,signature)->'receipt') is distinct from receipt_body then raise exception 'Receipt replay changed';end if;
 begin perform commercial_work.apply_refund_owner_decision(command_body||jsonb_build_object('approved',false));raise exception 'TEST FAIL conflicting replay';exception when others then if sqlerrm like 'TEST FAIL%' then raise;end if;end;
 if commercial_work.refund_owner_directory() @> jsonb_build_array(jsonb_build_object('id',owner_proposal)) then raise exception 'Delivered case still offered';end if;
 if not exists(select 1 from jsonb_array_elements(public.commercial_refund_owner_exchange_status(owner_assessment)) s where s->>'id'=owner_proposal::text and s->>'status'='decision_delivered') then raise exception 'Missing delivered status';end if;
 if exists(select 1 from merch_orders.cash_refunds where order_id=ord) then raise exception 'Decision changed cash ledger';end if;

 -- Owner approval alone cannot write cash or mark an Anime plan refund approved.
 begin perform public.merch_confirm_refund(k||'unauthorized',ord,k||'extra',null,null,exact_amount,clock_timestamp(),k,k||'unauthorized'); raise exception 'TEST FAIL legacy writer bypass';exception when others then if sqlerrm like 'TEST FAIL%' then raise;end if;end;
 if has_function_privilege('authenticated','public.commercial_claim_exceptional_refund(uuid)','EXECUTE') or has_function_privilege('anon','public.commercial_claim_exceptional_refund(uuid)','EXECUTE') then raise exception 'Claim exposed to browser';end if;
 if (commercial_work.refund_execution_outcomes(jsonb_build_array(command_id))->0->>'status') is distinct from 'not_claimed' then raise exception 'Wrong unclaimed status';end if;
 claimed:=public.commercial_claim_exceptional_refund(command_id);
 if claimed->>'dispatch_key' is distinct from command_id::text or claimed->>'amount_centavos' is distinct from exact_amount::text then raise exception 'Invalid dispatch identity';end if;
 begin perform public.commercial_claim_exceptional_refund(command_id);raise exception 'TEST FAIL duplicate dispatch';exception when others then if sqlerrm like 'TEST FAIL%' then raise;end if;end;
 if (commercial_work.refund_execution_outcomes(jsonb_build_array(command_id))->0->>'status') is distinct from 'dispatch_claimed' then raise exception 'Wrong claimed status';end if;
 provider_value:=claimed->>'provider';charge_key:=claimed->>'charge';provider_ref_value:=k||'confirmed';confirm_stamp:=clock_timestamp();
  update commercial_work.delegation set valid_until=now()-interval '1 minute' where user_id=checker and scope='finance';
 -- A previously admitted transfer may be confirmed after grant revocation. No new dispatch.
 begin perform commercial_work.require_refund_execution(owner_key,exact_amount+1,provider_value,confirm_stamp,provider_ref_value,k);raise exception 'TEST FAIL wrong confirmation amount';exception when others then if sqlerrm like 'TEST FAIL%' then raise;end if;end;
 perform public.merch_confirm_refund(k||'execution',ord,charge_key,null,null,exact_amount,confirm_stamp,'owner-refund:'||command_id::text,provider_ref_value);
 perform public.merch_confirm_refund(k||'execution',ord,charge_key,null,null,exact_amount,confirm_stamp,'owner-refund:'||command_id::text,provider_ref_value);
 if (select count(*) from merch_orders.cash_refunds where order_id=ord and payment_ref=charge_key)<>1 then raise exception 'Cash ledger replay duplicated';end if;
 if (select count(*) from commercial_work.refund_execution_receipt where refund_execution_receipt.command_id=fixture.command_id)<>1 then raise exception 'Receipt count wrong';end if;
 if (commercial_work.refund_execution_outcomes(jsonb_build_array(command_id))->0->>'status') is distinct from 'provider_confirmed' then raise exception 'Final outcome missing';end if;

 if not exists(select 1 from jsonb_array_elements(public.commercial_refund_owner_exchange_status(owner_assessment)) s where s->>'id'=owner_proposal::text and s->>'status'='decision_stale') then raise exception 'Expired local delegation did not invalidate decision';end if;

 if commercial_work.refund_owner_current(owner_proposal) or commercial_work.refund_owner_packet(owner_proposal) is not null then raise exception 'Expired authority left packet active';end if;

 result:=public.commercial_refund_exception_workspace('open',1);
 -- Confirmed charge is no longer in the open source queue.
 result:=public.commercial_refund_exception_workspace('history',1);
 if not exists(select 1 from jsonb_array_elements(result->'rows') x where x->>'assessment_id'=assessment::text and x->>'review_evidence'=k) then raise exception 'Review evidence absent';end if;
end $test$;
rollback;