-- Fase 2.04 — Pastikan pengguna login bisa menjalankan fungsi aplikasi (idempoten, aman diulang).
-- Project Supabase baru tidak otomatis memberi izin EXECUTE; pengunjung (anon) tetap tidak boleh.
-- Hak per peran tetap dicek di dalam setiap fungsi (mis. staff_invite hanya owner).

grant usage on schema public to authenticated;
grant usage on schema private to authenticated;

do $$
declare f text;
begin
  foreach f in array array[
    'public.app_whoami()','public.app_setup_gym(text,text,text)','public.staff_invite(text,text,public.staff_role,text)',
    'public.shift_open(numeric)','public.shift_close(numeric,text)',
    'public.register_member(text,text,text,text,text,uuid,public.payment_method,text,uuid,uuid,date,boolean)',
    'public.sell_addon(uuid,uuid,uuid,date,public.payment_method,text,uuid)','public.member_qr_token()',
    'public.checkin_preview(text)','public.checkin_confirm(text)','public.checkout_self()','public.checkout_assist(uuid)',
    'public.member_confirm_pt_session(uuid)',
    'private.my_gym_id()','private.my_staff_id()','private.has_role(public.staff_role[])',
    'private.my_person_id()','private.my_branch_id()','private.today_jkt()']
  loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
