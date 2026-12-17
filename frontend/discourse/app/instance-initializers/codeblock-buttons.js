import { scheduleOnce } from "@ember/runloop";
import CodeblockButtons from "discourse/lib/codeblock-buttons";
import { isTesting } from "discourse/lib/environment";
import { withPluginApi } from "discourse/lib/plugin-api";

export default {
  initialize(owner) {
    const site = owner.lookup("service:site");
    const siteSettings = owner.lookup("service:site-settings");
    let pendingAttachments = [];
    let pendingOffsetMeasurements = [];
    let offsetFlushScheduled = false;

    function flushPendingOffsets() {
      offsetFlushScheduled = false;
      const offsets = pendingOffsetMeasurements;
      pendingOffsetMeasurements = [];
      CodeblockButtons.applyScrollbarOffsets(offsets, { skipZero: true });
    }

    function flushPendingAttachments() {
      const batch = pendingAttachments;
      pendingAttachments = [];

      const pendingOffsets = [];
      for (const { cb, post, postElement } of batch) {
        if (cb.isCleanedUp || !postElement.isConnected) {
          continue;
        }
        const offsets = cb.attachToPost(post, postElement, {
          deferOffsets: true,
        });
        if (offsets.length) {
          pendingOffsets.push(...offsets);
        }
      }

      if (!pendingOffsets.length) {
        return;
      }

      if (isTesting()) {
        CodeblockButtons.applyScrollbarOffsets(pendingOffsets);
        return;
      }

      // Defer scrollbar-width reads until after the browser paints the newly
      // mounted posts so reading offsetWidth/clientWidth reuses the clean layout
      // instead of forcing a synchronous reflow inside afterRender.
      pendingOffsetMeasurements.push(...pendingOffsets);
      if (!offsetFlushScheduled) {
        offsetFlushScheduled = true;
        requestAnimationFrame(() => {
          setTimeout(flushPendingOffsets, 0);
        });
      }
    }

    withPluginApi((api) => {
      function _attachCommands(postElement, helper) {
        if (!helper) {
          return;
        }

        const post = helper.getModel();
        const cb = new CodeblockButtons({
          site,
          showFullscreen: true,
          showCopy: true,
        });

        // Batch across all posts rendered in the same flush so DOM writes happen
        // before a single scrollbar-gutter read pass instead of forcing layout per post.
        pendingAttachments.push({ cb, post, postElement });
        scheduleOnce("afterRender", flushPendingAttachments);

        return cb.cleanup;
      }

      if (siteSettings.show_copy_button_on_codeblocks) {
        api.decorateCookedElement(_attachCommands, {
          onlyStream: true,
        });
      }
    });
  },
};
