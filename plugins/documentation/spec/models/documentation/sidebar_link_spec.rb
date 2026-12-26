# frozen_string_literal: true

describe Documentation::SidebarLink do
  fab!(:category, :category_with_definition)
  fab!(:index_topic) do
    Fabricate(:topic, category: category).tap { |topic| Fabricate(:post, topic:) }
  end

  fab!(:doc_index) { Fabricate(:documentation_index, category:, index_topic:) }
  fab!(:sidebar_section) do
    Fabricate(:documentation_sidebar_section, index: doc_index, position: 1, title: "Links")
  end

  it "enforces unique positioning within a section" do
    described_class.create!(sidebar_section:, position: 1, title: "Docs", href: "/docs")

    duplicate = described_class.new(sidebar_section:, position: 1)

    expect(duplicate).not_to be_valid
    expect(duplicate.errors[:position]).to include(I18n.t("errors.messages.taken"))
  end

  it "requires a href" do
    link = described_class.new(sidebar_section:, position: 1, title: "Docs")

    expect(link).not_to be_valid
    expect(link.errors[:href]).to include(I18n.t("errors.messages.blank"))
  end

  it "accepts linking directly to a topic" do
    topic = Fabricate(:topic, category:)

    link = described_class.create!(sidebar_section:, position: 1, title: topic.title, topic:)

    expect(link.reload.topic).to eq(topic)
    expect(link.href).to eq(topic.relative_url)
  end

  it "rejects deleted topics" do
    topic = Fabricate(:topic, category: category).tap { |topic| Fabricate(:post, topic:) }
    topic.trash!

    link =
      described_class.new(
        sidebar_section: sidebar_section,
        position: 1,
        topic_id: topic.id,
        href: topic.relative_url,
      )

    expect(link).not_to be_valid
    expect(link.errors).to include(:topic_id)
  end

  it "rejects href values longer than the limit" do
    link = described_class.new(sidebar_section:, position: 1, href: "https://" + "a" * 1992)

    expect(link).to be_valid

    link.href = "https://" + "a" * 1993

    expect(link).not_to be_valid
    expect(link.errors[:href]).to include(
      I18n.t("errors.messages.too_long", count: described_class::MAX_HREF_LENGTH),
    )
  end

  it "rejects title values longer than the limit" do
    link = described_class.new(sidebar_section:, position: 1, href: "/docs", title: "a" * 255)

    expect(link).to be_valid

    link.title = "a" * 256

    expect(link).not_to be_valid
    expect(link.errors[:title]).to include(
      I18n.t("errors.messages.too_long", count: described_class::MAX_TITLE_LENGTH),
    )
  end
end
