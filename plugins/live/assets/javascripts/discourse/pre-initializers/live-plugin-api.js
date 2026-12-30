import { withPluginApi } from "discourse/lib/plugin-api";
import {
  clearLiveMediaProcessors,
  registerLiveAudioProcessor,
  registerLiveVideoProcessor,
} from "discourse/plugins/live/discourse/lib/live/media-processors";

/**
 * Registers a local camera video processor for Discourse Live calls.
 * When active, the highest-priority enabled processor wraps the raw camera
 * MediaStream before publishing to mesh peers or LiveKit (and in the video
 * settings preview), superseding the built-in background blur.
 * `isEnabled` is not observed: call `liveWebrtc.reconcileVideoEffects()`
 * after its answer changes.
 *
 * @memberof PluginApi
 * @instance
 * @function registerLiveVideoProcessor
 * @param {Object} processor
 * @param {string} processor.id - unique processor identifier
 * @param {number} [processor.priority=0] - higher wins when multiple are enabled
 * @param {Function} [processor.isAvailable] - returns whether usable in this session
 * @param {Function} processor.isEnabled - returns whether currently enabled
 * @param {Function} processor.create - returns { setup(rawStream): Promise<MediaStream>, teardown() }
 * @param {Function} [processor.onFailure] - called if setup fails
 */

/**
 * Registers a post-suppression local microphone processor for Discourse Live
 * calls. Runs after AI noise suppression and the input gate so injected audio
 * (e.g. sound effects) is not stripped by noise suppression or gated out.
 * `isEnabled` is not observed: call `liveWebrtc.reconcileAudioProcessors()`
 * after its answer changes.
 *
 * @memberof PluginApi
 * @instance
 * @function registerLiveAudioProcessor
 * @param {Object} processor
 * @param {string} processor.id - unique processor identifier
 * @param {number} [processor.priority=0] - execution order (higher runs first)
 * @param {Function} [processor.isAvailable] - returns whether usable in this session
 * @param {Function} processor.isEnabled - returns whether currently enabled
 * @param {Function} processor.create - returns { setup(upstream): Promise<MediaStream>|MediaStream, teardown() }
 * @param {Function} [processor.onFailure] - called if setup fails
 */

export default {
  name: "live-plugin-api",
  after: "inject-discourse-objects",

  initialize() {
    withPluginApi((api) => {
      const apiPrototype = Object.getPrototypeOf(api);

      if (!apiPrototype.hasOwnProperty("registerLiveVideoProcessor")) {
        Object.defineProperty(apiPrototype, "registerLiveVideoProcessor", {
          value(processor) {
            registerLiveVideoProcessor(processor);
          },
        });
      }

      if (!apiPrototype.hasOwnProperty("registerLiveAudioProcessor")) {
        Object.defineProperty(apiPrototype, "registerLiveAudioProcessor", {
          value(processor) {
            registerLiveAudioProcessor(processor);
          },
        });
      }
    });
  },

  teardown() {
    clearLiveMediaProcessors();
  },
};
