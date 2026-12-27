import { expect, type Page } from '@playwright/test';
import { mkdir, writeFile } from 'node:fs/promises';
import { join } from 'node:path';

const shots = process.env.REDESIGN_SHOTS_DIR ?? 'test-results/redesign';

/** Wait for data and for both native CSS and JS-driven springs to finish. */
export async function captureRedesign(page: Page, filename: string) {
  await expect(page.locator('.da-skeleton:visible')).toHaveCount(0);
  await page.evaluate(() => document.fonts.ready.then(() => undefined));
  let previous: Buffer | undefined;
  await expect
    .poll(
      async () => {
        const current = await page.screenshot({ animations: 'disabled', scale: 'css' });
        const stable = previous?.equals(current);
        previous = current;
        return stable;
      },
      { message: `Waiting for a stable layout in ${filename}` },
    )
    .toBe(true);
  await mkdir(shots, { recursive: true });
  await writeFile(join(shots, filename), previous!);
}
