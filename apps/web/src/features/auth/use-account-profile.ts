import { useQuery } from '@tanstack/react-query';
import { getCurrentAccount } from './draft-account';

export function useAccountProfile(options?: { enabled?: boolean | undefined }) {
  return useQuery({
    queryKey: ['auth', 'me'],
    queryFn: ({ signal }) => getCurrentAccount(signal),
    staleTime: Infinity,
    ...(options?.enabled === undefined ? {} : { enabled: options.enabled }),
  });
}
