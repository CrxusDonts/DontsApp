export function sessionStorageKey(apiOrigin: string): string {
  return `dontsapp:backend:session:v1:${encodeURIComponent(new URL(apiOrigin).origin)}`;
}
