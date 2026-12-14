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

  it "renders desktop minimap rail with indented bars, hover tooltip, jump, and collapse reactivity" do
    nested_view.visit_nested(topic)

    expect(page).to have_css(".nested-minimap-rail")
    expect(page).to have_css(".nested-minimap__bar", count: 4)
    expect(page).to have_css(
      ".nested-minimap__bar.--pinned[data-minimap-post='#{root1.post_number}']",
    )
    expect(page).to have_css(".nested-minimap__bar.--op[data-minimap-post='#{child1.post_number}']")

    # At the top with a short OP, all 4 replies are in view and the lens must
    # span from the first visible bar through the last visible bar.
    expect(
      try_until_success do
        lens_covers_all = page.evaluate_script(<<~JS)
          (() => {
            const lens = document.querySelector(".nested-minimap__lens").getBoundingClientRect();
            const first = document.querySelector('.nested-minimap__bar[data-minimap-post="#{root1.post_number}"]').getBoundingClientRect();
            const last = document.querySelector('.nested-minimap__bar[data-minimap-post="#{root2.post_number}"]').getBoundingClientRect();
            return lens.top <= first.top + 1 && lens.bottom >= last.bottom - 1;
          })()
        JS
        expect(lens_covers_all).to eq(true)
      end,
    ).to be_truthy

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
    find(".nested-minimap__step-btn[title='Next thread']").click
    expect(page).to have_css(".nested-post[data-highlighted]")

    # Collapsing root1 removes its descendants from the minimap silhouette.
    nested_view.click_depth_line(root1)
    expect(page).to have_css(".nested-minimap__bar", count: 2)
    expect(page).to have_css(
      ".nested-minimap__bar.--collapsed[data-minimap-post='#{root1.post_number}']",
    )
  end

  it "shows a mobile trigger pill and opens the minimap drawer on mobile", mobile: true do
    nested_view.visit_nested(topic)

    expect(page).to have_no_css(".nested-minimap-rail")
    expect(page).to have_css(".nested-view__minimap-trigger")

    find(".nested-view__minimap-trigger").click
    expect(page).to have_css(".nested-minimap-drawer")
    expect(page).to have_css(".nested-minimap-drawer .nested-minimap__bar", count: 4)

    find(".nested-minimap-drawer__close").click
    expect(page).to have_no_css(".nested-minimap-drawer")
  end
end
