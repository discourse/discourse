// Register the public wrappers eagerly. Registering their implementations
// here would also pull them into the initial bundle.
const rawModules = import.meta.glob(
  [
    "./**/*.{gjs,js,ts,gts}",
    "!./components/d-sheet*.{gts,ts}",
    "!./components/d-sheet/**",
    "!./components/d-scroll.ts",
    "!./components/d-scroll/**",
    "!./components/d-toast/**",
  ],
  { eager: true }
);

const compatModules = {};
for (let [key, mod] of Object.entries(rawModules)) {
  key = key.replace(/\.(gjs|js|ts|gts)$/, "");
  compatModules[key] = mod;
}

export default compatModules;
