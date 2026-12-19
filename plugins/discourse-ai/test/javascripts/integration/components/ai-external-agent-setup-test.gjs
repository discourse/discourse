import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { i18n } from "discourse-i18n";
import AiExternalAgentSetup from "discourse/plugins/discourse-ai/discourse/components/ai-external-agent-setup";

const GROUPS = [{ id: 10, name: "trust_level_0", full_name: "Trust level 0" }];
const FEATURE = { ai_agents: 0, sidebar_link: true };
const SETUP = {
  feature_enabled: true,
  bot_available: true,
  trust_level: 2,
  api_keys: { active: 0, global: 0, last_used_at: null },
  site_groups: [
    { id: 3, name: "staff", full_name: "Staff" },
    { id: 20, name: "customers" },
  ],
};

function agentWithSetup(setup) {
  return {
    name: "Helpful bot",
    enabled: true,
    allow_personal_messages: true,
    allowed_group_ids: [10],
    user: { id: -1201, username: "helpful_bot" },
    setup: { ...SETUP, ...setup },
  };
}

module("Integration | Component | AiExternalAgentSetup", function (hooks) {
  setupRenderingTest(hooks, { stubRouter: true });

  test("shows the most recent admin key audit after the role is gone", async function (assert) {
    const agent = agentWithSetup({
      bot_roles: {
        admin: {
          state: "absent",
          can_grant: true,
          key_audit: {
            count: 1,
            created_by_id: -1201,
            created_from: "2026-10-01T12:00:00Z",
            created_through: "2026-10-02T12:00:00Z",
          },
        },
        moderator: { state: "absent", can_grant: true },
      },
    });
    await render(
      <template>
        <AiExternalAgentSetup
          @agent={{agent}}
          @feature={{FEATURE}}
          @groups={{GROUPS}}
        />
      </template>
    );

    assert
      .dom(".ai-external-agent-setup__list")
      .includesText(
        "Previous admin grant",
        "a past grant has its own audit row"
      );
    assert
      .dom(".ai-external-agent-setup__detail a[href*='created_by_id']")
      .hasText(
        "1 API key created while admin",
        "the previous grant window is linked"
      );
  });

  test("keeps a live admin title while its timeframe change is awaiting confirmation", async function (assert) {
    const agent = agentWithSetup({
      bot_roles: {
        admin: {
          state: "managed",
          expires_at: "2027-12-01T12:00:00Z",
          can_change: true,
          can_revoke: true,
          pending: {
            requested_by: "admin",
            timeframe: "week",
            expires_at: "2027-11-30T12:00:00Z",
          },
        },
        moderator: { state: "absent", can_grant: true },
      },
    });
    await render(
      <template>
        <AiExternalAgentSetup
          @agent={{agent}}
          @feature={{FEATURE}}
          @groups={{GROUPS}}
        />
      </template>
    );

    assert
      .dom(".ai-external-agent-setup__role .ai-external-agent-setup__title")
      .includesText("Admin until", "the title describes the effective role");
    assert
      .dom(".ai-external-agent-setup__role .ai-external-agent-setup__detail")
      .includesText(
        "requested admin",
        "pending confirmation remains in the details"
      );
  });

  test("offers exactly one revoke control for an overdue role, with no grant or change", async function (assert) {
    const agent = agentWithSetup({
      bot_roles: {
        admin: {
          state: "managed",
          overdue: true,
          expires_at: "2026-10-01T12:00:00Z",
          can_revoke: true,
        },
        moderator: { state: "absent", can_grant: true },
      },
    });
    await render(
      <template>
        <AiExternalAgentSetup
          @agent={{agent}}
          @feature={{FEATURE}}
          @groups={{GROUPS}}
        />
      </template>
    );

    assert
      .dom(".ai-external-agent-setup__role .ai-external-agent-setup__title")
      .includesText("removal pending", "expiry is visible");
    assert
      .dom('.bot-role-actions__revoke[data-role="admin"]')
      .exists({ count: 1 }, "there is one revoke control");
    assert
      .dom(
        '.bot-role-actions__grant[data-role="admin"], .bot-role-actions__change[data-role="admin"]'
      )
      .doesNotExist("the overdue role cannot be granted or changed");
    assert
      .dom('.bot-role-actions__grant[data-role="moderator"]')
      .exists({ count: 1 }, "the other role can still be granted once");
  });

  test("offers to generate a key when the account has none", async function (assert) {
    const agent = agentWithSetup();
    const generateKey = () => assert.step("generate key");
    await render(
      <template>
        <AiExternalAgentSetup
          @agent={{agent}}
          @feature={{FEATURE}}
          @groups={{GROUPS}}
          @onGenerateKey={{generateKey}}
        />
      </template>
    );

    assert
      .dom(".ai-external-agent-setup__list")
      .includesText("No API key", "no keys are counted");
    assert
      .dom(".ai-external-agent-setup__list")
      .includesText(
        "Trust level 2 · Active and interactive",
        "states the linked account's status"
      );
    assert
      .dom(".ai-external-agent-setup__detail a")
      .hasText("@helpful_bot", "identifies the bot by its username");
    assert
      .dom(".ai-external-agent-setup__groups > :first-child")
      .hasText(
        "Members of Trust level 0 can mention or message this bot.",
        "shows the bot's allowed groups on their own line"
      );
    assert
      .dom(".ai-external-agent-setup__groups > :last-child")
      .hasText(
        "They can also use it in AI conversations if they belong to Staff or customers.",
        "shows that the AI conversations page also requires one site-wide group"
      );
    assert
      .dom(
        ".ai-external-agent-setup__list > .ai-external-agent-instructions + li"
      )
      .includesText(
        "No posts since connecting",
        "the test-message step immediately follows the instructions"
      );
    await click(
      ".ai-external-agent-setup__actions button.btn-primary:not([disabled])"
    );
    assert.verifySteps(
      ["generate key"],
      "calls the supplied generation action"
    );
  });

  test("warns about a granular-only key and explains the disabled feature", async function (assert) {
    const agent = agentWithSetup({
      feature_enabled: false,
      bot_available: false,
      api_keys: { active: 1, global: 0, last_used_at: null },
    });
    await render(
      <template>
        <AiExternalAgentSetup
          @agent={{agent}}
          @feature={{FEATURE}}
          @groups={{GROUPS}}
        />
      </template>
    );

    assert
      .dom(".ai-external-agent-notice")
      .includesText("AI bot is turned off", "shows the feature notice");
    assert
      .dom(".ai-external-agent-setup__list")
      .includesText(
        i18n("discourse_ai.ai_agent.external.bot_unavailable"),
        "explains why the account is unavailable"
      );
    assert
      .dom(".ai-external-agent-setup__list")
      .includesText(
        "Granular keys cannot listen for messages.",
        "explains why the existing key is insufficient"
      );
    assert
      .dom(".ai-external-agent-setup__actions button.btn-primary")
      .isDisabled("cannot generate a key for an unavailable bot");
    assert
      .dom(".ai-external-agent-setup__item:last-child button")
      .isDisabled("cannot start a conversation with the feature off");
  });

  test("shows the last key use and opens a conversation when the bot has replied", async function (assert) {
    const timestamp = new Date().toISOString();
    const agent = agentWithSetup({
      api_keys: { active: 2, global: 1, last_used_at: timestamp },
      last_posted_at: timestamp,
      can_talk: true,
    });
    await render(
      <template>
        <AiExternalAgentSetup
          @agent={{agent}}
          @feature={{FEATURE}}
          @groups={{GROUPS}}
        />
      </template>
    );

    const checklist = assert.dom(".ai-external-agent-setup__list");
    checklist.includesText("2 API keys", "shows the number of active keys");
    checklist.includesText(
      "API key last used",
      "shows when the key was last used"
    );
    checklist.includesText("Last post", "shows when the bot posted");
    assert
      .dom(
        ".ai-external-agent-setup__item.is-posted .ai-external-agent-setup__title"
      )
      .hasText("Posted since connecting", "reports the post");
    assert
      .dom(".ai-external-agent-setup__item.is-posted a")
      .hasAttribute(
        "href",
        "/discourse-ai/ai-bot/conversations?agent=Helpful%20bot",
        "selects the agent by its exact name"
      );
  });

  // parity: plugin-ai.pbc.settings-jumps
  test("links access to the allowed groups site setting", async function (assert) {
    const agent = agentWithSetup({});
    await render(
      <template>
        <AiExternalAgentSetup
          @agent={{agent}}
          @feature={{FEATURE}}
          @groups={{GROUPS}}
        />
      </template>
    );

    assert
      .dom("a[href*='filter=ai_bot_allowed_groups']")
      .hasAttribute(
        "href",
        "/admin/site_settings/category/all_results?filter=ai_bot_allowed_groups"
      );
  });
});

module(
  "Integration | Component | AiExternalAgentSetup | bot account link",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.owner.setupRouter();
    });

    function accountLink() {
      return [...document.querySelectorAll(".ai-external-agent-setup a")].find(
        (link) => link.textContent.trim() === "@helpful_bot"
      );
    }

    test("opens today's user page", async function (assert) {
      const agent = agentWithSetup({});
      await render(
        <template>
          <AiExternalAgentSetup
            @agent={{agent}}
            @feature={{FEATURE}}
            @groups={{GROUPS}}
          />
        </template>
      );

      assert.strictEqual(
        accountLink().getAttribute("href"),
        "/admin/users/-1201/helpful_bot"
      );
    });

    test("with the new admin navigation, opens the user's page under All users", async function (assert) {
      this.siteSettings.admin_new_navigation = true;
      const agent = agentWithSetup({});
      await render(
        <template>
          <AiExternalAgentSetup
            @agent={{agent}}
            @feature={{FEATURE}}
            @groups={{GROUPS}}
          />
        </template>
      );

      assert.strictEqual(
        accountLink().getAttribute("href"),
        "/admin/features/members/users/all-users/-1201/helpful_bot"
      );
    });
  }
);
