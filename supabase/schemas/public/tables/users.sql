create table "public"."users" (
  "user_id"      uuid not null,
  "name"         text not null default ''::text,
  "role"         text not null default 'student'::text,
  "picture"      text,
  "slack_userid" text,
  constraint "users_name_key" unique (name),
  constraint "users_picture_key" unique (picture),
  constraint "users_pkey" primary key (user_id),
  constraint "users_user_id_fkey" foreign key (user_id) references auth.users(id) on delete cascade
);

alter table "public"."users"
  enable row level security;

create trigger enforce_role_change_permissions
  before update on public.users
  for each row
  execute function public.prevent_role_change();

create policy "allow admins to delete users" on "public"."users"
  for delete
  to "authenticated"
  using ((public.current_user_role() = ANY (ARRAY['president'::text, 'programDirector'::text, 'teamAdministrator'::text])));

create policy "allow all users view acess" on "public"."users"
  for select
  to "authenticated"
  using (true);

create policy "allow user to create thier own row" on "public"."users"
  for insert
  to "authenticated"
  with check (true);

create policy "allow users to update own row, admins update any row" on "public"."users"
  for update
  to "authenticated"
  using (((user_id = auth.uid()) or (public.current_user_role() = ANY (ARRAY['president'::text, 'programDirector'::text, 'teamAdministrator'::text]))))
  with check (((user_id = auth.uid()) OR (public.current_user_role() = ANY (ARRAY['president'::text, 'programDirector'::text, 'teamAdministrator'::text]))));

comment on column "public"."users"."slack_userid" is '[SENSITIVE]';

grant delete, insert, maintain, references, select, trigger, truncate, update on table "public"."users" to "anon", "authenticated";

revoke all on table "public"."users" from "postgres";

grant delete, insert, maintain, references, select, trigger, truncate, update on table "public"."users" to "postgres";

grant delete, insert, maintain, references, select, trigger, truncate, update on table "public"."users" to "service_role";
