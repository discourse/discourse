# frozen_string_literal: true

RSpec.describe "Nested view structural tree minimap" do
  fab!(:admin)
  fab!(:user1, :user)
  fab!(:user2, :user)
  fab!(:topic) { Fabricate(:topic, user: admin) }
  fab!(:op) do
    Fabricate(:post, topic: topic, user: admin, post_number: 1, raw: "Original post body.")
  end
  fab!(:root1) do
    Fabricate(
      :post,
      topic: topic,
      user: user1,
      raw: "First root thread discussing minimap navigation and branch skew.",
    )
  end
  fab!(:child1) do
    Fabricate(
      :post,
      topic: topic,
      user: admin,
      reply_to_post_number: root1.post_number,
      raw: "OP reply nested under the first root thread.",
    )
  end
  fab!(:grandchild1) do
    Fabricate(
      :post,
      topic: topic,
      user: user2,
      reply_to_post_number: child1.post_number,
      raw: "Deep grandchild comment at depth two.",
    )
  end
  fab!(:root2) do
    Fabricate(
      :post,
      topic: topic,
      user: user2,
      raw: "Second top-level thread with a fresh perspective.",
    )
  end

  let(:nested_view) { PageObjects::Pages::NestedView.new }

  before do
    SiteSetting.nested_replies_enabled = true
    Fabricate(:nested_topic, topic: topic).update!(pinned_post_ids: [root1.id])
    sign_in(admin)
  end

  context "when the minimap is disabled" do
    before do
      SiteSetting.nested_replies_minimap_enabled = false
      topic.add_small_action(admin, "closed.enabled")
    end

    it "keeps topic controls available without the desktop rail" do
      SiteSetting.content_localization_enabled = true
      topic.update!(locale: SiteSetting.default_locale == "ja" ? "en" : "ja")
      Fabricate(:topic_localization, topic:, locale: SiteSetting.default_locale)

      nested_view.visit_nested(topic)

      expect(nested_view).to have_controls_bar
      expect(page).to have_no_css(".nested-minimap-rail")
      expect(nested_view).to have_floating_reply_button
      expect(nested_view).to have_admin_menu_button
      expect(page).to have_css(".nested-view__controls .topic-content-language-preferences")
      expect(page).to have_no_css("#topic-footer-button-activity-log")

      nested_view.click_sort("new")
      expect(nested_view).to have_sort_active("new")
      find(".nested-view__controls .nested-view__activity-link").click
      expect(PageObjects::Components::NestedActivityLog.new).to be_open
    end

    it "keeps sorting, activity and tracking accessible without the mobile drawer", mobile: true do
      nested_view.visit_nested(topic)

      expect(page).to have_css(".nested-view__controls .nested-sort-selector__trigger")
      expect(page).to have_css(".nested-view__controls .nested-view__activity-link")
      expect(page).to have_no_css(".nested-view__minimap-trigger")
      expect(nested_view).to have_notification_button
    end
  end

  it "renders desktop minimap rail with indented bars, hover tooltip, jump, and collapse reactivity" do
    nested_view.visit_nested(topic)

    expect(page).to have_css(".nested-minimap-rail")
    expect(page).to have_css(".nested-minimap__bar", count: 4)
    expect(page).to have_css(
      ".nested-minimap__bar.--pinned[data-minimap-post='#{root1.post_number}']",
    )
    expect(page).to have_css(".nested-minimap__bar.--op[data-minimap-post='#{child1.post_number}']")

    # At the top with a short OP, all 4 replies are in view and every visible
    # hairline tick should illuminate with `--in-viewport`.
    expect(page).to have_css(".nested-minimap__bar.--in-viewport", count: 4)

    # Hovering over a bar shows the preview tooltip with author and excerpt.
    page.execute_script(<<~JS)
      const viewport = document.querySelector(".nested-minimap__viewport");
      const bar = document.querySelector('.nested-minimap__bar[data-minimap-post="#{root2.post_number}"]');
      const rect = bar.getBoundingClientRect();
      viewport.dispatchEvent(new PointerEvent("pointermove", {
        bubbles: true,
        clientX: rect.left + 10,
        clientY: rect.top + rect.height / 2,
      }));
    JS

    expect(page).to have_css(".nested-minimap-tooltip")
    expect(find(".nested-minimap-tooltip__author")).to have_text("@#{user2.username}")
    expect(find(".nested-minimap-tooltip__excerpt")).to have_text("Second top-level thread")

    # Stepping to next root jumps directly and highlights the target post.
    click_button(
      class: "nested-minimap__step-btn",
      title: I18n.t("js.nested_replies.minimap.next_thread"),
    )
    expect(page).to have_css(".nested-post[data-highlighted]")

    # Collapsing root1 removes its descendants from the minimap silhouette.
    nested_view.click_depth_line(root1)
    expect(page).to have_css(".nested-minimap__bar", count: 2)
    expect(page).to have_css(
      ".nested-minimap__bar.--collapsed[data-minimap-post='#{root1.post_number}']",
    )
  end

  it "hosts sort, admin menu, reply, and tracking on the desktop rail without duplicating bottom controls" do
    composer = PageObjects::Components::Composer.new
    nested_view.visit_nested(topic)

    expect(page).to have_css(".nested-minimap-rail__controls .toggle-admin-menu")
    expect(page).to have_css(".nested-minimap-rail__sort .nested-sort-selector.--compact")
    sort_title = I18n.t("js.nested_replies.sort.title", sort: I18n.t("js.nested_replies.sort.top"))
    within(".nested-minimap-rail__sort") do
      expect(page).to have_button(class: "nested-sort-selector__trigger", title: sort_title)
    end
    expect(page).to have_css(".nested-sort-selector__trigger", count: 1)
    expect(page).to have_no_css(".nested-view__controls")
    expect(page).to have_no_css(".nested-view__floating-actions")

    expect(nested_view).to have_admin_menu_button
    expect(nested_view).to have_notification_button
    expect(nested_view).to have_floating_reply_button

    nested_view.click_sort("new")
    expect(nested_view).to have_sort_active("new")

    nested_view.change_notification_level(3)
    expect(page).to have_css(
      ".nested-minimap-rail .notifications-tracking-trigger-btn[data-level-id='3']",
    )

    nested_view.click_floating_reply_button
    expect(composer).to be_opened
    expect(nested_view).to have_no_floating_reply_button

    composer.close
    expect(composer).to be_closed
    expect(nested_view).to have_floating_reply_button
  end

  it "shows a mobile trigger pill and opens the minimap drawer on mobile", mobile: true do
    nested_view.visit_nested(topic)

    expect(page).to have_no_css(".nested-minimap-rail")
    expect(page).to have_css(".nested-view__floating-actions")
    expect(page).to have_css(".nested-view__minimap-trigger")

    find(".nested-view__minimap-trigger").click
    expect(page).to have_css(".nested-minimap-drawer")
    expect(page).to have_css(".nested-minimap-drawer .nested-minimap__bar", count: 4)

    find(".nested-minimap-drawer__close").click
    expect(page).to have_no_css(".nested-minimap-drawer")
  end

  it "hosts sort and tracking in the minimap drawer instead of a pinned bar on mobile",
     mobile: true do
    nested_view.visit_nested(topic)

    expect(nested_view).to have_no_controls_bar
    expect(page).to have_no_css(".nested-view__floating-actions .topic-notifications-button")

    find(".nested-view__minimap-trigger").click
    find(".nested-minimap-drawer__controls .nested-sort-selector__trigger").click
    find(".dropdown-menu .btn", text: I18n.t("js.nested_replies.sort.new")).click
    expect(nested_view).to have_sort_active("new")
    expect(page).to have_current_path(/sort=new/)

    find(".nested-minimap-drawer__controls .notifications-tracking-trigger-btn").click
    find(".notifications-tracking-btn[data-level-id='3']").click
    expect(page).to have_css(
      ".nested-minimap-drawer__controls .notifications-tracking-trigger-btn[data-level-id='3']",
    )
  end

  it "opens the drawer's sort and tracking menus above it in a narrow desktop window" do
    resize_window(width: 800) do
      nested_view.visit_nested(topic)

      expect(page).to have_no_css(".nested-minimap-rail")
      find(".nested-view__minimap-trigger").click

      find(".nested-minimap-drawer__controls .nested-sort-selector__trigger").click
      find(".dropdown-menu .btn", text: I18n.t("js.nested_replies.sort.new")).click
      expect(nested_view).to have_sort_active("new")

      find(".nested-minimap-drawer__controls .notifications-tracking-trigger-btn").click
      find(".notifications-tracking-btn[data-level-id='3']").click
      expect(page).to have_css(
        ".nested-minimap-drawer__controls .notifications-tracking-trigger-btn[data-level-id='3']",
      )
    end
  end

  it "keeps keyboard focus inside the minimap drawer while it is open", mobile: true do
    nested_view.visit_nested(topic)

    trigger = find(".nested-view__minimap-trigger")
    trigger.send_keys(:enter)
    expect(page).to have_css(".nested-minimap-drawer__close:focus")

    find(".nested-minimap-drawer__close").send_keys(%i[shift tab])
    expect(page).to have_css(".nested-minimap-drawer .nested-minimap__viewport:focus")

    find(".nested-minimap-drawer .nested-minimap__viewport").send_keys(:tab)
    expect(page).to have_css(".nested-minimap-drawer__close:focus")

    find(".nested-minimap-drawer__close").send_keys(:escape)
    expect(page).to have_no_css(".nested-minimap-drawer")
    expect(page).to have_css(".nested-view__minimap-trigger:focus")
  end
end
