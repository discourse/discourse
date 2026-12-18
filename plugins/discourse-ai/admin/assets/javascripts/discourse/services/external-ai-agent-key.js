import Service from "@ember/service";

export default class ExternalAiAgentKey extends Service {
  #pending;

  handOff(agentId, key) {
    this.#pending = key ? { agentId, key } : undefined;
  }

  take(agentId) {
    const pending = this.#pending;
    this.#pending = undefined;
    if (pending?.agentId === agentId) {
      return pending.key;
    }
  }
}
