import getURL from "discourse/lib/get-url";

export default class SectionLink {
  #router;

  constructor({ external, icon, id, name, value }, section, router) {
    this.external = external;
    this.prefixValue = icon;
    this.id = id;
    this.name = name;
    this.text = name;
    this.value = value;
    this.section = section;
    this.#router = router;
    this.withAnchor = value.match(/#\w+$/gi);
  }

  get shouldDisplay() {
    return true;
  }

  /**
   * The saved value may lack the subfolder. A path the router does not know
   * may belong to another app on the same host, so it stays as typed.
   */
  get href() {
    const prefixed = getURL(this.value);

    if (prefixed === this.value) {
      return this.value;
    }

    try {
      const route = this.#router.recognize(prefixed);
      return route && route.name !== "unknown" ? prefixed : this.value;
    } catch {
      return this.value;
    }
  }
}
