import { createContext, type ReactNode, useContext } from 'react';
import { authenticatedFetch, authSession } from '../features/auth/auth-client';
import type { AuthSession } from '../features/auth/auth-session';

const AuthSessionContext = createContext<AuthSession | null>(null);
const AuthenticatedFetchContext = createContext<typeof fetch | null>(null);

export function AuthProviders({
  children,
  session = authSession,
  authFetch = authenticatedFetch,
}: {
  children: ReactNode;
  session?: AuthSession;
  authFetch?: typeof fetch;
}) {
  return (
    <AuthSessionContext.Provider value={session}>
      <AuthenticatedFetchContext.Provider value={authFetch}>{children}</AuthenticatedFetchContext.Provider>
    </AuthSessionContext.Provider>
  );
}

export function useAuthSession() {
  return useContext(AuthSessionContext) ?? authSession;
}

export function useAuthenticatedFetch() {
  return useContext(AuthenticatedFetchContext) ?? authenticatedFetch;
}
