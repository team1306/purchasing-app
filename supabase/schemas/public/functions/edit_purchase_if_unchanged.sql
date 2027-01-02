create or replace function public.edit_purchase_if_unchanged (
  p_item_id  text,
  p_expected jsonb,
  p_changes  jsonb
)
  returns jsonb
  language plpgsql
  set search_path to ''
  AS $function$
declare
  v_id public.purchases."purchaseID"%type := p_item_id;
  v_purchase public.purchases%rowtype;
  v_changes public.purchases%rowtype;
begin
  if auth.uid() is null then
    raise sqlstate 'PT401' using message = 'Not authenticated';
  end if;
  select * into v_purchase from public.purchases
    where "purchaseID" = v_id for update;
  if not found then
    raise sqlstate 'PT404' using message = 'Purchase not found';
  end if;
  if p_expected is null or not (p_expected ?& array['approvers', 'status', 'items', 'expidited'])
    or not (to_jsonb(v_purchase) @> p_expected)
    -- Array containment ignores order and duplicates; equality is required here.
    or to_jsonb(v_purchase)->'approvers' is distinct from p_expected->'approvers'
    or to_jsonb(v_purchase)->'items' is distinct from p_expected->'items' then
    raise sqlstate 'PT409' using message = 'Order changed; refresh and try again';
  end if;
  v_changes := jsonb_populate_record(v_purchase, p_changes);
  update public.purchases set
    "requestName" = v_changes."requestName", requestor = v_changes.requestor,
    catagory = v_changes.catagory, status = v_changes.status, vendor = v_changes.vendor,
    reason = v_changes.reason, expidited = v_changes.expidited,
    items = v_changes.items, cost = v_changes.cost, approvers = v_changes.approvers
    where "purchaseID" = v_id returning * into v_purchase;
  if not found then
    raise sqlstate 'PT403' using message = 'Order update denied';
  end if;
  return to_jsonb(v_purchase);
end;
$function$;

revoke all on function "public"."edit_purchase_if_unchanged"(text, jsonb, jsonb) from public, "anon";

grant execute on function "public"."edit_purchase_if_unchanged"(text, jsonb, jsonb) to "authenticated";

revoke all on function "public"."edit_purchase_if_unchanged"(text, jsonb, jsonb) from "postgres";

grant execute on function "public"."edit_purchase_if_unchanged"(text, jsonb, jsonb) to "postgres";

grant execute on function "public"."edit_purchase_if_unchanged"(text, jsonb, jsonb) to "service_role";
