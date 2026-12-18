# frozen_string_literal: true

RSpec.describe "Nested view real-time updates" do
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:other_user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:admin)
  fab!(:topic) { Fabricate(:topic, user: user) }
  fab!(:op) { Fabricate(:post, topic: topic, user: user, post_number: 1) }
  fab!(:root_reply) do
    Fabricate(:post, topic: topic, user: Fabricate(:user), raw: "Existing root reply")
  end

  let(:nested_view) { PageObjects::Pages::NestedView.new }
  let(:activity_log) { PageObjects::Components::NestedActivityLog.new }

  before do
    SiteSetting.nested_replies_enabled = true
    Fabricate(:nested_topic, topic: topic)
    sign_in(user)
  end

  describe "new root post by another user" do
    it "shows new replies notification banner and loads posts on click" do
      nested_view.visit_nested(topic)
      expect(nested_view).to have_nested_view
      expect(nested_view).to have_root_post(root_reply)

      # Create a root post via PostCreator which triggers MessageBus
      PostCreator.create!(
        other_user,
        topic_id: topic.id,
        raw: "A brand new root reply from another user",
      )

      expect(page).to have_css(".nested-view__new-replies-btn", wait: 10)

      find(".nested-view__new-replies-btn").click

      expect(page).to have_no_css(".nested-view__new-replies-btn")
      expect(page).to have_content("A brand new root reply from another user")
    end
  end

  describe "new child reply by another user" do
    it "shows the new child in the tree" do
      nested_view.visit_nested(topic)
      expect(nested_view).to have_nested_view
      expect(nested_view).to have_root_post(root_reply)

      new_child =
        PostCreator.create!(
          other_user,
          topic_id: topic.id,
          reply_to_post_number: root_reply.post_number,
          raw: "A child reply via message bus",
        )

      expect(page).to have_css(
        "[data-post-number='#{new_child.post_number}']",
        text: "A child reply via message bus",
        wait: 10,
      )
    end
  end

  describe "immediate withdrawal of a nested child" do
    fab!(:withdrawal_group, :group)

    fab!(:child_reply) do
      Fabricate(
        :post,
        topic: topic,
        user: other_user,
        reply_to_post_number: root_reply.post_number,
        raw: "Child reply to withdraw",
      )
    end

    fab!(:grandchild_reply) do
      Fabricate(
        :post,
        topic: topic,
        user: user,
        reply_to_post_number: child_reply.post_number,
        raw: "Surviving grandchild reply",
      )
    end

    before do
      withdrawal_group.add(other_user)
      SiteSetting.immediately_delete_own_posts_and_topics_allowed_groups = withdrawal_group.id.to_s
      SiteSetting.delete_removed_posts_after = 24
    end

    it "updates mounted descendants after withdrawal and recovery without reloading" do
      nested_view.visit_nested(topic)

      expect(nested_view).to have_post(root_reply)
      expect(nested_view).to have_post(child_reply)
      expect(nested_view).to have_post(grandchild_reply)
      expect(page).to have_css(
        ".nested-post.--depth-2 > .nested-post__main > [data-post-number='#{grandchild_reply.post_number}']",
      )

      channel = "/topic/#{topic.id}"
      message_id = MessageBus.publish(channel, { type: "test_probe" })

      wait_for_browser_condition(<<~JS, channel, message_id)
        window.MessageBus?.callbacks.some((entry) => entry.channel === arguments[0] && entry.last_id >= arguments[1])
      JS

      PostDestroyer.new(other_user, child_reply).destroy

      expect(nested_view).to have_no_post(child_reply)
      expect(nested_view).to have_post(root_reply)
      expect(nested_view).to have_post(grandchild_reply)
      expect(page).to have_css(
        ".nested-post.--depth-1 > .nested-post__main > [data-post-number='#{grandchild_reply.post_number}']",
      )

      withdrawn = Post.with_deleted.find(child_reply.id)
      PostDestroyer.new(other_user, withdrawn).recover

      expect(nested_view).to have_post(child_reply)
      expect(nested_view).to have_no_deleted_placeholder_for(child_reply)
      expect(nested_view).to have_post(grandchild_reply)
      expect(page).to have_css(
        ".nested-post.--depth-2 > .nested-post__main > [data-post-number='#{grandchild_reply.post_number}']",
      )
      expect(page).to have_content("Child reply to withdraw")
    end

    it "preserves the viewport anchor during withdrawal and recovery in another branch" do
      additional_roots =
        18.times.map do |index|
          Fabricate(
            :post,
            topic: topic,
            user: user,
            raw: "Additional root reply for viewport testing #{index}",
            reply_to_post_number: nil,
          )
        end

      nested_view.visit_nested(topic, query: "sort=old")

      expect(nested_view).to have_post(child_reply)

      anchor = additional_roots[6]

      expect(nested_view).to have_root_post(anchor)

      channel = "/topic/#{topic.id}"
      message_id = MessageBus.publish(channel, { type: "test_probe" })

      wait_for_browser_condition(<<~JS, channel, message_id)
        window.MessageBus?.callbacks.some((entry) => entry.channel === arguments[0] && entry.last_id >= arguments[1])
      JS

      selector = ".nested-post [data-post-number='#{anchor.post_number}']"

      wait_for_browser_condition(<<~JS, selector)
        (() => {
          const element = document.querySelector(arguments[0]);
          if (!element) {
            return false;
          }

          const offset = element.getBoundingClientRect().top;

          if (Math.abs(offset - 10) > 2) {
            window.scrollTo({
              top: window.scrollY + offset - 10,
              behavior: "instant",
            });
            return false;
          }

          return window.scrollY > 500;
        })()
      JS

      expected_offset =
        page.evaluate_script(
          "document.querySelector(arguments[0]).getBoundingClientRect().top",
          selector,
        )

      page.execute_script(<<~JS)
        for (const key of Object.keys(sessionStorage)) {
          if (key.startsWith("nested-view-scroll:")) {
            sessionStorage.removeItem(key);
          }
        }
      JS

      previous_key =
        page.evaluate_script('Discourse.lookup("controller:nested").rootNodes[0]._renderKey')

      PostDestroyer.new(other_user, child_reply).destroy

      wait_for_browser_condition(<<~JS, previous_key)
        Discourse.lookup("controller:nested").rootNodes[0]?._renderKey !== arguments[0]
      JS

      expect(nested_view).to have_no_post(child_reply)

      wait_for_browser_condition(<<~JS, selector, expected_offset)
        (() => {
          const element = document.querySelector(arguments[0]);
          return (
            Discourse.lookup("controller:nested").scrollAnchor === null &&
            element &&
            Math.abs(element.getBoundingClientRect().top - arguments[1]) <= 15
          );
        })()
      JS

      actual_offset =
        page.evaluate_script(
          "document.querySelector(arguments[0]).getBoundingClientRect().top",
          selector,
        )

      expect(actual_offset).to be_within(15).of(expected_offset)

      previous_key =
        page.evaluate_script('Discourse.lookup("controller:nested").rootNodes[0]._renderKey')

      PostDestroyer.new(other_user, child_reply.reload).recover

      wait_for_browser_condition(<<~JS, previous_key)
        Discourse.lookup("controller:nested").rootNodes[0]?._renderKey !== arguments[0]
      JS

      expect(nested_view).to have_post(child_reply)

      wait_for_browser_condition(<<~JS, selector, expected_offset)
        (() => {
          const element = document.querySelector(arguments[0]);
          return (
            Discourse.lookup("controller:nested").scrollAnchor === null &&
            element &&
            Math.abs(element.getBoundingClientRect().top - arguments[1]) <= 15
          );
        })()
      JS

      recovered_offset =
        page.evaluate_script(
          "document.querySelector(arguments[0]).getBoundingClientRect().top",
          selector,
        )

      expect(recovered_offset).to be_within(15).of(expected_offset)
    end

    it "preserves loaded root pages after withdrawal and recovery in another branch" do
      additional_roots =
        22.times.map do |index|
          Fabricate(
            :post,
            topic: topic,
            user: user,
            raw: "Additional root reply number #{index}",
            reply_to_post_number: nil,
          )
        end

      nested_view.visit_nested(topic, query: "sort=old")

      expect(nested_view).to have_root_post(root_reply)
      expect(nested_view).to have_post(child_reply)

      page.execute_script('Discourse.lookup("controller:nested").loadMoreRoots()')

      wait_for_browser_condition(<<~JS)
        Discourse.lookup("controller:nested").page === 1
      JS

      expected_root_ids = [root_reply.id, *additional_roots.map(&:id)]

      expect(
        page.evaluate_script(
          'Discourse.lookup("controller:nested").rootNodes.map((node) => node.post.id)',
        ),
      ).to eq(expected_root_ids)

      channel = "/topic/#{topic.id}"
      message_id = MessageBus.publish(channel, { type: "test_probe" })

      wait_for_browser_condition(<<~JS, channel, message_id)
        window.MessageBus?.callbacks.some((entry) => entry.channel === arguments[0] && entry.last_id >= arguments[1])
      JS

      previous_key =
        page.evaluate_script('Discourse.lookup("controller:nested").rootNodes[0]._renderKey')

      PostDestroyer.new(other_user, child_reply).destroy

      wait_for_browser_condition(<<~JS, previous_key)
        Discourse.lookup("controller:nested").rootNodes[0]?._renderKey !== arguments[0]
      JS

      expect(nested_view).to have_no_post(child_reply)

      expect(
        page.evaluate_script(
          'Discourse.lookup("controller:nested").rootNodes.map((node) => node.post.id)',
        ),
      ).to eq(expected_root_ids)

      expect(page.evaluate_script('Discourse.lookup("controller:nested").page')).to eq(1)

      previous_key =
        page.evaluate_script('Discourse.lookup("controller:nested").rootNodes[0]._renderKey')

      PostDestroyer.new(other_user, child_reply.reload).recover

      wait_for_browser_condition(<<~JS, previous_key)
        Discourse.lookup("controller:nested").rootNodes[0]?._renderKey !== arguments[0]
      JS

      expect(nested_view).to have_post(child_reply)

      expect(
        page.evaluate_script(
          'Discourse.lookup("controller:nested").rootNodes.map((node) => node.post.id)',
        ),
      ).to eq(expected_root_ids)

      expect(page.evaluate_script('Discourse.lookup("controller:nested").page')).to eq(1)
    end

    it "preserves a manually expanded branch during withdrawal and recovery" do
      unrelated_root = Fabricate(:post, topic: topic, user: user, reply_to_post_number: nil)

      unrelated_child =
        Fabricate(:post, topic: topic, user: user, reply_to_post_number: unrelated_root.post_number)

      nested_view.visit_nested(topic, query: "sort=old&collapse_replies=true")

      expect(nested_view).to have_no_post(child_reply)
      expect(nested_view).to have_no_post(unrelated_child)

      nested_view.click_replies_toggle(root_reply)
      nested_view.click_replies_toggle(unrelated_root)

      expect(nested_view).to have_post(child_reply)
      expect(nested_view).to have_post(unrelated_child)

      channel = "/topic/#{topic.id}"
      message_id = MessageBus.publish(channel, { type: "test_probe" })

      wait_for_browser_condition(<<~JS, channel, message_id)
        window.MessageBus?.callbacks.some((entry) => entry.channel === arguments[0] && entry.last_id >= arguments[1])
      JS

      previous_key =
        page.evaluate_script('Discourse.lookup("controller:nested").rootNodes[0]._renderKey')

      PostDestroyer.new(other_user, child_reply).destroy

      wait_for_browser_condition(<<~JS, previous_key)
        Discourse.lookup("controller:nested").rootNodes[0]?._renderKey !== arguments[0]
      JS

      expect(nested_view).to have_no_post(child_reply)
      expect(nested_view).to have_post(unrelated_child)

      previous_key =
        page.evaluate_script('Discourse.lookup("controller:nested").rootNodes[0]._renderKey')

      PostDestroyer.new(other_user, child_reply.reload).recover

      wait_for_browser_condition(<<~JS, previous_key)
        Discourse.lookup("controller:nested").rootNodes[0]?._renderKey !== arguments[0]
      JS

      expect(nested_view).to have_post(child_reply)
      expect(nested_view).to have_post(unrelated_child)
    end

    it "preserves a manually collapsed branch during withdrawal and recovery" do
      unrelated_root = Fabricate(:post, topic: topic, user: user, reply_to_post_number: nil)

      unrelated_child =
        Fabricate(:post, topic: topic, user: user, reply_to_post_number: unrelated_root.post_number)

      nested_view.visit_nested(topic, query: "sort=old")

      expect(nested_view).to have_post(child_reply)
      expect(nested_view).to have_post(unrelated_child)

      nested_view.click_depth_line(unrelated_root)

      expect(nested_view).to have_collapsed_bar_for(unrelated_root)
      expect(nested_view).to have_no_post(unrelated_child)

      channel = "/topic/#{topic.id}"
      message_id = MessageBus.publish(channel, { type: "test_probe" })

      wait_for_browser_condition(<<~JS, channel, message_id)
        window.MessageBus?.callbacks.some((entry) => entry.channel === arguments[0] && entry.last_id >= arguments[1])
      JS

      previous_key =
        page.evaluate_script('Discourse.lookup("controller:nested").rootNodes[0]._renderKey')

      PostDestroyer.new(other_user, child_reply).destroy

      wait_for_browser_condition(<<~JS, previous_key)
        Discourse.lookup("controller:nested").rootNodes[0]?._renderKey !== arguments[0]
      JS

      expect(nested_view).to have_no_post(child_reply)
      expect(nested_view).to have_collapsed_bar_for(unrelated_root)
      expect(nested_view).to have_no_post(unrelated_child)

      previous_key =
        page.evaluate_script('Discourse.lookup("controller:nested").rootNodes[0]._renderKey')

      PostDestroyer.new(other_user, child_reply.reload).recover

      wait_for_browser_condition(<<~JS, previous_key)
        Discourse.lookup("controller:nested").rootNodes[0]?._renderKey !== arguments[0]
      JS

      expect(nested_view).to have_post(child_reply)
      expect(nested_view).to have_collapsed_bar_for(unrelated_root)
      expect(nested_view).to have_no_post(unrelated_child)

      nested_view.click_collapsed_bar(unrelated_root)

      expect(nested_view).to have_post(unrelated_child)
    end

    it "preserves loaded child pages after withdrawal in an unrelated branch" do
      unrelated_root =
        Fabricate(
          :post,
          topic: topic,
          user: user,
          raw: "Unrelated branch containing paginated children",
          reply_to_post_number: nil,
        )

      children =
        4.times.map do |index|
          Fabricate(
            :post,
            topic: topic,
            user: user,
            reply_to_post_number: unrelated_root.post_number,
            raw: "Unrelated surviving child #{index}",
          )
        end

      15.times do |index|
        Fabricate(
          :post,
          topic: topic,
          user: user,
          raw: "Trailing root reply #{index}",
          reply_to_post_number: nil,
        )
      end

      nested_view.visit_nested(topic, query: "sort=old")

      expect(nested_view).to have_post(child_reply)
      expect(nested_view).to have_load_more_children_for(unrelated_root)

      nested_view.click_load_more_children(unrelated_root)

      children.each { |child| expect(nested_view).to have_post(child) }

      channel = "/topic/#{topic.id}"
      message_id = MessageBus.publish(channel, { type: "test_probe" })

      wait_for_browser_condition(<<~JS, channel, message_id)
        window.MessageBus?.callbacks.some((entry) => entry.channel === arguments[0] && entry.last_id >= arguments[1])
      JS

      anchor = children.last
      selector = ".nested-post [data-post-number='#{anchor.post_number}']"

      wait_for_browser_condition(<<~JS, selector)
        (() => {
          const element = document.querySelector(arguments[0]);
          if (!element) {
            return false;
          }

          const offset = element.getBoundingClientRect().top;

          if (Math.abs(offset - 10) > 2) {
            window.scrollTo({
              top: window.scrollY + offset - 10,
              behavior: "instant",
            });
            return false;
          }

          return window.scrollY > 100;
        })()
      JS

      expected_offset =
        page.evaluate_script(
          "document.querySelector(arguments[0]).getBoundingClientRect().top",
          selector,
        )

      previous_key =
        page.evaluate_script('Discourse.lookup("controller:nested").rootNodes[0]._renderKey')

      PostDestroyer.new(other_user, child_reply).destroy

      wait_for_browser_condition(<<~JS, previous_key)
        Discourse.lookup("controller:nested").rootNodes[0]?._renderKey !== arguments[0]
      JS

      expect(nested_view).to have_no_post(child_reply)
      expect(nested_view).to have_post(unrelated_root)

      children.each { |child| expect(nested_view).to have_post(child) }

      wait_for_browser_condition(<<~JS, selector, expected_offset)
        (() => {
          const element = document.querySelector(arguments[0]);
          return (
            Discourse.lookup("controller:nested").scrollAnchor === null &&
            element &&
            Math.abs(element.getBoundingClientRect().top - arguments[1]) <= 15
          );
        })()
      JS

      previous_key =
        page.evaluate_script('Discourse.lookup("controller:nested").rootNodes[0]._renderKey')

      PostDestroyer.new(other_user, child_reply.reload).recover

      wait_for_browser_condition(<<~JS, previous_key)
        Discourse.lookup("controller:nested").rootNodes[0]?._renderKey !== arguments[0]
      JS

      expect(nested_view).to have_post(child_reply)
      children.each { |child| expect(nested_view).to have_post(child) }

      wait_for_browser_condition(<<~JS, selector, expected_offset)
        (() => {
          const element = document.querySelector(arguments[0]);
          return (
            Discourse.lookup("controller:nested").scrollAnchor === null &&
            element &&
            Math.abs(element.getBoundingClientRect().top - arguments[1]) <= 15
          );
        })()
      JS
    end

    it "preserves a paginated viewport anchor when its parent is withdrawn and recovered" do
      parent =
        Fabricate(
          :post,
          topic: topic,
          user: other_user,
          raw: "Root containing paginated children",
          reply_to_post_number: nil,
        )

      children =
        (NestedReplies::TreeLoader::CHILDREN_PER_PAGE + 1).times.map do |index|
          Fabricate(
            :post,
            topic: topic,
            user: user,
            reply_to_post_number: parent.post_number,
            raw: "Surviving child #{index}",
          )
        end

      15.times do |index|
        Fabricate(
          :post,
          topic: topic,
          user: user,
          raw: "Trailing root #{index}",
          reply_to_post_number: nil,
        )
      end

      nested_view.visit_nested(topic, query: "sort=old")

      expect(nested_view).to have_load_more_children_for(parent)

      nested_view.click_load_more_children(parent)

      expect(nested_view).to have_load_more_children_for(parent)

      nested_view.click_load_more_children(parent)

      anchor = children.last

      expect(nested_view).to have_post(anchor)
      expect(page.evaluate_script('Discourse.lookup("controller:nested").page')).to eq(0)

      channel = "/topic/#{topic.id}"
      message_id = MessageBus.publish(channel, { type: "test_probe" })

      wait_for_browser_condition(<<~JS, channel, message_id)
        window.MessageBus?.callbacks.some((entry) => entry.channel === arguments[0] && entry.last_id >= arguments[1])
      JS

      selector = ".nested-post [data-post-number='#{anchor.post_number}']"

      wait_for_browser_condition(<<~JS, selector)
        (() => {
          const element = document.querySelector(arguments[0]);
          if (!element) {
            return false;
          }

          const offset = element.getBoundingClientRect().top;

          if (Math.abs(offset - 10) > 2) {
            window.scrollTo({
              top: window.scrollY + offset - 10,
              behavior: "instant",
            });
            return false;
          }

          return window.scrollY > 100;
        })()
      JS

      expected_offset =
        page.evaluate_script(
          "document.querySelector(arguments[0]).getBoundingClientRect().top",
          selector,
        )

      previous_key =
        page.evaluate_script('Discourse.lookup("controller:nested").rootNodes[0]._renderKey')

      PostDestroyer.new(other_user, parent).destroy

      wait_for_browser_condition(<<~JS, previous_key)
        Discourse.lookup("controller:nested").rootNodes[0]?._renderKey !== arguments[0]
      JS

      expect(nested_view).to have_no_post(parent)

      # The surviving child is now a root beyond the original loaded page.
      expect(
        page.evaluate_script(
          'Discourse.lookup("controller:nested").rootNodes.map((node) => node.post.id)',
        ),
      ).to include(anchor.id)

      expect(nested_view).to have_root_post(anchor)

      wait_for_browser_condition(<<~JS, selector, expected_offset)
        (() => {
          const element = document.querySelector(arguments[0]);
          return (
            Discourse.lookup("controller:nested").scrollAnchor === null &&
            element &&
            Math.abs(element.getBoundingClientRect().top - arguments[1]) <= 15
          );
        })()
      JS

      previous_key =
        page.evaluate_script('Discourse.lookup("controller:nested").rootNodes[0]._renderKey')

      PostDestroyer.new(other_user, parent.reload).recover

      wait_for_browser_condition(<<~JS, previous_key)
        Discourse.lookup("controller:nested").rootNodes[0]?._renderKey !== arguments[0]
      JS

      expect(nested_view).to have_post(anchor)

      expect(page).to have_css(
        ".nested-post.--depth-1 > .nested-post__main > [data-post-number='#{anchor.post_number}']",
      )

      wait_for_browser_condition(<<~JS, selector, expected_offset)
        (() => {
          const element = document.querySelector(arguments[0]);
          return (
            Discourse.lookup("controller:nested").scrollAnchor === null &&
            element &&
            Math.abs(element.getBoundingClientRect().top - arguments[1]) <= 15
          );
        })()
      JS
    end

    it "does not reuse stale fetched children after withdrawal and recovery" do
      siblings =
        3.times.map do |index|
          Fabricate(
            :post,
            topic: topic,
            user: user,
            reply_to_post_number: root_reply.post_number,
            raw: "Additional surviving sibling #{index}",
          )
        end

      nested_view.visit_nested(topic)

      expect(nested_view).to have_load_more_children_for(root_reply)
      nested_view.click_load_more_children(root_reply)

      siblings.each { |sibling| expect(nested_view).to have_post(sibling) }
      expect(nested_view).to have_post(child_reply)
      expect(nested_view).to have_post(grandchild_reply)

      channel = "/topic/#{topic.id}"
      message_id = MessageBus.publish(channel, { type: "test_probe" })

      wait_for_browser_condition(<<~JS, channel, message_id)
        window.MessageBus?.callbacks.some((entry) => entry.channel === arguments[0] && entry.last_id >= arguments[1])
      JS

      PostDestroyer.new(other_user, child_reply).destroy

      expect(nested_view).to have_no_post(child_reply)

      siblings.each { |sibling| expect(nested_view).to have_post(sibling) }
      expect(nested_view).to have_post(grandchild_reply)

      withdrawn = Post.with_deleted.find(child_reply.id)
      PostDestroyer.new(other_user, withdrawn).recover

      expect(nested_view).to have_post(child_reply)
      expect(nested_view).to have_no_deleted_placeholder_for(child_reply)
      expect(nested_view).to have_post(grandchild_reply)
    end
  end

  describe "stale events from another topic" do
    fab!(:other_topic) { Fabricate(:topic, user: other_user, title: "Topic with stale replies") }
    fab!(:other_op) { Fabricate(:post, topic: other_topic, user: other_user, post_number: 1) }
    fab!(:other_root) do
      Fabricate(:post, topic: other_topic, user: other_user, raw: "Other topic root reply")
    end
    fab!(:other_sibling) do
      Fabricate(:post, topic: other_topic, user: other_user, raw: "Other topic sibling reply")
    end
    fab!(:wrong_topic_reply) do
      Fabricate(
        :post,
        topic: other_topic,
        user: other_user,
        raw: "Wrong topic leaked reply",
        reply_to_post_number: other_root.post_number,
      )
    end
    fab!(:existing_child) do
      Fabricate(
        :post,
        topic: topic,
        user: user,
        raw: "Legitimate child reply",
        reply_to_post_number: root_reply.post_number,
      )
    end

    before { Fabricate(:nested_topic, topic: other_topic) }

    it "ignores stale created events for posts from a different topic" do
      nested_view.visit_nested(topic)
      expect(nested_view).to have_nested_view
      expect(page).to have_content("Legitimate child reply")

      page.execute_script(<<~JS)
        window.__stalePostLookupFinished = false;
        jQuery(document).one("ajaxComplete", (_event, _xhr, settings) => {
          if (settings.url.includes("/posts/#{wrong_topic_reply.id}.json")) {
            window.__stalePostLookupFinished = true;
          }
        });
        Discourse.lookup("controller:nested")._onMessage({
          type: "created",
          id: #{wrong_topic_reply.id},
          user_id: #{other_user.id}
        });
      JS

      try_until_success(reason: "stale post lookup finishes") do
        expect(page.evaluate_script("window.__stalePostLookupFinished")).to eq(true)
      end

      expect(page).to have_no_content("Wrong topic leaked reply")
    end
  end

  describe "small_action posts" do
    it "adds the activity log button and updates the modal without inserting the action into the tree" do
      nested_view.visit_nested(topic)
      expect(nested_view).to have_root_post(root_reply)
      expect(nested_view).to have_no_activity_log_button

      # The tree can render before the first topic long poll is connected.
      channel = "/topic/#{topic.id}"
      message_id = MessageBus.publish(channel, { type: "test_probe" })
      wait_for_browser_condition(<<~JS, channel, message_id)
        window.MessageBus?.callbacks.some((entry) => entry.channel === arguments[0] && entry.last_id >= arguments[1])
      JS

      small_action = topic.add_small_action(admin, "closed.enabled")

      expect(nested_view).to have_activity_log_button
      expect(page).to have_no_css("[data-post-number='#{small_action.post_number}']")

      nested_view.open_activity_log
      expect(activity_log).to have_item(small_action)

      revised = PostRevisor.new(small_action)
      revised.revise!(admin, raw: "Updated through the message bus")

      expect(activity_log).to have_item_text(small_action, "Updated through the message bus")
    end
  end
end
