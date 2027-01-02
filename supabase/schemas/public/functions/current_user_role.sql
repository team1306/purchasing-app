create or replace function public.current_user_role()
  returns text
  language sql
  stable
  security definer
  set search_path to 'public'
  AS $function$
  select role from public.users where user_id = auth.uid();
$function$;

revoke all on function "public"."current_user_role"() from public;

grant execute on function "public"."current_user_role"() to "anon", "authenticated";

revoke all on function "public"."current_user_role"() from "postgres";

grant execute on function "public"."current_user_role"() to "postgres";

grant execute on function "public"."current_user_role"() to "service_role";
