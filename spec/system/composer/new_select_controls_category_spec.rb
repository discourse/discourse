# frozen_string_literal: true

describe "Composer category picker with the new select controls" do
  with_select_controls(true)

  fab!(:admin)
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:gardening) { Fabricate(:category, name: "Gardening") }
  fab!(:cooking) { Fabricate(:category, name: "Cooking") }
  fab!(:tomatoes) { Fabricate(:category, name: "Tomatoes", parent_category: gardening) }
  fab!(:topic) { Fabricate(:topic, category: cooking, user: user) }
  fab!(:post) { Fabricate(:post, topic: topic, user: user) }

  let(:composer) { PageObjects::Components::Composer.new }
  let(:topic_page) { PageObjects::Pages::Topic.new }

  def picker(selector)
    PageObjects::Components::UiKit::DSelect.at(selector)
  end

  it "creates a topic in the picked category" do
    sign_in(user)
    visit "/new-topic"
    expect(composer).to be_opened

    composer.fill_title("Growing tomatoes on a small balcony")
    composer.fill_content("Which varieties do well in containers on a sunny balcony?")
    picker("#reply-control .category-input .d-select-category").select(tomatoes.id)
    composer.submit

    expect(topic_page).to have_topic_title("Growing tomatoes on a small balcony")
    expect(Topic.where(title: "Growing tomatoes on a small balcony").pick(:category_id)).to eq(
      tomatoes.id,
    )
  end
end
