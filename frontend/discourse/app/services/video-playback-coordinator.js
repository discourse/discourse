import Service from "@ember/service";

export default class VideoPlaybackCoordinatorService extends Service {
  #activePlayer = null;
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
