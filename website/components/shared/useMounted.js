import { useSyncExternalStore } from "react";

const subscribe = () => () => {};

/** False in the server HTML and while React hydrates it, then true. */
export function useMounted() {
  return useSyncExternalStore(subscribe, () => true, () => false);
}
