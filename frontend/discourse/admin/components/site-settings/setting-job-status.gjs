import Component from "@glimmer/component";
import { service } from "@ember/service";
import JobStatus from "discourse/admin/components/site-settings/job-status";
import { bind } from "discourse/lib/decorators";

/**
 * Follows the job that applies a setting to existing records (default
 * categories and tags) and shows its progress with the settings list's
 * status display. The progress is kept on the setting, so the simple
 * settings form can wait for the job.
 *
 * @param {SiteSetting} setting
 */
export default class SiteSettingJobStatus extends Component {
  @service messageBus;

  constructor() {
    super(...arguments);

    if (this.args.setting.hasJob) {
      this.messageBus.subscribe(this.channel, this.onMessage);
    }
  }

  willDestroy() {
    super.willDestroy(...arguments);

    if (this.args.setting.hasJob) {
      this.messageBus.unsubscribe(this.channel, this.onMessage);
    }
  }

  get channel() {
    return `/site_setting/${this.args.setting.setting}/process`;
  }

  @bind
  onMessage({ status, progress }) {
    this.args.setting.jobStatus = status;
    this.args.setting.jobProgress = progress;
  }

  <template>
    <JobStatus
      @progress={{@setting.jobProgress}}
      @status={{@setting.jobStatus}}
    />
  </template>
}
