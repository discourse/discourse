const BINDING = "__testImpactTake";
const BINDING_WAIT_MS = 10000;

// While the test impact map is recorded (see patch-testem-test-impact.js),
// waits at the start of each top-level module for the coverage of the one
// before to be taken, handing over where the module's first test is defined.
export async function setupTestImpact(QUnit, coreModules) {
  const params = new URLSearchParams(window.location.search);
  if (params.has("test_impact_shadow") && window.Testem) {
    QUnit.testDone((test) => {
      if (test.failed && !test.todo) {
        window.Testem.useCustomAdapter((socket) => {
          socket.emit("test-metadata", "test-impact-failure", {
            stack: test.source,
          });
        });
      }
    });
  }
  if (!params.has("test_impact")) {
    return;
  }

  // Read by the recorder when the run ends, to tell why modules went missing.
  const stats = (window.__testImpactStats = {
    bindingTimedOut: false,
    tests: 0,
    modules: 0,
    lastModule: null,
  });

  const started = Date.now();
  while (typeof window[BINDING] !== "function") {
    if (Date.now() - started > BINDING_WAIT_MS) {
      stats.bindingTimedOut = true;
      return;
    }
    await new Promise((resolve) => setTimeout(resolve, 50));
  }

  // Shuffled tests interleave modules, and async work a test leaves behind
  // would land in another module's coverage. bin/qunit leaves out the seed
  // for tests registered at boot; this covers those loaded from here on.
  QUnit.config.seed = undefined;

  // Core loaders synchronously register their modules. The first test's
  // stack can point to a shared wrapper such as chromeTest instead.
  const owners = new WeakMap();
  for (const [key, load] of Object.entries(coreModules ?? {})) {
    if (typeof load === "function" && key.startsWith("./")) {
      coreModules[key] = () => {
        const modules = QUnit.config.modules;
        const start = modules.length;
        const result = load();
        for (const registered of modules.slice(start)) {
          owners.set(registered, `frontend/discourse/tests/${key.slice(2)}`);
        }
        return result;
      };
    }
  }

  let current;
  QUnit.testStart(() => {
    stats.tests++;
    const test = QUnit.config.current;
    let module = test.module;
    while (module.parentModule) {
      module = module.parentModule;
    }
    if (module === current) {
      return;
    }

    current = module;
    stats.modules++;
    stats.lastModule = module.name;
    return new Promise((resolve) => {
      window.__testImpactTaken = resolve;
      window[BINDING](
        JSON.stringify({
          module: module.name,
          stack: test.stack,
          spec: owners.get(module),
        })
      );
    });
  });
}
