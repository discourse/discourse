import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { isEmpty } from "@ember/utils";
import { ajax } from "discourse/lib/ajax";
import { visible } from "discourse/lib/dom-utils";
import EmbedMode from "discourse/lib/embed-mode";
import { isTesting } from "discourse/lib/environment";
import {
  processNestedContextResponse,
  processNestedRootResponse,
} from "discourse/lib/nested-topic-model";
import {
  hydrateExpansionState,
  hydrateFetchedChildrenCache,
  hydrateNestedModelData,
  isValidNestedViewCacheSnapshot,
  NESTED_VIEW_CACHE_FORMAT_VERSION,
} from "discourse/lib/nested-view-cache-snapshot";
import resolvePermalink from "discourse/lib/permalink-check";
import PreloadStore from "discourse/lib/preload-store";
import processNode, {
  registerPostInTopicPostStream,
} from "discourse/lib/process-node";
import DiscourseURL from "discourse/lib/url";
import Draft from "discourse/models/draft";
import Topic, { isNestedTopicResponse } from "discourse/models/topic";
import DiscourseRoute from "discourse/routes/discourse";

export function nestedQueryString(params) {
  const query = new URLSearchParams();

  for (const [key, value] of Object.entries(params)) {
    if (value !== undefined && value !== null) {
      query.set(key, value);
    }
  }

  return query.toString();
}

function originalTopicPath(topic, params) {
  let path = `/t/${topic.slug}/${topic.id}`;
  const nearPost = params.nearPost;
  if (nearPost && nearPost !== "last" && nearPost !== 999999999) {
    path += `/${nearPost}`;
  }
  return path;
}

// This route is used for retrieving a topic based on params
export default class TopicFromParams extends DiscourseRoute {
  @service appEvents;
  @service composer;
  @service header;
  @service historyStore;
  @service nestedViewCache;
  @service router;
  @service screenTrack;
  @service site;
  @service siteSettings;
  @service store;

  buildRouteInfoMetadata() {
    return {
      scrollOnTransition: false,
    };
  }

  // Avoid default model hook
  model(params, transition) {
    params = params || {};
    params.track_visit = true;

    const topic = this.modelFor("topic");
    const queryParams = transition?.to?.queryParams || {};

    if (
      topic.is_nested_view ||
      (this.siteSettings.nested_replies_enabled &&
        PreloadStore.get(`nested_topic_${topic.id}`))
    ) {
      return this.#loadNestedModel(topic, params, queryParams).catch((e) => {
        if (!isTesting()) {
          // eslint-disable-next-line no-console
          console.log("Could not view nested topic", e);
        }
        params._loading_error = true;
        return params;
      });
    }

    if (this.siteSettings.nested_replies_enabled) {
      const cachedParams = this.#tryRestoreNestedParamsFromCache(
        topic,
        params,
        queryParams
      );
      if (cachedParams) {
        return cachedParams;
      }
    }

    const postStream = topic.postStream;
    params.forceLoad = true;

    const refreshParams = { ...params };
    if (refreshParams.nearPost === "last") {
      refreshParams.nearPost = 999999999;
    }

    if (this.siteSettings.nested_replies_enabled) {
      refreshParams.nested_view = true;
      if (queryParams.sort) {
        refreshParams.sort = queryParams.sort;
      }
      if (
        queryParams.context !== undefined &&
        queryParams.context !== null &&
        queryParams.context !== ""
      ) {
        refreshParams.context = queryParams.context;
      }
    }

    return postStream
      .refresh(refreshParams)
      .then((response) => {
        if (refreshParams.nearPost !== undefined) {
          params.nearPost = refreshParams.nearPost;
        }
        if (isNestedTopicResponse(response)) {
          return this.#hydrateNestedParams(
            topic,
            params,
            queryParams,
            response
          );
        }
        if (topic.is_nested_view) {
          return this.#loadNestedModel(topic, params, queryParams);
        }
        return params;
      })
      .catch(async (e) => {
        if (!isTesting()) {
          // eslint-disable-next-line no-console
          console.log("Could not view topic", e);
        }

        // The id-only topic JSON drops the slug, so the server can't match a
        // permalink for the original URL; resolve it here instead.
        if (topic.errorHtml) {
          const result = await resolvePermalink(
            originalTopicPath(topic, params),
            transition,
            this.router
          ).catch(() => null);
          if (result?.type === "redirect") {
            return params;
          }
        }

        params._loading_error = true;
        return params;
      });
  }

  afterModel(model) {
    const topic = this.modelFor("topic");

    if (model._nested) {
      this.header.enterTopic(model._nested.topic, !model._nested.contextMode);
      return;
    }

    const isLoadingFirstPost =
      topic.postStream.firstPostPresent &&
      !(model.nearPost && model.nearPost > 1);
    this.header.enterTopic(topic, isLoadingFirstPost);
  }

  deactivate() {
    super.deactivate(...arguments);

    const topicController = this.controllerFor("topic");
    const nestedController = this.controllerFor("nested");
    this.#saveNestedToCache(nestedController);

    topicController.unsubscribe();
    this.#resetTopicControllerBulkSelection(topicController);
    nestedController.unsubscribe();
    nestedController.topic = null;
  }

  setupController(controller, params, { _discourse_anchor, data }) {
    // Don't do anything else if we couldn't load
    // TODO: Tests require this but it seems bad
    if (params._loading_error) {
      return;
    }

    if (params._nested) {
      this.#setupNestedController(params._nested);
      this.#setupComposer(params._nested.topic, data.editFirstPost);
      return;
    }

    const topicController = this.controllerFor("topic");
    const nestedController = this.controllerFor("nested");
    const wasNestedView = Boolean(nestedController.topic);
    if (wasNestedView) {
      this.#saveNestedToCache(nestedController);
    }
    nestedController.unsubscribe();
    if (wasNestedView) {
      this.#resetTopicControllerBulkSelection(topicController);
      nestedController.topic = null;
    }
    const topic = this.modelFor("topic");
    const postStream = topic.postStream;

    // there are no closestPost for hidden topics
    if (topic.view_hidden) {
      return;
    }

    // The post we requested might not exist. Let's find the closest post —
    // a topic with no posts at all has none, so everything keyed off a post
    // is skipped below while the route itself still sets up.
    const closestPost = postStream.closestPostForPostNumber(
      params.nearPost || 1
    );
    const closest = closestPost?.post_number;

    topicController.setProperties({
      "model.currentPost": closest,
      enteredIndex: closestPost
        ? topic.postStream.progressIndexOfPost(closestPost)
        : undefined,
      enteredAt: Date.now().toString(),
      userLastReadPostNumber: topic.last_read_post_number,
      highestPostNumber: topic.highest_post_number,
    });

    this.appEvents.trigger("page:topic-loaded", topic);
    this.#announceUnreadPosts(topic);
    topicController.subscribe();
    if (wasNestedView) {
      this.screenTrack.start(topic.id, topicController);
    }

    if (closestPost) {
      // Highlight our post after the next render
      schedule("afterRender", () =>
        this.appEvents.trigger("post:highlight", closest)
      );

      const opts = {};
      if (document.location.hash) {
        opts.anchor = document.location.hash.slice(1);
      } else if (_discourse_anchor) {
        opts.anchor = _discourse_anchor;
      }
      DiscourseURL.jumpToPost(closest, opts);

      // completely clear out all the bookmark related attributes
      // because they are not in the response if bookmarked == false
      if (!closestPost.bookmarked) {
        closestPost.clearBookmark();
      }
    }

    this.#setupComposer(topic, data.editFirstPost);
  }

  @action
  willTransition(transition) {
    this.controllerFor("topic").set("previousURL", document.location.pathname);

    transition.followRedirects().finally(() => {
      const routeName = this.router.currentRouteName;

      if (!routeName?.startsWith("topic.")) {
        this.header.clearTopic();
      }
    });

    // NOTE: omitting this return can break the back button when transitioning quickly between
    // topics and the latest page.
    return true;
  }

  captureLiveScrollAnchor() {
    const anchor = this.#findScrollAnchor({ relative: true });
    return anchor ? { ...anchor, liveRefresh: true } : null;
  }

  #nestedRequestMeta(topic, params, queryParams) {
    const sort =
      queryParams.sort ||
      this.siteSettings.nested_replies_default_sort ||
      "top";
    const postNumber = Number(params.nearPost);
    const targetsPost = Number.isInteger(postNumber) && postNumber > 1;
    const slug = topic.slug || params.slug || "topic";
    const nestedParams = {
      ...params,
      post_number: targetsPost ? postNumber : null,
      context: queryParams.context,
    };
    const cacheKey = this.nestedViewCache.buildKey(topic.id, {
      ...nestedParams,
      sort,
    });
    return { sort, postNumber, targetsPost, slug, nestedParams, cacheKey };
  }

  #tryRestoreNestedParamsFromCache(topic, params, queryParams) {
    const { cacheKey } = this.#nestedRequestMeta(topic, params, queryParams);
    const cached = this.#restoreNestedFromCache(cacheKey);
    if (!cached) {
      return null;
    }

    params._nested = cached;
    params._nested.collapseReplies = this.#truthyQueryParam(
      queryParams.collapse_replies || queryParams.collapseReplies
    );
    return params;
  }

  async #hydrateNestedParams(topic, params, queryParams, data) {
    const { sort, slug, nestedParams, cacheKey } = this.#nestedRequestMeta(
      topic,
      params,
      queryParams
    );

    let rootData = data;
    let anchorPath = [];

    const liveRefresh =
      this.controllerFor("nested").viewStateForRefresh(cacheKey);
    const scrollAnchor =
      liveRefresh?.scrollAnchor ?? this.#loadScrollAnchor(cacheKey);

    if (!data.target_post) {
      const lastLoadedPage = this.controllerFor("nested").rootPageForRefresh(
        topic.id,
        data.sort || sort
      );

      let page = 1;

      const loadNextRootPage = async () => {
        const query = nestedQueryString({
          page,
          sort: data.effective_sort || sort,
        });

        const nextPage = await ajax(`/n/${slug}/${topic.id}.json?${query}`);

        rootData = {
          ...rootData,
          ...nextPage,
          roots: [...rootData.roots, ...nextPage.roots],
        };

        page++;
      };

      // Refresh the previously loaded root range.
      while (page <= lastLoadedPage && rootData.has_more_roots) {
        await loadNextRootPage();
      }

      const anchorNumber = liveRefresh?.scrollAnchor?.postNumber;

      // Withdrawal and recovery can move a previously loaded child to a
      // different root or child page. Resolve its current ancestry instead
      // of relying solely on the old pagination state.
      if (
        anchorNumber > 1 &&
        !this.#containsNestedPost(rootData.roots, anchorNumber)
      ) {
        anchorPath = await this.#loadLiveAnchorPath(
          slug,
          topic.id,
          data.effective_sort || sort,
          anchorNumber
        );

        if (anchorPath.length) {
          const anchorRoot = anchorPath[0];

          while (
            rootData.has_more_roots &&
            !rootData.roots.some(
              (root) => Number(root.post_number) === anchorRoot
            )
          ) {
            await loadNextRootPage();
          }
        }
      }
    }

    this._restoringFromCache = null;
    params._nested = data.target_post
      ? processNestedContextResponse({
          data,
          params: nestedParams,
          site: this.site,
          sort,
          store: this.store,
        })
      : processNestedRootResponse({
          data: rootData,
          params: { ...nestedParams, post_number: null },
          site: this.site,
          siteSettings: this.siteSettings,
          store: this.store,
        });

    // Topic lists share this model, and a cached list is restored without
    // refetching, so the visit has to clear the dot here.
    params._nested.topic.set("has_new_replies", false);

    await Topic.applyTransformations([params._nested.topic]);

    if (liveRefresh || scrollAnchor) {
      this._restoringFromCache = {
        expansionState: liveRefresh?.expansionState ?? new Map(),
        fetchedChildrenCache: liveRefresh
          ? await this.#refreshFetchedChildren(
              params._nested,
              liveRefresh.childPages,
              anchorPath
            )
          : new Map(),
        scrollAnchor,
      };
    }

    params._nested.collapseReplies = this.#truthyQueryParam(
      queryParams.collapse_replies || queryParams.collapseReplies
    );

    return params;
  }

  #containsNestedPost(nodes, postNumber) {
    return nodes.some(
      (node) =>
        Number(node.post_number) === postNumber ||
        this.#containsNestedPost(node.children || [], postNumber)
    );
  }

  async #loadLiveAnchorPath(slug, topicId, sort, postNumber) {
    try {
      const query = nestedQueryString({ sort });
      const context = await ajax(
        `/n/${slug}/${topicId}/context/${postNumber}.json?${query}`
      );

      if (!context.target_post || context.ancestors_truncated) {
        return [];
      }

      const path = [
        ...(context.ancestor_chain || []),
        context.target_post,
      ].filter((post) => Number(post.post_number) > 1);

      const root = path[0];

      if (
        !root ||
        (root.reply_to_post_number && Number(root.reply_to_post_number) !== 1)
      ) {
        return [];
      }

      return path.map((post) => Number(post.post_number));
    } catch {
      // The anchor may itself have been withdrawn. Retain the existing
      // scroll fallback rather than failing the authoritative refresh.
      return [];
    }
  }

  async #refreshFetchedChildren(model, childPages, anchorPath = []) {
    const cache = new Map();

    if (!childPages.size && anchorPath.length < 2) {
      return cache;
    }

    const anchorChildren = new Map(
      anchorPath
        .slice(0, -1)
        .map((number, index) => [number, anchorPath[index + 1]])
    );

    const refreshNode = async (node, depth) => {
      if (depth >= this.siteSettings.nested_replies_max_depth) {
        return;
      }

      const key = `${model.topic.id}:${node.post.post_number}`;
      let children = [...(node.children || [])];

      const anchorChild = anchorChildren.get(Number(node.post.post_number));
      const needsAnchorChild = () =>
        anchorChild !== undefined &&
        !children.some(
          (child) => Number(child.post.post_number) === anchorChild
        );

      if (childPages.has(key) || needsAnchorChild()) {
        const lastPage = childPages.get(key) ?? -1;
        const seen = new Set(children.map((child) => child.post.post_number));
        let hasMore = false;
        let fetchedPage = 0;

        // Preserve freshly preloaded subtrees while refetching the
        // child pagination range. Never reuse the outgoing post objects.
        for (let page = 0; page <= lastPage || needsAnchorChild(); page++) {
          const query = nestedQueryString({
            page,
            sort: model.effectiveSort,
            depth: depth + 1,
          });

          const data = await ajax(
            `/n/${model.topic.slug}/${model.topic.id}/children/${node.post.post_number}.json?${query}`
          );

          for (const child of data.children || []) {
            if (
              String(child.topic_id) !== String(model.topic.id) ||
              seen.has(child.post_number)
            ) {
              continue;
            }

            seen.add(child.post_number);
            children.push(processNode(this.store, model.topic, child));
          }

          fetchedPage = data.page ?? page;
          hasMore = data.has_more || false;

          if (!hasMore) {
            break;
          }
        }

        cache.set(key, {
          childNodes: children,
          page: fetchedPage,
          hasMore,
          fetchedFromServer: true,
        });
      }

      await Promise.all(children.map((child) => refreshNode(child, depth + 1)));
    };

    await Promise.all(model.rootNodes.map((root) => refreshNode(root, 0)));

    return cache;
  }

  async #loadNestedModel(topic, params, queryParams) {
    const cachedParams = this.#tryRestoreNestedParamsFromCache(
      topic,
      params,
      queryParams
    );
    if (cachedParams) {
      return cachedParams;
    }

    const { sort, postNumber, targetsPost, slug } = this.#nestedRequestMeta(
      topic,
      params,
      queryParams
    );

    const data = targetsPost
      ? await PreloadStore.getAndRemove(`nested_topic_${topic.id}`, () => {
          const query = nestedQueryString({
            sort,
            track_visit: true,
            context: queryParams.context,
          });
          return ajax(
            `/n/${slug}/${topic.id}/context/${postNumber}.json?${query}`
          );
        })
      : await PreloadStore.getAndRemove(`nested_topic_${topic.id}`, () => {
          const query = nestedQueryString({ sort, track_visit: true });
          return ajax(`/n/${slug}/${topic.id}.json?${query}`);
        });

    return this.#hydrateNestedParams(topic, params, queryParams, data);
  }

  #restoreNestedFromCache(cacheKey) {
    const cached = this.nestedViewCache.get(cacheKey);
    if (!cached) {
      this._restoringFromCache = null;
      return null;
    }

    const shouldRestore = this.nestedViewCache.consumeTraversal({
      allowLocalSignal: true,
      isPoppedState: this.historyStore.isPoppedState,
    });

    if (!shouldRestore) {
      this._restoringFromCache = null;
      return null;
    }

    const restored = this.#hydrateCachedEntry(cached);
    if (!restored) {
      this.nestedViewCache.remove(cacheKey);
      this._restoringFromCache = null;
      return null;
    }

    this._restoringFromCache = restored;
    return restored.modelData;
  }

  #scrollAnchorKey(cacheKey) {
    return `nested-view-scroll:${cacheKey}`;
  }

  #announceUnreadPosts(topic) {
    getOwner(this).lookup("route:topic").announceUnreadPosts(topic);
  }

  #loadScrollAnchor(cacheKey) {
    try {
      const value = sessionStorage.getItem(this.#scrollAnchorKey(cacheKey));
      return value ? JSON.parse(value) : null;
    } catch {
      return null;
    }
  }

  #hydrateCachedEntry(cached) {
    if (
      cached.formatVersion !== NESTED_VIEW_CACHE_FORMAT_VERSION ||
      !isValidNestedViewCacheSnapshot(cached.modelData)
    ) {
      return null;
    }

    const modelData = hydrateNestedModelData(this.store, cached.modelData);

    return {
      modelData,
      expansionState: hydrateExpansionState(cached.expansionState),
      fetchedChildrenCache: hydrateFetchedChildrenCache(
        this.store,
        modelData.topic,
        cached.fetchedChildrenCache
      ),
      scrollAnchor: cached.scrollAnchor,
      rootHeights: cached.rootHeights || null,
    };
  }

  #setupNestedController(model) {
    const topicController = this.controllerFor("topic");
    const nestedController = this.controllerFor("nested");

    const restoringFromCache = this._restoringFromCache;

    if (!this.#teardownCurrentNestedTopic(nestedController, model.topic.id)) {
      nestedController.unsubscribe();
    }

    topicController.set("model", model.topic);
    this.#resetTopicControllerBulkSelection(topicController);
    topicController.setProperties({
      enteredAt: Date.now().toString(),
      userLastReadPostNumber: model.topic.last_read_post_number,
      highestPostNumber: model.topic.highest_post_number,
      sort: model.sort,
      context: model.context ?? (model.contextNoAncestors ? 0 : null),
      collapseReplies: model.collapseReplies,
    });

    if (restoringFromCache) {
      nestedController.expansionState = restoringFromCache.expansionState;
      nestedController.fetchedChildrenCache =
        restoringFromCache.fetchedChildrenCache;
      nestedController.scrollAnchor = restoringFromCache.scrollAnchor;
      nestedController.cachedRootHeights =
        restoringFromCache.rootHeights || null;
      this._restoringFromCache = null;
    } else {
      nestedController.expansionState = new Map();
      nestedController.fetchedChildrenCache = new Map();
      nestedController.scrollAnchor = null;
      nestedController.cachedRootHeights = null;
    }

    nestedController.setProperties(model);

    // Set the topic route's currentModel so route actions that call
    // this.modelFor("topic") (e.g. showFeatureTopic, showTopicTimerModal)
    // find the hydrated topic.
    getOwner(this).lookup("route:topic").currentModel = model.topic;

    // The Topic details setter replaces _details without preserving the
    // back-reference to the parent topic. Restore it so that
    // topic.details.updateNotifications() can construct the correct URL.
    model.topic.details.set("topic", model.topic);

    // Store the OP in the postStream so core components that read loaded posts
    // (e.g. share modal's "reply as new topic", bulk selection) find it.
    if (model.opPost && model.topic.postStream) {
      registerPostInTopicPostStream(model.topic, model.opPost);
    }

    this.appEvents.trigger("page:topic-loaded", model.topic);
    this.#announceUnreadPosts(model.topic);
    topicController.subscribe();
    nestedController.subscribe();
    this.screenTrack.start(model.topic.id, nestedController);

    if (restoringFromCache?.scrollAnchor) {
      if (!restoringFromCache.scrollAnchor.liveRefresh) {
        schedule("afterRender", () =>
          this.#restoreScrollAnchor(restoringFromCache.scrollAnchor)
        );
      }
    } else if (!model.contextMode) {
      schedule("afterRender", () => window.scrollTo(0, 0));
    }
  }

  #setupComposer(topic, editFirstPost) {
    if (editFirstPost) {
      const topicController = this.controllerFor("topic");
      schedule("afterRender", () => topicController.editFirstPost());
    } else if (!isEmpty(topic.draft) && !EmbedMode.enabled) {
      this.composer.open({
        draft: Draft.getLocal(topic.draft_key, topic.draft),
        draftKey: topic.draft_key,
        draftSequence: topic.draft_sequence,
        ignoreIfChanged: true,
        topic,
      });
    }
  }

  #restoreScrollAnchor(anchor) {
    if (Number.isFinite(anchor.scrollY)) {
      window.scrollTo(0, anchor.scrollY);
      return;
    }

    const article = document.querySelector(
      `.nested-post [data-post-number="${anchor.postNumber}"]`
    );
    const element = article?.closest(".nested-post") || article;
    if (element) {
      const rect = element.getBoundingClientRect();
      window.scrollTo(0, window.scrollY + rect.top - anchor.offsetFromTop);
    } else if (Number.isFinite(anchor.fallbackScrollY)) {
      window.scrollTo(0, anchor.fallbackScrollY);
    }
  }

  #teardownCurrentNestedTopic(controller, nextTopicId) {
    const currentTopicId = controller.topic?.id;

    if (!currentTopicId || String(currentTopicId) === String(nextTopicId)) {
      return false;
    }

    this.#saveNestedToCache(controller);
    controller.unsubscribe();
    this.screenTrack.stop();
    return true;
  }

  #saveNestedToCache(controller) {
    if (!controller.topic) {
      return;
    }

    const anchor = this.#findScrollAnchor();
    controller.saveToCache(anchor);
  }

  #findScrollAnchor({ relative = false } = {}) {
    const articles = document.querySelectorAll(
      ".nested-post [data-post-number]"
    );
    let best = null;
    let bestDistance = Infinity;

    for (const el of articles) {
      if (!visible(el)) {
        continue;
      }

      const element = relative ? el.closest(".nested-post") || el : el;
      const rect = element.getBoundingClientRect();
      const distance = Math.abs(rect.top);
      if (distance < bestDistance) {
        bestDistance = distance;
        best = {
          postNumber: Number(el.dataset.postNumber),
          offsetFromTop: rect.top,
          ...(relative
            ? { fallbackScrollY: window.scrollY }
            : { scrollY: window.scrollY }),
        };
      }
    }

    return best;
  }

  #resetTopicControllerBulkSelection(topicController) {
    topicController.set("multiSelect", false);
    topicController.selectedPostIds = [];
  }

  #truthyQueryParam(value) {
    return value === true || value === "true" || value === "1" || value === 1;
  }
}
