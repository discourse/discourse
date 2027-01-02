import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import ScreenedIpAddressModal from "discourse/admin/components/modal/screened-ip-address";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";

module(
  "Integration | Component | Modal | screened-ip-address",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.added = [];
      this.closed = false;
      const model = {
        onAdd: (record) =>
          this.added.push([record.ip_address, record.action_name]),
      };
      const closeModal = () => (this.closed = true);
      this.renderModal = () =>
        render(
          <template>
            <ScreenedIpAddressModal
              @closeModal={{closeModal}}
              @inline={{true}}
              @model={{model}}
            />
          </template>
        );
    });

    test("adds the address with its action, and closes", async function (assert) {
      pretender.post("/admin/logs/screened_ip_addresses.json", (request) =>
        response({
          screened_ip_address: { id: 1, ...parsePostData(request.requestBody) },
        })
      );
      await this.renderModal();
      assert.form().field("action_name").hasValue("block");

      await formKit().field("ip_address").fillIn("1.2.3.4");
      await formKit().field("action_name").select("do_nothing");
      await formKit().submit();

      assert.deepEqual(this.added, [["1.2.3.4", "do_nothing"]]);
      assert.true(this.closed);
    });

    test("stays open with the reason when the address is refused", async function (assert) {
      pretender.post("/admin/logs/screened_ip_addresses.json", () =>
        response(422, { errors: ["Not an address"] })
      );
      await this.renderModal();
      await formKit().field("ip_address").fillIn("nonsense");
      await formKit().submit();

      assert.form().field("ip_address").hasError("Not an address");
      assert.deepEqual(this.added, []);
      assert.false(this.closed);
    });

    // parity: logs.screened-ips.allow-admin-option
    test("offers allowing admins only while their IP allowlist is on", async function (assert) {
      const admin = "[data-name=action_name] option[value=allow_admin]";
      await this.renderModal();
      assert.dom(admin).doesNotExist();

      this.siteSettings.use_admin_ip_allowlist = true;
      await this.renderModal();
      assert.dom(admin).exists();
    });
  }
);
