# frozen_string_literal: true

describe "Tag drop with the new select controls" do
  with_select_controls(true)

  let(:tags_page) { PageObjects::Pages::Tag.new }
  let(:topic_list) { PageObjects::Components::TopicList.new }

  fab!(:tag_2) { Fabricate(:tag, name: "cat") }

  context "when navigating to a synonym tag" do
    fab!(:target_tag) { Fabricate(:tag, name: "broccoli") }
    fab!(:synonym_tag) { Fabricate(:tag, name: "cauliflower", target_tag:) }
    fab!(:target_tagged_topic) { Fabricate(:topic, tags: [target_tag]) }

    it "redirects to the target tag, within a category too, from the new select controls tag drop" do
      tags_page.visit_tag(tag_2)

      tags_page.tags_dropdown.search(synonym_tag.name)
      tags_page.tags_dropdown.select_by_name(synonym_tag.name)

      expect(topic_list).to have_topic(target_tagged_topic)
      expect(page).to have_current_path("/tag/#{target_tag.name}/#{target_tag.id}")
      expect(tags_page.tags_dropdown).to have_name(target_tag.name)

      category = Fabricate(:category)
      target_tagged_topic.update!(category: category)

      page.visit("/tags/c/#{category.slug}/#{category.id}/#{tag_2.name}")

      tags_page.tags_dropdown.search(synonym_tag.name)
      tags_page.tags_dropdown.select_by_name(synonym_tag.name)

      expect(topic_list).to have_topic(target_tagged_topic)
      expect(page).to have_current_path(
        "/tags/c/#{category.slug}/#{category.id}/#{target_tag.name}/#{target_tag.id}",
      )
      expect(tags_page.tags_dropdown).to have_name(target_tag.name)
    end
  end
end
