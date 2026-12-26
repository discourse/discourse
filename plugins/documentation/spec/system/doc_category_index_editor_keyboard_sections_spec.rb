# frozen_string_literal: true

describe "Doc Category Index Editor | keyboard reordering" do
  fab!(:admin)
  fab!(:category, :documentation_category)

  let(:editor) { PageObjects::Components::DocIndexEditor.new }

  before do
    SiteSetting.documentation_enabled = true
    SiteSetting.documentation_index_editor = true
    sign_in(admin)
  end

  context "with links across two sections" do
    before do
      editor.visit_doc_index_tab(category)
      editor.switch_to_mode("mode_direct")
      editor.add_section(title: "Guides")
      editor.add_manual_link(title: "First", url: "/first")
      editor.add_section(title: "Reference")
      editor.add_manual_link(title: "Second", url: "/second")
    end

    it "keeps directional moves inside the current section" do
      { "First" => :down, "Second" => :up }.each do |link, direction|
        editor.link_row(link).open_menu
        expect(page).to have_css(".d-reorderable-list__move-item.--list", count: 1)
        expect(page).to have_no_css(".d-reorderable-list__move-item:not(.--list)")
        find('[role="menuitem"]:focus').send_keys([:alt, direction])
      end
      expect(editor.links_in_section("Guides")).to eq(["First"])
      expect(editor.links_in_section("Reference")).to eq(["Second"])
    end

    it "sends a link to a named section and keeps focus on it" do
      editor.move_link_to_section("First", "Reference")

      expect(editor).to have_links_in_section("Guides", count: 0)
      expect(editor.links_in_section("Reference")).to eq(%w[Second First])
      expect(editor).to have_focused_move_button("First")
    end

    it "reorders the sections themselves" do
      expect(editor).to have_section_order(%w[Guides Reference])

      editor.move_section("Guides", :down)

      expect(editor).to have_section_order(%w[Reference Guides])
    end

    it "keeps a moved link with its section" do
      editor.move_section("Reference", :up)

      expect(editor).to have_section_order(%w[Reference Guides])
      expect(editor.links_in_section("Reference")).to eq(%w[Second])
      expect(editor.links_in_section("Guides")).to eq(%w[First])
    end
  end
end
