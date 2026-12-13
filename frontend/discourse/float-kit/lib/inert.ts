const locks = new WeakMap<HTMLElement, { count: number }>();

/** A closed view can also be behind a modal. Only the last owner restores interaction. */
export default function acquireInert(element: HTMLElement) {
  let lock = locks.get(element);
  if (!lock) {
    if (element.inert) {
      return;
    }

    element.inert = true;
    lock = { count: 0 };
    locks.set(element, lock);
  }

  lock.count++;
  return () => {
    lock.count--;
    if (lock.count === 0) {
      locks.delete(element);
      element.inert = false;
    }
  };
}
