# frozen_string_literal: true

RSpec.describe "Assign | Group assigned" do
  fab!(:admin)
  fab!(:group) { Fabricate(:group, assignable_level: Group::ALIAS_LEVELS[:everyone]) }
  fab!(:topic)
  fab!(:post) { Fabricate(:post, topic: topic) }

  let(:topic_list) { PageObjects::Components::TopicList.new }
  let(:topic_list_header) { PageObjects::Components::TopicListHeader.new }
  let(:topic_bulk_modal) { PageObjects::Modals::TopicBulkActions.new }
  let(:assign_modal) { PageObjects::Modals::Assign.new }

  before do
    group.add(admin)
    SiteSetting.assign_enabled = true
    SiteSetting.assign_allowed_on_groups = group.id.to_s
    sign_in(admin)
  end

  it "shows empty state when group has no assignments" do
    visit "/g/#{group.name}/assigned/everyone"

    expect(page).to have_css(".empty-state")
    expect(page).to have_css(".empty-state__title")
  end

  it "allows to bulk select assigned topics" do
    Assigner.new(topic, Discourse.system_user).assign(admin)
    visit "/g/#{group.name}/assigned/everyone"

    topic_list_header.click_bulk_select_button
    topic_list.click_topic_checkbox(topic)

    # Click Assign Button
    topic_list_header.click_bulk_select_topics_dropdown
    expect(topic_list_header).to have_assign_topics_button
    topic_list_header.click_assign_topics_button
    expect(topic_list_header).to have_bulk_select_modal

    # Assign User
    PageObjects::Modals::Assign.new.search_for_assignee(admin)

    # Click Confirm
    topic_list_header.click_bulk_topics_confirm

    expect(topic_bulk_modal).to be_closed
    expect(Assignment.find_by(topic: topic).assigned_to).to eq(admin)
  end
end
