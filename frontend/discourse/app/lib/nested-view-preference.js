import { get } from "@ember/object";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { NESTED_READING_OFFSET } from "discourse/lib/nested-minimap-layout";
import { headerOffset } from "discourse/lib/offset-calculator";
import { userPath } from "discourse/lib/url";

const ANON_KEY = "prefer_flat_replies";
const temporaryFlatPreferences = new WeakSet();

export function clearAnonymousFlatRepliesPreference(keyValueStore) {
  temporaryFlatPreferences.delete(keyValueStore);
  keyValueStore.remove(ANON_KEY);
}

/**
 * Whether the viewer prefers flat replies in nested topics. Anonymous viewers
 * keep the choice in local storage. Saved choices are ignored while the site
 * doesn't allow the flat view.
 */
export function prefersFlatReplies(siteSettings, currentUser, keyValueStore) {
  if (!siteSettings.nested_replies_allow_flat_view) {
    return false;
  }
  if (currentUser) {
    return !!get(currentUser, "user_option.prefer_flat_replies");
  }
  return (
    temporaryFlatPreferences.has(keyValueStore) ||
    keyValueStore.get(ANON_KEY) === "true"
  );
}

function saveFlatRepliesPreference(user, preferFlat) {
  return ajax(userPath(`${user.username_lower}.json`), {
    type: "PUT",
    data: { prefer_flat_replies: preferFlat },
  });
}

/**
 * Carries a flat preference chosen while anonymous over to the account once
 * the viewer logs in.
 */
export async function adoptAnonymousFlatRepliesPreference(
  siteSettings,
  currentUser,
  keyValueStore
) {
  if (!currentUser || !prefersFlatReplies(siteSettings, null, keyValueStore)) {
    return;
  }

  if (!get(currentUser, "user_option.prefer_flat_replies")) {
    currentUser.set("user_option.prefer_flat_replies", true);
    await saveFlatRepliesPreference(currentUser, true);
  }

  clearAnonymousFlatRepliesPreference(keyValueStore);
}

function currentPostNumber(router, topic) {
  let viewportTop = headerOffset();
  if (topic.rendersNested) {
    const controls = document.querySelector(
      ".nested-view:not(.nested-context-view) > .nested-view__controls, .nested-context-view__banner"
    );
    const rect = controls?.getBoundingClientRect();
    if (rect && rect.top <= viewportTop && rect.bottom > viewportTop) {
      viewportTop = rect.bottom;
    }
    viewportTop += NESTED_READING_OFFSET;
  }

  // A single thread shows the first post only as context above the thread.
  const selector = topic.rendersNested
    ? ".nested-view:not(.nested-context-view) [data-post-number], .nested-context-view [data-post-number]:not(.nested-view__op-article)"
    : ".topic-post[data-post-number]";
  const visiblePost = [...document.querySelectorAll(selector)].find(
    (element) => {
      const rect = element.getBoundingClientRect();
      return (
        rect.width > 0 &&
        rect.height > 0 &&
        rect.bottom > viewportTop &&
        rect.top < window.innerHeight
      );
    }
  );

  if (visiblePost) {
    return Number(visiblePost.dataset.postNumber);
  }

  if (!topic.rendersNested) {
    return topic.currentPost;
  }
  if (router.currentRoute?.name === "topic.fromParamsNear") {
    return Number(router.currentRoute.params.nearPost);
  }
}

/**
 * Applies a change that flips the topic between nested and flat, then re-enters
 * the topic route at the visible post. A same-topic URL change would otherwise
 * be handled in place and skip the view setup.
 */
export async function switchTopicView(router, topic, applyChange) {
  const postNumber = currentPostNumber(router, topic);
  const targetsPost = Number.isInteger(postNumber) && postNumber > 1;
  const current = router.currentRoute;

  // currentRoute only changes once a navigation completes.
  let pending = null;
  const navigationStarted = (transition) => (pending = transition);
  const navigationEnded = () => (pending = null);
  router.on("routeWillChange", navigationStarted);
  router.on("routeDidChange", navigationEnded);
  try {
    await applyChange();
  } finally {
    router.off("routeWillChange", navigationStarted);
    router.off("routeDidChange", navigationEnded);
  }

  const destination =
    pending && !pending.isAborted ? pending.to : router.currentRoute;
  if (destination !== current) {
    const parent = destination?.parent;
    if (
      parent?.name === "topic" &&
      Number(parent.params.id) === Number(topic.id)
    ) {
      router.refresh();
    }
    return;
  }

  const isCurrentRoute = targetsPost
    ? current?.name === "topic.fromParamsNear" &&
      Number(current.params.nearPost) === postNumber
    : current?.name === "topic.fromParams";

  let path = `/t/${topic.slug}/${topic.id}`;
  if (targetsPost) {
    path += `/${postNumber}`;
  }

  // A superseding query param change can abort this transition.
  const transition = isCurrentRoute
    ? router.refresh()
    : router.replaceWith(path);
  if (topic.rendersNested && !targetsPost && transition?.data) {
    transition.data.showNestedOp = true;
  }
}

export async function toggleFlatRepliesPreference({
  currentUser,
  keyValueStore,
  router,
  topic,
}) {
  const preferFlat = topic.rendersNested;

  try {
    await switchTopicView(router, topic, async () => {
      if (!currentUser) {
        if (preferFlat) {
          if (keyValueStore.set({ key: ANON_KEY, value: "true" }) === false) {
            temporaryFlatPreferences.add(keyValueStore);
          }
        } else {
          clearAnonymousFlatRepliesPreference(keyValueStore);
        }
        // Local storage isn't tracked.
        topic.notifyPropertyChange("rendersNested");
        return;
      }

      // Saved first so the view doesn't switch while the request is in flight.
      await saveFlatRepliesPreference(currentUser, preferFlat);
      currentUser.set("user_option.prefer_flat_replies", preferFlat);
      clearAnonymousFlatRepliesPreference(keyValueStore);
    });
  } catch (e) {
    popupAjaxError(e);
  }
}
