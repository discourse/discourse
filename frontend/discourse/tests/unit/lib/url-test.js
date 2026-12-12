import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import { setPrefix } from "discourse/lib/get-url";
import { withPluginApi } from "discourse/lib/plugin-api";
import DiscourseURL, {
  applyQueryParams,
  getCanonicalUrl,
  getCategoryAndTagUrl,
  isHttpUrl,
  prefixProtocol,
  searchParamsFromPath,
  userPath,
} from "discourse/lib/url";
import Session from "discourse/models/session";
import Site from "discourse/models/site";
import { logIn } from "discourse/tests/helpers/qunit-helpers";

module("Unit | Utility | url", function (hooks) {
  setupTest(hooks);

  test("isInternal with a HTTP url", function (assert) {
    sinon.stub(DiscourseURL, "origin").get(() => "http://eviltrout.com");

    assert.false(DiscourseURL.isInternal(null), "a blank URL is not internal");
    assert.true(DiscourseURL.isInternal("/test"), "relative URLs are internal");
    assert.true(
      DiscourseURL.isInternal("docs"),
      "non-prefixed relative URLs are internal"
    );
    assert.true(DiscourseURL.isInternal("#foo"), "anchor URLs are internal");
    assert.true(
      DiscourseURL.isInternal("//eviltrout.com"),
      "a url on the same host is internal (protocol-less)"
    );
    assert.true(
      DiscourseURL.isInternal("http://eviltrout.com/tophat"),
      "a url on the same host is internal"
    );
    assert.true(
      DiscourseURL.isInternal("https://eviltrout.com/moustache"),
      "a url on a HTTPS of the same host is internal"
    );
    assert.false(
      DiscourseURL.isInternal("//twitter.com.com"),
      "a different host is not internal (protocol-less)"
    );
    assert.false(
      DiscourseURL.isInternal("http://twitter.com"),
      "a different host is not internal"
    );
    assert.false(
      DiscourseURL.isInternal("ftp://eviltrout.com"),
      "a different protocol is not internal"
    );
    assert.false(
      DiscourseURL.isInternal("ftp::/eviltrout.com"),
      "an invalid URL is not internal"
    );
  });

  test("isInternal with a HTTPS url", function (assert) {
    sinon.stub(DiscourseURL, "origin").get(() => "https://eviltrout.com");
    assert.true(
      DiscourseURL.isInternal("http://eviltrout.com/monocle"),
      "HTTPS urls match HTTP urls"
    );
    assert.true(
      DiscourseURL.isInternal("https://eviltrout.com/monocle"),
      "HTTPS urls match HTTPS urls"
    );
  });

  test("isInternal on subfolder install", function (assert) {
    sinon.stub(DiscourseURL, "origin").get(() => "http://eviltrout.com/forum");
    assert.false(
      DiscourseURL.isInternal("http://eviltrout.com"),
      "the host root is not internal"
    );
    assert.false(
      DiscourseURL.isInternal("http://eviltrout.com/tophat"),
      "a url on the same host but on a different folder is not internal"
    );
    assert.true(
      DiscourseURL.isInternal("http://eviltrout.com/forum/moustache"),
      "a url on the same host and on the same folder is internal"
    );
    assert.true(DiscourseURL.isInternal("/test"), "relative URLs are internal");
    assert.true(
      DiscourseURL.isInternal("docs"),
      "non-prefixed relative URLs are internal"
    );
    assert.true(DiscourseURL.isInternal("#foo"), "anchor URLs are internal");
  });

  test("isInternalTopic", function (assert) {
    sinon.stub(DiscourseURL, "origin").get(() => "https://eviltrout.com");
    assert.true(DiscourseURL.isInternalTopic("https://eviltrout.com/t/123"));
    assert.false(DiscourseURL.isInternalTopic("https://eviltrout.com/n/123"));
    assert.false(DiscourseURL.isInternalTopic("https://eviltrout.com/admin"));
    assert.false(DiscourseURL.isInternalTopic("https://eviltrout.com/u/test"));
    assert.false(DiscourseURL.isInternalTopic("https://eviltrout.com/tamales"));
    assert.false(
      DiscourseURL.isInternalTopic("https://eviltrout.com/categories")
    );
  });

  test("isInternalTopic on subfolder install", function (assert) {
    sinon.stub(DiscourseURL, "origin").get(() => "https://eviltrout.com/forum");

    assert.true(
      DiscourseURL.isInternalTopic("https://eviltrout.com/forum/t/123")
    );
    assert.false(
      DiscourseURL.isInternalTopic("https://eviltrout.com/forum/n/123")
    );
    assert.false(
      DiscourseURL.isInternalTopic("https://eviltrout.com/forum/admin")
    );
    assert.false(
      DiscourseURL.isInternalTopic("https://eviltrout.com/t/something")
    );
  });

  test("userPath", function (assert) {
    assert.strictEqual(userPath(), "/u");
    assert.strictEqual(userPath("eviltrout"), "/u/eviltrout");
  });

  test("userPath with prefix", function (assert) {
    setPrefix("/forum");
    assert.strictEqual(userPath(), "/forum/u");
    assert.strictEqual(userPath("eviltrout"), "/forum/u/eviltrout");
  });

  test("searchParamsFromPath parses app-relative paths", function (assert) {
    const params = searchParamsFromPath(
      "/admin/email-logs?subject=What?Now&address=sam%2Btest%40example.com#details?ignored"
    );

    assert.strictEqual(
      params.get("subject"),
      "What?Now",
      "preserves raw query delimiters inside values"
    );
    assert.strictEqual(
      params.get("address"),
      "sam+test@example.com",
      "decodes encoded values"
    );
    assert.false(params.has("ignored"), "ignores fragment contents");
    assert.strictEqual(
      [...searchParamsFromPath("")].length,
      0,
      "returns empty parameters for an empty path"
    );
  });

  test("applyQueryParams updates paths without dropping URL parts", function (assert) {
    assert.strictEqual(
      applyQueryParams(
        "/admin/email-logs?subject=What?Now&remove=1#details?tab=raw",
        { filter: "new value", remove: null }
      ),
      "/admin/email-logs?subject=What%3FNow&filter=new+value#details?tab=raw",
      "preserves query values and the complete fragment"
    );
    assert.strictEqual(
      applyQueryParams("", { filter: "value" }),
      "/?filter=value",
      "uses the app root for an empty path"
    );
  });

  test("routeTo with prefix", async function (assert) {
    setPrefix("/forum");

    sinon.stub(DiscourseURL, "router").get(() => {
      return {
        currentURL: "/forum",
      };
    });
    sinon.stub(DiscourseURL, "handleURL");
    DiscourseURL.routeTo("/my/messages");
    assert.true(
      DiscourseURL.handleURL.calledWith(`/my/messages`),
      "navigates to the messages page"
    );
  });

  test("routeTo protocol/domain stripping", async function (assert) {
    sinon.stub(DiscourseURL, "origin").get(() => "http://example.com");
    sinon.stub(DiscourseURL, "handleURL");
    sinon.stub(DiscourseURL, "router").get(() => {
      return {
        currentURL: "/bar",
      };
    });

    DiscourseURL.routeTo("http://example.com/foo1");
    assert.true(
      DiscourseURL.handleURL.calledWith(`/foo1`),
      "strips the protocol and domain when http"
    );

    DiscourseURL.routeTo("https://example.com/foo2");
    assert.true(
      DiscourseURL.handleURL.calledWith(`/foo2`),
      "strips the protocol and domain when https"
    );

    DiscourseURL.routeTo("//example.com/foo3");
    assert.true(
      DiscourseURL.handleURL.calledWith(`/foo3`),
      "strips the protocol and domain when protocol-less"
    );

    DiscourseURL.routeTo("https://example.com/t//1");
    assert.true(
      DiscourseURL.handleURL.calledWith(`/t//1`),
      "does not strip double-slash in the middle of urls"
    );

    DiscourseURL.routeTo("/t//2");
    assert.true(
      DiscourseURL.handleURL.calledWith(`/t//2`),
      "does not strip double-slash in the middle of urls, even without a domain"
    );
  });

  test("routeTo does not rewrite routes started with /my", async function (assert) {
    logIn(this.owner);
    sinon.stub(DiscourseURL, "router").get(() => {
      return { currentURL: "/" };
    });
    sinon.stub(DiscourseURL, "handleURL");
    DiscourseURL.routeTo("/myfeed");
    assert.true(
      DiscourseURL.handleURL.calledWith(`/myfeed`),
      "navigates to the unmodified route"
    );
  });

  test("prefixProtocol", async function (assert) {
    assert.strictEqual(
      prefixProtocol("mailto:mr-beaver@aol.com"),
      "mailto:mr-beaver@aol.com"
    );
    assert.strictEqual(
      prefixProtocol("discourse.org"),
      "https://discourse.org"
    );
    assert.strictEqual(
      prefixProtocol("www.discourse.org"),
      "https://www.discourse.org"
    );
    assert.strictEqual(
      prefixProtocol("www.discourse.org/mailto:foo"),
      "https://www.discourse.org/mailto:foo"
    );
    assert.strictEqual(
      prefixProtocol("http://www.discourse.org"),
      "http://www.discourse.org"
    );
    assert.strictEqual(
      prefixProtocol("ftp://www.discourse.org"),
      "ftp://www.discourse.org"
    );
    assert.strictEqual(prefixProtocol("/my/preferences"), "/my/preferences");
    assert.strictEqual(prefixProtocol("#anchor-fragment"), "#anchor-fragment");
  });

  test("isHttpUrl", function (assert) {
    assert.true(isHttpUrl("http://www.discourse.org"));
    assert.true(isHttpUrl("https://www.discourse.org"));
    assert.true(isHttpUrl("  https://www.discourse.org  "));

    assert.false(isHttpUrl("ftp://www.discourse.org"));
    assert.false(isHttpUrl("mailto:mr-beaver@aol.com"));
    assert.false(isHttpUrl("www.discourse.org"));
    assert.false(isHttpUrl("not a url"));
    assert.false(isHttpUrl(""));
    assert.false(isHttpUrl(null));
    assert.false(isHttpUrl(undefined));
  });

  test("getCategoryAndTagUrl", function (assert) {
    const cat = { path: "/c/foo/1", default_list_filter: "all" };
    const noneCat = { path: "/c/foo/1", default_list_filter: "none" };
    const noneTag = { slug: "none", id: null };
    const bugTag = { slug: "bug", id: 7 };

    // category only
    assert.strictEqual(getCategoryAndTagUrl(cat, true), "/c/foo/1");
    assert.strictEqual(getCategoryAndTagUrl(cat, false), "/c/foo/1/none");
    assert.strictEqual(getCategoryAndTagUrl(noneCat, true), "/c/foo/1/all");
    assert.strictEqual(getCategoryAndTagUrl(noneCat, false), "/c/foo/1/none");

    // category + tag
    assert.strictEqual(
      getCategoryAndTagUrl(cat, true, "none"),
      "/tags/c/foo/1/none"
    );
    assert.strictEqual(
      getCategoryAndTagUrl(cat, true, noneTag),
      "/tags/c/foo/1/none"
    );
    assert.strictEqual(
      getCategoryAndTagUrl(cat, true, bugTag),
      "/tags/c/foo/1/bug/7"
    );

    // tag only
    assert.strictEqual(getCategoryAndTagUrl(null, true, "none"), "/tag/none");
    assert.strictEqual(getCategoryAndTagUrl(null, true, bugTag), "/tag/bug/7");
  });

  test("routeTo redirects secure uploads URLS because they are server side only", async function (assert) {
    sinon.stub(DiscourseURL, "redirectTo");
    sinon.stub(DiscourseURL, "handleURL");
    DiscourseURL.routeTo("/secure-uploads/original/1X/test.pdf");
    assert.true(
      DiscourseURL.redirectTo.calledWith("/secure-uploads/original/1X/test.pdf")
    );
  });

  test("routeTo redirects server-side-only URLs on subfolder setup", async function (assert) {
    setPrefix("/forum");
    sinon.stub(DiscourseURL, "redirectTo");
    sinon.stub(DiscourseURL, "handleURL");

    DiscourseURL.routeTo("/forum/uploads/short-url/test.csv.gz");
    assert.true(
      DiscourseURL.redirectTo.calledWith(
        "/forum/uploads/short-url/test.csv.gz"
      ),
      "uploads short-url on subfolder is redirected to server"
    );

    DiscourseURL.redirectTo.resetHistory();

    DiscourseURL.routeTo("/forum/secure-uploads/original/1X/test.pdf");
    assert.true(
      DiscourseURL.redirectTo.calledWith(
        "/forum/secure-uploads/original/1X/test.pdf"
      ),
      "secure-uploads on subfolder is redirected to server"
    );
  });

  test("routeTo redirects server-side-only routes", async function (assert) {
    sinon.stub(DiscourseURL, "redirectTo");
    sinon.stub(DiscourseURL, "handleURL");

    const routes = [
      "/safe-mode",
      "/dev-mode",
      "/session-become-admin",
      "/session-become-admin/",
      "/theme-qunit",
      "/llms.txt",
      "/robots.txt",
      "/offline.html",
      "/manifest.webmanifest",
      "/opensearch.xml",
    ];

    for (const route of routes) {
      DiscourseURL.redirectTo.resetHistory();
      DiscourseURL.routeTo(route);
      assert.true(
        DiscourseURL.redirectTo.calledWith(route),
        `${route} is redirected to server`
      );
    }
  });

  test("routeTo loads the page for links that preview a theme or turn on safe mode", function (assert) {
    sinon.stub(DiscourseURL, "redirectTo");
    sinon.stub(DiscourseURL, "handleURL");

    for (const path of [
      "/?preview_theme_id=3",
      "/latest?preview_color_scheme_id=5&preview_dark_color_scheme_id=6",
      "http://test.localhost/?preview_base_font=inter",
      "/t/some-topic/1?preview_heading_font=lora",
      "/?preview_component_ids=12",
      "/categories?safe_mode=no_themes",
    ]) {
      DiscourseURL.redirectTo.resetHistory();
      DiscourseURL.routeTo(path);

      assert.true(
        DiscourseURL.redirectTo.calledWith(path),
        `${path} is loaded from the server`
      );
    }

    DiscourseURL.redirectTo.resetHistory();
    DiscourseURL.routeTo("/latest?order=preview_theme_id");
    assert.false(
      DiscourseURL.redirectTo.called,
      "a value that only mentions a preview stays in the app"
    );
  });

  test("routeTo redirects paths registered as server-rendered homepages", function (assert) {
    const site = Site.current();
    const originalOptions = site.homepage_options;
    site.set("homepage_options", [
      { id: "directory", path: "/directory", server_side: true },
    ]);
    sinon.stub(DiscourseURL, "redirectTo");

    try {
      for (const path of [
        "/directory/people/1/example",
        "/directory?neighborhood=mississippi",
        "/directory#shops",
      ]) {
        DiscourseURL.redirectTo.resetHistory();
        DiscourseURL.routeTo(path);

        assert.true(
          DiscourseURL.redirectTo.calledWith(path),
          `${path} is redirected to the server`
        );
      }
    } finally {
      site.set("homepage_options", originalOptions);
    }
  });

  test("routeTo full page loads when a refresh is required", async function (assert) {
    sinon.stub(DiscourseURL, "isComposerOpen").get(() => false);
    sinon.stub(DiscourseURL, "redirectTo");
    sinon.stub(DiscourseURL, "handleURL");

    try {
      Session.currentProp("requiresRefresh", true);

      DiscourseURL.routeTo("/t/some-topic/123");
      assert.true(
        DiscourseURL.redirectTo.calledWith("/t/some-topic/123"),
        "does a full page load when a refresh is required"
      );

      DiscourseURL.redirectTo.resetHistory();

      withPluginApi((api) => {
        api.registerValueTransformer(
          "full-page-refresh-on-navigation",
          () => false
        );
      });

      DiscourseURL.routeTo("/t/some-topic/123");
      assert.false(
        DiscourseURL.redirectTo.called,
        "the transformer can defer the full page load"
      );
      assert.true(
        DiscourseURL.handleURL.calledWith("/t/some-topic/123"),
        "navigates within the app instead"
      );
    } finally {
      Session.resetCurrent(null);
    }
  });

  test("anchor handling", async function (assert) {
    sinon.stub(DiscourseURL, "jumpToElement");
    sinon.stub(DiscourseURL, "replaceState");
    DiscourseURL.routeTo("#heading1");
    assert.true(
      DiscourseURL.jumpToElement.calledWith("heading1"),
      "in-page anchors call jumpToElement"
    );
    assert.true(
      DiscourseURL.replaceState.calledWith("#heading1"),
      "in-page anchors call replaceState with the url fragment"
    );
  });

  test("handleURL restores the anchor after the transition", async function (assert) {
    let redirected = false;
    sinon.stub(DiscourseURL, "routerService").get(() => ({
      transitionTo: () => ({
        promise: Promise.resolve(),
        followRedirects: () =>
          new Promise((resolve) =>
            setTimeout(() => {
              redirected = true;
              resolve();
            }, 0)
          ),
      }),
    }));
    sinon.stub(DiscourseURL, "jumpToElement");
    sinon.stub(DiscourseURL, "replaceState");

    await DiscourseURL.handleURL("/t/some-topic/123#heading1");

    assert.true(redirected, "waits for redirects before restoring");
    assert.true(
      DiscourseURL.replaceState.calledWith("#heading1"),
      "the anchor is put back on the URL once the route has settled"
    );
    assert.true(
      DiscourseURL.jumpToElement.calledWith("heading1"),
      "the anchor is scrolled to"
    );

    DiscourseURL.replaceState.resetHistory();
    await DiscourseURL.handleURL("/t/some-topic/123");
    assert.false(
      DiscourseURL.replaceState.called,
      "no replaceState without an anchor"
    );
  });

  test("getCanonicalUrl", function (assert) {
    assert.strictEqual(
      getCanonicalUrl("http://eviltrout.com/t/this-is-a-test/1/"),
      "http://eviltrout.com/t/this-is-a-test/1",
      "trailing slashes are removed"
    );

    assert.strictEqual(
      getCanonicalUrl(
        "http://eviltrout.com/t/this-is-a-test/1/?page=2&u=john&not_allowed=true"
      ),
      "http://eviltrout.com/t/this-is-a-test/1?page=2",
      "disallowed query params are removed"
    );

    assert.strictEqual(
      getCanonicalUrl("http://eviltrout.com/t/this-is-a-test/2"),
      "http://eviltrout.com/t/this-is-a-test/2",
      "canonical urls are not modified"
    );

    assert.strictEqual(
      getCanonicalUrl("http://eviltrout.com/t/this-is-a-test/2/?"),
      "http://eviltrout.com/t/this-is-a-test/2",
      "trailing /? are removed"
    );

    assert.strictEqual(
      getCanonicalUrl("http://eviltrout.com/t/this-is-a-test/2?"),
      "http://eviltrout.com/t/this-is-a-test/2",
      "trailing ? are removed"
    );
  });
});
