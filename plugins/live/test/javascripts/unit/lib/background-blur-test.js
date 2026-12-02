import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import Site from "discourse/models/site";
import BackgroundBlurManager, {
  boxBlurAlpha,
  boxBlurRgb,
  loadSegmenter,
  setCanvasFilterSupportForTesting,
  setVisionLoaderForTesting,
} from "discourse/plugins/live/discourse/lib/live/background-blur";

module("Live | Unit | Lib | background-blur", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.originalAssetsPath = Site.current().live_assets_path;
    Site.current().set("live_assets_path", "/plugins/live/javascripts/0.0.0");
  });

  hooks.afterEach(function () {
    this.manager?.teardown();
    setCanvasFilterSupportForTesting(null);
    setVisionLoaderForTesting(null);
    Site.current().set("live_assets_path", this.originalAssetsPath);
  });

  test("boxBlurRgb blurs edges without NaN and clamps to frame boundaries", function (assert) {
    const width = 16;
    const height = 4;
    const data = new Uint8ClampedArray(width * height * 4);

    for (let y = 0; y < height; y++) {
      for (let x = 0; x < width; x++) {
        const i = (y * width + x) * 4;
        data[i] = x < 8 ? 240 : 0;
        data[i + 1] = 0;
        data[i + 2] = x < 8 ? 0 : 240;
        data[i + 3] = 128;
      }
    }

    boxBlurRgb(data, width, height, 2, 2);

    const midLeftIdx = (2 * width + 7) * 4;
    const midRightIdx = (2 * width + 8) * 4;
    assert.true(data[midLeftIdx] > 0, "left boundary retains some red");
    assert.true(
      data[midLeftIdx] < 240,
      "left boundary intensity softens across edge"
    );
    assert.true(
      data[midLeftIdx + 2] > 0,
      "blue bleeds across the step edge into left side"
    );
    assert.true(data[midRightIdx] > 0, "red bleeds into right side");
    assert.true(
      data[midRightIdx + 2] < 240,
      "right boundary pixel softens across edge"
    );
    assert.strictEqual(data[midLeftIdx + 3], 255, "forces opaque alpha");

    const tiny = new Uint8ClampedArray([10, 20, 30, 50]);
    boxBlurRgb(tiny, 1, 1, 3, 2);
    assert.deepEqual(
      Array.from(tiny),
      [10, 20, 30, 255],
      "preserves exact RGB on 1x1 edge-clamped frames"
    );
  });

  test("boxBlurAlpha feathers sharp alpha edges while preserving RGB channels", function (assert) {
    const width = 16;
    const height = 4;
    const data = new Uint8ClampedArray(width * height * 4);

    for (let y = 0; y < height; y++) {
      for (let x = 0; x < width; x++) {
        const i = (y * width + x) * 4;
        data[i] = 12;
        data[i + 1] = 34;
        data[i + 2] = 56;
        data[i + 3] = x < 8 ? 0 : 255;
      }
    }

    boxBlurAlpha(data, width, height, 2);

    const boundaryIdx = (2 * width + 7) * 4;
    assert.true(data[boundaryIdx + 3] > 0, "boundary gains non-zero alpha");
    assert.true(
      data[boundaryIdx + 3] < 255,
      "feathers hard mask transition below full opacity"
    );
    assert.strictEqual(data[boundaryIdx], 12, "preserves R channel");
    assert.strictEqual(data[boundaryIdx + 1], 34, "preserves G channel");
    assert.strictEqual(data[boundaryIdx + 2], 56, "preserves B channel");
  });

  test("loadSegmenter falls back from GPU delegate to CPU delegate", async function (assert) {
    const delegatesAttempted = [];
    const fakeSegmenter = { segmentForVideo() {} };

    setVisionLoaderForTesting(async () => ({
      FilesetResolver: {
        forVisionTasks: async () => ({ wasm: true }),
      },
      ImageSegmenter: {
        createFromOptions: async (_fileset, options) => {
          const delegate = options.baseOptions.delegate;
          delegatesAttempted.push(delegate);
          if (delegate === "GPU") {
            throw new Error("WebGL backend unavailable");
          }
          return fakeSegmenter;
        },
      },
    }));

    const result = await loadSegmenter();

    assert.strictEqual(result, fakeSegmenter, "returns the CPU segmenter");
    assert.deepEqual(
      delegatesAttempted,
      ["GPU", "CPU"],
      "retries with CPU delegate when GPU initialization fails"
    );
  });

  test("BackgroundBlurManager composites via software blur when ctx.filter is unsupported and waits for dimensions", async function (assert) {
    setCanvasFilterSupportForTesting(false);

    const width = 64;
    const height = 48;
    const maskWidth = 16;
    const maskHeight = 12;
    let segmentSource = null;

    setVisionLoaderForTesting(async () => ({
      FilesetResolver: {
        forVisionTasks: async () => ({}),
      },
      ImageSegmenter: {
        createFromOptions: async () => ({
          segmentForVideo: (source, _timestamp, callback) => {
            segmentSource = source;
            // Left quarter is sharp red background, center/right is person.
            const values = new Float32Array(maskWidth * maskHeight);
            for (let y = 0; y < maskHeight; y++) {
              for (let x = 0; x < maskWidth; x++) {
                values[y * maskWidth + x] = x >= maskWidth / 2 ? 1 : 0;
              }
            }
            callback({
              confidenceMasks: [
                {
                  width: maskWidth,
                  height: maskHeight,
                  getAsFloat32Array: () => values,
                },
              ],
            });
          },
        }),
      },
    }));

    const originalCreateElement = document.createElement.bind(document);
    const originalCaptureStream = HTMLCanvasElement.prototype.captureStream;
    const originalDrawImage = CanvasRenderingContext2D.prototype.drawImage;
    let dimsReady = false;
    let hiddenVideo = null;
    let outputCanvas = null;
    const captureCalls = [];
    const videoDrawOps = [];
    let usedDestinationIn = false;

    document.createElement = (tagName, options) => {
      if (tagName === "video") {
        const videoProxyCanvas = originalCreateElement("canvas");
        videoProxyCanvas.width = width;
        videoProxyCanvas.height = height;
        const vctx = videoProxyCanvas.getContext("2d");
        vctx.fillStyle = "rgb(255, 0, 0)";
        vctx.fillRect(0, 0, width / 4, height);
        vctx.fillStyle = "rgb(0, 255, 0)";
        vctx.fillRect(width / 4, 0, width / 4, height);
        vctx.fillStyle = "rgb(0, 0, 255)";
        vctx.fillRect(width / 2, 0, width / 2, height);

        Object.defineProperty(videoProxyCanvas, "videoWidth", {
          get: () => (dimsReady ? width : 0),
        });
        Object.defineProperty(videoProxyCanvas, "videoHeight", {
          get: () => (dimsReady ? height : 0),
        });
        videoProxyCanvas.play = () => {
          setTimeout(() => {
            dimsReady = true;
            videoProxyCanvas.dispatchEvent(new Event("loadeddata"));
          }, 15);
          return Promise.resolve();
        };

        hiddenVideo = videoProxyCanvas;
        return videoProxyCanvas;
      }

      return originalCreateElement(tagName, options);
    };

    HTMLCanvasElement.prototype.captureStream = function (fps) {
      outputCanvas = this;
      captureCalls.push({
        fps,
        width: this.width,
        height: this.height,
      });
      return originalCaptureStream.call(this, fps);
    };

    CanvasRenderingContext2D.prototype.drawImage = function (source, ...args) {
      if (hiddenVideo && source === hiddenVideo) {
        videoDrawOps.push(this.globalCompositeOperation);
      }
      if (this.globalCompositeOperation === "destination-in") {
        usedDestinationIn = true;
      }
      return originalDrawImage.call(this, source, ...args);
    };

    try {
      const rawStream = {
        getVideoTracks: () => [
          { kind: "video", readyState: "live", stop() {} },
        ],
      };
      const manager = (this.manager = new BackgroundBlurManager());
      const processedStream = await manager.setup(rawStream, 80);

      assert.true(manager.active, "marks manager active after setup");
      assert.strictEqual(manager.stream, processedStream);
      assert.strictEqual(
        hiddenVideo.style.opacity,
        "0.001",
        "avoids opacity: 0 on hidden video element so WebKit keeps decoding"
      );
      assert.deepEqual(
        captureCalls,
        [{ fps: 30, width, height }],
        "waits for non-zero video dimensions before calling captureStream(30)"
      );
      assert.true(
        segmentSource instanceof HTMLCanvasElement,
        "segments the captured canvas frame rather than the raw video element"
      );
      assert.notStrictEqual(
        segmentSource,
        hiddenVideo,
        "does not pass the hidden video directly to segmentForVideo"
      );
      assert.true(
        videoDrawOps.length > 0,
        "captures the video element via drawImage"
      );
      assert.true(
        videoDrawOps.every((op) => op === "source-over"),
        "always draws the video element with source-over so WebKit never ignores masking"
      );
      assert.true(
        usedDestinationIn,
        "applies the segmentation mask using destination-in compositing"
      );

      const outputData = outputCanvas
        .getContext("2d")
        .getImageData(0, 0, width, height).data;

      // In the background around the red/green seam (x = 16), software blur
      // blends red and green across the boundary instead of keeping a hard step.
      const seamIdx = (Math.floor(height / 2) * width + 16) * 4;
      assert.true(
        outputData[seamIdx] > 10,
        "red channel bleeds into the blurred green background seam"
      );
      assert.true(
        outputData[seamIdx + 1] > 10,
        "green channel stays mixed at the blurred background seam"
      );

      // Inside the segmented person region (far right), blue remains crisp.
      const personIdx = (Math.floor(height / 2) * width + (width - 4)) * 4;
      assert.true(
        outputData[personIdx + 2] > 200,
        "keeps the segmented person cutout blue channel sharp"
      );
      assert.true(
        outputData[personIdx] < 50,
        "does not bleed background red into the person cutout"
      );

      manager.teardown();
      assert.false(manager.active, "clears active flag on teardown");
      assert.strictEqual(manager.stream, null, "clears stream on teardown");
      assert.false(
        hiddenVideo.isConnected,
        "removes hidden video element from the document on teardown"
      );
    } finally {
      CanvasRenderingContext2D.prototype.drawImage = originalDrawImage;
      document.createElement = originalCreateElement;
      HTMLCanvasElement.prototype.captureStream = originalCaptureStream;
    }
  });
});
