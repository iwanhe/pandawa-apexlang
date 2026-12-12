import { expect, test } from '@playwright/test';
import { closeDialogs, collectDiagnostics, login, openDialog, pageUrl, waitApex } from './helpers';

/**
 * Konfigurasi aman dari deployments/default.json (T4, generator 1.7.0).
 * Hanya terbukti setelah zip dari generator >= 1.7.0 di-import dengan Replace Existing Application:
 *   - debug aplikasi mati: parameter debug di URL diabaikan;
 *   - Session State Protection (SSP) aktif: Home (pageAccessProtection argumentsMustHaveChecksum)
 *     menolak URL dengan argumen tanpa checksum, sedangkan link buatan APEX (dengan checksum),
 *     misalnya link Edit di report yang mengisi primary key form, tetap berfungsi.
 * Aplikasi yang masih hasil import generator <= 1.6.0 gagal di test ini (debug menyala, SSP mati).
 */

/** URL halaman yang sama dengan tambahan parameter debug, untuk friendly URL dan f?p. */
function withDebug(url: string): string {
  const u = new URL(url);
  if (u.pathname.includes('/r/')) {
    u.searchParams.set('debug', 'YES');
    return u.toString();
  }
  const [app, pageNo, session] = (u.searchParams.get('p') ?? '').split(':');
  u.search = `?p=${app}:${pageNo}:${session ?? ''}::YES`;
  return u.toString();
}

/** URL halaman dengan argumen clear cache tanpa checksum. */
function withClearCache(url: string, pageNo: number): string {
  const u = new URL(url);
  if (u.pathname.includes('/r/')) {
    u.searchParams.set('clear', 'RP');
    return u.toString();
  }
  const [app, , session] = (u.searchParams.get('p') ?? '').split(':');
  u.search = `?p=${app}:${pageNo}:${session ?? ''}::NO:RP`;
  return u.toString();
}

const SSP_ERROR = /session state protection|checksum/i;

test.describe('konfigurasi aman (debug, Session State Protection)', () => {
  test.skip(({ isMobile }) => isMobile, 'Konfigurasi aplikasi cukup dicek di desktop');

  test('debug=YES di URL diabaikan karena debug aplikasi mati', async ({ page }, testInfo) => {
    const diag = collectDiagnostics(page);
    try {
      await login(page);
      const home = pageUrl(page.url(), 'home', 100);
      await page.goto(withDebug(home));
      await waitApex(page);
      const state = await page.evaluate(() => {
        const w = window as unknown as { apex?: { debug?: { getLevel?: () => number } } };
        const input = document.getElementById('pdebug') as HTMLInputElement | null;
        return { level: w.apex?.debug?.getLevel?.() ?? -1, pdebug: input?.value ?? null };
      });
      await testInfo.attach('debug.json', { body: JSON.stringify(state), contentType: 'application/json' });
      expect(state.level, `apex.debug.getLevel() = ${state.level}, pdebug = ${state.pdebug}`).toBe(0);
      expect(state.pdebug ?? '', 'pdebug').not.toMatch(/YES|LEVEL/i);
    } finally {
      await diag.attach(testInfo);
    }
  });

  test('Home menolak argumen URL tanpa checksum (SSP aktif)', async ({ page }, testInfo) => {
    const diag = collectDiagnostics(page);
    try {
      await login(page);
      const home = pageUrl(page.url(), 'home', 100);
      const resp = await page.goto(withClearCache(home, 100));
      await page.waitForLoadState('load');
      const body = await page.locator('body').innerText();
      await testInfo.attach('home-tanpa-checksum.txt', { body: `HTTP ${resp?.status()}\n${body}`, contentType: 'text/plain' });
      expect(body, 'URL dengan clear cache tanpa checksum seharusnya ditolak SSP').toMatch(SSP_ERROR);
    } finally {
      await diag.attach(testInfo);
    }
  });

  test('link Edit di report (mengisi primary key dengan checksum) tetap membuka form', async ({ page }, testInfo) => {
    const diag = collectDiagnostics(page);
    try {
      await login(page);
      await page.goto(pageUrl(page.url(), 'requests', 300));
      await waitApex(page);
      const frame = await openDialog(page, 'request');
      expect(frame, 'Link ke form request tidak ditemukan di halaman requests').not.toBeNull();
      const body = await frame!.locator('body').innerText();
      await testInfo.attach('form-request.txt', { body, contentType: 'text/plain' });
      expect(body, 'Form request terbuka dengan error SSP').not.toMatch(SSP_ERROR);
      expect(body, 'Form request terbuka dengan error ORA-').not.toMatch(/ORA-\d{5}/);
      await closeDialogs(page);
    } finally {
      await diag.attach(testInfo);
    }
  });
});
