create table "public"."budget" (
  "categoryID"     text    not null,
  "categoryName"   text    not null,
  "categoryPhase"  text    not null,
  "categoryBudget" numeric not null,
  "categorySpent"  numeric not null default 0.00,
  "enabled"        boolean not null default false,
  constraint "budget_pkey" primary key ("categoryID")
);

alter table "public"."budget"
  enable row level security;

create policy "Enable read access for all users" on "public"."budget"
  for select
  to "authenticated"
  using (true);

create policy "allow admins to modify budget" on "public"."budget"
  for all
  to "authenticated"
  using ((public.current_user_role() = ANY (ARRAY['president'::text, 'programDirector'::text, 'teamAdministrator'::text, 'treasurer'::text])))
  with check ((public.current_user_role() = ANY (ARRAY['president'::text, 'programDirector'::text, 'teamAdministrator'::text, 'treasurer'::text])));

grant delete, insert, maintain, references, select, trigger, truncate, update on table "public"."budget" to "anon", "authenticated";

revoke all on table "public"."budget" from "postgres";

grant delete, insert, maintain, references, select, trigger, truncate, update on table "public"."budget" to "postgres";

grant delete, insert, maintain, references, select, trigger, truncate, update on table "public"."budget" to "service_role";
