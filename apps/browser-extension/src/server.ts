import { normalizeBaseUrl, validateVerificationUri } from '@dontsapp/sdk';

export function normalizeServer(value: string): string {
  try {
    const normalized = normalizeBaseUrl(value);
    const url = new URL(normalized);
    const loopback =
      url.hostname === 'localhost' || url.hostname === '[::1]' || /^127\.\d{1,3}\.\d{1,3}\.\d{1,3}$/.test(url.hostname);
    if ((url.protocol !== 'https:' && !(url.protocol === 'http:' && loopback)) || normalized !== url.origin)
      throw new Error();
    return url.origin;
  } catch {
    throw new Error('INVALID_SERVER');
  }
}
export const serverPermission = (server: string) => ({ origins: [`${normalizeServer(server)}/*`] });
export function verificationUrl(value: string, server: string): string {
  try {
    return validateVerificationUri(value, {
      expectedOrigin: normalizeServer(server),
      expectedPath: '/authorize-device',
    });
  } catch {
    throw new Error('INVALID_VERIFICATION_URL');
  }
}
