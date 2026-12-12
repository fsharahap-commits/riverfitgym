-- Pindahkan fungsi bantu RLS ke schema privat yang tidak diekspos lewat API
create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated;

alter function public.my_gym_id() set schema private;
alter function public.my_staff_id() set schema private;
alter function public.has_role(public.staff_role[]) set schema private;

revoke execute on function private.my_gym_id() from public, anon;
revoke execute on function private.my_staff_id() from public, anon;
revoke execute on function private.has_role(public.staff_role[]) from public, anon;
grant execute on function private.my_gym_id() to authenticated;
grant execute on function private.my_staff_id() to authenticated;
grant execute on function private.has_role(public.staff_role[]) to authenticated;

-- Fungsi trigger tidak boleh dipanggil langsung lewat API
do $$
declare f text;
begin
  foreach f in array array['tg_audit()','tg_checkin_end_freeze()','tg_freeze_end()','tg_person_secret()',
    'tg_set_updated_at()','tg_audit_immutable()','tg_block_delete()','tg_payments_guard()','tg_sales_guard()',
    'tg_immutable_row()','tg_memberships_guard()','tg_freeze_insert_guard()','tg_checkin_guard()']
  loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
  end loop;
end $$;
