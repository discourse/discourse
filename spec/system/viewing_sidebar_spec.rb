# frozen_string_literal: true

describe "Viewing sidebar" do
  let(:sidebar) { PageObjects::Components::NavigationMenu::Sidebar.new }

  context "as logged in user" do
    fab!(:admin) { Fabricate(:admin, refresh_auto_groups: true) }
    fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
    fab!(:category_sidebar_section_link) { Fabricate(:category_sidebar_section_link, user: user) }

    before { sign_in(user) }

    describe "when overriding the navigation menu with query parameters" do
      it "toggles between sidebar and header dropdown via query parameters" do
        SiteSetting.navigation_menu = "header dropdown"
        visit("/latest?navigation_menu=sidebar")

        expect(sidebar).to be_visible
        expect(page).to have_css(".hamburger-dropdown")

        SiteSetting.navigation_menu = "sidebar"
        visit("/latest?navigation_menu=header_dropdown")

        expect(sidebar).to be_not_visible

        header_dropdown = PageObjects::Components::SidebarHeaderDropdown.new
        header_dropdown.click

        expect(header_dropdown).to be_visible
      end
    end

    describe "Community sidebar section" do
      fab!(:user) { Fabricate(:user, locale: "pl_PL") }
      fab!(:translation_override) do
        TranslationOverride.create!(
          locale: "pl_PL",
          translation_key: "js.sidebar.sections.community.links.topics.content",
          value: "Tematy",
        )
        TranslationOverride.create!(
          locale: "pl_PL",
          translation_key: "js.sidebar.sections.community.links.topics.title",
          value: "Wszystkie tematy",
        )
      end

      before { SiteSetting.allowed_user_locales = "all" }

      it "has correct translations" do
        sign_in user
        visit("/latest")
        links = page.all("#sidebar-section-content-community .sidebar-section-link-wrapper a")
        expect(links.map(&:text)[0]).to eq("Tematy")
        expect(links.map { |link| link[:title] }[0]).to eq("Wszystkie tematy")
      end
    end

    describe "when viewing community links and tags sections" do
      let(:more_trigger_selector) do
        ".sidebar-section[data-section-name='community'] .sidebar-more-section-trigger"
      end
      let(:more_links_selector) { ".sidebar-more-section-content" }

      fab!(:tag1) do
        Fabricate(:tag, name: "tag 1", description: "tag 1 description <script>").tap do |tag|
          Fabricate.times(1, :topic, tags: [tag])
        end
      end

      fab!(:tag2) do
        Fabricate(:tag, name: "tag 2").tap { |tag| Fabricate.times(2, :topic, tags: [tag]) }
      end

      fab!(:tag3) do
        Fabricate(:tag, name: "tag 3", description: "tag 3 description").tap do |tag|
          Fabricate.times(3, :topic, tags: [tag])
        end
      end

      fab!(:tag4) do
        Fabricate(:tag, name: "tag 4").tap { |tag| Fabricate.times(2, :topic, tags: [tag]) }
      end

      fab!(:tag5) do
        Fabricate(:tag, name: "tag 5").tap { |tag| Fabricate.times(2, :topic, tags: [tag]) }
      end

      fab!(:tag6) do
        Fabricate(:tag, name: "tag 6").tap { |tag| Fabricate.times(1, :topic, tags: [tag]) }
      end

      it "displays community more links and tags based on user links, setting, and visibility" do
        visit("/latest")

        expect(sidebar).to be_visible
        expect(sidebar).to have_no_panel_header

        find(more_trigger_selector).click
        expect(page).to have_selector(more_links_selector, visible: true)
        expect(page).to have_selector("#{more_trigger_selector}[aria-expanded='true']")

        find(more_trigger_selector).click
        expect(page).not_to have_selector(more_links_selector)
        expect(page).to have_selector("#{more_trigger_selector}[aria-expanded='false']")

        find(more_trigger_selector).click
        find(".d-header-wrap").click
        expect(page).not_to have_selector(more_links_selector)

        expect(sidebar).to have_tags_section
        expect(sidebar).to have_tag_section_links([tag3, tag2, tag4, tag5, tag1])
        expect(sidebar).to have_all_tags_section_link

        Fabricate(:sidebar_section_link, linkable: tag3, user: user)
        Fabricate(:sidebar_section_link, linkable: tag1, user: user)
        Fabricate(:sidebar_section_link, linkable: tag2, user: user)

        visit("/latest")

        expect(sidebar).to be_visible
        expect(sidebar).to have_tags_section
        expect(sidebar).to have_tag_section_links([tag1, tag2, tag3])
        expect(sidebar).to have_all_tags_section_link

        SiteSetting.tagging_enabled = false

        visit("/latest")

        expect(sidebar).to be_visible
        expect(sidebar).to have_no_tags_section

        SiteSetting.tagging_enabled = true

        visit("/latest")

        expect(sidebar).to be_visible
        expect(sidebar).to have_tags_section

        SidebarSectionLink.where(linkable_type: "Tag").delete_all
        Tag.delete_all

        visit("/latest")

        expect(sidebar).to be_visible
        expect(sidebar).to have_no_tags_section
      end
    end

    describe "when My messages sidebar link" do
      fab!(:private_message) do
        Fabricate(:private_message_post, user: user, recipient: admin).topic
      end
      let(:user_private_messages_page) { PageObjects::Pages::UserPrivateMessages.new }

      it "shows for users who can send private messages with unread state and translation overrides" do
        sign_in(admin)
        visit("/")
        expect(sidebar).to have_my_messages_link
        expect(sidebar).to have_my_messages_link_with_unread_icon

        admin.user_option.update!(sidebar_show_count_of_new_items: true)
        TranslationOverride.upsert!(
          "en",
          "js.sidebar.sections.community.links.my_messages.content",
          "Overrided",
        )

        visit("/")
        expect(sidebar).to have_my_messages_link("Overrided")
        expect(sidebar).to have_my_messages_link_with_unread_count

        admin.user_option.update!(sidebar_show_count_of_new_items: false)
        user_private_messages_page.visit(admin)
        expect(sidebar).to have_my_messages_link_with_unread_icon

        user_private_messages_page.click_unseen_private_message(private_message.id)
        expect(sidebar).to have_my_messages_link_without_unread_icon
        expect(sidebar).to have_my_messages_link("Overrided")
      end

      it "hides from a user who cannot send private messages" do
        SiteSetting.personal_message_enabled_groups = Group::AUTO_GROUPS[:admins]
        sign_in(user)
        visit("/")
        expect(sidebar).to have_no_my_messages_link
      end
    end
  end

  context "as anonymous user" do
    describe "My messages sidebar link" do
      it "hides from anonymous users" do
        visit("/")
        expect(sidebar).to have_no_my_messages_link
      end
    end
  end
end
