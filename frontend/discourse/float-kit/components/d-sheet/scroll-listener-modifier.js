import { modifier } from "ember-modifier";

export default modifier((element, [handler, isScrollOngoing]) => {
  if (!isScrollOngoing) {
    return;
  }

  let frame;
  function loop() {
    handler();
    frame = requestAnimationFrame(loop);
  }

  loop();
  return () => cancelAnimationFrame(frame);
});
