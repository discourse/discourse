import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { getOwner } from "@ember/owner";
import { service } from "@ember/service";
import AdminEmailPreview from "discourse/admin/components/admin-email-preview";
import EmailPreviewState, {
  loadEmailPreview,
} from "discourse/admin/lib/email-preview-state";
import EmailPreview from "discourse/admin/models/email-preview";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

/**
 * Email › Preview in its feature tab: today's email preview, with the
 * previewed user, date, type, language and theme in the tab's query params
 * (today's names).
 */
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
    this.#load();
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.state.cancelPending();
  }

  async #load() {
    const params = this.args.queryParams ?? {};
    const { emailPreview, previewTypes, previewParams } =
      await loadEmailPreview(
        {
          username: params.username,
          lastSeen: params.last_seen_at,
          emailType: params.email_type,
          locale: params.locale,
          themeId: params.theme_id,
        },
        this.currentUser
      );
    if (this.isDestroying) {
      return;
    }
    this.state.model = emailPreview ?? EmailPreview.create();
    this.state.resetForPreview(
      previewParams,
      previewTypes,
      Boolean(emailPreview)
    );
    this.loaded = true;
  }

  <template>
    <DConditionalLoadingSpinner @condition={{not this.loaded}}>
      <AdminEmailPreview @state={{this.state}} />
    </DConditionalLoadingSpinner>
  </template>
}
