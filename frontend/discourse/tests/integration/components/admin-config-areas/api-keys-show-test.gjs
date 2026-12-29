import {
  click,
  fillIn,
  find,
  findAll,
  render,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import ApiKeysShow from "discourse/admin/components/admin-config-areas/api-keys-show";
import ApiKeyIpSummary from "discourse/admin/components/api-key-ip-summary";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { i18n } from "discourse-i18n";

const ROW = ".api-key-show__allowed-ips-row";
const EDIT = `${ROW} .api-key-show__ip-access .btn`;
const SAVE = `${ROW} button[type='submit']`;
const WARNING = `${ROW} .api-key-ip-summary__warning`;
const ADDRESS = `${ROW} [data-name='ipAddresses'] input`;

module(
  "Integration | Component | AdminConfigAreas | ApiKeysShow",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.payloads = [];
      this.key = {
        id: 34,
        truncated_key: "abcd",
        description: "Metrics",
        created_at: "2026-12-01T00:00:00Z",
        updated_at: "2026-12-01T00:00:00Z",
        api_key_scopes: [],
        allowed_ips: ["default"],
        default_allowed_ips: ["0.0.0.0/0", "::/0"],
        allowed_ips_invalid: false,
        default_allowed_ips_invalid: false,
      };
      this.renderKey = async (attrs = {}) => {
        Object.assign(this.key, attrs);
        const key = this.owner
          .lookup("service:store")
          .createRecord("api-key", this.key);
        await render(<template><ApiKeysShow @apiKey={{key}} /></template>);
      };
      pretender.put("/admin/api/keys/34", (request) => {
        const { key } = JSON.parse(request.requestBody);
        this.payloads.push(key);
        return response({
          key: {
            ...this.key,
            ...key,
            allowed_ips_invalid: false,
            ...this.serverValues,
          },
        });
      });
    });

    test("summarizes how inherited ranges affect the key's own addresses", async function (assert) {
      const emptyDefaults = [];
      await render(
        <template>
          <ApiKeyIpSummary
            class="combined"
            @defaults={{array "::/0"}}
            @entries={{array "0.0.0.0/0" "default"}}
          />
          <ApiKeyIpSummary
            class="invalid-default"
            @defaultInvalid={{true}}
            @defaults={{emptyDefaults}}
            @entries={{array "192.0.2.1" "default"}}
          />
        </template>
      );

      assert
        .dom(".combined .api-key-ip-summary__own")
        .hasText("0.0.0.0/0", "shows the key's range");
      assert
        .dom(".combined .api-key-ip-summary__default")
        .includesText("::/0", "shows the inherited range");
      assert
        .dom(".combined .api-key-ip-summary__link")
        .hasAttribute(
          "href",
          /filter=api_key_default_allowed_ips/,
          "links to the default setting"
        );
      assert
        .dom(".combined .api-key-ip-summary__warning")
        .includesText(i18n("admin.api.ip.combined_any"), "allows all IPs");
      assert
        .dom(".invalid-default .api-key-ip-summary__warning")
        .includesText(
          i18n("admin.api.ip.default_invalid_own_only"),
          "only key IPs work"
        );
    });

    test("renders the normalized server response immediately and reopens with those values", async function (assert) {
      await this.renderKey();
      await click(EDIT);
      assert.dom(SAVE).isDisabled("unchanged policy cannot be saved");
      await formKit().field("ipMode").select("only");
      await fillIn(ADDRESS, "192.0.2.41/24");
      this.serverValues = { allowed_ips: ["192.0.2.0/24"] };
      await click(SAVE);
      assert.deepEqual(
        this.payloads,
        [{ allowed_ips: ["192.0.2.41/24"] }],
        "sends the edit"
      );
      assert
        .dom(`${ROW} .api-key-ip-summary`)
        .hasText("192.0.2.0/24", "shows the saved range instead of stale data");
      await click(EDIT);
      assert.dom(`${ROW} select`).hasValue("only", "reopens in the saved mode");
      assert
        .dom(ROW)
        .includesText("192.0.2.0/24", "preloads the normalized address");
    });

    test("warns if adding addresses to an open default will not restrict access", async function (assert) {
      await this.renderKey();
      await click(EDIT);
      await formKit().field("ipMode").select("extend");
      assert
        .dom(WARNING)
        .includesText(
          i18n("admin.api.ip.unrestricted_default"),
          "warns before saving"
        );
      await fillIn(ADDRESS, "192.0.2.41");
      await click(SAVE);
      assert.deepEqual(
        this.payloads[0].allowed_ips,
        ["192.0.2.41", "default"],
        "keeps both sources"
      );
    });

    test("disables edits and cancellation while the IP policy saves", async function (assert) {
      let pending;
      pretender.put(
        "/admin/api/keys/34",
        (request) => {
          pending = request;
          return response({
            key: { ...this.key, allowed_ips: ["192.0.2.41"] },
          });
        },
        true
      );

      await this.renderKey();
      await click(EDIT);
      await formKit().field("ipMode").select("only");
      await fillIn(ADDRESS, "192.0.2.41");
      const saving = click(SAVE);
      await waitUntil(() => pending);

      try {
        assert.dom(`${ROW} select`).isDisabled("cannot change the access mode");
        assert.dom(ADDRESS).isDisabled("cannot change addresses");
        assert
          .dom(`${ROW} .form-kit__actions button[type='button']`)
          .isDisabled("cannot cancel the pending edit");
      } finally {
        pretender.resolve(pending);
        await saving;
      }

      assert.dom(EDIT).exists("the editor closes once the save completes");
    });

    for (const restoring of [false, true]) {
      test(`a late ${restoring ? "restore" : "revoke"} response preserves the saved IP policy`, async function (assert) {
        const revokedAt = "2026-12-02T00:00:00Z";
        const label = restoring ? "admin.api.undo_revoke" : "admin.api.revoke";
        const nextLabel = restoring
          ? "admin.api.revoke"
          : "admin.api.undo_revoke";
        const controls = ".api-key-show .controls";
        await this.renderKey({ revoked_at: restoring ? revokedAt : null });
        let pending;
        pretender.post(
          `/admin/api/keys/34/${restoring ? "undo-revoke" : "revoke"}`,
          (request) => {
            pending = request;
            return response({
              api_key: {
                ...this.key,
                revoked_at: restoring ? null : revokedAt,
              },
            });
          },
          true
        );

        await click(EDIT);
        await formKit().field("ipMode").select("only");
        await fillIn(ADDRESS, "192.0.2.41");
        const button = findAll(`${controls} button`).find(
          (element) => element.textContent.trim() === i18n(label)
        );
        const changingRevocation = click(button);
        await waitUntil(() => pending);
        try {
          find(SAVE).click();
          await waitUntil(() => !find(SAVE));
        } finally {
          pretender.resolve(pending);
          await changingRevocation;
        }

        assert.true(
          findAll(`${controls} button`).some(
            (element) => element.textContent.trim() === i18n(nextLabel)
          ),
          "updates revocation state"
        );
        assert
          .dom(`${ROW} .api-key-ip-summary`)
          .hasText(
            "192.0.2.41",
            "the older response doesn't replace the saved policy"
          );
      });
    }

    test("a late IP policy response preserves a restore made meanwhile", async function (assert) {
      const controls = ".api-key-show .controls";
      const button = (label) =>
        findAll(`${controls} button`).find(
          (element) => element.textContent.trim() === i18n(label)
        );
      // the PUT response still carries the revocation the restore removed
      await this.renderKey({ revoked_at: "2026-12-02T00:00:00Z" });
      let pending;
      pretender.put(
        "/admin/api/keys/34",
        (request) => {
          pending = request;
          return response({
            key: { ...this.key, allowed_ips: ["192.0.2.41"] },
          });
        },
        true
      );
      pretender.post("/admin/api/keys/34/undo-revoke", () =>
        response({ api_key: { ...this.key, revoked_at: null } })
      );

      await click(EDIT);
      await formKit().field("ipMode").select("only");
      await fillIn(ADDRESS, "192.0.2.41");
      const saving = click(SAVE);
      await waitUntil(() => pending);
      try {
        button("admin.api.undo_revoke").click();
        await waitUntil(() => button("admin.api.revoke"));
      } finally {
        pretender.resolve(pending);
        await saving;
      }

      assert.true(!!button("admin.api.revoke"), "the key stays restored");
      assert.false(
        !!button("admin.api.delete"),
        "permanent deletion is not offered for an active key"
      );
      assert
        .dom(`${ROW} .api-key-ip-summary`)
        .hasText("192.0.2.41", "shows the saved policy");
    });

    test("previews and confirms a reset to a restricted default", async function (assert) {
      await this.renderKey({
        allowed_ips: ["192.0.2.1"],
        default_allowed_ips: ["2001:db8::/32"],
      });
      const confirm = sinon
        .stub(this.owner.lookup("service:dialog"), "confirm")
        .resolves(false);
      await click(EDIT);
      await formKit().field("ipMode").select("site");
      assert.dom(ROW).includesText("2001:db8::/32", "previews the default");
      await click(SAVE);
      assert.strictEqual(
        confirm.firstCall.args[0].message,
        i18n("admin.api.ip.confirm_site"),
        "confirms inheritance"
      );
      assert.strictEqual(this.payloads.length, 0, "cancel preserves the key");
    });

    test("requires a deliberate, confirmed block and respects cancellation", async function (assert) {
      await this.renderKey({ allowed_ips: ["192.0.2.1"] });
      const confirm = sinon.stub(
        this.owner.lookup("service:dialog"),
        "confirm"
      );
      confirm.onFirstCall().resolves(false);
      confirm.onSecondCall().resolves(true);
      await click(EDIT);
      await formKit().field("ipMode").select("block");
      await click(SAVE);
      assert.strictEqual(
        confirm.firstCall.args[0].message,
        i18n("admin.api.ip.confirm_blocked"),
        "confirms loss of access"
      );
      assert.strictEqual(this.payloads.length, 0, "cancel keeps the old rule");
      await click(SAVE);
      assert.deepEqual(
        this.payloads,
        [{ allowed_ips: [] }],
        "explicit block clears the list"
      );
      assert
        .dom(WARNING)
        .includesText(
          i18n("admin.api.ip.blocked"),
          "shows the blocked state immediately"
        );
    });

    test("does not silently activate a malformed key and previews its reset", async function (assert) {
      await this.renderKey({
        allowed_ips: ["192.0.2.1"],
        allowed_ips_invalid: true,
      });
      const confirm = sinon
        .stub(this.owner.lookup("service:dialog"), "confirm")
        .resolves(true);
      assert
        .dom(WARNING)
        .includesText(
          i18n("admin.api.ip.invalid"),
          "invalid lists deny access"
        );
      await click(EDIT);
      assert
        .dom(ROW)
        .includesText(i18n("admin.api.ip.repair"), "keeps the warning visible");
      assert
        .dom(SAVE)
        .isDisabled("the valid subset alone cannot be saved unchanged");
      await formKit().field("ipMode").select("site");
      assert
        .dom(ROW)
        .includesText(
          i18n("admin.api.ip.any"),
          "previews the unrestricted default"
        );
      await click(SAVE);
      assert.strictEqual(
        confirm.firstCall.args[0].message,
        i18n("admin.api.ip.confirm_any"),
        "confirms unrestricted access"
      );
      assert.deepEqual(
        this.payloads,
        [{ allowed_ips: ["default"] }],
        "resets a malformed list"
      );
      assert.dom(WARNING).doesNotExist("clears the warning");
    });
  }
);
