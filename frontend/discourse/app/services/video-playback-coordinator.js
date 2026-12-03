import Service from "@ember/service";
import { linksToVideoAt } from "discourse/lib/video-link";

export default class VideoPlaybackCoordinatorService extends Service {
  #activePlayer = null;
  #followedLink = null;
  #placesInPosts = new Map();
  #positions = new Map();

  registerPlay(player) {
    if (this.#activePlayer && this.#activePlayer !== player) {
      this.#activePlayer.pauseFromCoordinator?.();
    }
    this.#activePlayer = player;
  }

  unregister(player) {
    if (this.#activePlayer === player) {
      this.#activePlayer = null;
    }
    this.#placesInPosts.delete(player);
  }

  /**
   * A link to a post can ask one of the post's videos to start at a given time. The
   * player showing that video starts it now, or as soon as it is rendered.
   *
   * @param {{ topicId: number, postNumber: number, video: number, seconds: number }|null} link
   */
  followLink(link) {
    this.#followedLink = link;
    for (const [player, place] of this.#placesInPosts) {
      if (linksToVideoAt(place, link)) {
        player.startFromLink();
      }
    }
  }

  /**
   * @param {Object} player
   * @param {{ topicId: number, postNumber: number, video: number }} place
   */
  registerInPost(player, place) {
    this.#placesInPosts.set(player, place);
    if (linksToVideoAt(place, this.#followedLink)) {
      player.startFromLink();
    }
  }

  /**
   * Where the link that was followed asks this player to start. A link is followed once,
   * so the next player for the same video picks up where this one stops instead.
   *
   * @returns {number|null}
   */
  takeLinkedStart(player) {
    const link = this.#followedLink;
    if (!linksToVideoAt(this.#placesInPosts.get(player), link)) {
      return null;
    }

    this.#followedLink = null;
    return link.seconds;
  }

  /**
   * A player is torn down when its post scrolls far out of view. The position lets the
   * next player for the same video pick up where that one stopped.
   */
  rememberPosition(token, seconds) {
    if (seconds > 0) {
      this.#positions.set(token, seconds);
    } else {
      this.#positions.delete(token);
    }
  }

  positionFor(token) {
    return this.#positions.get(token) ?? null;
  }
}
