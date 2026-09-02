import Service from "@ember/service";

export default class MediaPlaybackCoordinator extends Service {
  #activePlayer?: HTMLMediaElement;

  /** Pause the previously active player when another starts playing. */
  registerPlay(player: HTMLMediaElement): void {
    if (this.#activePlayer !== player) {
      this.#activePlayer?.pause();
      this.#activePlayer = player;
    }
  }

  /** Release a player without disturbing another that has already started. */
  unregister(player: HTMLMediaElement): void {
    if (this.#activePlayer === player) {
      this.#activePlayer = undefined;
    }
  }
}
