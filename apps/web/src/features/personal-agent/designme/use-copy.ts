import { useCopyState } from '../../../ui/copy-text';

export function useCopy() {
  const { state, copy } = useCopyState(2000);
  return { state, copy };
}
