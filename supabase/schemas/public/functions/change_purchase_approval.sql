create or replace function public.change_purchase_approval (
  p_item_id       text,
  p_approval_role text,
  p_approved      boolean
)
  returns jsonb
  language plpgsql
  set search_path to ''
  AS $function$
declare
  v_id public.purchases."purchaseID"%type := p_item_id;
  v_purchase public.purchases%rowtype;
  v_user_id text := auth.uid()::text;
  v_approvers jsonb;
  v_slot jsonb;
  v_index integer;
  v_status text;
begin
  if v_user_id is null then
    raise sqlstate 'PT401' using message = 'Not authenticated';
  end if;
  if p_approval_role is null or p_approval_role = '' or p_approved is null then
    raise sqlstate 'PT400' using message = 'Missing approval role or action';
  end if;

  -- The lock lasts through the update. A waiting approver reads the committed
  -- list, rather than replacing it with a snapshot from before the first save.
  select * into v_purchase from public.purchases
    where "purchaseID" = v_id for update;
  if not found then
    raise sqlstate 'PT404' using message = 'Purchase not found';
  end if;

  if (p_approved and v_purchase.status not in ('needsAproval', 'needsApproval'))
    or (not p_approved and v_purchase.status not in ('needsAproval', 'needsApproval', 'approved'))
    or v_purchase.status is null then
    raise sqlstate 'PT409' using message = 'Order changed; refresh and try again';
  end if;

  -- approvers is a PostgreSQL jsonb[]; serialize it as a JSON array to edit it.
  v_approvers := coalesce(to_jsonb(v_purchase.approvers), '[]'::jsonb);
  select entry.value, (entry.ordinality - 1)::integer into v_slot, v_index
    from jsonb_array_elements(v_approvers) with ordinality as entry(value, ordinality)
    where entry.value->>'requiredRole' = p_approval_role
    order by entry.ordinality limit 1;
  if not found then
    raise sqlstate 'PT404' using message = 'Approval slot not found';
  end if;
  if coalesce((v_slot->>'approved')::boolean, false) = p_approved then
    raise sqlstate 'PT409' using message = 'Approval changed; refresh and try again';
  end if;
  if not p_approved and btrim(coalesce(v_slot->>'approver', '')) <> v_user_id then
    raise sqlstate 'PT403' using message = 'Only the original approver can withdraw';
  end if;

  v_approvers := jsonb_set(v_approvers, array[v_index::text],
    v_slot || jsonb_build_object('approved', p_approved,
      'approver', case when p_approved then v_user_id else '' end));
  v_status := case
    when not exists (select 1 from jsonb_array_elements(v_approvers) as entry(value)
      where not coalesce((entry.value->>'approved')::boolean, false)) then 'approved'
    when v_purchase.status = 'approved' then 'needsAproval'
    else v_purchase.status end;

  -- Convert back through the table's row type, including its native array type.
  v_purchase := jsonb_populate_record(v_purchase, jsonb_build_object('approvers', v_approvers));
  update public.purchases set approvers = v_purchase.approvers, status = v_status
    where "purchaseID" = v_id returning * into v_purchase;
  if not found then
    raise sqlstate 'PT403' using message = 'Approval update denied';
  end if;
  return to_jsonb(v_purchase);
end;
$function$;

revoke all on function "public"."change_purchase_approval"(text, text, boolean) from public, "anon";

grant execute on function "public"."change_purchase_approval"(text, text, boolean) to "authenticated";

revoke all on function "public"."change_purchase_approval"(text, text, boolean) from "postgres";

grant execute on function "public"."change_purchase_approval"(text, text, boolean) to "postgres";

grant execute on function "public"."change_purchase_approval"(text, text, boolean) to "service_role";
