# frozen_string_literal: true

RSpec.describe "Category hashtag decoration" do
  fab!(:author) { Fabricate(:user, trust_level: TrustLevel[1]) }
  fab!(:viewer, :user)
  fab!(:category)

  let(:topic_page) { PageObjects::Pages::Topic.new }
  let(:composer) { PageObjects::Components::Composer.new }

  it "does not turn hostile category hashtag attributes into viewer-visible HTML" do
    sign_in(author)
    topic_page.open_new_topic
    composer.fill_title("Hostile category hashtag attributes")
    composer.fill_content(<<~HTML)
      <a class="hashtag-cooked" data-type="category" data-id="#{category.id}" data-style-type='"><img class="style-type-injected-image">'><span class="hashtag-icon-placeholder"></span>#{category.name}</a>
      <a class="hashtag-cooked" data-type="category" data-id='#{category.id}"><img class="id-injected-image">' data-style-type="square"><span class="hashtag-icon-placeholder"></span>#{category.name}</a>
    HTML
    composer.create
    expect(topic_page).to have_topic_title("Hostile category hashtag attributes")

    topic = Topic.find_by!(title: "Hostile category hashtag attributes")
    sign_in(viewer)
    topic_page.visit_topic(topic)

    expect(page).to have_css("#post_1 .hashtag-cooked", count: 2)
    expect(page).to have_no_css("#post_1 .style-type-injected-image")
    expect(page).to have_no_css("#post_1 .id-injected-image")
  end

  it "only renders a hashtag data-icon when it is a single token" do
    post = PostCreator.create!(author, title: "Hostile hashtag icon", raw: <<~HTML)
        <a class="hashtag-cooked" href="/login" data-type="tag" data-style-type="icon" data-icon="wrench pswp"><span class="hashtag-icon-placeholder"></span>hostile</a>
        <a class="hashtag-cooked" href="/about" data-type="tag" data-style-type="icon" data-icon="wrench"><span class="hashtag-icon-placeholder"></span>valid</a>
      HTML

    topic_page.visit_topic(post.topic)

    expect(page).to have_css(
      "#post_1 a.hashtag-cooked[href='/login'] svg.d-icon-tag",
      visible: :all,
    )
    expect(page).to have_css(
      "#post_1 a.hashtag-cooked[href='/about'] svg.d-icon-wrench",
      visible: :all,
    )
  end
end
