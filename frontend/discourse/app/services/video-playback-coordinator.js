import Service from "@ember/service";

export default class VideoPlaybackCoordinatorService extends Service {
  #activePlayer = null;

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
}
