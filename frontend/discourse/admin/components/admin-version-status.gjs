import Component from "@glimmer/component";
import { versionStatus } from "discourse/admin/lib/version-status";
import VersionCheck from "discourse/admin/models/version-check";
import PluginOutlet from "discourse/components/plugin-outlet";
import dashIfEmpty from "discourse/helpers/dash-if-empty";
import lazyHash from "discourse/helpers/lazy-hash";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dFormatDate from "discourse/ui-kit/helpers/d-format-date";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

/**
 * Spike: the installed version (with extra commits and a GitHub link),
 * whether it's up to date and when Discourse was last updated. Updates owns
 * these (OV3, PM 420271 post 116); the dashboard's System section links here.
 * `@version` is /admin/version_check.json.
 */
export default class AdminVersionStatus extends Component {
  get versionCheck() {
    return new VersionCheck(this.args.version);
  }

  get status() {
    return versionStatus(this.versionCheck);
  }

  <template>
    <div class="admin-version-status">
      <div class="db-system__headline">
        <div class="db-group">
          <div class="db-system__value">
            {{dashIfEmpty this.versionCheck.installed_version}}
          </div>

          {{#if this.versionCheck.installedCommitsAhead}}
            <span
              class="db-pill"
              title={{i18n
                "admin.dashboard.commits_ahead"
                count=this.versionCheck.installedCommitsAhead
              }}
            >
              {{i18n
                "admin.dashboard.sections.system.commits"
                count=this.versionCheck.installedCommitsAhead
              }}
            </span>
          {{/if}}
        </div>

        {{#if this.versionCheck.gitLink}}
          <a
            class="db-system__link"
            href={{this.versionCheck.gitLink}}
            rel="noopener noreferrer"
            target="_blank"
            title={{i18n
              "admin.dashboard.commit_on_github"
              sha=this.versionCheck.shortSha
            }}
          >
            {{i18n "admin.dashboard.sections.system.view_on_github"}}
            {{dIcon "up-right-from-square"}}
          </a>
        {{/if}}
      </div>

      <div class={{dConcatClass "db-system__footer" this.status.className}}>
        <span class="db-system__label">
          {{dIcon this.status.icon class="db-system__status-icon"}}
          {{this.status.message}}
        </span>
      </div>

      {{#if @version.discourse_updated_at}}
        <div class="admin-version-status__updated db-system__label">
          {{i18n "admin.dashboard.sections.system.discourse_updated"}}
          {{dFormatDate @version.discourse_updated_at leaveAgo="true"}}
        </div>
      {{/if}}

      <PluginOutlet
        @name="admin-upgrade-header"
        @outletArgs={{lazyHash versionCheck=this.versionCheck}}
      />
    </div>
  </template>
}
