import { waitForPromise } from "@ember/test-waiters";

export default async function loadHls() {
  const module = await waitForPromise(
    import(/* dynamicChunkName: "hls" */ "hls.js")
  );
  return module.default || module;
}
