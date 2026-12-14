import { modifier } from "ember-modifier";

export default modifier(
  (
    _element: HTMLElement,
    [handler, isScrollOngoing]: [() => void, boolean | undefined]
  ) => {
    if (!isScrollOngoing) {
      return;
    }

    let frame: number;
    function loop() {
      handler();
      frame = requestAnimationFrame(loop);
    }

    loop();
    return () => cancelAnimationFrame(frame);
  }
);
