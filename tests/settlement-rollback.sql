-- Run after migration in an isolated transaction; never persist fixtures.
begin;
do $test$
declare supplier uuid:=gen_random_uuid(); maker uuid:=gen_random_uuid(); checker uuid:=gen_random_uuid(); app uuid:=gen_random_uuid(); qual uuid:=gen_random_uuid(); item uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); prev uuid:=gen_random_uuid(); next_id uuid:=gen_random_uuid(); d uuid:=gen_random_uuid(); nd uuid:=gen_random_uuid(); stamp timestamptz; k text:='rollback-'||gen_random_uuid()::text; day date:=(now() at time zone 'Asia/Manila')::date; terms jsonb; next_terms jsonb; old_end timestamptz; result jsonb; other uuid:=gen_random_uuid(); paid_at timestamptz:=now();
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
 insert into commercial_work.request(id,item_id,revision,stage,budget_id,amount,quantity,exclusive,scope,requested_by,expires_at) values(prev,item,1,'wholesale',b,1000,1,false,'test',maker,now()+interval '2 days');
 insert into commercial_work.review(request_id,kind,actor,evidence) values(prev,'routine',checker,'test prior approval');
 insert into commercial_work.contract(request_id,contract_ref,notice_ref,recorded_by) values(prev,k,'test',maker);
 insert into commercial_work.delivery(id,request_id,subject_ref,quantity,delivery_ref,submitted_by) values(d,prev,k,1,k,supplier);
 insert into commercial_work.acceptance(delivery_id,accepted_units,payable,acceptance_ref,invoice_ref,actor) values(d,1,1000,k,k,checker);

 insert into commercial_work.delegation(user_id,scope,authority_ref,valid_from,valid_until) values(maker,'payment','test',now()-interval '1 day',now()+interval '1 day'),(checker,'payment','test',now()-interval '1 day',now()+interval '1 day');
 perform set_config('request.jwt.claim.sub',maker::text,true);
 result:=public.commercial_settlement_workspace('all',1,d);
 if result->'summary'->>'awaiting_transfer'<>'1000' or result->'rows'->0->>'can_execute'<>'false' then raise exception 'Requester execution gate or initial balance wrong';end if;
 perform set_config('request.jwt.claim.sub',checker::text,true);
 result:=public.commercial_settlement_workspace('awaiting_transfer',1,d);
 if result->'rows'->0->>'can_execute'<>'true' or result->'rows'->0->>'invoice_ref'<>k then raise exception 'Transfer queue wrong';end if;
 perform public.commercial_record_execution(d,1000,k,'test external execution',paid_at);
 result:=public.commercial_settlement_workspace('all',1,d);
 if result->'summary'->>'awaiting_reconciliation'<>'1000' or result->'rows'->0->>'can_reconcile'<>'false' then raise exception 'Execution incorrectly reconciled';end if;
 perform set_config('request.jwt.claim.sub',maker::text,true);
 result:=public.commercial_settlement_workspace('awaiting_reconciliation',1,d);
 if result->'rows'->0->>'can_reconcile'<>'true' or result->'rows'->0->>'execution_provider'<>k or (result->'rows'->0->>'executed_at')::timestamptz<>paid_at then raise exception 'Exact reconciliation evidence missing';end if;
 begin perform public.commercial_confirm_payment(d,999,k,'test mismatch',paid_at);raise exception 'TEST FAIL wrong amount accepted';exception when others then if sqlerrm like 'TEST FAIL%' then raise;end if;end;
 perform public.commercial_confirm_payment(d,1000,k,'test independent reconciliation',paid_at);
 result:=public.commercial_settlement_workspace('all',1,d);
 if result->'summary'->>'reconciled'<>'1000' or result->'summary'->>'awaiting_transfer'<>'0' or result->'summary'->>'awaiting_reconciliation'<>'0' or result->'rows'->0->>'status'<>'reconciled' then raise exception 'Reconciled totals incorrect';end if;
 -- Force an inconsistent evidence record in rollback-only fixtures; it must not be counted as reconciled.
 update commercial_work.payment set amount=999 where delivery_id=d;
 result:=public.commercial_settlement_workspace('mismatch',1,d);
 if result->'summary'->>'mismatch_amount'<>'1000' or result->'summary'->>'reconciled'<>'0' or result->'rows'->0->>'can_reconcile'<>'false' or result->'rows'->0->>'status'<>'mismatch' then raise exception 'Mismatch was counted or actionable';end if;
 update commercial_work.payment set amount=1000 where delivery_id=d;
 result:=public.commercial_settlement_workspace('awaiting_transfer',1,d);
 if jsonb_array_length(result->'rows')<>0 or result->'summary'->>'reconciled'<>'1000' then raise exception 'Filtered list and scoped summary inconsistent';end if;
 perform set_config('request.jwt.claim.sub',supplier::text,true);
 result:=public.commercial_settlement_workspace('all',1,d);
 if result->>'staff'<>'false' or result->'rows'->0->>'paid_amount'<>'1000' or result->'rows'->0->>'execution_provider' is not null or result->'rows'->0->>'reconciliation_ref' is not null or result->'rows'->0->>'can_reconcile'<>'false' then raise exception 'Supplier scope or evidence leakage';end if;
 insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data,raw_app_meta_data) values(other,k||'other@example.invalid',now(),'{}','{}');
 insert into public.portal_accounts(user_id,account_type,display_name,status) values(other,'wholesaler','Other rollback fixture','active') on conflict(user_id) do update set account_type='wholesaler',status='active';
 insert into public.supplier_relationships(user_id,supplier_type,invited_email,status) values(other,'wholesaler',k||'other@example.invalid','completed');
 perform set_config('request.jwt.claim.sub',other::text,true);
 result:=public.commercial_settlement_workspace('all',1,d);
 if jsonb_array_length(result->'rows')<>0 or result->'summary'->>'payable'<>'0' then raise exception 'Cross supplier disclosure';end if;
 perform set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
 begin perform public.commercial_settlement_workspace('all',1,d);raise exception 'TEST FAIL unauthorized reader';exception when insufficient_privilege then null;end;
end $test$;
rollback;