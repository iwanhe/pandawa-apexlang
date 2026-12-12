#!/usr/bin/env bash
# Jalankan database/install.sql + semua tests/db/test_*.sql ke database Oracle
# (mis. container Oracle Free di GitHub Actions). Bila ada database/upgrade_code.sql, uji juga
# upgrade kode saja di atas schema yang sudah berisi data (T3), lalu jalankan ulang test_*.sql.
#   DB_CONN="apx/password@localhost:1521/FREEPDB1" SQLCL_BIN=/opt/sqlcl/bin/sql tests/db/run.sh [folder-proyek]
# folder-proyek = folder berisi app.yaml (default: root repo). Test: <folder>/tests/db/test_*.sql
# Gagal (exit != 0) bila ada error SQL, objek INVALID, test yang raise error, atau data/objek
# kode yang berubah setelah upgrade_code.sql.
# Hanya untuk database test: uji upgrade membuat tabel PANDAWA_UPG_SNAPSHOT dan procedure
# PANDAWA_UPG_FINGERPRINT sementara, dan men-drop lalu memasang ulang package/trigger/view aplikasi.
# Opsional DB_SYS_CONN="system/password@localhost:1521/FREEPDB1": di database TANPA APEX,
# buat context APEX$SESSION tiruan supaya test bisa mensimulasikan sesi APEX (#12).
# Database yang sudah ada APEX-nya tidak disentuh; test sesi APEX lalu dilewati (SKIP).
set -euo pipefail
cd "$(dirname "$0")/../.."
cd "${1:-.}"
: "${DB_CONN:?set DB_CONN user/password@host:port/service}"
SQL="${SQLCL_BIN:-sql}"
PREFIX="$(python3 -c "import yaml;print('APX_'+yaml.safe_load(open('app.yaml'))['app']['code'].upper())")"

run_sql() {
  echo "==> $1"
  "$SQL" -S "$DB_CONN" <<SQLEOF
set define off
set serveroutput on
whenever sqlerror exit failure rollback
@$1
exit
SQLEOF
}

if [ -n "${DB_SYS_CONN:-}" ]; then
  APP_SCHEMA="$(printf '%s' "${DB_CONN%%/*}" | tr '[:lower:]' '[:upper:]')"
  echo "==> simulasi sesi APEX (context APEX\$SESSION -> ${APP_SCHEMA}.APX_TEST_APEX_SESSION)"
  "$SQL" -S "$DB_SYS_CONN" <<SQLEOF
set define off
set serveroutput on
whenever sqlerror exit failure rollback
declare
   l_apex    number;
   l_schema  varchar2(128);
   l_package varchar2(128);
begin
   select count(*) into l_apex from dba_registry where comp_id = 'APEX';
   if l_apex > 0 then
      dbms_output.put_line('APEX terpasang: context APEX\$SESSION milik APEX, simulasi dilewati.');
      return;
   end if;
   begin
      select schema, package
        into l_schema, l_package
        from dba_context
       where namespace = 'APEX\$SESSION';
   exception
      when no_data_found then
         null;
   end;
   if l_schema is null then
      execute immediate 'create context apex\$session using ${APP_SCHEMA}.apx_test_apex_session';
      dbms_output.put_line('OK: context APEX\$SESSION tiruan dibuat.');
   elsif l_schema = '${APP_SCHEMA}' and l_package = 'APX_TEST_APEX_SESSION' then
      dbms_output.put_line('OK: context APEX\$SESSION tiruan sudah ada.');
   else
      dbms_output.put_line('Context APEX\$SESSION sudah dipakai ' || l_schema || '.' || l_package || ', simulasi dilewati.');
   end if;
end;
/
exit
SQLEOF
fi

run_sql database/install.sql

echo "==> compile & cek objek INVALID (${PREFIX}_%)"
"$SQL" -S "$DB_CONN" <<SQLEOF
set define off
set serveroutput on
set linesize 200
whenever sqlerror exit failure rollback
exec dbms_utility.compile_schema(schema => user, compile_all => false)
column name format a40
column text format a120
select name, type, line, text from user_errors where name like '${PREFIX}\_%' escape '\' order by name, sequence;
declare
   l_invalid number;
begin
   select count(*) into l_invalid from user_objects where status = 'INVALID' and object_name like '${PREFIX}\_%' escape '\';
   if l_invalid > 0 then
      raise_application_error(-20999, l_invalid || ' objek INVALID, lihat user_errors di atas.');
   end if;
   dbms_output.put_line('OK: semua objek ${PREFIX}_* VALID');
end;
/
exit
SQLEOF

run_tests() {
  for t in tests/db/test_*.sql; do
    [ -e "$t" ] || continue
    run_sql "$t"
  done
}
run_tests

# --- Upgrade kode saja (T3) ---------------------------------------------------------------------
# upgrade_code.sql dijalankan dua kali di atas schema yang sudah berisi data (install + seed):
#   1. di atas kode yang sudah terpasang (create or replace, sama dengan upgrade biasa);
#   2. setelah semua package/trigger/view yang dibuatnya di-drop (meniru kode lama yang hilang/rusak).
# Setiap kali: jumlah baris + hash isi setiap tabel ${PREFIX}_* harus sama dengan sebelum upgrade,
# dan setiap objek kode ${PREFIX}_* yang ada sebelumnya harus ada lagi dan VALID.
upgrade_check() {
  echo "==> cek setelah upgrade_code.sql ($1)"
  "$SQL" -S "$DB_CONN" <<SQLEOF
set define off
set serveroutput on
whenever sqlerror exit failure rollback
exec pandawa_upg_fingerprint('AFTER')
declare
   l_diff   varchar2(4000);
   l_tables number;
   l_rows   number;
begin
   select listagg(kind || ' ' || name, ', ' on overflow truncate) within group (order by kind, name)
     into l_diff
     from ((select kind, name, val from pandawa_upg_snapshot where phase = 'BEFORE'
            minus
            select kind, name, val from pandawa_upg_snapshot where phase = 'AFTER')
           union
           (select kind, name, val from pandawa_upg_snapshot where phase = 'AFTER'
            minus
            select kind, name, val from pandawa_upg_snapshot where phase = 'BEFORE'));
   if l_diff is not null then
      raise_application_error(-20991, 'Berbeda dengan sebelum upgrade_code.sql: ' || l_diff);
   end if;
   select count(*), sum(val) into l_tables, l_rows from pandawa_upg_snapshot where phase = 'AFTER' and kind = 'ROWS';
   dbms_output.put_line('OK ($1): ' || l_tables || ' tabel, ' || l_rows || ' baris, isi sama; objek kode lengkap dan VALID');
end;
/
exit
SQLEOF
}

if [ -f database/upgrade_code.sql ]; then
  CODE_OBJS="$(python3 -I - database/upgrade_code.sql <<'PY'
import re
import sys
src = open(sys.argv[1], encoding="utf-8").read()
pat = re.compile(r"^create\s+or\s+replace\s+(?:(?:no\s+)?force\s+)?(?:(?:editionable|noneditionable)\s+)?"
                 r"(package\s+body|package|trigger|function|procedure|view)\s+(\w+)", re.I | re.M)
seen = []
for kind, name in pat.findall(src):
    obj = (re.sub(r"\s+", " ", kind).upper(), name.upper())
    if obj[0] != "PACKAGE BODY" and obj not in seen:
        seen.append(obj)
print(",".join("'%s:%s'" % o for o in seen))
PY
)"
  [ -n "$CODE_OBJS" ] || { echo "upgrade_code.sql tidak membuat objek kode apa pun" >&2; exit 1; }

  echo "==> upgrade_code.sql: snapshot data dan objek kode (${PREFIX}_*)"
  "$SQL" -S "$DB_CONN" <<SQLEOF
set define off
set serveroutput on
whenever sqlerror exit failure rollback
begin
   execute immediate 'drop table pandawa_upg_snapshot purge';
exception
   when others then
      if sqlcode != -942 then
         raise;
      end if;
end;
/
create table pandawa_upg_snapshot (
   phase varchar2(10)
  ,kind  varchar2(10)
  ,name  varchar2(300)
  ,val   number
);
create or replace procedure pandawa_upg_fingerprint (
   p_phase in varchar2
)
is
   l_sql  varchar2(32767);
   l_rows number;
   l_hash number;
begin
   delete from pandawa_upg_snapshot where phase = p_phase;
   for t in (select table_name
               from user_tables
              where table_name like '${PREFIX}\_%' escape '\'
              order by table_name)
   loop
      l_sql := 'select count(*), 0';
      for c in (select column_name
                  from user_tab_cols
                 where table_name = t.table_name
                   and hidden_column = 'NO'
                   and data_type not in ('CLOB', 'NCLOB', 'BLOB', 'BFILE', 'LONG', 'LONG RAW', 'XMLTYPE')
                 order by column_id)
      loop
         l_sql := l_sql || ' + nvl(sum(ora_hash(' || dbms_assert.enquote_name(c.column_name, false) || ')), 0)';
      end loop;
      execute immediate l_sql || ' from ' || dbms_assert.enquote_name(t.table_name, false)
         into l_rows, l_hash;
      insert into pandawa_upg_snapshot values (p_phase, 'ROWS', t.table_name, l_rows);
      insert into pandawa_upg_snapshot values (p_phase, 'HASH', t.table_name, l_hash);
   end loop;
   insert into pandawa_upg_snapshot
   select p_phase, 'OBJ', object_type || ' ' || object_name, case status when 'VALID' then 1 else 0 end
     from user_objects
    where object_name like '${PREFIX}\_%' escape '\'
      and object_type in ('PACKAGE', 'PACKAGE BODY', 'TRIGGER', 'VIEW', 'FUNCTION', 'PROCEDURE');
   commit;
end pandawa_upg_fingerprint;
/
exec pandawa_upg_fingerprint('BEFORE')
declare
   l_rows    number;
   l_invalid number;
begin
   select nvl(sum(val), 0) into l_rows from pandawa_upg_snapshot where phase = 'BEFORE' and kind = 'ROWS';
   select count(*) into l_invalid from pandawa_upg_snapshot where phase = 'BEFORE' and kind = 'OBJ' and val = 0;
   if l_rows = 0 then
      raise_application_error(-20990, 'Schema tanpa data: uji upgrade_code.sql tidak bermakna (seed kosong?).');
   end if;
   if l_invalid > 0 then
      raise_application_error(-20990, l_invalid || ' objek INVALID sebelum upgrade.');
   end if;
   dbms_output.put_line('Snapshot: ' || l_rows || ' baris di tabel ${PREFIX}_*');
end;
/
exit
SQLEOF

  run_sql database/upgrade_code.sql
  upgrade_check "1: di atas kode terpasang"

  echo "==> drop package/trigger/view yang dibuat upgrade_code.sql (meniru kode lama hilang)"
  "$SQL" -S "$DB_CONN" <<SQLEOF
set define off
set serveroutput on
whenever sqlerror exit failure rollback
declare
   l_kind    varchar2(30);
   l_name    varchar2(128);
   l_dropped number := 0;
   l_left    number;
begin
   for r in (select column_value as obj from table(sys.odcivarchar2list(${CODE_OBJS})))
   loop
      l_kind := substr(r.obj, 1, instr(r.obj, ':') - 1);
      l_name := substr(r.obj, instr(r.obj, ':') + 1);
      execute immediate 'drop ' || lower(l_kind) || ' ' || dbms_assert.enquote_name(l_name, false);
      l_dropped := l_dropped + 1;
   end loop;
   select count(*)
     into l_left
     from user_objects
    where object_type || ':' || object_name in (select column_value from table(sys.odcivarchar2list(${CODE_OBJS})));
   if l_left > 0 then
      raise_application_error(-20992, l_left || ' objek masih ada setelah drop.');
   end if;
   dbms_output.put_line('Di-drop: ' || l_dropped || ' objek kode');
end;
/
exit
SQLEOF

  run_sql database/upgrade_code.sql
  upgrade_check "2: setelah kode di-drop"

  echo "==> test database ulang setelah upgrade"
  run_tests

  "$SQL" -S "$DB_CONN" <<SQLEOF
whenever sqlerror exit failure rollback
drop procedure pandawa_upg_fingerprint;
drop table pandawa_upg_snapshot purge;
exit
SQLEOF
fi
echo "SEMUA TEST DATABASE LULUS"
