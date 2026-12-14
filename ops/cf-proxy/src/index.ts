import {
  authorizeProxyRequest,
  jsonResponse,
  type ProxyEnv,
  UNSAFE_TEXT_CHARS,
  validateSingleTargetParam,
  validateTargetUrl,
} from './request-policy.ts';

export type { ProxyEnv } from './request-policy.ts';

const OPENAI_API_HOST = 'api.openai.com';
const OPENAI_PATH_PREFIX = '/openai';

export type FetchLike = (input: RequestInfo | URL, init?: RequestInit) => Promise<Response>;

export const MAX_PROXY_BODY_BYTES = 33_554_432; // 32 MiB
export const MAX_PROXY_REDIRECTS = 5;
const PROXY_USER_AGENT = 'DontsApp-Outbound-Proxy/1.0';

const REDIRECT_STATUSES = new Set([301, 302, 303, 307, 308]);
const EMPTY_BODY_STATUSES = new Set([204, 205, 304]);
const RELAY_ALLOWED_METHODS = new Set(['GET', 'HEAD', 'POST', 'PUT', 'PATCH', 'DELETE']);
const STRIPPED_RELAY_REQUEST_HEADERS = new Set([
  'x-proxy-authorization',
  'host',
  'connection',
  'keep-alive',
  'proxy-authenticate',
  'proxy-authorization',
  'te',
  'trailer',
  'transfer-encoding',
  'upgrade',
  'cookie',
  'content-length',
  'accept-encoding',
  'cdn-loop',
  'true-client-ip',
  'x-real-ip',
]);
const STRIPPED_RELAY_REQUEST_PREFIXES = ['cf-', 'x-forwarded-', 'x-amzn-'];
const SAFE_RELAY_RESPONSE_HEADERS = [
  'content-type',
  'etag',
  'mcp-session-id',
  'connect-content-encoding',
  'connect-accept-encoding',
  'retry-after',
  'x-request-id',
  'openai-processing-ms',
  'openai-version',
  'x-accel-buffering',
];

const CONTROL_CHARS = /[\u0000-\u001f\u007f]/;
function errorMessage(error: unknown): string {
  return error instanceof Error ? error.message : String(error);
}

function sanitizeAcceptHeader(rawAccept: string | null): string {
  if (!rawAccept) {
    return '*/*';
  }
  const trimmed = rawAccept.trim();
  if (!trimmed || trimmed.length > 512 || CONTROL_CHARS.test(trimmed)) {
    return '*/*';
  }
  return trimmed;
}

function parseContentLength(raw: string | null): number | null {
  if (raw === null) {
    return null;
  }
  const trimmed = raw.trim();
  if (!/^\d+$/.test(trimmed)) {
    return null;
  }
  const parsed = Number(trimmed);
  return Number.isSafeInteger(parsed) ? parsed : null;
}

function createByteLimitTransform(
  limitMessage: string,
  onOverflow?: () => void,
): TransformStream<Uint8Array, Uint8Array> {
  let bytesTransferred = 0;
  return new TransformStream<Uint8Array, Uint8Array>({
    transform(chunk, controller) {
      bytesTransferred += chunk.byteLength;
      if (bytesTransferred > MAX_PROXY_BODY_BYTES) {
        onOverflow?.();
        controller.error(new RangeError(limitMessage));
        return;
      }
      controller.enqueue(chunk);
    },
  });
}

function buildSafeResponseHeaders(upstreamResponse: Response, parsedContentLength: number | null): Headers {
  const headers = new Headers({
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
  });
  const contentType = upstreamResponse.headers.get('content-type');
  if (contentType && !CONTROL_CHARS.test(contentType)) {
    headers.set('Content-Type', contentType);
  }
  const etag = upstreamResponse.headers.get('etag');
  if (etag && !CONTROL_CHARS.test(etag)) {
    headers.set('ETag', etag);
  }
  const lastModified = upstreamResponse.headers.get('last-modified');
  if (lastModified && !CONTROL_CHARS.test(lastModified)) {
    headers.set('Last-Modified', lastModified);
  }
  const contentEncoding = upstreamResponse.headers.get('content-encoding')?.trim().toLowerCase();
  if (parsedContentLength !== null && (!contentEncoding || contentEncoding === 'identity')) {
    headers.set('Content-Length', String(parsedContentLength));
  }
  return headers;
}

function buildRelayRequestHeaders(incomingHeaders: Headers): Headers {
  const headers = new Headers();
  incomingHeaders.forEach((value, rawName) => {
    const name = rawName.toLowerCase();
    if (STRIPPED_RELAY_REQUEST_HEADERS.has(name)) {
      return;
    }
    if (STRIPPED_RELAY_REQUEST_PREFIXES.some(prefix => name.startsWith(prefix))) {
      return;
    }
    if (CONTROL_CHARS.test(value)) {
      return;
    }
    headers.append(rawName, value);
  });
  if (!headers.has('user-agent')) {
    headers.set('User-Agent', PROXY_USER_AGENT);
  }
  return headers;
}

function buildRelayResponseHeaders(upstreamResponse: Response, parsedContentLength: number | null): Headers {
  const headers = new Headers({
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
  });
  for (const name of SAFE_RELAY_RESPONSE_HEADERS) {
    const value = upstreamResponse.headers.get(name);
    if (value && !CONTROL_CHARS.test(value)) {
      headers.set(name, value);
    }
  }
  if (REDIRECT_STATUSES.has(upstreamResponse.status)) {
    const location = upstreamResponse.headers.get('location');
    if (location && !CONTROL_CHARS.test(location)) {
      headers.set('Location', location);
    }
  }
  const contentEncoding = upstreamResponse.headers.get('content-encoding')?.trim().toLowerCase();
  if (parsedContentLength !== null && (!contentEncoding || contentEncoding === 'identity')) {
    headers.set('Content-Length', String(parsedContentLength));
  }
  return headers;
}

async function handleFetchProxy(
  request: Request,
  requestUrl: URL,
  env: ProxyEnv,
  upstreamFetch: FetchLike,
): Promise<Response> {
  const authError = await authorizeProxyRequest(request, env, 'authorization');
  if (authError) {
    return authError;
  }

  const targetResult = validateSingleTargetParam(request, requestUrl);
  if (!targetResult.ok) {
    return targetResult.response;
  }

  const upstreamHeaders = new Headers({
    Accept: sanitizeAcceptHeader(request.headers.get('accept')),
    'User-Agent': PROXY_USER_AGENT,
  });
  const ifNoneMatch = request.headers.get('if-none-match')?.trim();
  if (ifNoneMatch && ifNoneMatch.length <= 512 && !CONTROL_CHARS.test(ifNoneMatch)) {
    upstreamHeaders.set('If-None-Match', ifNoneMatch);
  }
  const ifModifiedSince = request.headers.get('if-modified-since')?.trim();
  if (ifModifiedSince && ifModifiedSince.length <= 128 && !CONTROL_CHARS.test(ifModifiedSince)) {
    upstreamHeaders.set('If-Modified-Since', ifModifiedSince);
  }

  const requireFinalUrl = request.headers.get('X-Donts-Require-Final-URL') === '1';
  if (requireFinalUrl) {
    upstreamHeaders.set('Accept-Encoding', 'gzip');
  }
  let currentUrl = targetResult.url;
  for (let redirects = 0; redirects <= MAX_PROXY_REDIRECTS; redirects++) {
    let upstreamResponse: Response;
    try {
      upstreamResponse = await upstreamFetch(
        new Request(currentUrl.toString(), {
          method: request.method,
          headers: upstreamHeaders,
          redirect: 'manual',
        }),
      );
    } catch (error) {
      console.error(
        JSON.stringify({
          event: 'outbound_proxy_fetch_failed',
          hop: redirects,
          host: currentUrl.hostname,
          // Transport errors may contain the entire subscription URL, including private parameters.
          error: requireFinalUrl ? 'fetch_failed' : errorMessage(error),
        }),
      );
      return jsonResponse(
        502,
        { error: 'upstream_fetch_failed', message: 'Failed to reach upstream HTTPS target.' },
        request.method,
      );
    }

    if (REDIRECT_STATUSES.has(upstreamResponse.status)) {
      const location = upstreamResponse.headers.get('location');
      await upstreamResponse.body?.cancel();
      if (redirects >= MAX_PROXY_REDIRECTS) {
        return jsonResponse(
          502,
          { error: 'too_many_redirects', message: `Upstream exceeded maximum of ${MAX_PROXY_REDIRECTS} redirects.` },
          request.method,
        );
      }
      if (!location || location.trim().length === 0) {
        return jsonResponse(
          502,
          { error: 'invalid_redirect', message: 'Upstream redirect response omitted Location header.' },
          request.method,
        );
      }
      const nextValidation = validateTargetUrl(location, currentUrl, requestUrl.hostname);
      if (!nextValidation.ok) {
        return jsonResponse(
          nextValidation.status,
          { error: nextValidation.error, message: nextValidation.message },
          request.method,
        );
      }
      currentUrl = nextValidation.url;
      continue;
    }

    const parsedContentLength = parseContentLength(upstreamResponse.headers.get('content-length'));
    if (parsedContentLength !== null && parsedContentLength > MAX_PROXY_BODY_BYTES) {
      await upstreamResponse.body?.cancel();
      return jsonResponse(
        413,
        {
          error: 'payload_too_large',
          message: `Upstream response exceeded ${MAX_PROXY_BODY_BYTES} bytes limit.`,
        },
        request.method,
      );
    }

    const responseHeaders = buildSafeResponseHeaders(upstreamResponse, parsedContentLength);
    // Resolve relative feed and article links against the validated final hop, never an upstream header.
    if (requireFinalUrl) {
      responseHeaders.set('X-Donts-Final-URL', currentUrl.href);
    }
    if (request.method === 'HEAD' || EMPTY_BODY_STATUSES.has(upstreamResponse.status) || !upstreamResponse.body) {
      await upstreamResponse.body?.cancel();
      return new Response(null, {
        status: upstreamResponse.status,
        statusText: upstreamResponse.statusText,
        headers: responseHeaders,
      });
    }

    const byteCounter = createByteLimitTransform(`Upstream response exceeded ${MAX_PROXY_BODY_BYTES} bytes limit`);
    return new Response(upstreamResponse.body.pipeThrough(byteCounter), {
      status: upstreamResponse.status,
      statusText: upstreamResponse.statusText,
      headers: responseHeaders,
    });
  }

  return jsonResponse(
    502,
    { error: 'too_many_redirects', message: `Upstream exceeded maximum of ${MAX_PROXY_REDIRECTS} redirects.` },
    request.method,
  );
}

function isOfficialOpenAiTarget(targetUrl: URL): boolean {
  const host = targetUrl.hostname.toLowerCase().replace(/\.$/, '');
  return (
    targetUrl.protocol === 'https:' && host === OPENAI_API_HOST && (targetUrl.port === '' || targetUrl.port === '443')
  );
}

function resolveOpenAiUpstreamOrigin(
  env: ProxyEnv,
  requestHostname: string,
  method: string,
): { ok: true; origin: URL | null } | { ok: false; response: Response } {
  const rawOrigin = env.OPENAI_UPSTREAM_ORIGIN;
  if (typeof rawOrigin !== 'string' || rawOrigin.trim().length === 0) {
    return { ok: true, origin: null };
  }
  const validation = validateTargetUrl(rawOrigin.trim(), null, requestHostname);
  if (!validation.ok || validation.url.pathname !== '/' || validation.url.search !== '' || validation.url.hash !== '') {
    return {
      ok: false,
      response: jsonResponse(
        503,
        { error: 'proxy_not_configured', message: 'OpenAI upstream origin configuration is invalid.' },
        method,
      ),
    };
  }
  return { ok: true, origin: validation.url };
}

function validateOpenAiPathTarget(
  request: Request,
  requestUrl: URL,
): { ok: true; url: URL } | { ok: false; response: Response } {
  const suffix = requestUrl.pathname.slice(OPENAI_PATH_PREFIX.length);
  const upstreamPath = suffix.length > 0 ? suffix : '/';
  if (
    !upstreamPath.startsWith('/') ||
    upstreamPath.startsWith('//') ||
    UNSAFE_TEXT_CHARS.test(upstreamPath) ||
    UNSAFE_TEXT_CHARS.test(requestUrl.search)
  ) {
    return {
      ok: false,
      response: jsonResponse(400, { error: 'invalid_url', message: 'OpenAI proxy path is invalid.' }, request.method),
    };
  }
  let targetUrl: URL;
  try {
    targetUrl = new URL(`${upstreamPath}${requestUrl.search}`, `https://${OPENAI_API_HOST}`);
  } catch {
    return {
      ok: false,
      response: jsonResponse(400, { error: 'invalid_url', message: 'OpenAI proxy path is malformed.' }, request.method),
    };
  }
  if (!isOfficialOpenAiTarget(targetUrl)) {
    return {
      ok: false,
      response: jsonResponse(
        400,
        { error: 'invalid_url', message: 'OpenAI proxy path must stay on api.openai.com.' },
        request.method,
      ),
    };
  }
  return { ok: true, url: targetUrl };
}

async function relayToValidatedTarget(
  request: Request,
  requestUrl: URL,
  targetUrl: URL,
  env: ProxyEnv,
  upstreamFetch: FetchLike,
): Promise<Response> {
  const requestContentLength = parseContentLength(request.headers.get('content-length'));
  if (requestContentLength !== null && requestContentLength > MAX_PROXY_BODY_BYTES) {
    await request.body?.cancel();
    return jsonResponse(
      413,
      {
        error: 'payload_too_large',
        message: `Relay request exceeded ${MAX_PROXY_BODY_BYTES} bytes limit.`,
      },
      request.method,
    );
  }

  let fetchUrl = targetUrl;
  let attachUpstreamProxyAuth = false;
  if (isOfficialOpenAiTarget(targetUrl)) {
    const upstreamOrigin = resolveOpenAiUpstreamOrigin(env, requestUrl.hostname, request.method);
    if (!upstreamOrigin.ok) {
      await request.body?.cancel();
      return upstreamOrigin.response;
    }
    if (upstreamOrigin.origin !== null) {
      fetchUrl = new URL(`${targetUrl.pathname}${targetUrl.search}`, upstreamOrigin.origin);
      attachUpstreamProxyAuth = true;
    }
  }

  const upstreamHeaders = buildRelayRequestHeaders(request.headers);
  if (attachUpstreamProxyAuth) {
    upstreamHeaders.set('X-Proxy-Authorization', `Bearer ${env.PROXY_AUTH_TOKEN!.trim()}`);
  }
  const requestInit: RequestInit & { duplex?: 'half' } = {
    method: request.method,
    headers: upstreamHeaders,
    redirect: 'manual',
  };

  let requestOverflow = false;
  if (request.method !== 'GET' && request.method !== 'HEAD' && request.body !== null) {
    const requestLimiter = createByteLimitTransform(
      `Relay request exceeded ${MAX_PROXY_BODY_BYTES} bytes limit`,
      () => {
        requestOverflow = true;
      },
    );
    requestInit.body = request.body.pipeThrough(requestLimiter);
    requestInit.duplex = 'half';
  }

  let upstreamResponse: Response;
  try {
    upstreamResponse = await upstreamFetch(new Request(fetchUrl.toString(), requestInit));
  } catch (error) {
    if (requestOverflow) {
      return jsonResponse(
        413,
        {
          error: 'payload_too_large',
          message: `Relay request exceeded ${MAX_PROXY_BODY_BYTES} bytes limit.`,
        },
        request.method,
      );
    }
    console.error(
      JSON.stringify({
        event: 'outbound_proxy_relay_failed',
        method: request.method,
        host: targetUrl.hostname,
        error: errorMessage(error),
      }),
    );
    return jsonResponse(
      502,
      { error: 'upstream_fetch_failed', message: 'Failed to reach upstream HTTPS target.' },
      request.method,
    );
  }

  const parsedContentLength = parseContentLength(upstreamResponse.headers.get('content-length'));
  if (parsedContentLength !== null && parsedContentLength > MAX_PROXY_BODY_BYTES) {
    await upstreamResponse.body?.cancel();
    return jsonResponse(
      413,
      {
        error: 'payload_too_large',
        message: `Upstream response exceeded ${MAX_PROXY_BODY_BYTES} bytes limit.`,
      },
      request.method,
    );
  }

  const responseHeaders = buildRelayResponseHeaders(upstreamResponse, parsedContentLength);
  if (request.method === 'HEAD' || EMPTY_BODY_STATUSES.has(upstreamResponse.status) || !upstreamResponse.body) {
    await upstreamResponse.body?.cancel();
    return new Response(null, {
      status: upstreamResponse.status,
      statusText: upstreamResponse.statusText,
      headers: responseHeaders,
    });
  }

  const byteCounter = createByteLimitTransform(`Upstream response exceeded ${MAX_PROXY_BODY_BYTES} bytes limit`);
  return new Response(upstreamResponse.body.pipeThrough(byteCounter), {
    status: upstreamResponse.status,
    statusText: upstreamResponse.statusText,
    headers: responseHeaders,
  });
}

async function handleApiRelayProxy(
  request: Request,
  requestUrl: URL,
  env: ProxyEnv,
  upstreamFetch: FetchLike,
): Promise<Response> {
  const authError = await authorizeProxyRequest(request, env, 'x-proxy-authorization');
  if (authError) {
    await request.body?.cancel();
    return authError;
  }

  const targetResult = validateSingleTargetParam(request, requestUrl);
  if (!targetResult.ok) {
    await request.body?.cancel();
    return targetResult.response;
  }

  return relayToValidatedTarget(request, requestUrl, targetResult.url, env, upstreamFetch);
}

async function handleOpenAiPathProxy(
  request: Request,
  requestUrl: URL,
  env: ProxyEnv,
  upstreamFetch: FetchLike,
): Promise<Response> {
  const authError = await authorizeProxyRequest(request, env, 'x-proxy-authorization');
  if (authError) {
    await request.body?.cancel();
    return authError;
  }

  const targetResult = validateOpenAiPathTarget(request, requestUrl);
  if (!targetResult.ok) {
    await request.body?.cancel();
    return targetResult.response;
  }

  return relayToValidatedTarget(request, requestUrl, targetResult.url, env, upstreamFetch);
}

export async function handleRequest(
  request: Request,
  env: ProxyEnv = {},
  upstreamFetch: FetchLike = fetch,
): Promise<Response> {
  const requestUrl = new URL(request.url);
  if (requestUrl.pathname === '/health') {
    if (request.method !== 'GET' && request.method !== 'HEAD') {
      return jsonResponse(
        405,
        { error: 'method_not_allowed', message: 'Only GET and HEAD methods are supported.' },
        request.method,
        { Allow: 'GET, HEAD' },
      );
    }
    return jsonResponse(200, { status: 'UP' }, request.method);
  }
  if (requestUrl.pathname === '/fetch') {
    if (request.method !== 'GET' && request.method !== 'HEAD') {
      return jsonResponse(
        405,
        { error: 'method_not_allowed', message: 'Only GET and HEAD methods are supported.' },
        request.method,
        { Allow: 'GET, HEAD' },
      );
    }
    return handleFetchProxy(request, requestUrl, env, upstreamFetch);
  }
  if (requestUrl.pathname === '/proxy') {
    if (!RELAY_ALLOWED_METHODS.has(request.method)) {
      return jsonResponse(
        405,
        { error: 'method_not_allowed', message: 'Only GET, HEAD, POST, PUT, PATCH and DELETE methods are supported.' },
        request.method,
        { Allow: 'GET, HEAD, POST, PUT, PATCH, DELETE' },
      );
    }
    return handleApiRelayProxy(request, requestUrl, env, upstreamFetch);
  }
  if (requestUrl.pathname === OPENAI_PATH_PREFIX || requestUrl.pathname.startsWith(`${OPENAI_PATH_PREFIX}/`)) {
    if (!RELAY_ALLOWED_METHODS.has(request.method)) {
      return jsonResponse(
        405,
        { error: 'method_not_allowed', message: 'Only GET, HEAD, POST, PUT, PATCH and DELETE methods are supported.' },
        request.method,
        { Allow: 'GET, HEAD, POST, PUT, PATCH, DELETE' },
      );
    }
    return handleOpenAiPathProxy(request, requestUrl, env, upstreamFetch);
  }

  return jsonResponse(404, { error: 'not_found', message: 'Endpoint not found.' }, request.method);
}

export default {
  fetch(request: Request, env: ProxyEnv): Promise<Response> {
    return handleRequest(request, env);
  },
};
