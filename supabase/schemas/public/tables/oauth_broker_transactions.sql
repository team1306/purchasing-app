create table "public"."oauth_broker_transactions" (
  "key"        text                     not null,
  "kind"       text                     not null,
  "payload"    jsonb                    not null,
  "expires_at" timestamp with time zone not null,
  constraint "oauth_broker_transactions_kind_check" check ((kind = ANY (ARRAY['state'::text, 'code'::text]))),
  constraint "oauth_broker_transactions_pkey" primary key (key)
);

alter table "public"."oauth_broker_transactions"
  enable row level security;

create index oauth_broker_transactions_expires_idx on public.oauth_broker_transactions using btree (expires_at);

grant delete, insert, maintain, references, select, trigger, truncate, update on table "public"."oauth_broker_transactions" to "anon", "authenticated";

revoke all on table "public"."oauth_broker_transactions" from "postgres";

grant delete, insert, maintain, references, select, trigger, truncate, update on table "public"."oauth_broker_transactions" to "postgres";

grant delete, insert, maintain, references, select, trigger, truncate, update on table "public"."oauth_broker_transactions" to "service_role";
