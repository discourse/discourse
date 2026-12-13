import { untrack } from "@glimmer/validator";
import { modifier } from "ember-modifier";

type ElementHandler = (element: HTMLElement) => void;

export default modifier(
  (
    element: HTMLElement,
    [register, unregister]: [ElementHandler, ElementHandler]
  ) => {
    untrack(() => register(element));

    return () => untrack(() => unregister(element));
  }
);
