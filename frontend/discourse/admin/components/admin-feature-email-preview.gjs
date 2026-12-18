import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { getOwner } from "@ember/owner";
import { service } from "@ember/service";
import AdminEmailPreview from "discourse/admin/components/admin-email-preview";
import EmailPreviewState, {
  loadEmailPreview,
} from "discourse/admin/lib/email-preview-state";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

// Spike: Email › Preview is the email preview; the previewed user, date,
// type, language and theme live in the tab's query params.
export default class AdminFeatureEmailPreview extends Component {
  @service currentUser;

  @tracked loaded = false;

  state = new EmailPreviewState(getOwner(this), {
    onRefresh: (params) =>
      this.args.onChangeQueryParams?.({
        username: params.username || null,
        last_seen_at: params.lastSeen || null,
        email_type: params.emailType || null,
        locale: params.locale || null,
        theme_id: params.themeId || null,
      }),
  });

  constructor() {
    super(...arguments);
    this.load();
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.state.cancelPending();
  }

  async load() {
    const params = this.args.queryParams ?? {};
    const preview = await loadEmailPreview(
      {
        username: params.username,
        lastSeen: params.last_seen_at,
        emailType: params.email_type,
        locale: params.locale,
        themeId: params.theme_id,
      },
      this.currentUser
    );
    if (!this.isDestroying) {
      this.state.resetForPreview(preview);
      this.loaded = true;
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{if this.loaded false true}}>
      <AdminEmailPreview @state={{this.state}} />
    </DConditionalLoadingSpinner>
  </template>
}
