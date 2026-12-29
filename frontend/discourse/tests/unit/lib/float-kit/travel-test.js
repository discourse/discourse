import { module, test } from "qunit";
import sinon from "sinon";
import ScrollProgressCalculator from "discourse/float-kit/components/d-sheet/scroll-progress-calculator";
import {
  createTravelEasing,
  travelToDetent,
} from "discourse/float-kit/components/d-sheet/travel";
import { resetSiteDirForTesting } from "discourse/lib/text-direction";
import {
  FakeAnimation,
  serializedTransformOrigin,
  sheetDimensions,
  stubAnimationFrames,
} from "discourse/tests/helpers/d-sheet-animation";
import { fixture } from "discourse/tests/helpers/qunit-helpers";

const spring = { damping: 44, easing: "spring", mass: 1, stiffness: 520 };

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
        animate() {
          return new FakeAnimation();
        },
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

  module("RTL", function (rtlHooks) {
    let wasRTL;
    rtlHooks.beforeEach(() => {
      wasRTL = document.documentElement.classList.contains("rtl");
      document.documentElement.classList.add("rtl");
      resetSiteDirForTesting();
    });

    rtlHooks.afterEach(() => {
      document.documentElement.classList.toggle("rtl", wasRTL);
      resetSiteDirForTesting();
    });

    test.each(
      "horizontal travel and native scrolling agree at a detent",
      {
        left: ["left", -40, 1 / 3],
        right: ["right", -30, 1 / 3],
        centered: ["horizontal", -90, 1],
      },
      function (assert, [tracks, left, progress]) {
        const port = document.createElement("div");
        port.style.cssText = "direction: rtl; width: 100px; overflow: auto";
        const content = document.createElement("div");
        content.style.cssText = "width: 240px; height: 1px";
        port.append(content);
        fixture().append(port);

        const centered = tracks === "horizontal";
        const options = travelOptions({
          tracks,
          contentPlacement: centered ? "center" : tracks,
          dimensions: sheetDimensions(centered ? [60] : [20, 60]),
          hasOppositeTracks: centered,
          scrollContainer: port,
          snapBackAcceleratorTravelAxisSize: 0,
        });
        travelToDetent(options);
        assert.strictEqual(
          port.scrollLeft,
          left,
          "the native scroll offset is negative"
        );

        const calculator = new ScrollProgressCalculator(options);
        assert.strictEqual(
          calculator.calculateProgress().rawProgress,
          progress,
          "reading the native offset recovers the logical progress"
        );
      }
    );

    test("a mirrored opening starts at the closed edge", function (assert) {
      const frames = stubAnimationFrames();
      const onTravel = sinon.spy();
      const scrollTo = sinon.spy();
      const cancel = startSmoothTravel({
        tracks: "right",
        contentPlacement: "right",
        dimensions: {
          ...sheetDimensions(),
          progressValueAtDetents: [
            { before: -0.01, exact: 0, after: 0.01 },
            { before: 0.99, exact: 1, after: 1.01 },
          ],
        },
        contentWrapper: { getBoundingClientRect: () => ({ left: -60 }) },
        scrollContainer: { scrollTo },
        onTravel,
      });
      frames.flush(0, 1, 2);
      assert.true(
        scrollTo.firstCall.args[0].left < 0,
        "animated travel uses the signed scroll position"
      );
      assert.strictEqual(
        onTravel.firstCall.args[0].progress,
        0,
        "mirrored geometry reports closed progress"
      );
      cancel();
    });
  });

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

  test("short spring travel passes valid easing to Web Animations", function (assert) {
    const frames = stubAnimationFrames();
    const animate = sinon.stub().returns(new FakeAnimation());
    sinon.stub(CSS, "supports").returns(true);

    const cancelTravel = startSmoothTravel({
      animationConfig: spring,
      contentWrapper: {
        animate,
        getBoundingClientRect() {
          return { left: 0, top: 60.5 };
        },
      },
      currentDetent: 1,
      destinationDetent: 0,
    });
    frames.flush(0, 1);

    assert.true(animate.calledOnce, "the content animates once");
    assert.strictEqual(
      animate.firstCall.args[0].at(-1).transform,
      "translateY(0px)",
      "even a one-sample spring reaches its resting position"
    );
    assert.strictEqual(
      animate.firstCall.args[1].easing,
      "linear",
      "Element.animate never receives a one-stop linear() easing"
    );
    cancelTravel();
  });

  test.each(
    "sampled travel reaches its destination on an eight-frame boundary",
    [true, false],
    function (assert, linearEasing) {
      const frames = stubAnimationFrames();
      const animate = sinon.stub().returns(new FakeAnimation());
      sinon.stub(CSS, "supports").returns(linearEasing);
      const cancel = startSmoothTravel({
        animationConfig: { duration: 16, easing: "linear" },
        travelAnimations: [
          {
            config: { opacity: ({ progress }) => progress },
            target: { animate },
          },
        ],
      });

      frames.flush(0, 1);
      const [keyframes] = animate.firstCall.args;
      assert.strictEqual(keyframes[0].opacity, 0);
      assert.strictEqual(keyframes.at(-1).opacity, 1);
      cancel();
    }
  );

  test.each(
    "an invalid delay cannot leave travel waiting for another frame",
    { "not a number": NaN, infinite: Infinity },
    function (assert, delay) {
      const frames = stubAnimationFrames();
      const setSegment = sinon.spy();
      const cancel = startSmoothTravel({
        animationConfig: {
          contentMove: false,
          delay,
          duration: 10,
          easing: "linear",
        },
        setSegment,
      });

      frames.flush(0, 1, 2, 12);
      assert.true(setSegment.calledWithExactly([1, 1]));
      assert.strictEqual(
        frames.size,
        0,
        "travel has stopped requesting frames"
      );
      cancel();
    }
  );

  test("delayed travel holds the initial position and defers progress", function (assert) {
    const frames = stubAnimationFrames();
    const animate = sinon.stub().returns(new FakeAnimation());
    const onTravel = sinon.spy();
    const setSegment = sinon.spy();
    const cancel = startSmoothTravel({
      animationConfig: { delay: 50, duration: 10, easing: "linear" },
      contentWrapper: {
        animate,
        getBoundingClientRect: () => ({ left: 0, top: 60 }),
      },
      onTravel,
      setSegment,
    });

    frames.flush(0, 1, 2, 20);
    const [, timing] = animate.firstCall.args;
    assert.strictEqual(timing.delay, 50);
    assert.strictEqual(
      timing.fill,
      "backwards",
      "the content stays at its origin"
    );
    assert.false(onTravel.called, "no progress during the delay");
    assert.false(setSegment.called, "the current detent stays active");

    frames.flush(70);
    assert.true(setSegment.calledOnceWithExactly([1, 1]));
    cancel();
  });

  test.each(
    "smooth travel starts at the measured edge",
    {
      top: ["top", 0, -60, "translateY(-60px)"],
      bottom: ["bottom", 0, 60, "translateY(60px)"],
      left: ["left", -60, 0, "translateX(-60px)"],
      right: ["right", 60, 0, "translateX(60px)"],
      centered: ["horizontal", 80, 0, "translateX(80px)"],
    },
    function (assert, [tracks, left, top, expected]) {
      const frames = stubAnimationFrames();
      const animate = sinon.stub().returns(new FakeAnimation());
      const cancel = startSmoothTravel({
        animationConfig: { duration: 10, easing: "linear" },
        contentPlacement: tracks === "horizontal" ? "center" : tracks,
        contentWrapper: {
          animate,
          getBoundingClientRect: () => ({ left, top }),
        },
        tracks,
      });

      frames.flush(0, 1);
      const [keyframes] = animate.firstCall.args;
      assert.strictEqual(keyframes[0].transform, expected);
      cancel();
    }
  );

  test.each(
    "finishing an outlet persists its origin and final style",
    { linear: { duration: 2, easing: "linear" }, spring },
    function (assert, animationConfig) {
      const frames = stubAnimationFrames();
      const target = document.createElement("div");
      const animation = new FakeAnimation();
      sinon.stub(target, "animate").returns(animation);
      const cancel = startSmoothTravel({
        animationConfig,
        travelAnimations: [
          {
            config: {
              opacity: ({ progress }) => progress,
              transformOrigin: "50% 20%",
            },
            target,
          },
        ],
      });

      frames.flush(0, 1);
      assert.strictEqual(
        target.style.transformOrigin,
        serializedTransformOrigin("50% 20%")
      );
      assert.strictEqual(target.style.opacity, "");

      animation.finish();
      assert.strictEqual(
        target.style.opacity,
        "1",
        "the outlet retains the exact destination opacity"
      );
      cancel();
    }
  );

  test("smooth travel uses default motion when settings are omitted", function (assert) {
    const frames = stubAnimationFrames();
    const cancel = startSmoothTravel({ animationConfig: undefined });
    frames.flush(0, 1);
    assert.strictEqual(
      frames.size,
      1,
      "the default spring starts reporting progress"
    );
    cancel();
  });

  test.each(
    "smooth travel without a mounted animation target finishes at its destination",
    ["view", "contentWrapper"],
    function (assert, element) {
      const setSegment = sinon.spy();
      const onTravelEnd = sinon.spy();
      startSmoothTravel({ [element]: null, setSegment, onTravelEnd });
      assert.true(setSegment.calledOnceWithExactly([1, 1]));
      assert.true(onTravelEnd.calledOnce);
    }
  );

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

    frames.flush(0, 1);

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
          return new FakeAnimation();
        },
      },
    };

    const cancelTravel = startSmoothTravel({
      belowSheetsInStack: [
        { stackingAnimations: [outlet] },
        { stackingAnimations: [outlet], travelProgress: 0.25 },
      ],
    });
    frames.flush(0, 1);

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

  test("overshooting full height keeps the sheet at its last detent", function (assert) {
    const frames = stubAnimationFrames();
    const onTravel = sinon.spy();
    const setSegment = sinon.spy();
    const cancelTravel = startSmoothTravel({
      dimensions: sheetDimensions([30, 60]),
      destinationDetent: 2,
      contentWrapper: {
        getBoundingClientRect() {
          return { left: 0, top: -3 };
        },
      },
      onTravel,
      setSegment,
    });

    frames.flush(0, 1, 2);

    const { progress, range } = onTravel.firstCall.args[0];
    assert.true(progress > 1, "the sheet has moved past full height");
    assert.deepEqual(range, { start: 2, end: 2 });
    assert.true(setSegment.calledOnceWithExactly([2, 2]));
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

    frames.flush(0, 1, 2);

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

    frames.flush(0, 1, 2);

    assert.deepEqual(
      calls,
      ["programmatic", "start", "backdrop", "travel", "segment"],
      "travel callbacks run before the resolved segment is stored"
    );

    cancelTravel();
  });

  test("canceling from a progress callback stops the remaining callbacks", function (assert) {
    const frames = stubAnimationFrames();
    const onTravel = sinon.spy();
    const setSegment = sinon.spy();
    const interrupt = sinon.spy(() => cancel());
    const cancel = startSmoothTravel({
      onTravel,
      setSegment,
      travelAnimations: [{ callback: interrupt }],
    });

    frames.flush(0, 1, 2, 20);
    assert.true(interrupt.calledOnce);
    assert.false(onTravel.called);
    assert.false(setSegment.called);
    assert.strictEqual(frames.size, 0);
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

    frames.flush(0, 1, 2, 20);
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

  test.each(
    "smooth travel without animation samples still updates the backdrop",
    {
      "already at the destination": { animationConfig: spring, top: 0 },
      "zero duration": {
        animationConfig: { easing: "linear", duration: 0 },
        top: 60,
      },
    },
    function (assert, { animationConfig, top }) {
      const contentWrapper = {
        getBoundingClientRect() {
          return { top };
        },
      };

      startSmoothTravel({
        animationConfig,
        contentWrapper,
        onTravelStart: () => assert.step("start"),
        onTravel: ({ progress }) => assert.step(`travel ${progress}`),
        onTravelEnd: () => assert.step("end"),
        travelAnimations: [
          { callback: (progress) => assert.step(`backdrop ${progress}`) },
        ],
      });

      assert.verifySteps(["start", "travel 1", "backdrop 1", "end"]);
    }
  );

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

    const cancelTravel = startSmoothTravel({ animationConfig: spring, view });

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
    cancelTravel();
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
