export function processBehavior({ nativeEvent, defaultBehavior, handler }) {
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
    changeDefault(changes) {
      result = { ...defaultBehavior, ...changes };
      Object.assign(event, changes);
    },
  };
  handler(event);
  return result;
}
