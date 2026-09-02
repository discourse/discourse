export default function decorateMediaPlayback(element, { owner }) {
  let lastVideo;
  const coordinator = owner.lookup("service:media-playback-coordinator");

  function onPlay({ target }) {
    if (
      target instanceof HTMLVideoElement &&
      target.controls &&
      !target.muted
    ) {
      lastVideo = target;
      coordinator.registerPlay(target);
    }
  }

  // Video placeholders can insert the media element after the post is decorated.
  element.addEventListener("play", onPlay, true);
  return () => {
    element.removeEventListener("play", onPlay, true);
    if (lastVideo) {
      coordinator.unregister(lastVideo);
    }
  };
}
