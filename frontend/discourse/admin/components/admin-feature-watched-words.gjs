import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import AdminWatchedWordsAction from "discourse/admin/components/admin-watched-words-action";
import WatchedWordsState from "discourse/admin/lib/watched-words-state";
import WatchedWord from "discourse/admin/models/watched-word";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DTextField from "discourse/ui-kit/d-text-field";

// Spike: each Moderation › Watched words tab is one action of today's
// watched words page (the same AdminWatchedWordsAction and state); the tabs
// replace the page's action list. The search filter lives in the tab's
// query params.
export default class AdminFeatureWatchedWords extends Component {
  @tracked loaded = false;

  state = new WatchedWordsState(getOwner(this));

  constructor() {
    super(...arguments);
    this.state.filter = this.args.queryParams?.filter ?? "";
    this.state.subscribe();
    this.load();
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.state.unsubscribe();
  }

  async load() {
    try {
      this.state.setWords(await WatchedWord.findAll());
      this.loaded = true;
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  clearFilter() {
    this.state.filter = "";
    this.filterChanged("");
  }

  @action
  filterChanged(filter) {
    this.args.onChangeQueryParams?.({ filter: filter || null });
  }

  <template>
    <DConditionalLoadingSpinner @condition={{if this.loaded false true}}>
      <div class="admin-controls">
        <div class="controls">
          <div class="inline-form">
            <DTextField
              class="no-blur"
              @onChange={{this.filterChanged}}
              @placeholderKey="admin.watched_words.search"
              @value={{this.state.filter}}
            />
            <DButton
              class="btn-default"
              @action={{this.clearFilter}}
              @label="admin.watched_words.clear_filter"
            />
          </div>
        </div>
      </div>
      <div class="watched-words-detail">
        <AdminWatchedWordsAction
          @actionKey={{@actionKey}}
          @state={{this.state}}
        />
      </div>
    </DConditionalLoadingSpinner>
  </template>
}
