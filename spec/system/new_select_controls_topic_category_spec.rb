# frozen_string_literal: true

describe "Topic category editing with the new select controls" do
  with_select_controls(true)

  fab!(:admin)
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:gardening) { Fabricate(:category, name: "Gardening") }
  fab!(:cooking) { Fabricate(:category, name: "Cooking") }
  fab!(:tomatoes) { Fabricate(:category, name: "Tomatoes", parent_category: gardening) }
  fab!(:topic) { Fabricate(:topic, category: cooking, user: user) }
  fab!(:post) { Fabricate(:post, topic: topic, user: user) }

  let(:topic_page) { PageObjects::Pages::Topic.new }

  def picker(selector)
    PageObjects::Components::UiKit::DSelect.at(selector)
  end

  it "moves a topic to the picked category" do
    sign_in(user)
    topic_page.visit_topic(topic)
    page.find(".edit-topic", visible: false).click
    picker(".edit-category__wrapper .d-select-category").select(gardening.id)
    find("#topic-title .submit-edit").click

    expect(page).to have_no_css("#topic-title .submit-edit")
    expect(topic.reload.category_id).to eq(gardening.id)
  end
end
