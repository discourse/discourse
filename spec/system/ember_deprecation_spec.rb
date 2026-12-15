# frozen_string_literal: true

describe "JS Deprecation Handling" do
  it "can successfully print a deprecation message after applying production-mode shims" do
    visit("/latest")
    expect(find("#main-outlet-wrapper")).to be_visible

    # Intercept console.warn so we can enumerate calls later
    page.execute_script <<~JS
      window.intercepted_warnings = [];
      console.warn = (msg) => window.intercepted_warnings.push([msg, (new Error()).stack])
    JS

    warn_calls = nil
    page.driver.with_browser_page { |browser_page| warn_calls = browser_page.evaluate <<~JS }
        () => {
          const { deprecate } = require('@ember/debug');
          deprecate("Some message", false, { id: "fake.deprecation", for: "discourse", since: "3.4.0", until: "3.5.0" });
          return window.intercepted_warnings;
        }
      JS

    expect(warn_calls.size).to eq(1)
    call, backtrace = warn_calls[0]

    expect(call).to start_with("DEPRECATION: Some message [deprecation id: fake.deprecation]")
  end

  describe "raising on Discourse deprecations",
           expected_js_deprecations: %w[discourse.test.raise-in-system-spec] do
    def deprecation_raised?
      visit("/latest")
      expect(find("#main-outlet-wrapper")).to be_visible

      page.evaluate_script(<<~JS)
        (() => {
          const deprecated = require("discourse/lib/deprecated").default;
          try {
            deprecated("Fake deprecation message", { id: "discourse.test.raise-in-system-spec" });
            return false;
          } catch {
            return true;
          }
        })()
      JS
    end

    it "raises in core specs" do
      expect(deprecation_raised?).to eq(true)

      fatal_log = ->(log) { log[:message].start_with?("fatal_deprecation:") }
      try_until_success { expect($system_browser_logger.logs.any?(&fatal_log)).to eq(true) }

      # The fatal log is what fails a spec that hits a deprecation, so this spec drops it once checked.
      $system_browser_logger.logs.reject!(&fatal_log)
    end

    context "when EMBER_RAISE_ON_DEPRECATION is 0" do
      around do |example|
        original = ENV["EMBER_RAISE_ON_DEPRECATION"]
        ENV["EMBER_RAISE_ON_DEPRECATION"] = "0"
        example.run
      ensure
        ENV["EMBER_RAISE_ON_DEPRECATION"] = original
      end

      it "does not raise" do
        expect(deprecation_raised?).to eq(false)
      end
    end
  end

  it "shows warnings to admins for critical deprecations" do
    sign_in Fabricate(:admin)

    SiteSetting.warn_critical_js_deprecations = true
    SiteSetting.warn_critical_js_deprecations_message =
      "Discourse core changes will be applied to your site on Jan 15."

    visit("/latest")

    expect(page).to have_css("#site-logo")

    page.execute_script <<~JS
      const deprecated = require("discourse/lib/deprecated").default;
      deprecated("Fake deprecation message", { id: "fake.deprecation1" })
      deprecated("Other fake deprecation message", { id: "fake.deprecation2" })
    JS

    message = find("#global-notice-critical-deprecation--fake-deprecation1")
    expect(message).to have_text("One of your themes or plugins contains code which needs updating")
    expect(message).to have_text("fake.deprecation1")
    expect(message).to have_text(SiteSetting.warn_critical_js_deprecations_message)

    message = find("#global-notice-critical-deprecation--fake-deprecation2")
    expect(message).to have_text("One of your themes or plugins contains code which needs updating")
    expect(message).to have_text("fake.deprecation2")
    expect(message).to have_text(SiteSetting.warn_critical_js_deprecations_message)
  end

  it "emits ember-this-fallback deprecation for theme templates using property fallback",
     expected_js_deprecations: %w[ember-this-fallback.this-property-fallback] do
    t = Fabricate(:theme, name: "Theme With Loose Template")
    t.set_field(
      target: :extra_js,
      name: "discourse/connectors/below-footer/my-connector.js",
      value: <<~JS,
      import Component from "@glimmer/component";
      import { setComponentTemplate } from "@ember/component";
      import { hbs } from "ember-cli-htmlbars";

      export default class MyConnector extends Component {}
      setComponentTemplate(hbs`{{someProperty}}`, MyConnector);
    JS
    )
    t.save!
    SiteSetting.default_theme_id = t.id

    visit "/latest"
    expect(find("#main-outlet-wrapper")).to be_visible

    try_until_success do
      expect(
        $system_browser_logger.logs.any? do |log|
          log[:message].include?("ember-this-fallback.this-property-fallback")
        end,
      ).to eq(true)
    end
  end

  it "can show warnings triggered during initial render" do
    sign_in Fabricate(:admin)

    t = Fabricate(:theme, name: "Theme With Tests")
    t.set_field(
      target: :extra_js,
      type: :js,
      name: "discourse/connectors/below-footer/my-connector.gjs",
      value: <<~JS,
        import deprecated from "discourse/lib/deprecated";
        function triggerDeprecation(){
          deprecated("Fake deprecation message", { id: "fake.deprecation" })
        }
        export default <template>
          {{triggerDeprecation}}
        </template>
      JS
    )
    t.save!
    SiteSetting.default_theme_id = t.id

    visit "/latest"

    expect(page).to have_css("#global-notice-critical-deprecation--fake-deprecation")
  end

  it "shows warnings for Discourse and Ember deprecations triggered before the handler is set up" do
    sign_in Fabricate(:admin)

    SiteSetting.warn_critical_js_deprecations = true

    t = Fabricate(:theme, name: "Theme With Early Deprecations")
    t.set_field(
      target: :extra_js,
      type: :js,
      name: "discourse/api-initializers/trigger-early-deprecations.js",
      value: <<~JS,
        import { deprecate } from "@ember/debug";
        import { apiInitializer } from "discourse/lib/api";
        import deprecated from "discourse/lib/deprecated";

        // Both fire during boot, before the admin-banner handler exists.
        deprecated("Fake deprecation message", { id: "fake.deprecation1" });
        deprecate("Fake ember deprecation message", false, {
          id: "fake.deprecation2",
          for: "discourse",
          since: "3.4.0",
          until: "3.5.0",
        });

        export default apiInitializer(() => {});
      JS
    )
    t.save!
    SiteSetting.default_theme_id = t.id

    visit "/latest"

    expect(page).to have_css("#global-notice-critical-deprecation--fake-deprecation1")
    expect(page).to have_css("#global-notice-critical-deprecation--fake-deprecation2")
  end
end
