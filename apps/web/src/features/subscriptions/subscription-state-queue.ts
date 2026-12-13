import { type QueryClient, useQueryClient } from '@tanstack/react-query';

const pending = new WeakMap<QueryClient, Promise<void>>();

export function useSubscriptionStateQueue() {
  const client = useQueryClient();
  return <T>(write: () => Promise<T>): Promise<T> => {
    const result = (pending.get(client) ?? Promise.resolve()).then(write);
    pending.set(
      client,
      result.then(
        () => undefined,
        () => undefined,
      ),
    );
    return result;
  };
}
