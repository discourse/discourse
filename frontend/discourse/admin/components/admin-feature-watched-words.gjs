import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import AdminWatchedWordsAction from "discourse/admin/components/admin-watched-words-action";
import AdminWatchedWordsActions from "discourse/admin/components/admin-watched-words-actions";
import WatchedWord from "discourse/admin/models/watched-word";
import DFilterInput from "discourse/ui-kit/d-filter-input";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

// Spike: each Watched words tab is one action's words
// (AdminWatchedWordsAction); the tabs are the action list. The search
// filter lives in the tab's query params.
export default class AdminFeatureWatchedWords extends Component {
  @service adminWatchedWords;

  @tracked loaded = false;

  constructor() {
    super(...arguments);
    this.state.subscribe();
  }

  get state() {
    return this.adminWatchedWords.state;
  }

  @action
  async load() {
    const words = await WatchedWord.findAll();
    if (!this.isDestroying) {
      // The state is shared by the tabs, so it's set once loaded rather
      // than while the previous tab still renders it.
      this.state.filter = this.args.queryParams?.filter ?? "";
      this.state.setWords(words);
      this.loaded = true;
    }
  }

  @action
  clearFilter() {
    this.state.filter = "";
    this.filterChanged("");
  }

  @action
  updateFilter(event) {
    this.state.filter = event.target.value;
    this.filterChanged(this.state.filter);
  }

  filterChanged(filter) {
    this.args.onChangeQueryParams?.({ filter: filter || null });
  }

  <template>
    <AdminLoadedContent @load={{this.load}} @loaded={{this.loaded}}>
      <div class="admin-feature-watched-words">
        <DPageSubheader>
          <:actions as |actions|>
            <AdminWatchedWordsActions
              @actionKey={{@actionKey}}
              @actions={{actions}}
              @state={{this.state}}
            />
          </:actions>
          <:moreActions as |actions|>
            <AdminWatchedWordsActions
              @actionKey={{@actionKey}}
              @actions={{actions}}
              @more={{true}}
              @state={{this.state}}
            />
          </:moreActions>
        </DPageSubheader>
        <DFilterInput
          class="no-blur"
          placeholder={{i18n "admin.watched_words.search"}}
          @containerClass="admin-nav-filter"
          @filterAction={{this.updateFilter}}
          @icons={{hash left="magnifying-glass"}}
          @onClearInput={{this.clearFilter}}
          @value={{this.state.filter}}
        />
        <div class="watched-words-detail">
          <AdminWatchedWordsAction
            @actionKey={{@actionKey}}
            @state={{this.state}}
          />
        </div>
      </div>
    </AdminLoadedContent>
  </template>
}
