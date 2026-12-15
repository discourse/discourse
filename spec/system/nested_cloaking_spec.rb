# frozen_string_literal: true

RSpec.describe "Nested view cloaking" do
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:topic) { Fabricate(:topic, user: user) }
  fab!(:op) { Fabricate(:post, topic: topic, user: user, post_number: 1) }

  let(:nested_view) { PageObjects::Pages::NestedView.new }

  fab!(:nested_topic) { Fabricate(:nested_topic, topic: topic) }

  before do
    SiteSetting.nested_replies_enabled = true
    sign_in(user)
  end

  context "with many root posts" do
    before_all do
      20.times do |i|
        root =
          Fabricate(
            :post,
            topic: topic,
            user: Fabricate(:user),
            raw: "Root post number #{i + 1} with enough content to take up space",
          )
        Fabricate(
          :post,
          topic: topic,
          user: Fabricate(:user),
          raw: "Child reply to root #{i + 1}",
          reply_to_post_number: root.post_number,
        )
      end
    end

    it "cloaks distant root subtrees without rendering their post content or children" do
      nested_view.visit_nested(topic)
      expect(nested_view).to have_nested_view

      expect(nested_view).to have_cloaked_root
      expect(page).to have_no_css(
        ".nested-view__roots > .nested-post--cloaked .nested-post__article",
      )
      expect(page).to have_no_css(
        ".nested-view__roots > .nested-post--cloaked .nested-post-children",
      )

      expect(page).to have_no_css(
        ".nested-view__roots > .nested-post:first-child.nested-post--cloaked",
      )
    end

    it "uncloaks roots when scrolling to them" do
      nested_view.visit_nested(topic)
      expect(nested_view).to have_nested_view

      send_keys(SystemHelpers::PAGE_BOTTOM_KEY)

      expect(page).to have_css(
        ".nested-view__roots > .nested-post:first-child.nested-post--cloaked",
        wait: 5,
      )

      send_keys(SystemHelpers::PAGE_TOP_KEY)

      expect(page).to have_no_css(
        ".nested-view__roots > .nested-post:first-child.nested-post--cloaked",
      )
    end

    it "cloaks distant lower-post-number roots when sorted by top" do
      last_root =
        topic
          .posts
          .where("reply_to_post_number IS NULL OR reply_to_post_number = 1")
          .where(post_number: 2..)
          .order(:post_number)
          .last
      last_root.update_columns(like_count: 500)

      nested_view.visit_nested(topic, query: "sort=top")
      expect(nested_view).to have_nested_view

      # The promoted highest-post-number root is first and visible, while distant
      # lower-post-number roots remain cloaked despite falling between OP (#1) and it.
      expect(page).to have_no_css(
        ".nested-view__roots > .nested-post:first-child.nested-post--cloaked",
      )
      expect(page).to have_css(
        ".nested-view__roots > .nested-post:last-child.nested-post--cloaked",
        wait: 5,
      )
    end
  end

  context "with a tall single root containing many descendants" do
    before_all do
      root =
        Fabricate(
          :post,
          topic: topic,
          user: Fabricate(:user),
          raw: "Tall root post with many nested replies",
        )
      # Depth 1 branch with enough height to push later siblings well past the 100% cloaking margin.
      first_child =
        Fabricate(
          :post,
          topic: topic,
          user: Fabricate(:user),
          raw: "First tall child\n\n#{("Long branch paragraph.\n\n" * 60).strip}",
          reply_to_post_number: root.post_number,
        )
      Fabricate(
        :post,
        topic: topic,
        user: Fabricate(:user),
        raw: "Deep grandchild under first child",
        reply_to_post_number: first_child.post_number,
      )
      Fabricate(
        :post,
        topic: topic,
        user: Fabricate(:user),
        raw: "Second child far below the viewport",
        reply_to_post_number: root.post_number,
      )
    end

    it "cloaks off-screen descendant subtrees inside an uncloaked root and uncloaks them on scroll" do
      resize_window(height: 500) do
        nested_view.visit_nested(topic)
        expect(nested_view).to have_nested_view

        expect(page).to have_no_css(
          ".nested-view__roots > .nested-post:first-child.nested-post--cloaked",
        )
        expect(page).to have_css(
          ".nested-view__roots > .nested-post:first-child .nested-post-children .nested-post--cloaked",
          wait: 5,
        )

        send_keys(SystemHelpers::PAGE_BOTTOM_KEY)

        expect(page).to have_css(
          ".nested-post__article",
          text: "Second child far below the viewport",
          wait: 5,
        )
      end
    end
  end
end
