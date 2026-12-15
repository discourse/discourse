import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import moment from "moment";
import { withPluginApi } from "discourse/lib/plugin-api";
import { i18n } from "discourse-i18n";
import ComposerEventEditor from "discourse/plugins/discourse-events/discourse/components/composer-event-editor";
import DiscoursePostEvent from "discourse/plugins/discourse-events/discourse/components/discourse-post-event";
import DiscoursePostEventOneboxPreview from "discourse/plugins/discourse-events/discourse/components/discourse-post-event/onebox-preview";
import decorateEventOneboxes from "discourse/plugins/discourse-events/discourse/lib/decorate-event-oneboxes";
import DiscoursePostEventEvent from "discourse/plugins/discourse-events/discourse/models/discourse-post-event-event";

const ComposerEventEditorTemplate = <template>
  <ComposerEventEditor />
</template>;

const EventOneboxTemplate = <template>
  <DiscoursePostEvent @event={{@data.event}} @linkToPost={{true}} />
</template>;

const EventOneboxPreviewTemplate = <template>
  <DiscoursePostEventOneboxPreview
    @fallbackHtml={{@data.fallbackHtml}}
    @readOnly={{@data.readOnly}}
    @topicId={{@data.topicId}}
  />
</template>;

class PostEvent extends Component {
  @cached
  get event() {
    const payload = this.args.data.post.event;
    return payload ? DiscoursePostEventEvent.create(payload) : null;
  }

  <template>
    {{#if this.event}}
      <DiscoursePostEvent
        @event={{this.event}}
        @hideLivestreamVideo={{@data.hideLivestreamVideo}}
        @post={{@data.post}}
      />
    {{/if}}
  </template>
}

function _invalidEventPreview(eventContainer) {
  eventContainer.classList.add(
    "discourse-post-event-preview",
    "alert",
    "alert-error"
  );
  eventContainer.classList.remove("discourse-post-event");
  eventContainer.innerText = i18n(
    "discourse_post_event.preview.more_than_one_event"
  );
}

function _decorateEventOneboxes(cooked, helper) {
  const oneboxes = helper.getModel()?.event_oneboxes;
  if (!oneboxes) {
    return;
  }

  cooked
    .querySelectorAll(
      "aside.quote[data-topic][data-post='1']:not([data-username])"
    )
    .forEach((aside) => {
      const topicId = parseInt(aside.dataset.topic, 10);
      const data = topicId && oneboxes[topicId];
      if (!data) {
        return;
      }

      const wrapper = document.createElement("div");
      wrapper.className = "discourse-post-event-onebox";
      aside.replaceWith(wrapper);

      const event = DiscoursePostEventEvent.create(data);
      helper.renderGlimmer(wrapper, EventOneboxTemplate, { event });
    });
}

function _decorateInternalEventOneboxes(cooked, helper, readOnly) {
  // Composer previews and chat only have cooked onebox markup, so resolve events
  // by topic id and retain the original onebox as the loading and non-event fallback.
  cooked
    .querySelectorAll(
      "aside.quote[data-topic][data-post='1']:not([data-username])"
    )
    .forEach((aside) => {
      const topicId = parseInt(aside.dataset.topic, 10);
      if (!topicId) {
        return;
      }

      const fallbackHtml = aside.outerHTML;
      const wrapper = document.createElement("div");
      aside.replaceWith(wrapper);

      helper.renderGlimmer(wrapper, EventOneboxPreviewTemplate, {
        fallbackHtml,
        readOnly,
        topicId,
      });
    });
}

function _decorateEventPreview(api, cooked, helper) {
  const eventContainers = cooked.querySelectorAll(".discourse-post-event");

  eventContainers.forEach((eventContainer, index) => {
    if (index > 0) {
      _invalidEventPreview(eventContainer);
      return;
    }

    eventContainer.innerHTML = "";
    helper.renderGlimmer(eventContainer, ComposerEventEditorTemplate);
  });
}

function initializeDiscoursePostEventDecorator(api) {
  const currentUser = api.container.lookup("service:current-user");
  const timezone = currentUser?.user_option?.timezone || moment.tz.guess();

  api.addTrackedPostProperties(
    "event",
    "event_oneboxes",
    "event_onebox_occurrences"
  );

  api.decorateCookedElement(
    (cooked, helper) => {
      decorateEventOneboxes(
        cooked,
        timezone,
        helper?.getModel()?.event_onebox_occurrences
      );

      if (cooked.classList.contains("d-editor-preview")) {
        _decorateEventPreview(api, cooked, helper);
        if (helper) {
          _decorateInternalEventOneboxes(cooked, helper, true);
        }
        return;
      }

      if (helper) {
        _decorateEventOneboxes(cooked, helper);

        const post = helper.getModel();

        if (!post) {
          return;
        }

        const postEventNode = cooked.querySelector(".discourse-post-event");

        if (!postEventNode) {
          return;
        }

        let hideLivestreamVideo = false;
        if (
          postEventNode.parentElement.classList.contains(
            "post__contents-cooked-quote"
          )
        ) {
          hideLivestreamVideo = true;
        }

        const wrapper = document.createElement("div");
        postEventNode.before(wrapper);

        helper.renderGlimmer(wrapper, PostEvent, {
          hideLivestreamVideo,
          post,
        });
      }
    },
    {
      id: "discourse-post-event-decorator",
    }
  );

  if (api.decorateChatMessage) {
    api.decorateChatMessage(
      (cooked, helper) => {
        decorateEventOneboxes(cooked, timezone);
        _decorateInternalEventOneboxes(cooked, helper, false);
      },
      { id: "discourse-post-event-onebox" }
    );
  }

  api.replaceIcon(
    "notification.discourse_post_event.notifications.invite_user_notification",
    "calendar-day"
  );

  api.replaceIcon(
    "notification.discourse_post_event.notifications.invite_user_auto_notification",
    "calendar-day"
  );

  api.replaceIcon(
    "notification.discourse_calendar.invite_user_notification",
    "calendar-day"
  );

  api.replaceIcon(
    "notification.discourse_post_event.notifications.invite_user_predefined_attendance_notification",
    "calendar-day"
  );

  api.replaceIcon(
    "notification.discourse_post_event.notifications.before_event_reminder",
    "calendar-day"
  );

  api.replaceIcon(
    "notification.discourse_post_event.notifications.after_event_reminder",
    "calendar-day"
  );

  api.replaceIcon(
    "notification.discourse_post_event.notifications.ongoing_event_reminder",
    "calendar-day"
  );
}

export default {
  name: "discourse-post-event-decorator",

  initialize(container) {
    const siteSettings = container.lookup("service:site-settings");

    withPluginApi((api) => {
      api.addTrackedTopicProperties(
        "event_starts_at",
        "event_ends_at",
        "event_all_day",
        "event_timezone",
        "event_show_local_time"
      );

      if (siteSettings.discourse_post_event_enabled) {
        initializeDiscoursePostEventDecorator(api);
      }
    });
  },
};
