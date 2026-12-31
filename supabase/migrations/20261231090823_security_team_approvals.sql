create index commands_company_time on public.commands(company_id,created_at);
-- Security extension: verified sessions, tenant MFA policy, controlled team access and expense approvals.
alter table public.companies add column require_mfa boolean not null default false;
create function private.session_valid() returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists(select 1 from auth.users u join auth.sessions s on s.user_id=u.id where u.id=auth.uid() and u.email_confirmed_at is not null and s.id::text=auth.jwt()->>'session_id' and (s.not_after is null or s.not_after>now()))
$$;
create function private.strong_session() returns boolean language sql stable security definer set search_path='' as $$select private.session_valid() and coalesce(auth.jwt()->>'aal','aal1')='aal2' and exists(select 1 from auth.mfa_factors where user_id=auth.uid() and status='verified')$$;
create or replace function private.has_member(cid uuid) returns boolean language sql stable security definer set search_path='' as $$
 select private.session_valid() and exists(select 1 from public.memberships m join public.companies c on c.id=m.company_id where m.company_id=cid and m.user_id=auth.uid() and (not c.require_mfa or private.strong_session())) and (not exists(select 1 from auth.mfa_factors where user_id=auth.uid() and status='verified') or private.strong_session())
$$;
create or replace function private.member_role(cid uuid) returns text language sql stable security definer set search_path='' as $$select role from public.memberships where company_id=cid and user_id=auth.uid() and private.has_member(cid)$$;
revoke all on function private.session_valid(),private.strong_session() from public,anon,authenticated;
create function private.session_access() returns jsonb language plpgsql stable security definer set search_path='' as $$begin
 if not private.session_valid() then raise exception 'A confirmed, active session is required';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('company_id',c.id,'name',c.name,'role',m.role,'requires_mfa',c.require_mfa,'allowed',private.has_member(c.id)) order by c.id) from public.memberships m join public.companies c on c.id=m.company_id where m.user_id=auth.uid()),'[]');end$$;
create function public.session_access() returns jsonb language sql security invoker set search_path='' as $$select private.session_access()$$;
revoke all on function private.session_access(),public.session_access() from public,anon;
grant execute on function private.session_access(),public.session_access() to authenticated;
-- New companies start protected; existing companies activate after the owner verifies MFA.
alter function public.create_company(text,text,text,date) set schema private;
alter function private.create_company(text,text,text,date) rename to create_company_v1;
revoke all on function private.create_company_v1(text,text,text,date) from public,anon,authenticated;
create function private.create_secure_company(p_name text,p_currency text,p_country text,p_year_start date) returns uuid language plpgsql security definer set search_path='' as $$declare cid uuid;begin
 if not private.strong_session() then raise exception 'Verify authenticator MFA before creating a company';end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text,1));cid:=private.create_company_v1(p_name,p_currency,p_country,p_year_start);update public.companies set require_mfa=true where id=cid;return cid;end$$;
create function public.create_company(p_name text,p_currency text,p_country text,p_year_start date) returns uuid language sql security invoker set search_path='' as $$select private.create_secure_company(p_name,p_currency,p_country,p_year_start)$$;
revoke all on function private.create_secure_company(text,text,text,date),public.create_company(text,text,text,date) from public,anon;
grant execute on function private.create_secure_company(text,text,text,date),public.create_company(text,text,text,date) to authenticated;
create table public.team_invitations(id uuid primary key,company_id uuid not null references public.companies,email text not null,role text not null check(role in('accountant','clerk','auditor')),token_hash bytea not null,expires_at timestamptz not null,created_by uuid not null references auth.users,accepted_at timestamptz,revoked_at timestamptz,unique(company_id,email));
alter table public.team_invitations enable row level security;
revoke all on public.team_invitations from public,anon,authenticated;
-- Invitations are visible only through the owner RPC; hashes never leave the database.
create table public.expense_requests(id uuid primary key,company_id uuid not null references public.companies,description text not null check(length(trim(description)) between 1 and 1000),date date not null,amount numeric(20,2) not null check(amount>0 and amount::text<>'NaN'),account text not null,status text not null default 'pending' check(status in('pending','approved','rejected')),created_by uuid not null references auth.users,reviewed_by uuid references auth.users,expense_id uuid,foreign key(company_id,account) references public.accounts(company_id,code));
create index expense_requests_company on public.expense_requests(company_id,date);
alter table public.expense_requests enable row level security;
revoke all on public.expense_requests from public,anon,authenticated;
grant select on public.expense_requests to authenticated;
create policy tenant_read on public.expense_requests for select to authenticated using(private.has_member(company_id));
alter function private.run_command(uuid,jsonb) rename to run_command_v2;
revoke all on function private.run_command_v2(uuid,jsonb) from public,anon,authenticated;
create function private.run_command(cid uuid,a jsonb) returns void language plpgsql security definer set search_path='' as $$
declare r text;typ text:=a->>'type';k uuid:=(a->>'key')::uuid;v jsonb;e public.expense_requests%rowtype;amt numeric;
begin
 r:=private.member_role(cid);if r is null or r='auditor' then raise exception 'Insufficient permissions or MFA required';end if;
 perform pg_advisory_xact_lock(hashtextextended(cid::text,0));
 if exists(select 1 from public.commands where company_id=cid and key=k) then if exists(select 1 from public.commands where company_id=cid and key=k and actor=auth.uid() and payload=a) then return;end if;raise exception 'Idempotency key already used for a different request';end if;
 if (select count(*) from public.commands where company_id=cid and created_at>now()-interval '1 minute')>=300 then raise exception 'Company command rate limit reached. Retry after one minute';end if;
 if typ='requireMfa' then
 if r<>'owner' or not private.strong_session() then raise exception 'An owner with verified MFA is required';end if;update public.companies set require_mfa=true where id=cid;
 elsif typ='expenseRequest' then
 v:=a->'expense';amt:=private.amount_value(v->>'amount');if amt<=0 or not exists(select 1 from public.accounts where company_id=cid and code=v->>'account' and type='expense') then raise exception 'Invalid expense request';end if;
 insert into public.expense_requests(id,company_id,description,date,amount,account,created_by) values((v->>'id')::uuid,cid,trim(v->>'description'),(v->>'date')::date,amt,v->>'account',auth.uid());
 elsif typ in ('approveExpense','rejectExpense') then
 if r not in ('owner','accountant') then raise exception 'Accountant approval required';end if;
 select * into e from public.expense_requests where company_id=cid and id=(a->>'id')::uuid and status='pending';if not found then raise exception 'Pending expense request not found';end if;
 if r<>'owner' and e.created_by=auth.uid() then raise exception 'A different accountant must approve this expense';end if;
 if typ='approveExpense' then
 perform private.run_command_v2(cid,jsonb_build_object('type','expense','key',k,'date',e.date,'expense',jsonb_build_object('id',e.id,'date',e.date,'amount',e.amount::text,'account',e.account,'description',e.description)));
 update public.commands set payload=a where company_id=cid and key=k;update public.expense_requests set status='approved',reviewed_by=auth.uid(),expense_id=id where id=e.id;return;
 end if;update public.expense_requests set status='rejected',reviewed_by=auth.uid() where id=e.id;
 else
 if typ='expense' then raise exception 'Submit an expense request for approval';end if;
 perform private.run_command_v2(cid,a);return;
 end if;
 insert into public.commands values(cid,k,a,auth.uid(),now());insert into public.audit_logs(company_id,actor,action,source) values(cid,auth.uid(),typ,coalesce(a->>'id',k::text));
end$$;
revoke all on function private.run_command(uuid,jsonb) from public,anon;
grant execute on function private.run_command(uuid,jsonb) to authenticated;
create or replace function public.app_command(cid uuid,a jsonb) returns void language sql security invoker set search_path='' as $$select private.run_command(cid,a)$$;
create function private.team_admin(cid uuid,a jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare typ text:=a->>'type';who uuid:=(a->>'userId')::uuid;target_role text:=a->>'role';email_text text:=lower(trim(a->>'email'));inv public.team_invitations%rowtype;
begin
 if private.member_role(cid) is distinct from 'owner' or not private.strong_session() then raise exception 'Owner access with verified MFA required';end if;
 perform pg_advisory_xact_lock(hashtextextended(cid::text,0));
 if typ='invite' then
 if target_role not in ('accountant','clerk','auditor') or email_text is null or email_text !~ '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$' or length(email_text)>254 or coalesce(a->>'token','') !~ '^[a-f0-9]{64}$' then raise exception 'Invalid invitation';end if;
 if (select count(*) from public.team_invitations where company_id=cid and revoked_at is null and accepted_at is null and expires_at>now())>=25 then raise exception 'Active invitation limit reached';end if;
 insert into public.team_invitations(id,company_id,email,role,token_hash,expires_at,created_by) values((a->>'id')::uuid,cid,email_text,target_role,sha256(convert_to(a->>'token','UTF8')),now()+interval '48 hours',auth.uid()) on conflict(company_id,email) do update set id=excluded.id,role=excluded.role,token_hash=excluded.token_hash,expires_at=excluded.expires_at,created_by=excluded.created_by,accepted_at=null,revoked_at=null;
 elsif typ='revokeInvite' then update public.team_invitations set revoked_at=now() where company_id=cid and id=(a->>'id')::uuid and accepted_at is null;
 elsif typ in ('role','remove') then
 if target_role is not null and target_role not in ('owner','accountant','clerk','auditor') then raise exception 'Invalid role';end if;
 if exists(select 1 from public.memberships where company_id=cid and user_id=who and role='owner') and (typ='remove' or target_role<>'owner') and (select count(*) from public.memberships where company_id=cid and role='owner')<=1 then raise exception 'The last owner must remain';end if;
 if typ='remove' then delete from public.memberships where company_id=cid and user_id=who;else if target_role is null then raise exception 'Role is required';end if;update public.memberships set role=target_role where company_id=cid and user_id=who;end if;
 elsif typ<>'list' then raise exception 'Unsupported team action';end if;
 if typ<>'list' then insert into public.audit_logs(company_id,actor,action,source) values(cid,auth.uid(),'team:'||typ,coalesce(a->>'userId',a->>'id'));end if;
 return jsonb_build_object('members',(select jsonb_agg(jsonb_build_object('id',m.user_id,'email',u.email,'role',m.role)) from public.memberships m join auth.users u on u.id=m.user_id where m.company_id=cid),'invitations',(select jsonb_agg(jsonb_build_object('id',id,'email',email,'role',role,'expires',expires_at,'accepted',accepted_at,'revoked',revoked_at)) from public.team_invitations where company_id=cid));
end$$;
create function public.team_admin(cid uuid,a jsonb) returns jsonb language sql security invoker set search_path='' as $$select private.team_admin(cid,a)$$;
revoke all on function private.team_admin(uuid,jsonb),public.team_admin(uuid,jsonb) from public,anon;
grant execute on function private.team_admin(uuid,jsonb),public.team_admin(uuid,jsonb) to authenticated;
create function private.accept_invite(secret text) returns void language plpgsql security definer set search_path='' as $$declare inv public.team_invitations%rowtype;begin
 if not private.strong_session() or length(secret)<>64 then raise exception 'Sign in with a confirmed account and verify MFA first';end if;
 select * into inv from public.team_invitations where token_hash=sha256(convert_to(secret,'UTF8')) and accepted_at is null and revoked_at is null and expires_at>now();if not found then raise exception 'Invitation invalid or expired';end if;
 perform pg_advisory_xact_lock(hashtextextended(inv.company_id::text,0));select * into inv from public.team_invitations where id=inv.id for update;
 if inv.accepted_at is not null or inv.revoked_at is not null or inv.expires_at<=now() or not exists(select 1 from auth.users where id=auth.uid() and lower(email)=inv.email and email_confirmed_at is not null) then raise exception 'Invitation invalid or email does not match';end if;
 insert into public.memberships values(inv.company_id,auth.uid(),inv.role) on conflict(company_id,user_id) do nothing;update public.team_invitations set accepted_at=now() where id=inv.id;insert into public.audit_logs(company_id,actor,action,source) values(inv.company_id,auth.uid(),'team:accept',inv.id::text);
end$$;
create function public.accept_invite(secret text) returns void language sql security invoker set search_path='' as $$select private.accept_invite(secret)$$;
revoke all on function private.accept_invite(text),public.accept_invite(text) from public,anon;
grant execute on function private.accept_invite(text),public.accept_invite(text) to authenticated;
create function public.audit_page(cid uuid,before_id bigint default null) returns jsonb language plpgsql security invoker set search_path='' as $$begin if not private.has_member(cid) then raise exception 'Company access denied';end if;return coalesce((select jsonb_agg(to_jsonb(x) order by id desc) from (select id,actor,action,source,created_at from public.audit_logs where company_id=cid and (before_id is null or id<before_id) order by id desc limit 50)x),'[]');end$$;
revoke all on function public.audit_page(uuid,bigint) from public,anon;
grant execute on function public.audit_page(uuid,bigint) to authenticated;
alter function public.books_snapshot(uuid) rename to books_snapshot_v2;
alter function public.books_snapshot_v2(uuid) set schema private;
revoke all on function private.books_snapshot_v2(uuid) from public,anon;
grant execute on function private.books_snapshot_v2(uuid) to authenticated;
create function public.books_snapshot(cid uuid) returns jsonb language plpgsql security invoker set search_path='' as $$declare b jsonb;begin b:=private.books_snapshot_v2(cid);return b||jsonb_build_object('securityVersion',1,'company',b->'company'||jsonb_build_object('requireMfa',(select require_mfa from public.companies where id=cid)),'expenseRequests',coalesce((select jsonb_agg(jsonb_build_object('id',id,'description',description,'date',date,'amount',amount::text,'account',account,'status',status,'createdBy',created_by)) from public.expense_requests where company_id=cid),'[]'));end$$;
revoke all on function public.books_snapshot(uuid) from public,anon;
grant execute on function public.books_snapshot(uuid) to authenticated;
-- Private attachments: append-only files; no public URLs or client overwrite/delete rights.
update public.companies set modules=array_append(modules,'Documents') where not('Documents'=any(modules));
alter table public.companies alter column modules set default array['Sales','Customers','Purchases','Suppliers','Expenses','Banking','Accounting','Reports','Documents'];
create function private.attachment_access(object_name text,writing boolean default false) returns boolean language plpgsql stable security definer set search_path='' as $$
declare parts text[]:=string_to_array(object_name,'/');cid uuid;record_id uuid;r text;
begin
 if array_length(parts,1)<>4 or parts[1] !~ '^[a-f0-9-]{36}$' or parts[3] !~ '^[a-f0-9-]{36}$' or parts[4] !~ '^[a-f0-9-]{36}[.](pdf|png|jpg)$' then return false;end if;
 begin cid:=parts[1]::uuid;record_id:=parts[3]::uuid;exception when invalid_text_representation then return false;end;
 r:=private.member_role(cid);if r is null or(writing and r='auditor') then return false;end if;
 return case parts[2] when 'invoice' then exists(select 1 from public.invoices where company_id=cid and id=record_id) when 'bill' then exists(select 1 from public.supplier_bills where company_id=cid and id=record_id) when 'expense' then exists(select 1 from public.expenses where company_id=cid and id=record_id) or exists(select 1 from public.expense_requests where company_id=cid and id=record_id) else false end;
end$$;
revoke all on function private.attachment_access(text,boolean) from public,anon;
grant execute on function private.attachment_access(text,boolean) to authenticated;
do $$begin if to_regclass('storage.buckets') is not null then
 insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('company-documents','company-documents',false,5242880,array['application/pdf','image/png','image/jpeg']);
 execute 'create policy mfaro_documents_read on storage.objects for select to authenticated using(bucket_id=''company-documents'' and private.attachment_access(name,false))';
 execute 'create policy mfaro_documents_insert on storage.objects for insert to authenticated with check(bucket_id=''company-documents'' and private.attachment_access(name,true))';
 end if;end$$;
