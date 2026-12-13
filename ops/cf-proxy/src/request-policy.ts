export interface ProxyEnv {
  PROXY_AUTH_TOKEN?: string;
  OPENAI_UPSTREAM_ORIGIN?: string;
}

const MAX_TARGET_URL_LENGTH = 4096;
const BLOCKED_EXACT_HOSTS = new Set(['localhost', 'ddonts.com']);
const BLOCKED_HOST_SUFFIXES = ['.localhost', '.local', '.internal', '.invalid', '.ddonts.com'];

// Matches ASCII control characters and whitespace anywhere in target URLs or headers.
export const UNSAFE_TEXT_CHARS = /[\u0000-\u001f\u007f\s]/;
const BEARER_HEADER_PATTERN = /^Bearer\s+(\S+)$/i;

type TimingSafeSubtleCrypto = SubtleCrypto & {
  timingSafeEqual?: (a: ArrayBuffer | ArrayBufferView, b: ArrayBuffer | ArrayBufferView) => boolean;
};

type TargetValidationResult =
  | { ok: true; url: URL }
  | { ok: false; status: 400 | 403; error: 'invalid_url' | 'blocked_target'; message: string };

export function jsonResponse(
  status: number,
  payload: Record<string, unknown>,
  method: string,
  extraHeaders?: Record<string, string>,
): Response {
  const headers = new Headers({
    'Cache-Control': 'no-store',
    'Content-Type': 'application/json; charset=utf-8',
    'X-Content-Type-Options': 'nosniff',
  });
  if (extraHeaders) {
    for (const [key, value] of Object.entries(extraHeaders)) {
      headers.set(key, value);
    }
  }
  return new Response(method === 'HEAD' ? null : JSON.stringify(payload), {
    status,
    headers,
  });
}

async function constantTimeTokenMatch(provided: string, expected: string): Promise<boolean> {
  const encoder = new TextEncoder();
  const [providedDigest, expectedDigest] = await Promise.all([
    crypto.subtle.digest('SHA-256', encoder.encode(provided)),
    crypto.subtle.digest('SHA-256', encoder.encode(expected)),
  ]);
  const subtle = crypto.subtle as TimingSafeSubtleCrypto;
  if (typeof subtle.timingSafeEqual === 'function') {
    return subtle.timingSafeEqual(providedDigest, expectedDigest);
  }
  const left = new Uint8Array(providedDigest);
  const right = new Uint8Array(expectedDigest);
  if (left.length !== right.length) {
    return false;
  }
  let diff = 0;
  for (let i = 0; i < left.length; i++) {
    diff |= (left[i] ?? 0) ^ (right[i] ?? 0);
  }
  return diff === 0;
}

function parseIpv4Octets(host: string): [number, number, number, number] | null {
  const parts = host.split('.');
  if (parts.length !== 4) {
    return null;
  }
  const octets: number[] = [];
  for (const part of parts) {
    if (!/^(?:0|[1-9][0-9]{0,2})$/.test(part)) {
      return null;
    }
    const value = Number(part);
    if (value < 0 || value > 255) {
      return null;
    }
    octets.push(value);
  }
  return [octets[0]!, octets[1]!, octets[2]!, octets[3]!];
}

function isBlockedIpv4(octets: [number, number, number, number]): boolean {
  const [a, b, c] = octets;
  if (a === 0 || a === 10 || a === 127 || a >= 224) {
    return true;
  }
  if (a === 100 && b >= 64 && b <= 127) {
    return true;
  }
  if (a === 169 && b === 254) {
    return true;
  }
  if (a === 172 && b >= 16 && b <= 31) {
    return true;
  }
  if (a === 192 && (b === 168 || (b === 0 && (c === 0 || c === 2)) || (b === 88 && c === 99))) {
    return true;
  }
  if (a === 198 && (b === 18 || b === 19 || (b === 51 && c === 100))) {
    return true;
  }
  if (a === 203 && b === 0 && c === 113) {
    return true;
  }
  return false;
}

function parseIpv6Hextets(literal: string): Uint16Array | null {
  if (!literal || literal.includes('%')) {
    return null;
  }
  const doubleColonParts = literal.split('::');
  if (doubleColonParts.length > 2) {
    return null;
  }

  const expandGroup = (section: string): number[] | null => {
    if (!section) {
      return [];
    }
    const tokens = section.split(':');
    const values: number[] = [];
    for (let index = 0; index < tokens.length; index++) {
      const token = tokens[index] ?? '';
      if (token.includes('.')) {
        if (index !== tokens.length - 1) {
          return null;
        }
        const octets = parseIpv4Octets(token);
        if (!octets) {
          return null;
        }
        values.push((octets[0] << 8) | octets[1], (octets[2] << 8) | octets[3]);
        continue;
      }
      if (!/^[0-9a-f]{1,4}$/i.test(token)) {
        return null;
      }
      values.push(Number.parseInt(token, 16));
    }
    return values;
  };

  if (doubleColonParts.length === 1) {
    const groups = expandGroup(doubleColonParts[0] ?? '');
    if (!groups || groups.length !== 8) {
      return null;
    }
    return Uint16Array.from(groups);
  }

  const left = expandGroup(doubleColonParts[0] ?? '');
  const right = expandGroup(doubleColonParts[1] ?? '');
  if (!left || !right || left.length + right.length >= 8) {
    return null;
  }
  const zeros = new Array<number>(8 - left.length - right.length).fill(0);
  return Uint16Array.from([...left, ...zeros, ...right]);
}

function isBlockedIpv6(words: Uint16Array): boolean {
  const w0 = words[0] ?? 0;
  const w1 = words[1] ?? 0;
  const w2 = words[2] ?? 0;
  // Require global unicast 2000::/3, rejecting ::, ::1, ::ffff:0:0/96, 64:ff9b::/96, ULA fc00::/7, fe80::/10, ff00::/8.
  if ((w0 & 0xe000) !== 0x2000) {
    return true;
  }
  // Reject 6to4 (2002::/16) and legacy 6bone (3ffe::/16) IPv6-transition prefixes.
  if (w0 === 0x2002 || w0 === 0x3ffe) {
    return true;
  }
  // Reject Teredo (2001::/32), 2001:1::/32, benchmarking (2001:2::/48), ORCHID(v2) (2001:10::/28, 2001:20::/28), and docs (2001:db8::/32).
  if (
    w0 === 0x2001 &&
    (w1 === 0x0000 ||
      w1 === 0x0001 ||
      (w1 === 0x0002 && w2 === 0x0000) ||
      (w1 & 0xfff0) === 0x0010 ||
      (w1 & 0xfff0) === 0x0020 ||
      w1 === 0x0db8)
  ) {
    return true;
  }
  return false;
}

function hasAuthorityAtSign(rawUrl: string): boolean {
  const schemeSeparator = rawUrl.indexOf('://');
  const start = schemeSeparator >= 0 ? schemeSeparator + 3 : rawUrl.startsWith('//') ? 2 : -1;
  if (start < 0) {
    return false;
  }
  const rest = rawUrl.slice(start);
  const authorityEnd = rest.search(/[/?#]/);
  const authority = authorityEnd >= 0 ? rest.slice(0, authorityEnd) : rest;
  return authority.includes('@');
}

export function validateTargetUrl(
  rawTarget: string,
  baseUrl: URL | null,
  requestHostname: string,
): TargetValidationResult {
  const candidate = baseUrl ? rawTarget.trim() : rawTarget;
  if (!candidate || candidate.length > MAX_TARGET_URL_LENGTH || UNSAFE_TEXT_CHARS.test(candidate)) {
    return {
      ok: false,
      status: 400,
      error: 'invalid_url',
      message: 'Target URL is missing, too long, or contains invalid characters.',
    };
  }
  if (hasAuthorityAtSign(candidate)) {
    return {
      ok: false,
      status: 400,
      error: 'invalid_url',
      message: 'Target URL must not contain user credentials.',
    };
  }

  let parsed: URL;
  try {
    parsed = baseUrl ? new URL(candidate, baseUrl) : new URL(candidate);
  } catch {
    return {
      ok: false,
      status: 400,
      error: 'invalid_url',
      message: 'Target URL is malformed.',
    };
  }

  if (parsed.username !== '' || parsed.password !== '') {
    return {
      ok: false,
      status: 400,
      error: 'invalid_url',
      message: 'Target URL must not contain user credentials.',
    };
  }
  if (parsed.protocol !== 'https:') {
    return {
      ok: false,
      status: 400,
      error: 'invalid_url',
      message: 'Only https:// target URLs are permitted.',
    };
  }

  const rawHost = parsed.hostname.toLowerCase();
  if (!rawHost || rawHost.includes('%')) {
    return {
      ok: false,
      status: 403,
      error: 'blocked_target',
      message: 'Target host is not allowed.',
    };
  }

  const host = rawHost.endsWith('.') ? rawHost.slice(0, -1) : rawHost;
  if (!host || host.endsWith('.') || host.includes('..')) {
    return {
      ok: false,
      status: 400,
      error: 'invalid_url',
      message: 'Target host is invalid.',
    };
  }

  if (host.startsWith('[') && host.endsWith(']')) {
    const words = parseIpv6Hextets(host.slice(1, -1));
    if (!words || isBlockedIpv6(words)) {
      return {
        ok: false,
        status: 403,
        error: 'blocked_target',
        message: 'Target IPv6 literal is blocked.',
      };
    }
    return { ok: true, url: parsed };
  }

  if (/^[0-9.]+$/.test(host)) {
    const octets = parseIpv4Octets(host);
    if (!octets || isBlockedIpv4(octets)) {
      return {
        ok: false,
        status: 403,
        error: 'blocked_target',
        message: 'Target IPv4 literal is blocked.',
      };
    }
    return { ok: true, url: parsed };
  }

  const normalizedRequestHost = requestHostname.toLowerCase().replace(/\.$/, '');
  if (
    BLOCKED_EXACT_HOSTS.has(host) ||
    BLOCKED_HOST_SUFFIXES.some(suffix => host.endsWith(suffix)) ||
    (normalizedRequestHost !== '' && host === normalizedRequestHost) ||
    !host.includes('.')
  ) {
    return {
      ok: false,
      status: 403,
      error: 'blocked_target',
      message: 'Target host is blocked by SSRF and anti-loop policy.',
    };
  }

  return { ok: true, url: parsed };
}

export async function authorizeProxyRequest(
  request: Request,
  env: ProxyEnv,
  headerName: 'authorization' | 'x-proxy-authorization',
): Promise<Response | null> {
  const expectedToken = env.PROXY_AUTH_TOKEN;
  if (typeof expectedToken !== 'string' || expectedToken.trim().length === 0) {
    return jsonResponse(
      503,
      { error: 'proxy_not_configured', message: 'Proxy authentication secret is not configured.' },
      request.method,
    );
  }

  const authHeader = request.headers.get(headerName);
  const bearerMatch = authHeader ? BEARER_HEADER_PATTERN.exec(authHeader.trim()) : null;
  const providedToken = bearerMatch?.[1];
  if (!providedToken || !(await constantTimeTokenMatch(providedToken, expectedToken))) {
    const extraHeaders = headerName === 'authorization' ? { 'WWW-Authenticate': 'Bearer' } : undefined;
    return jsonResponse(
      401,
      { error: 'unauthorized', message: 'Valid Bearer authentication is required.' },
      request.method,
      extraHeaders,
    );
  }
  return null;
}

export function validateSingleTargetParam(
  request: Request,
  requestUrl: URL,
): { ok: true; url: URL } | { ok: false; response: Response } {
  const targetParams = requestUrl.searchParams.getAll('url');
  if (targetParams.length !== 1) {
    return {
      ok: false,
      response: jsonResponse(
        400,
        { error: 'invalid_url', message: 'Exactly one url query parameter is required.' },
        request.method,
      ),
    };
  }
  const validation = validateTargetUrl(targetParams[0] ?? '', null, requestUrl.hostname);
  if (!validation.ok) {
    return {
      ok: false,
      response: jsonResponse(
        validation.status,
        { error: validation.error, message: validation.message },
        request.method,
      ),
    };
  }
  return { ok: true, url: validation.url };
}
