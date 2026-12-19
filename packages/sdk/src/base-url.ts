import { SdkError } from './errors.js';

export function normalizeBaseUrl(value: string): string {
  try {
    const url = new URL(value.trim());
    if (!['http:', 'https:'].includes(url.protocol) || url.username || url.password || url.search || url.hash)
      throw new Error();
    return `${url.origin}${url.pathname.replace(/\/+$/, '')}`;
  } catch {
    throw new SdkError('invalid_input', 'baseUrl must be an HTTP(S) URL without credentials, query or fragment.');
  }
}

export interface VerificationUriOptions {
  expectedOrigin?: string;
  expectedPath?: string;
  deviceCode?: string;
}

/** 校验设备授权回调地址，禁止携带 credentials、hash、额外查询参数或泄露 deviceCode。 */
export function validateVerificationUri(value: string, options: VerificationUriOptions = {}): string {
  try {
    const url = new URL(value);
    if (
      !['http:', 'https:'].includes(url.protocol) ||
      url.username ||
      url.password ||
      url.hash ||
      (options.expectedOrigin !== undefined && url.origin !== options.expectedOrigin) ||
      (options.expectedPath !== undefined && url.pathname !== options.expectedPath) ||
      [...url.searchParams.keys()].some(key => key !== 'user_code') ||
      (options.deviceCode !== undefined && value.includes(options.deviceCode))
    ) {
      throw new Error();
    }
    return url.href;
  } catch {
    throw new SdkError('transport', '设备授权地址无效。');
  }
}
