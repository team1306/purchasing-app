create or replace function public.prevent_role_change()
  returns trigger
  language plpgsql
  security definer
  AS $function$
begin
  if new.role is distinct from old.role
     and public.current_user_role() not in ('president', 'programDirector', 'teamAdministrator') then
    raise exception 'Not authorized to change role';
  end if;
  return new;
end;
$function$;

grant execute on function "public"."prevent_role_change"() to public, "anon", "authenticated";

revoke all on function "public"."prevent_role_change"() from "postgres";

grant execute on function "public"."prevent_role_change"() to "postgres";

grant execute on function "public"."prevent_role_change"() to "service_role";
