create or replace function public.consume_oauth_transaction (
  transaction_key text,
  expected_kind   text
)
  returns jsonb
  language plpgsql
  security definer
  set search_path to 'public'
  AS $function$
declare
  transaction_payload jsonb;
begin
  delete from public.oauth_broker_transactions
  where key = transaction_key
    and kind = expected_kind
    and expires_at > now()
  returning payload into transaction_payload;

  return transaction_payload;
end;
$function$;

grant execute on function "public"."consume_oauth_transaction"(text, text) to public, "anon", "authenticated";

revoke all on function "public"."consume_oauth_transaction"(text, text) from "postgres";

grant execute on function "public"."consume_oauth_transaction"(text, text) to "postgres";

grant execute on function "public"."consume_oauth_transaction"(text, text) to "service_role";
