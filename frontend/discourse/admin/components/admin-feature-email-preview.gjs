import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { getOwner } from "@ember/owner";
import { service } from "@ember/service";
import AdminEmailPreview from "discourse/admin/components/admin-email-preview";
import EmailPreviewState, {
  loadEmailPreview,
} from "discourse/admin/lib/email-preview-state";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

// Spike: Email › Preview is today's email preview, with its choices kept in
// the tab instead of in query params.
export default class AdminFeatureEmailPreview extends Component {
  @service currentUser;

  @tracked loaded = false;

  state = new EmailPreviewState(getOwner(this));

  constructor() {
    super(...arguments);
    this.load();
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.state.cancelPending();
  }

  async load() {
    this.state.resetForPreview(await loadEmailPreview({}, this.currentUser));
    this.loaded = true;
  }

  <template>
    <DConditionalLoadingSpinner @condition={{if this.loaded false true}}>
      <AdminEmailPreview @state={{this.state}} />
    </DConditionalLoadingSpinner>
  </template>
}
