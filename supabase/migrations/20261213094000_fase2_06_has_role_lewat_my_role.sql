-- Fase 2.06 — has_role memakai private.my_role(), satu sumber kebenaran untuk peran staf yang login.
create or replace function private.has_role(roles public.staff_role[]) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(private.my_role() = any(roles), false)
$$;
revoke execute on function private.has_role(public.staff_role[]) from public, anon;
grant execute on function private.has_role(public.staff_role[]) to authenticated;
