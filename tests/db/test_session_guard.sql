--------------------------------------------------------------------------------
-- Script : test_session_guard.sql
-- Author : Tim PANDAWA
-- Date   : 2026-12-12
-- Purpose: Test #12: set_bypass hanya berlaku dalam satu transaksi (sesi database
--          yang dipakai ulang tidak mewarisi bypass) dan set_test_user diabaikan
--          di sesi APEX (disimulasikan dengan context APEX$SESSION tiruan).
-- Jalankan setelah install.sql (lihat tests/db/run.sh). Bagian sesi APEX butuh
-- DB_SYS_CONN di run.sh dan database tanpa APEX; bila tidak ada, bagian itu SKIP.
-- Raise error bila gagal. Tidak ada data yang tersimpan (commit hanya pada
-- transaksi kosong).
--------------------------------------------------------------------------------
-- Helper test: mengisi context APEX$SESSION seperti APEX mengisinya untuk satu request.
create or replace package apx_test_apex_session as
   procedure start_session (
      p_username in varchar2
   );
   procedure end_session;
end apx_test_apex_session;
/

create or replace package body apx_test_apex_session as

   procedure start_session (
      p_username in varchar2
   )
   is
   begin
      dbms_session.set_context('APEX$SESSION', 'APP_USER', upper(p_username));
      dbms_session.set_context('APEX$SESSION', 'APP_SESSION', '1');
   end start_session;

   procedure end_session
   is
   begin
      dbms_session.clear_all_context('APEX$SESSION');
   end end_session;

end apx_test_apex_session;
/

declare
   l_doc    apx_demo_requests.request_id%type;
   l_appr   apx_demo_approvals.approval_id%type;

   procedure assert_true (
      p_ok  in boolean
     ,p_msg in varchar2
   )
   is
   begin
      if not nvl(p_ok, false) then
         raise_application_error(-20900, 'TEST GAGAL: ' || p_msg);
      end if;
      dbms_output.put_line('  ok  ' || p_msg);
   end assert_true;

   function expect_error (
      p_block in varchar2
     ,p_code  in number
   ) return boolean
   is
   begin
      execute immediate p_block;
      return false;
   exception
      when others then
         if sqlcode <> p_code then
            dbms_output.put_line('  (error lain: ' || sqlerrm || ')');
         end if;
         return sqlcode = p_code;
   end expect_error;

   function status_of (
      p_id in number
   ) return varchar2
   is
      l_s apx_demo_requests.status%type;
   begin
      select status into l_s from apx_demo_requests where request_id = p_id;
      return l_s;
   end status_of;

   function apex_sim_available return boolean
   is
   begin
      apx_test_apex_session.start_session('T_PROBE');
      apx_test_apex_session.end_session;
      return true;
   exception
      when others then
         dbms_output.put_line('  (simulasi sesi APEX tidak tersedia: ' || sqlerrm || ')');
         return false;
   end apex_sim_available;

   procedure cleanup
   is
   begin
      begin
         apx_test_apex_session.end_session;
      exception
         when others then
            null; -- context tiruan tidak ada: tidak ada yang perlu dibersihkan
      end;
      apx_demo_sec_pkg.set_test_user(null);
      apx_demo_approval_pkg.set_bypass(false);
      rollback;
   end cleanup;
begin
   rollback; -- mulai dari transaksi bersih

   select min(request_id)
     into l_doc
     from apx_demo_requests
    where status = 'DRAFT';
   assert_true(l_doc is not null, 'seed: ada dokumen DRAFT');

   -- 1. set_bypass terikat ke satu transaksi
   assert_true(not apx_demo_approval_pkg.bypass, 'bypass awal FALSE');
   apx_demo_approval_pkg.set_bypass(true);
   assert_true(apx_demo_approval_pkg.bypass, '#12 set_bypass(true) berlaku di transaksi yang sama');
   commit;
   assert_true(not apx_demo_approval_pkg.bypass, '#12 bypass mati sendiri setelah commit, walau tidak di-reset');
   apx_demo_approval_pkg.set_bypass(true);
   rollback;
   assert_true(not apx_demo_approval_pkg.bypass, '#12 bypass mati sendiri setelah rollback');
   apx_demo_approval_pkg.set_bypass(true);
   apx_demo_approval_pkg.set_bypass(null);
   assert_true(not apx_demo_approval_pkg.bypass, 'set_bypass(null) sama dengan FALSE');

   -- 2. trigger guard mengikuti bypass per transaksi
   apx_demo_approval_pkg.set_bypass(true);
   update apx_demo_requests set status = 'APPROVED' where request_id = l_doc;
   assert_true(status_of(l_doc) = 'APPROVED', 'seed/migrasi: dengan bypass, status boleh diubah langsung dalam transaksi itu');
   rollback;
   assert_true(status_of(l_doc) = 'DRAFT', 'rollback mengembalikan status DRAFT');
   apx_demo_approval_pkg.set_bypass(true);
   commit; -- transaksi kosong; meniru request APEX berikutnya di sesi pool yang sama
   assert_true(expect_error('update apx_demo_requests set status = ''APPROVED'' where request_id = ' || l_doc, -20112),
         'REQ-5.9 #12 transaksi berikutnya: trigger guard aktif lagi walau set_bypass(false) lupa dipanggil');
   rollback;

   -- 3. set_test_user di luar APEX tetap bisa dipakai unit test
   insert into apx_demo_user_roles (username, role_code) values ('T_REQ', 'REQUESTER');
   insert into apx_demo_user_roles (username, role_code) values ('T_MGR', 'MANAGER');
   apx_demo_sec_pkg.set_test_user('T_REQ');
   assert_true(apx_demo_sec_pkg.app_user = 'T_REQ', 'di luar APEX: set_test_user mengganti app_user');
   assert_true(apx_demo_sec_pkg.has_role('REQUESTER'), 'di luar APEX: role user test dipakai');

   -- 4. sesi APEX (simulasi): set_test_user diabaikan
   if apex_sim_available then
      apx_test_apex_session.start_session('T_MGR');
      assert_true(apx_demo_sec_pkg.app_user = 'T_MGR', '#12 sesi APEX: APP_USER menang atas override test dari pemakaian sesi sebelumnya');
      apx_demo_sec_pkg.set_test_user('T_DIR');
      assert_true(apx_demo_sec_pkg.app_user = 'T_MGR', '#12 sesi APEX: set_test_user diabaikan');
      assert_true(apx_demo_sec_pkg.has_role('MANAGER'), '#12 sesi APEX: role dihitung dari APP_USER');
      assert_true(not apx_demo_sec_pkg.has_role('DIRECTOR'), '#12 sesi APEX: role user yang ditiru lewat set_test_user tidak didapat');
      assert_true(not apx_demo_sec_pkg.has_role('REQUESTER'), '#12 sesi APEX: role override test lama tidak didapat');
      apx_demo_sec_pkg.set_test_user(null);
      assert_true(apx_demo_sec_pkg.app_user = 'T_MGR', '#12 sesi APEX: set_test_user(null) juga diabaikan');

      -- maker-checker tetap berlaku: pengaju tidak bisa "menjadi" approver lewat set_test_user
      apx_test_apex_session.start_session('T_REQ');
      apx_demo_approval_pkg.submit('REQ', l_doc);
      select approval_id
        into l_appr
        from apx_demo_approvals
       where doc_type = 'REQ'
         and doc_id   = l_doc
         and status   = 'PENDING';
      apx_demo_sec_pkg.set_test_user('T_MGR');
      assert_true(apx_demo_sec_pkg.app_user = 'T_REQ', '#12 sesi APEX: pengaju tetap dirinya walau memanggil set_test_user');
      assert_true(apx_demo_approval_pkg.can_act_yn(l_appr) = 'N', 'REQ-5.5 #12 sesi APEX: pengaju tetap tidak bisa memproses');
      assert_true(expect_error('begin apx_demo_approval_pkg.approve(' || l_appr || '); end;', -20106),
            'REQ-5.5 #12 sesi APEX: approve dokumen sendiri lewat set_test_user ditolak');
      assert_true(not apx_demo_approval_pkg.bypass, '#12 engine approval tidak meninggalkan bypass menyala');

      apx_test_apex_session.end_session;
      assert_true(apx_demo_sec_pkg.app_user = 'T_REQ', 'kembali di luar APEX: override test sebelumnya berlaku lagi');
   else
      dbms_output.put_line('  SKIP  bagian sesi APEX (jalankan run.sh dengan DB_SYS_CONN di database tanpa APEX)');
   end if;

   cleanup;
   dbms_output.put_line('test_session_guard: LULUS');
exception
   when others then
      cleanup;
      raise;
end;
/

drop package apx_test_apex_session;
