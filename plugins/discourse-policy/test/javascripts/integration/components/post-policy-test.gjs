import { tracked } from "@glimmer/tracking";
import EmberObject from "@ember/object";
import { click, findAll, render, rerender } from "@ember/test-helpers";
import { module, test } from "qunit";
import { getOwnerWithFallback } from "discourse/lib/get-owner";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";
import PostPolicy from "discourse/plugins/discourse-policy/discourse/components/post-policy";

function fabricatePost(options = {}) {
  const store = getOwnerWithFallback(this).lookup("service:store");
  const topic = store.createRecord("topic", { id: 123 });
  return store.createRecord("post", { id: 1, topic, ...options });
}

function fabricatePolicy(options = {}) {
  return EmberObject.create({ accept: "ok", revoke: "not ok", ...options });
}

module(
  "Discourse Policy | Integration | Component | PostPolicy",
  function (hooks) {
    setupRenderingTest(hooks);

    test("empty post", async function (assert) {
      await render(
        <template>
          <PostPolicy @policy={{this.policy}} @post={{this.post}} />
        </template>
      );

      assert.dom(".policy-footer").doesNotExist();
    });

    test("post#policy_can_accept", async function (assert) {
      this.post = fabricatePost({ policy_can_accept: true });
      this.policy = fabricatePolicy();

      await render(
        <template>
          <PostPolicy @policy={{this.policy}} @post={{this.post}} />
        </template>
      );

      assert.dom(".btn-accept-policy").exists();
      assert.dom(".btn-accept-policy").hasText(this.policy.accept);
    });

    test("post#policy_can_revoke", async function (assert) {
      this.post = fabricatePost({ policy_can_revoke: true });
      this.policy = fabricatePolicy();

      await render(
        <template>
          <PostPolicy @policy={{this.policy}} @post={{this.post}} />
        </template>
      );

      assert.dom(".btn-revoke-policy").exists();
      assert.dom(".btn-revoke-policy").hasText(this.policy.revoke);
    });

    test("post#policy_accepted_by_count", async function (assert) {
      this.post = fabricatePost({ policy_accepted_by_count: 10 });
      this.policy = fabricatePolicy();

      await render(
        <template>
          <PostPolicy @policy={{this.policy}} @post={{this.post}} />
        </template>
      );

      assert.dom(".toggle-accepted .user-count").hasText("10");
    });

    test("post#policy_not_accepted_by_count", async function (assert) {
      this.post = fabricatePost({ policy_not_accepted_by_count: 10 });
      this.policy = fabricatePolicy();

      await render(
        <template>
          <PostPolicy @policy={{this.policy}} @post={{this.post}} />
        </template>
      );

      assert.dom(".toggle-not-accepted .user-count").hasText("10");
    });

    test("no possible users", async function (assert) {
      this.post = fabricatePost({
        policy_accepted_by_count: 0,
        policy_not_accepted_by_count: 0,
        policy_stats: true,
      });
      this.policy = fabricatePolicy();

      await render(
        <template>
          <PostPolicy @policy={{this.policy}} @post={{this.post}} />
        </template>
      );

      assert
        .dom(".no-possible-users")
        .hasText(i18n("discourse_policy.no_possible_users"));
    });

    test("does not show 'no possible users' when no access to stats", async function (assert) {
      this.post = fabricatePost({
        policy_accepted_by_count: 0,
        policy_not_accepted_by_count: 0,
      });
      this.policy = fabricatePolicy();

      await render(
        <template>
          <PostPolicy @policy={{this.policy}} @post={{this.post}} />
        </template>
      );

      assert.dom(".no-possible-users").doesNotExist();
    });

    test("toggle state", async function (assert) {
      const acceptedByUsers = [
        { id: 1, username: "jeanne", avatar_template: "/images/avatar.png" },
      ];

      const notAcceptedByUsers = [
        { id: 2, username: "bob", avatar_template: "/images/avatar.png" },
        { id: 3, username: "alex", avatar_template: "/images/avatar.png" },
      ];

      this.post = fabricatePost({
        policy_accepted_by: acceptedByUsers,
        policy_accepted_by_count: 1,
        policy_not_accepted_by: notAcceptedByUsers,
        policy_not_accepted_by_count: 3,
      });
      this.policy = fabricatePolicy();

      await render(
        <template>
          <PostPolicy @policy={{this.policy}} @post={{this.post}} />
        </template>
      );

      assert
        .dom(".users.accepted")
        .doesNotExist("the avatar list starts closed");

      assert
        .dom(".policy-footer__avatar-preview .avatar")
        .exists("the accepted user has an avatar in the collapsed footer");

      await click(".toggle-accepted");

      assert
        .dom(".policy-footer__avatar-preview")
        .doesNotExist("the expanded list replaces the avatar preview");

      assert.dom(".users.accepted .avatar").exists({ count: 1 });
      assert.dom(".user-lists .toggle-accepted .user-count").hasText("1");
      assert.dom(".users.not-accepted").doesNotExist();

      await click(".toggle-not-accepted");

      assert.dom(".users.accepted").doesNotExist();
      assert.dom(".users.not-accepted .avatar").exists({ count: 2 });
      assert.dom(".user-lists .toggle-not-accepted .user-count").hasText("3");
      assert.dom(".load-more-users").hasText("+ 1");
      assert
        .dom(".toggle-not-accepted")
        .hasAttribute(
          "aria-expanded",
          "true",
          "the selected count exposes its expanded state"
        );

      await click(".toggle-accepted");

      assert.dom(".users.accepted").exists();
      assert.dom(".users.not-accepted").doesNotExist();
      await click(".toggle-accepted");

      assert
        .dom(".users.accepted")
        .doesNotExist("clicking the active count closes its list");
    });

    test("accept policy", async function (assert) {
      this.currentUser = {
        id: 1,
        username: "bob",
        avatar_template: "/images/avatar.png",
      };
      this.post = fabricatePost({
        policy_can_accept: true,
        policy_not_accepted_by: [this.currentUser],
        policy_not_accepted_by_count: 1,
      });
      this.policy = fabricatePolicy();

      await render(
        <template>
          <PostPolicy @policy={{this.policy}} @post={{this.post}} />
        </template>
      );

      pretender.put("/policy/accept", () => response({}));
      pretender.get("/posts/1.json", () =>
        response({
          policy_can_revoke: true,
          policy_accepted: true,
          policy_accepted_by: [this.currentUser],
          policy_accepted_by_count: 1,
          policy_not_accepted_by_count: 0,
        })
      );

      assert
        .dom(".toggle-accepted .user-count")
        .hasText("0", "zero accepted users still has a count");

      await click(".btn-accept-policy");

      assert.dom(".btn-revoke-policy").exists();
      assert.dom(".user-lists .toggle-accepted .user-count").hasText("1");
      assert
        .dom(".policy-footer__avatar-preview .avatar")
        .exists("accepting adds an avatar to the preview");

      assert
        .dom(".users.accepted")
        .doesNotExist("accepting keeps the avatar list closed");
    });

    test("a rejected revoke keeps the current list and count", async function (assert) {
      this.currentUser.setProperties({
        id: 1,
        username: "alice",
        avatar_template: "/images/avatar.png",
      });
      this.post = fabricatePost({
        policy_can_revoke: true,
        policy_accepted: true,
        policy_accepted_by: [this.currentUser],
        policy_accepted_by_count: 1,
      });
      this.policy = fabricatePolicy();

      await render(
        <template>
          <PostPolicy @policy={{this.policy}} @post={{this.post}} />
        </template>
      );

      pretender.put("/policy/unaccept", () =>
        response(403, { errors: ["Policy could not be revoked"] })
      );

      await click(".toggle-accepted");
      await click(".btn-revoke-policy");

      assert.dom(".btn-revoke-policy").isEnabled("the action can be retried");
      assert
        .dom(".toggle-accepted .user-count")
        .hasText("1", "the count stays the same");
      assert
        .dom(".users.accepted [data-user-card='alice']")
        .exists("the avatar stays in the accepted list");
    });

    test("revoking keeps other avatars in place when both lists are complete", async function (assert) {
      this.currentUser.setProperties({
        id: 2,
        username: "bob",
        avatar_template: "/images/avatar.png",
      });
      this.post = fabricatePost({
        policy_can_revoke: true,
        policy_accepted_by: [
          this.currentUser,
          { id: 4, username: "dana", avatar_template: "/images/avatar.png" },
          { id: 5, username: "eddie", avatar_template: "/images/avatar.png" },
        ],
        policy_accepted_by_count: 3,
        policy_not_accepted_by: [
          { id: 1, username: "alice", avatar_template: "/images/avatar.png" },
          { id: 3, username: "carol", avatar_template: "/images/avatar.png" },
        ],
        policy_not_accepted_by_count: 2,
      });
      this.policy = fabricatePolicy();

      await render(
        <template>
          <PostPolicy @policy={{this.policy}} @post={{this.post}} />
        </template>
      );

      pretender.put("/policy/unaccept", () => response({}));
      pretender.get("/posts/1.json", () =>
        response({
          policy_can_accept: true,
          policy_revoked: true,
          policy_accepted_by: this.post.policy_accepted_by.slice(1),
          policy_accepted_by_count: 2,
          policy_not_accepted_by: [
            this.post.policy_not_accepted_by[0],
            this.currentUser.getProperties("id", "username", "avatar_template"),
            this.post.policy_not_accepted_by[1],
          ],
          policy_not_accepted_by_count: 3,
        })
      );

      await click(".toggle-accepted");
      await click(".btn-revoke-policy");

      assert.deepEqual(
        findAll(".users.accepted [data-user-card]").map(
          (avatar) => avatar.dataset.userCard
        ),
        ["eddie", "dana"],
        "only the last avatar moves to fill the gap"
      );

      await click(".toggle-not-accepted");

      assert
        .dom(".btn-accept-policy")
        .exists("the policy can be accepted again");
      assert
        .dom(".toggle-not-accepted .user-count")
        .hasText("3", "the not accepted count includes the current user");
      assert.deepEqual(
        findAll(".users.not-accepted [data-user-card]").map(
          (avatar) => avatar.dataset.userCard
        ),
        ["alice", "carol", "bob"],
        "the current user goes at the end without shifting existing avatars"
      );
    });

    test("revoking keeps the expanded pages and swaps in the next avatar", async function (assert) {
      this.currentUser.setProperties({
        id: 1,
        username: "alice",
        avatar_template: "/images/avatar.png",
      });
      const bob = {
        id: 2,
        username: "bob",
        avatar_template: "/images/avatar.png",
      };
      const carol = {
        id: 3,
        username: "carol",
        avatar_template: "/images/avatar.png",
      };
      const dana = {
        id: 4,
        username: "dana",
        avatar_template: "/images/avatar.png",
      };
      const eddie = {
        id: 5,
        username: "eddie",
        avatar_template: "/images/avatar.png",
      };
      this.post = fabricatePost({
        policy_can_revoke: true,
        policy_accepted_by: [this.currentUser, bob],
        policy_accepted_by_count: 5,
      });
      this.policy = fabricatePolicy();

      const showWidget = tracked(true);
      await render(
        <template>
          {{#if showWidget.value}}
            <PostPolicy @policy={{this.policy}} @post={{this.post}} />
          {{/if}}
        </template>
      );

      let revoked = false;
      pretender.put("/policy/unaccept", () => {
        revoked = true;
        return response({});
      });
      pretender.get("/policy/accepted", (request) => {
        assert.strictEqual(
          request.queryParams.offset,
          "2",
          "pagination starts after the first page"
        );
        return response({ users: revoked ? [dana, eddie] : [carol, dana] });
      });
      pretender.get("/posts/1.json", () => {
        assert
          .dom(".users.accepted .avatar")
          .exists(
            { count: 4 },
            "all loaded avatar slots stay filled while refreshing"
          );
        assert
          .dom(".users.accepted .load-more-users")
          .hasText(
            "+ 1",
            "the counter holds its value until the replacement arrives"
          );
        return response({
          policy_can_accept: true,
          policy_accepted_by: [bob, carol],
          policy_accepted_by_count: 4,
          policy_not_accepted_by: [
            this.currentUser.getProperties("id", "username", "avatar_template"),
          ],
          policy_not_accepted_by_count: 1,
        });
      });

      await click(".toggle-accepted");
      await click(".users.accepted .load-more-users");
      await click(".btn-revoke-policy");

      assert.deepEqual(
        findAll(".users.accepted [data-user-card]").map(
          (avatar) => avatar.dataset.userCard
        ),
        ["eddie", "bob", "carol", "dana"],
        "the replacement takes the first slot and the loaded avatars stay put"
      );
      assert
        .dom(".users.accepted .load-more-users")
        .doesNotExist("the last avatar has joined the expanded list");
      assert
        .dom(".users.accepted .policy-footer__load-more.--placeholder")
        .hasAttribute(
          "aria-hidden",
          "true",
          "the exhausted control reserves its slot without being announced"
        );

      showWidget.value = false;
      await rerender();
      showWidget.value = true;
      await rerender();

      assert
        .dom(".toggle-accepted")
        .hasAttribute(
          "aria-expanded",
          "true",
          "the accepted list stays open after remounting"
        );
      assert
        .dom(".users.accepted .avatar")
        .exists({ count: 4 }, "the updated avatars stay visible");
    });

    test("load remaining accepted users", async function (assert) {
      const acceptedByUsers = [
        { id: 1, username: "alice", avatar_template: "/images/avatar.png" },
        { id: 2, username: "bob", avatar_template: "/images/avatar.png" },
      ];

      const additionalUsers = [
        { id: 3, username: "charlie", avatar_template: "/images/avatar.png" },
        { id: 4, username: "dana", avatar_template: "/images/avatar.png" },
      ];

      this.post = fabricatePost({
        policy_accepted_by: acceptedByUsers,
        policy_accepted_by_count: 4,
      });
      this.policy = fabricatePolicy();

      await render(
        <template>
          <PostPolicy @policy={{this.policy}} @post={{this.post}} />
        </template>
      );

      pretender.get("/policy/accepted", (request) => {
        assert.strictEqual(request.queryParams.post_id, "1");
        assert.strictEqual(request.queryParams.offset, "2");
        return response({ users: additionalUsers });
      });

      await click(".toggle-accepted");

      assert.dom(".users.accepted .avatar").exists({ count: 2 });
      assert.dom(".load-more-users").hasText("+ 2");

      await click(".users.accepted .load-more-users");

      assert.dom(".users.accepted .avatar").exists({ count: 4 });
      assert.dom(".load-more-users").doesNotExist();
    });

    test("load remaining not accepted users", async function (assert) {
      const notAcceptedByUsers = [
        { id: 1, username: "alice", avatar_template: "/images/avatar.png" },
        { id: 2, username: "bob", avatar_template: "/images/avatar.png" },
      ];

      const additionalUsers = [
        { id: 3, username: "charlie", avatar_template: "/images/avatar.png" },
        { id: 4, username: "dana", avatar_template: "/images/avatar.png" },
      ];

      this.post = fabricatePost({
        policy_not_accepted_by: notAcceptedByUsers,
        policy_not_accepted_by_count: 4,
      });
      this.policy = fabricatePolicy();

      await render(
        <template>
          <PostPolicy @policy={{this.policy}} @post={{this.post}} />
        </template>
      );

      pretender.get("/policy/not-accepted", (request) => {
        assert.strictEqual(request.queryParams.post_id, "1");
        assert.strictEqual(request.queryParams.offset, "2");
        return response({ users: additionalUsers });
      });

      await click(".toggle-not-accepted");

      assert.dom(".users.not-accepted .avatar").exists({ count: 2 });
      assert.dom(".load-more-users").hasText("+ 2");

      await click(".users.not-accepted .load-more-users");

      assert.dom(".users.not-accepted .avatar").exists({ count: 4 });
      assert.dom(".load-more-users").doesNotExist();
    });
  }
);
