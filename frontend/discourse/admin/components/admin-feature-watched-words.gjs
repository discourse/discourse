import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import AdminWatchedWordsAction from "discourse/admin/components/admin-watched-words-action";
import WatchedWord from "discourse/admin/models/watched-word";
import getURL from "discourse/lib/get-url";
import DFilterInput from "discourse/ui-kit/d-filter-input";
import { i18n } from "discourse-i18n";

/**
 * One Moderation › Watched words tab: today's words for the tab's action
 * (AdminWatchedWordsAction); the tabs are today's action list. Today's search
 * filter is the tab's `filter` query param.
 */
export default class AdminFeatureWatchedWords extends Component {
  @service adminWatchedWords;

  @tracked loaded = false;

  constructor() {
    super(...arguments);
    this.adminWatchedWords.subscribe();
  }

  get state() {
    return this.adminWatchedWords.state;
  }

  get actionKey() {
    return this.args.tab.id.replaceAll("-", "_");
  }

  get downloadUrl() {
    return getURL(
      `/admin/customize/watched_words/action/${this.actionKey}/download`
    );
  }

  @action
  async load() {
    const words = await WatchedWord.findAll();
    if (!this.isDestroying) {
      // The tabs share the state, so it changes once loaded rather than
      // while the previous tab still renders it.
      this.state.filter = this.args.queryParams?.filter ?? "";
      this.state.setWords(words);
      this.loaded = true;
    }
  }

  @action
  clearFilter() {
    this.state.filter = "";
    this.#filterChanged("");
  }

  @action
  updateFilter(event) {
    this.state.filter = event.target.value;
    this.#filterChanged(this.state.filter);
  }

  #filterChanged(filter) {
    this.args.onChangeQueryParams?.({ filter: filter || null });
  }

  <template>
    <AdminLoadedContent @load={{this.load}} @loaded={{this.loaded}}>
      <div class="admin-controls">
        <div class="controls">
          <DFilterInput
            class="no-blur admin-feature-watched-words__filter"
            placeholder={{i18n "admin.watched_words.search"}}
            @containerClass="admin-nav-filter"
            @filterAction={{this.updateFilter}}
            @icons={{hash left="magnifying-glass"}}
            @onClearInput={{this.clearFilter}}
            @value={{this.state.filter}}
          />
        </div>
      </div>
      <div class="watched-words-detail">
        <AdminWatchedWordsAction
          @actionKey={{this.actionKey}}
          @downloadUrl={{this.downloadUrl}}
          @state={{this.state}}
        />
      </div>
    </AdminLoadedContent>
  </template>
}
