import { module, test } from "qunit";
import sinon from "sinon";
import {
  createTravelEasing,
  travelToDetent,
} from "discourse/float-kit/components/d-sheet/travel";
import {
  sheetDimensions,
  stubAnimationFrames,
} from "discourse/tests/helpers/d-sheet-animation";

function scrollContainer() {
  return {
    scrollLeft: null,
    scrollTop: null,
    scrollTo(left, top) {
      this.scrollLeft = left;
      this.scrollTop = top;
    },
  };
}

function travelOptions(overrides = {}) {
  return {
    animationConfig: { skip: true },
    belowSheetsInStack: [],
    contentPlacement: "bottom",
    currentDetent: 0,
    destinationDetent: 1,
    dimensions: sheetDimensions(),
    hasOppositeTracks: false,
    scrollContainer: scrollContainer(),
    setSegment() {},
    swipeOutDisabledWithDetent: false,
    tracks: "bottom",
    travelAnimations: [],
    ...overrides,
  };
}

function startSmoothTravel(overrides) {
  return travelToDetent(
    travelOptions({
      animationConfig: { contentMove: false, duration: 2, easing: "linear" },
      contentWrapper: {
        getBoundingClientRect() {
          return { left: 0, top: 60 };
        },
      },
      view: {
        dataset: { dSheet: "view" },
        getBoundingClientRect() {
          return { left: 0, top: 0 };
        },
      },
      ...overrides,
    })
  );
}

module("Unit | Lib | float-kit | travel", function (hooks) {
  hooks.afterEach(() => sinon.restore());

  test("falls back from an invalid single-stop linear easing", function (assert) {
    assert.strictEqual(
      createTravelEasing([0.00052], true),
      "linear",
      "short spring travels use a valid Web Animations easing"
    );
    assert.strictEqual(
      createTravelEasing([0, 0.5, 1], true),
      "linear(0,0.5,1)",
      "multi-stop spring travels retain their optimized easing"
    );
  });

  test("short spring travel passes valid easing to Web Animations", async function (assert) {
    let timestamp = 0;
    const animationOptions = [];
    const animation = {
      addEventListener(type, callback) {
        if (type === "finish") {
          queueMicrotask(callback);
        }
      },
      removeEventListener() {},
    };
    const contentWrapper = {
      animate(_keyframes, options) {
        animationOptions.push(options);
        return animation;
      },
      getBoundingClientRect() {
        return { left: 0, top: 60.5 };
      },
    };

    sinon.stub(CSS, "supports").returns(true);
    sinon.stub(window, "requestAnimationFrame").callsFake((callback) => {
      callback(timestamp++);
      return timestamp;
    });

    travelToDetent(
      travelOptions({
        animationConfig: {
          damping: 44,
          easing: "spring",
          mass: 1,
          stiffness: 520,
        },
        contentWrapper,
        currentDetent: 1,
        destinationDetent: 0,
        view: {
          getBoundingClientRect() {
            return { left: 0, top: 0 };
          },
        },
      })
    );

    await Promise.resolve();

    assert.deepEqual(
      animationOptions.map(({ easing }) => easing),
      ["linear"],
      "Element.animate never receives a one-stop linear() easing"
    );
  });

  test("smooth travel positions the scroll container once", function (assert) {
    const frames = stubAnimationFrames();
    const scrollCalls = [];

    const cancelTravel = startSmoothTravel({
      scrollContainer: {
        scrollTo(options) {
          scrollCalls.push(options);
        },
      },
    });

    frames.flush(0);
    frames.flush(1);

    assert.deepEqual(
      scrollCalls,
      [{ left: 0, top: 10000 }],
      "the animated path uses one object-form scrollTo call"
    );

    cancelTravel();
  });

  test("smooth travel offsets stacking keyframes by the resting layers above", function (assert) {
    const frames = stubAnimationFrames();
    const samples = [];
    const outlet = {
      config: { "--stack-progress": ({ progress }) => progress },
      target: {
        animate(keyframes) {
          samples.push(keyframes.map((frame) => frame["--stack-progress"]));
          return Object.assign(new EventTarget(), { cancel() {} });
        },
      },
    };

    const cancelTravel = startSmoothTravel({
      belowSheetsInStack: [
        { stackingAnimations: [outlet] },
        { stackingAnimations: [outlet], travelProgress: 0.25 },
      ],
    });
    frames.flush(0);
    frames.flush(1);

    assert.deepEqual(
      samples,
      [
        [0.25, 1.25],
        [0, 1],
      ],
      "the base includes the middle sheet and the middle only sees the moving sheet"
    );
    cancelTravel();
  });

  test("smooth travel skips progress at a detent tolerance boundary", function (assert) {
    const frames = stubAnimationFrames();
    const onTravel = sinon.spy();
    const travelDimensions = sheetDimensions();
    travelDimensions.progressValueAtDetents = [
      { after: 0.25, before: -0.02, exact: 0 },
      { after: 1.02, before: 0.98, exact: 1 },
    ];

    const cancelTravel = startSmoothTravel({
      contentWrapper: {
        getBoundingClientRect() {
          return { left: 0, top: 45 };
        },
      },
      dimensions: travelDimensions,
      onTravel,
    });

    frames.flush(0);
    frames.flush(1);
    frames.flush(2);

    assert.true(
      onTravel.notCalled,
      "an unresolved boundary does not report the closed range"
    );

    cancelTravel();
  });

  test("smooth travel follows programmatic callback ordering", function (assert) {
    const frames = stubAnimationFrames();
    const calls = [];
    const travelDimensions = sheetDimensions();
    travelDimensions.progressValueAtDetents = [
      { after: 0.02, before: -0.02, exact: 0 },
      { after: 1.02, before: 0.98, exact: 1 },
    ];

    const cancelTravel = startSmoothTravel({
      dimensions: travelDimensions,
      onProgrammaticScroll() {
        calls.push("programmatic");
      },
      onTravel() {
        calls.push("travel");
      },
      onTravelStart() {
        calls.push("start");
      },
      setSegment() {
        calls.push("segment");
      },
      travelAnimations: [
        {
          callback() {
            calls.push("backdrop");
          },
        },
      ],
    });

    assert.deepEqual(
      calls,
      ["programmatic", "start"],
      "programmatic scroll is marked before travel starts"
    );

    frames.flush(0);
    frames.flush(1);
    frames.flush(2);

    assert.deepEqual(
      calls,
      ["programmatic", "start", "backdrop", "travel", "segment"],
      "travel callbacks run before the resolved segment is stored"
    );

    cancelTravel();
  });

  test("smooth travel reports exact terminal progress", async function (assert) {
    const frames = stubAnimationFrames();
    const calls = [];
    const travelEnded = Promise.withResolvers();

    const cancelTravel = startSmoothTravel({
      onTravel(payload) {
        calls.push(["travel", payload]);
      },
      onTravelEnd() {
        calls.push(["end"]);
        travelEnded.resolve();
      },
      setSegment(segment) {
        calls.push(["segment", segment]);
      },
      travelAnimations: [
        {
          callback(progress) {
            calls.push(["backdrop", progress]);
          },
        },
      ],
    });

    frames.flush(0);
    frames.flush(1);
    frames.flush(2);
    frames.flush(20);
    await travelEnded.promise;

    assert.deepEqual(calls, [
      ["backdrop", 1],
      [
        "travel",
        {
          progress: 1,
          progressAtDetents: [0, 1],
          range: { start: 1, end: 1 },
        },
      ],
      ["segment", [1, 1]],
      ["end"],
    ]);

    cancelTravel();
  });

  test("instant travel runs final callbacks before ending", function (assert) {
    const calls = [];
    const options = travelOptions({
      belowSheetsInStack: [
        {
          aggregatedStackingCallback(progress, tween) {
            calls.push(["stacking", progress, typeof tween]);
          },
        },
        { travelProgress: 0.25 },
      ],
      onTravel(payload) {
        calls.push(["onTravel", payload]);
      },
      onTravelEnd() {
        calls.push(["end"]);
      },
      onTravelStart() {
        calls.push(["start"]);
      },
      setSegment(segment) {
        calls.push(["segment", segment]);
      },
      travelAnimations: [
        {
          callback(progress, tween) {
            calls.push(["travel", progress, typeof tween]);
          },
        },
      ],
    });

    travelToDetent(options);

    assert.deepEqual(calls, [
      ["start"],
      ["segment", [1, 1]],
      [
        "onTravel",
        {
          progress: 1,
          progressAtDetents: [0, 1],
          range: { start: 1, end: 1 },
        },
      ],
      ["travel", 1, "function"],
      ["stacking", 1.25, "function"],
      ["end"],
    ]);
  });

  test("reveals an opening view only when travel is positioned", function (assert) {
    const frames = stubAnimationFrames();
    const view = {
      dataset: { dSheet: "view bottom hidden staging-opening" },
      getBoundingClientRect() {
        return { left: 0, top: 0 };
      },
    };

    travelToDetent(
      travelOptions({
        animationConfig: {
          damping: 44,
          easing: "spring",
          mass: 1,
          stiffness: 520,
        },
        contentWrapper: {
          animate() {
            return {
              addEventListener() {},
              removeEventListener() {},
            };
          },
          getBoundingClientRect() {
            return { left: 0, top: 60 };
          },
        },
        view,
      })
    );

    assert.true(
      view.dataset.dSheet.split(" ").includes("hidden"),
      "the view stays hidden before travel initialization"
    );

    frames.flush(0);

    assert.true(
      view.dataset.dSheet.split(" ").includes("hidden"),
      "the view stays hidden through the first animation frame"
    );

    frames.flush(1);

    assert.strictEqual(
      view.dataset.dSheet,
      "view bottom staging-opening",
      "the view is revealed after its final scroll position is applied"
    );
  });

  test("instant travel reveals an opening view", function (assert) {
    const view = { dataset: { dSheet: "view hidden bottom" } };

    travelToDetent(travelOptions({ view }));

    assert.strictEqual(
      view.dataset.dSheet,
      "view bottom",
      "skip and reduced-motion travel cannot leave the view hidden"
    );
  });

  test("centered tracks default to the bottom and right edges", function (assert) {
    for (const tracks of ["vertical", "horizontal"]) {
      const container = scrollContainer();

      travelToDetent(
        travelOptions({
          contentPlacement: "center",
          destinationDetent: 0,
          hasOppositeTracks: true,
          runTravelCallbacksAndAnimations: false,
          scrollContainer: container,
          tracks,
        })
      );

      assert.deepEqual(
        [container.scrollLeft, container.scrollTop],
        [0, 0],
        `${tracks} closes toward its default edge`
      );
    }
  });
});
