--------------------------------------------------------------------------------
-- Script : test_mbms_security.sql
-- Author : Tim PANDAWA
-- Date   : 2026-12-12
-- Purpose: Test otorisasi fail-closed (#11): user tanpa role dan role non-ADMIN
--          tidak mendapat akses, baik sebelum maupun sesudah ADMIN pertama
--          terdaftar; ADMIN terakhir tidak bisa dihapus atau diturunkan.
-- Jalankan setelah install.sql di database baru (lihat tests/db/run.sh).
-- Raise error bila gagal. Semua perubahan di-rollback.
--------------------------------------------------------------------------------
declare
   l_admins number;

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

   function admin_count return number
   is
      l_n number;
   begin
      select count(*) into l_n from apx_mbms_user_roles where role_code = 'ADMIN';
      return l_n;
   end admin_count;
begin
   -- 1. Belum ada ADMIN (setup belum selesai): tidak ada akses otomatis
   l_admins := admin_count;
   if l_admins = 0 then
      assert_true(apx_mbms_sec_pkg.bootstrap_mode, 'belum ada ADMIN: bootstrap_mode = TRUE');

      apx_mbms_sec_pkg.set_test_user('T_NOROLE');
      assert_true(not apx_mbms_sec_pkg.has_any_role, 'tanpa ADMIN: user tanpa role tidak bisa membuka aplikasi');
      assert_true(not apx_mbms_sec_pkg.has_role('ADMIN'), 'tanpa ADMIN: user tanpa role tidak dapat hak ADMIN');
      assert_true(not apx_mbms_sec_pkg.has_role('PROJECT_MGR'), 'tanpa ADMIN: user tanpa role tidak dapat role PROJECT_MGR');
      assert_true(apx_mbms_sec_pkg.has_role_yn('ADMIN') = 'N', 'tanpa ADMIN: has_role_yn = N');

      insert into apx_mbms_user_roles (username, role_code) values ('T_USER', 'PROJECT_MGR');
      assert_true(apx_mbms_sec_pkg.bootstrap_mode, 'role non-ADMIN tidak mengakhiri setup');
      assert_true(apx_mbms_sec_pkg.has_any_role('T_USER'), 'tanpa ADMIN: user ber-role PROJECT_MGR terdaftar');
      assert_true(apx_mbms_sec_pkg.has_role('PROJECT_MGR', 'T_USER'), 'tanpa ADMIN: user ber-role PROJECT_MGR punya role PROJECT_MGR');
      assert_true(not apx_mbms_sec_pkg.has_role('ADMIN', 'T_USER'), 'tanpa ADMIN: role PROJECT_MGR tidak dapat hak ADMIN');
      assert_true(not apx_mbms_sec_pkg.has_role('PROCUREMENT', 'T_USER'), 'tanpa ADMIN: role PROJECT_MGR tidak dapat role PROCUREMENT');
      assert_true(not apx_mbms_sec_pkg.has_any_role('T_NOROLE'), 'tanpa ADMIN: user tanpa role tetap ditolak');
   else
      dbms_output.put_line('  --  bagian "belum ada ADMIN" dilewati: database sudah punya ' || l_admins || ' ADMIN');
      insert into apx_mbms_user_roles (username, role_code) values ('T_USER', 'PROJECT_MGR');
   end if;

   -- 2. Sesudah ADMIN pertama terdaftar
   insert into apx_mbms_user_roles (username, role_code) values ('T_ADMIN', 'ADMIN');
   assert_true(not apx_mbms_sec_pkg.bootstrap_mode, 'ADMIN terdaftar: bootstrap_mode = FALSE');
   assert_true(not apx_mbms_sec_pkg.has_any_role('T_NOROLE'), 'ada ADMIN: user tanpa role tidak bisa membuka aplikasi');
   assert_true(not apx_mbms_sec_pkg.has_role('ADMIN', 'T_NOROLE'), 'ada ADMIN: user tanpa role tidak dapat hak ADMIN');
   assert_true(not apx_mbms_sec_pkg.has_role('ADMIN', 'T_USER'), 'ada ADMIN: role PROJECT_MGR tidak dapat hak ADMIN');
   assert_true(not apx_mbms_sec_pkg.has_role('PROCUREMENT', 'T_USER'), 'ada ADMIN: role PROJECT_MGR tidak dapat role PROCUREMENT');
   assert_true(apx_mbms_sec_pkg.has_role('ADMIN', 'T_ADMIN'), 'ada ADMIN: ADMIN punya hak ADMIN');
   assert_true(apx_mbms_sec_pkg.has_role('PROCUREMENT', 't_admin'), 'ada ADMIN: ADMIN lolos semua role (username tidak case-sensitive)');

   -- 3. ADMIN terakhir dilindungi trigger (hanya berlaku bila T_ADMIN satu-satunya ADMIN)
   if l_admins = 0 then
      assert_true(expect_error('delete from apx_mbms_user_roles where username = ''T_ADMIN''', -20130),
            'ADMIN terakhir tidak bisa dihapus');
      assert_true(expect_error('update apx_mbms_user_roles set role_code = ''PROJECT_MGR'' where username = ''T_ADMIN''', -20130),
            'ADMIN terakhir tidak bisa diturunkan ke role lain');
      assert_true(expect_error('delete from apx_mbms_user_roles', -20130),
            'hapus semua user role ditolak bila menghapus ADMIN terakhir');
      assert_true(admin_count = 1, 'ADMIN tetap ada setelah percobaan hapus/ubah');

      update apx_mbms_user_roles set role_code = 'PROCUREMENT' where username = 'T_USER';
      delete from apx_mbms_user_roles where username = 'T_USER';
      assert_true(admin_count = 1, 'ubah/hapus role non-ADMIN tetap boleh');

      insert into apx_mbms_user_roles (username, role_code) values ('T_ADMIN2', 'ADMIN');
      delete from apx_mbms_user_roles where username = 'T_ADMIN';
      assert_true(admin_count = 1, 'ADMIN boleh dihapus selama masih ada ADMIN lain');
      assert_true(expect_error('delete from apx_mbms_user_roles where role_code = ''ADMIN''', -20130),
            'ADMIN pengganti kini ADMIN terakhir dan dilindungi');
   end if;

   apx_mbms_sec_pkg.set_test_user(null);
   rollback;
   dbms_output.put_line('test_mbms_security: LULUS');
exception
   when others then
      apx_mbms_sec_pkg.set_test_user(null);
      rollback;
      raise;
end;
/
