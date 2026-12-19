import { createBackendClient } from '@dontsapp/api-client';
import { MotionRoot } from '@dontsapp/ui/kit/motion';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { createContext, type ReactNode, useContext, useState } from 'react';
import { authenticatedFetch, authSession } from '../features/auth/auth-client';
import type { AuthSession } from '../features/auth/auth-session';
import { getPlatform } from '../platform/runtime';
import { AuthProviders } from './auth-providers';

export { useAuthenticatedFetch, useAuthSession } from './auth-providers';

const backendClient = createBackendClient(getPlatform().apiOrigin, authenticatedFetch);
const BackendClientContext = createContext(backendClient);

export function AppProviders({
  children,
  client = backendClient,
  session = authSession,
  authFetch = authenticatedFetch,
}: {
  children: ReactNode;
  client?: ReturnType<typeof createBackendClient>;
  session?: AuthSession;
  authFetch?: typeof fetch;
}) {
  const [queryClient] = useState(
    () =>
      new QueryClient({
        defaultOptions: {
          queries: {
            staleTime: 30_000,
            gcTime: 10 * 60_000,
            refetchOnWindowFocus: false,
            retry: 1,
          },
        },
      }),
  );

  return (
    <MotionRoot>
      <AuthProviders session={session} authFetch={authFetch}>
        <BackendClientContext.Provider value={client}>
          <QueryClientProvider client={queryClient}>{children}</QueryClientProvider>
        </BackendClientContext.Provider>
      </AuthProviders>
    </MotionRoot>
  );
}

export function useBackendClient() {
  return useContext(BackendClientContext);
}
