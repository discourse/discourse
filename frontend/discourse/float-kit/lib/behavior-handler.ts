/** Event options after applying a handler's overrides to its defaults. */
export type Behavior<Key extends string> = Record<
  Key,
  boolean | null | undefined
>;

type BehaviorEvent<Key extends string, NativeEvent> = Behavior<Key> & {
  nativeEvent: NativeEvent;
  changeDefault(changes: Partial<Behavior<Key>>): void;
};

/** A sheet event accepts either fixed options or a callback that changes them. */
export type BehaviorHandler<
  Key extends string,
  NativeEvent extends Event | null,
> =
  | Partial<Behavior<Key>>
  | ((event: BehaviorEvent<Key, NativeEvent>) => void)
  | null;

/** Apply static overrides or let a handler update the defaults for this event. */
export function processBehavior<
  Key extends string,
  NativeEvent extends Event | null,
>({
  nativeEvent,
  defaultBehavior,
  handler,
}: {
  nativeEvent: NativeEvent;
  defaultBehavior: Behavior<Key>;
  handler?: BehaviorHandler<Key, NativeEvent>;
}): Behavior<Key> {
  if (!handler) {
    return defaultBehavior;
  }

  if (typeof handler !== "function") {
    return { ...defaultBehavior, ...handler };
  }

  let result = defaultBehavior;
  const event = {
    ...defaultBehavior,
    nativeEvent,
    changeDefault(changes: Partial<Behavior<Key>>) {
      result = { ...result, ...changes };
      Object.assign(event, changes);
    },
  };
  handler(event);
  return result;
}
