# frozen_string_literal: true

describe "Using #hashtag autocompletion to search for and lookup categories and tags" do
  fab!(:current_user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:category) do
    Fabricate(:category, name: "Cool Category", slug: "cool-cat", topic_count: 3234)
  end
  fab!(:category2) do
    Fabricate(:category, name: "Other Category", slug: "other-cat", topic_count: 23)
  end
  fab!(:tag) { Fabricate(:tag, name: "cooltag", staff_topic_count: 324, public_topic_count: 324) }
  fab!(:tag2) { Fabricate(:tag, name: "othertag", staff_topic_count: 66, public_topic_count: 66) }
  fab!(:topic) { Fabricate(:topic, category: category, tags: [tag]) }
  fab!(:post) { Fabricate(:post, topic: topic) }
  let(:uncategorized_category) { Category.find(SiteSetting.uncategorized_category_id) }
  let(:topic_page) { PageObjects::Pages::Topic.new }

  before { sign_in(current_user) }

  def initiate_autocomplete(initiation_text: "something #co", expected_count: 2)
    topic_page.clear_composer
    topic_page.type_in_composer(initiation_text)
    expect(page).to have_css(
      ".hashtag-autocomplete .hashtag-autocomplete__option .hashtag-autocomplete__link",
      count: expected_count,
    )
  end

  it "autocompletes categories and tags, previews clientside, ignores URL anchors, and cooks serverside on save" do
    topic_page.visit_topic_and_open_composer(topic)
    expect(topic_page).to have_expanded_composer

    topic_page.type_in_composer("#")
    expect(page).to have_css(
      ".hashtag-autocomplete .hashtag-autocomplete__option .hashtag-autocomplete__link",
      count: 5,
    )
    hashtag_results = page.all(".hashtag-autocomplete__link")
    expect(hashtag_results.map(&:text).map { |r| r.gsub("\n", " ") }).to eq(
      [
        "Cool Category",
        "Other Category",
        uncategorized_category.name,
        "cooltag (x325)",
        "othertag (x66)",
      ],
    )

    initiate_autocomplete
    hashtag_results = page.all(".hashtag-autocomplete__link", count: 2)
    expect(hashtag_results.map(&:text).map { |result| result.gsub("\n", " ") }).to eq(
      ["Cool Category", "cooltag (x325)"],
    )

    hashtag_results[0].click
    expect(page).to have_css(".hashtag-cooked")
    cooked_hashtag = page.find(".hashtag-cooked")

    expect(cooked_hashtag["outerHTML"]).to have_tag(
      "a",
      with: {
        class: "hashtag-cooked",
        href: category.url,
        "data-type": "category",
        "data-slug": category.slug,
        "data-id": category.id,
      },
    ) do
      with_tag(
        "span",
        with: {
          class: "hashtag-category-square hashtag-color--category-#{category.id}",
        },
      )
    end

    initiate_autocomplete
    hashtag_results = page.all(".hashtag-autocomplete__link", count: 2)
    hashtag_results[1].click
    expect(page).to have_css(".hashtag-cooked[data-type='tag']")
    cooked_hashtag = page.find(".hashtag-cooked")

    expect(cooked_hashtag["outerHTML"]).to have_tag(
      "a",
      with: {
        class: "hashtag-cooked",
        href: tag.url,
        "data-type": "tag",
        "data-slug": tag.name,
        "data-id": tag.id,
      },
    ) do
      with_tag(
        "svg",
        with: {
          class: "fa d-icon d-icon-tag svg-icon hashtag-color--tag-#{tag.id} svg-string",
        },
      ) { with_tag("use", with: { href: "#tag" }) }
    end

    # normal autocomplete works
    topic_page.clear_composer
    topic_page.type_in_composer("#co")
    expect(page).to have_css(".hashtag-autocomplete")

    # autocomplete does not trigger within a URL
    topic_page.clear_composer
    topic_page.type_in_composer("discourse.org/#co")
    expect(page).to have_no_css(".hashtag-autocomplete", wait: 2)

    topic_page.clear_composer
    topic_page.send_reply("this is a #cool-cat category and a #cooltag tag")

    expect(topic_page).to have_post_number(2)

    cooked_hashtags = page.all(".hashtag-cooked", count: 2)

    expect(cooked_hashtags[0]["outerHTML"]).to have_tag(
      "a",
      with: {
        class: "hashtag-cooked",
        href: category.url,
        "data-type": "category",
        "data-slug": category.slug,
        "data-id": category.id,
        "aria-label": category.name,
      },
    ) do
      with_tag(
        "span",
        with: {
          class: "hashtag-category-square hashtag-color--category-#{category.id}",
        },
      )
    end

    expect(cooked_hashtags[1]["outerHTML"]).to have_tag(
      "a",
      with: {
        class: "hashtag-cooked",
        href: tag.url,
        "data-type": "tag",
        "data-slug": tag.name,
        "data-id": tag.id,
        "aria-label": tag.name,
      },
    ) do
      with_tag(
        "svg",
        with: {
          class: "fa d-icon d-icon-tag svg-icon hashtag-color--tag-#{tag.id} svg-string",
        },
      ) { with_tag("use", with: { href: "#tag" }) }
    end
  end

  it "decorates small actions, user activity stream hashtags, and private category fallbacks" do
    admin = Fabricate(:admin)
    manager_group = Fabricate(:group, name: "Managers")
    private_category =
      Fabricate(:private_category, name: "Management", slug: "management", group: manager_group)
    Fabricate(:group_user, user: admin, group: manager_group)

    small_action_post =
      Fabricate(:small_action, raw: "this is a #cool-cat category and a #cooltag tag", topic: topic)
    activity_post =
      Fabricate(
        :post,
        raw: "this is a #cool-cat category and a #cooltag tag",
        topic: topic,
        user: current_user,
      )
    private_raw = "this is a secret #management category"
    post_with_private_category =
      Fabricate(
        :post,
        topic: topic,
        raw: private_raw,
        cooked: PrettyText.cook(private_raw, user_id: admin.id),
        user: admin,
      )

    UserActionManager.enable
    UserActionManager.post_created(activity_post)

    topic_page.visit_topic(topic)
    expect(topic_page).to have_post_number(small_action_post.post_number)
    expect(find(".small-action-custom-message")["innerHTML"]).to have_tag(
      "a",
      with: {
        class: "hashtag-cooked",
        href: tag.url,
        "data-type": "tag",
        "data-slug": tag.name,
        "data-id": tag.id,
        "aria-label": tag.name,
      },
    ) do
      with_tag(
        "svg",
        with: {
          class: "fa d-icon d-icon-tag svg-icon hashtag-color--tag-#{tag.id} svg-string",
        },
      ) { with_tag("use", with: { href: "#tag" }) }
    end
    expect(find(".small-action-custom-message")["innerHTML"]).to have_tag(
      "a",
      with: {
        class: "hashtag-cooked",
        href: category.url,
        "data-type": "category",
        "data-slug": category.slug,
        "data-id": category.id,
        "aria-label": category.name,
      },
    ) do
      with_tag(
        "span",
        with: {
          class: "hashtag-category-square hashtag-color--category-#{category.id}",
        },
      )
    end

    expect(topic_page).to have_post_number(post_with_private_category.post_number)
    expect(find("#post_#{post_with_private_category.post_number}")).to have_css(
      ".hashtag-cooked .hashtag-category-square",
    )
    generated_css = find("#hashtag-css-generator", visible: false).text(:all)
    expect(generated_css).to include(".hashtag-category-square")
    expect(generated_css).not_to include(".hashtag-color--category--#{private_category.id}")

    visit("/u/#{current_user.username}/activity")
    expect(
      find(".user-stream-item [data-post-id=\"#{activity_post.id}\"]")["innerHTML"],
    ).to have_tag(
      "a",
      with: {
        class: "hashtag-cooked",
        href: category.url,
        "data-type": "category",
        "data-slug": category.slug,
        "data-id": category.id,
        "aria-label": category.name,
      },
    ) do
      with_tag(
        "span",
        with: {
          class: "hashtag-category-square hashtag-color--category-#{category.id}",
        },
      )
    end
    expect(
      find(".user-stream-item [data-post-id=\"#{activity_post.id}\"]")["innerHTML"],
    ).to have_tag(
      "a",
      with: {
        class: "hashtag-cooked",
        href: tag.url,
        "data-type": "tag",
        "data-slug": tag.name,
        "data-id": tag.id,
        "aria-label": tag.name,
      },
    ) do
      with_tag(
        "svg",
        with: {
          class: "fa d-icon d-icon-tag svg-icon hashtag-color--tag-#{tag.id} svg-string",
        },
      ) { with_tag("use", with: { href: "#tag" }) }
    end
  end
end
