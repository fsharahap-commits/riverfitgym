-- Fase 2.05 — Cek peran langsung dari baris staf yang login, dan sebutkan perannya di pesan error.

create or replace function private.my_role() returns public.staff_role
language sql stable security definer set search_path = '' as $$
  select role from public.staff where user_id = auth.uid() and is_active limit 1
$$;
revoke execute on function private.my_role() from public, anon;
grant execute on function private.my_role() to authenticated;

create or replace function public.shift_open(p_opening_float numeric) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_staff uuid := private.my_staff_id(); v_role public.staff_role := private.my_role();
begin
  if v_staff is null then raise exception 'Akun ini belum tertaut ke data staf yang aktif.'; end if;
  if v_role not in ('owner','manager','supervisor','cashier') then
    raise exception 'Peran Anda (%) tidak bisa membuka shift.', v_role;
  end if;
  insert into public.shifts(gym_id, branch_id, cashier_id, opening_float)
  values (private.my_gym_id(), private.my_branch_id(), v_staff, greatest(coalesce(p_opening_float,0),0))
  returning id into v_id;
  return v_id;
exception when unique_violation then raise exception 'Anda masih punya shift yang terbuka.';
end $$;
revoke execute on function public.shift_open(numeric) from public, anon;
grant execute on function public.shift_open(numeric) to authenticated;
