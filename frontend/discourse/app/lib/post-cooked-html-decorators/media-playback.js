export default function decorateMediaPlayback(element, { owner }) {
  const played = new Set();
  const coordinator = owner.lookup("service:media-playback-coordinator");

  function onPlay({ target }) {
    if (
      target instanceof HTMLMediaElement &&
      target.controls &&
      !target.muted
    ) {
      played.add(target);
      coordinator.registerPlay(target);
    }
  }

  // Video placeholders can insert the media element after the post is decorated.
  element.addEventListener("play", onPlay, true);
  return () => {
    element.removeEventListener("play", onPlay, true);
    played.forEach((media) => coordinator.unregister(media));
  };
}
