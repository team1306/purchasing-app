create table "public"."purchases" (
  "purchaseID"        text    not null default 'ERROR'::text,
  "cost"              numeric not null,
  "requestor"         uuid    not null,
  "catagory"          text    not null,
  "status"            text    not null default 'needsAproval'::text,
  "items"             jsonb[] not null,
  "vendor"            text    not null default ''::text,
  "reason"            text,
  "requestName"       text    not null,
  "approvers"         jsonb[] not null,
  "expidited"         text    default 'NULL'::text,
  "slack-thread-id"   text,
  "vendorOrderNumber" text,
  constraint "purchases_catagory_fkey" foreign key (catagory) references public.budget("categoryID") on update cascade on delete set default,
  constraint "purchases_pkey" primary key ("purchaseID"),
  constraint "purchases_requestor_fkey" foreign key (requestor) references public.users(user_id)
);

alter table "public"."purchases"
  enable row level security;

create policy "Allow Updated for authed users" on "public"."purchases"
  for update
  to "authenticated"
  using (true)
  with check (true);

create policy "Enable insert for authenticated users only" on "public"."purchases"
  for insert
  to "authenticated"
  with check (true);

create policy "Enable read access for authenticated users only" on "public"."purchases"
  for select
  to "authenticated"
  using (true);

create policy "allow admins to delete purchases" on "public"."purchases"
  for delete
  to "authenticated"
  using ((( select public.current_user_role() as current_user_role) = ANY (ARRAY['president'::text, 'programDirector'::text, 'teamAdministrator'::text])));

grant delete, insert, maintain, references, select, trigger, truncate, update on table "public"."purchases" to "anon", "authenticated";

revoke all on table "public"."purchases" from "postgres";

grant delete, insert, maintain, references, select, trigger, truncate, update on table "public"."purchases" to "postgres";

grant delete, insert, maintain, references, select, trigger, truncate, update on table "public"."purchases" to "service_role";
