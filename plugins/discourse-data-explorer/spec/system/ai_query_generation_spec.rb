# frozen_string_literal: true

RSpec.describe "Data Explorer AI query generation" do
  fab!(:admin)

  before do
    SiteSetting.data_explorer_enabled = true
    sign_in admin
  end

  context "when ai queries setting is disabled" do
    before { SiteSetting.data_explorer_ai_queries_enabled = false }

    it "shows only the manual form with no mode switch" do
      visit("/admin/plugins/discourse-data-explorer/queries/new")

      expect(page).to have_css(".query-new")
      expect(page).to have_no_css(".query-mode-switch")
      expect(page).to have_css(".query-new [data-name='name']")
      expect(page).to have_no_css(".query-new__ai-section")
    end
  end

  context "when Discourse AI is disabled" do
    before do
      SiteSetting.discourse_ai_enabled = false
      SiteSetting.data_explorer_ai_queries_enabled = true
    end

    it "shows only the manual form with no mode switch" do
      visit("/admin/plugins/discourse-data-explorer/queries/new")

      expect(page).to have_css(".query-new")
      expect(page).to have_no_css(".query-mode-switch")
      expect(page).to have_css(".query-new [data-name='name']")
      expect(page).to have_no_css(".query-new__ai-section")
    end
  end

  context "when ai queries setting is enabled" do
    before do
      SiteSetting.discourse_ai_enabled = true
      SiteSetting.data_explorer_ai_queries_enabled = true
    end

    it "defaults to the AI form and lets the admin switch to manual and back" do
      visit("/admin/plugins/discourse-data-explorer/queries/new")

      expect(page).to have_css(".query-mode-switch")
      expect(page).to have_css(
        ".query-new__ai-heading",
        text: I18n.t("js.explorer.ai.description_title"),
      )
      expect(page).to have_css(".query-new__ai-section [data-name='prompt'] textarea")
      expect(page).to have_button(I18n.t("js.explorer.ai.generate"))

      find(".query-mode-switch .d-segmented-control__label:has(input[value='manual'])").click
      expect(page).to have_css(".query-new__manual-form")
      expect(page).to have_no_css(".query-new__ai-section")

      find(".query-mode-switch .d-segmented-control__label:has(input[value='ai'])").click
      expect(page).to have_css(".query-new__ai-section")
      expect(page).to have_no_css(".query-new__manual-form")
    end
  end

  context "when on the edit page" do
    fab!(:query) { Fabricate(:query, name: "Existing query", sql: "SELECT 1", user: admin) }

    before do
      SiteSetting.discourse_ai_enabled = true
      SiteSetting.data_explorer_ai_queries_enabled = true
    end

    it "starts in AI mode, enables regeneration after typing, and resets the prompt after a mode change" do
      visit("/admin/plugins/discourse-data-explorer/queries/#{query.id}")

      expect(page).to have_css(".query-ai-prompt")
      expect(page).to have_css(".query-results-modes input[value='sql']", visible: :all)
      expect(page).to have_css(".query-ai-prompt__regenerate[disabled]")

      fill_in("query-ai-prompt-input", with: "show me popular topics")
      expect(page).to have_css(".query-ai-prompt__regenerate:not([disabled])")

      find(".query-mode-switch .d-segmented-control__label:has(input[value='manual'])").click
      expect(page).to have_css(".query-mode-switch input[value='manual']:checked", visible: :all)
      expect(page).to have_no_css(".query-ai-prompt")
      expect(page).to have_no_css(".query-results-modes input[value='sql']", visible: :all)

      find(".query-mode-switch .d-segmented-control__label:has(input[value='ai'])").click
      expect(page).to have_field("query-ai-prompt-input", with: "")
    end

    it "switches between SQL, chart, and table views via the segmented control" do
      visit("/admin/plugins/discourse-data-explorer/queries/#{query.id}")

      # Default in AI mode is SQL — editor visible, results hidden
      expect(page).to have_css(".query-editor")
      expect(page).to have_no_css(".query-results")

      page.execute_script(
        "document.querySelector(\".query-results-modes input[value='table']\").closest('label').click()",
      )
      expect(page).to have_no_css(".query-editor")
      expect(page).to have_no_css(".sql")

      page.execute_script(
        "document.querySelector(\".query-results-modes input[value='sql']\").closest('label').click()",
      )
      expect(page).to have_css(".query-editor")
    end
  end

  context "when on the edit page for a default query" do
    before do
      SiteSetting.discourse_ai_enabled = true
      SiteSetting.data_explorer_ai_queries_enabled = true
    end

    it "disables the AI option in the mode switch" do
      visit("/admin/plugins/discourse-data-explorer/queries/-1")

      expect(page).to have_css(".query-mode-switch input[value='manual']:checked", visible: :all)
      expect(page).to have_css(".query-mode-switch input[value='ai'][disabled]", visible: :all)
      expect(page).to have_no_css(".query-ai-prompt")
    end
  end

  context "when remembering the last used mode" do
    fab!(:query) { Fabricate(:query, name: "First query", sql: "SELECT 1", user: admin) }
    fab!(:other_query) { Fabricate(:query, name: "Second query", sql: "SELECT 2", user: admin) }

    before do
      SiteSetting.discourse_ai_enabled = true
      SiteSetting.data_explorer_ai_queries_enabled = true
    end

    it "opens subsequent queries and the new query page in the last used mode" do
      visit("/admin/plugins/discourse-data-explorer/queries/new")
      expect(page).to have_css(".query-new__ai-section")

      find(".query-new__top-bar .back-button").click
      within(".discourse-data-explorer-query-list") { click_link("First query") }
      find(".query-mode-switch .d-segmented-control__label:has(input[value='manual'])").click
      expect(page).to have_no_css(".query-ai-prompt")

      find(".back-button").click
      find(".d-page-subheader .btn-primary").click
      expect(page).to have_css(".query-new__manual-form")
      expect(page).to have_no_css(".query-new__ai-section")

      visit("/admin/plugins/discourse-data-explorer/queries/#{other_query.id}")
      expect(page).to have_css(".query-editor")
      expect(page).to have_no_css(".query-ai-prompt")
    end
  end
end
