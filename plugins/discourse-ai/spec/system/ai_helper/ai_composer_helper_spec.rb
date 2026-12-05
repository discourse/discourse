# frozen_string_literal: true

RSpec.describe "AI Composer helper" do
  with_select_controls(false)

  fab!(:user) { Fabricate(:admin, refresh_auto_groups: true) }
  fab!(:fake_model)
  fab!(:non_member_group, :group)
  fab!(:embedding_definition)

  fab!(:custom_prompts_agent) do
    Fabricate(:ai_agent, allowed_group_ids: [Group::AUTO_GROUPS[:admins]])
  end

  before do
    enable_current_plugin
    SiteSetting.ai_default_llm_model = fake_model.id
    SiteSetting.ai_helper_custom_prompt_agent = custom_prompts_agent.id
    SiteSetting.ai_helper_enabled = true
    DiscourseAi::AiHelper::Assistant.clear_prompt_cache!
    Jobs.run_immediately!
    sign_in(user)
  end

  after { DiscourseAi::AiHelper::Assistant.clear_prompt_cache! }

  let(:input) { "The rain in spain stays mainly in the Plane." }
  let(:composer) { PageObjects::Components::Composer.new }
  let(:ai_helper_menu) { PageObjects::Components::AiComposerHelperMenu.new }
  let(:diff_modal) { PageObjects::Modals::DiffModal.new }
  let(:ai_suggestion_dropdown) { PageObjects::Components::AiSuggestionDropdown.new }
  let(:toasts) { PageObjects::Components::Toasts.new }
  let(:topic_page) { PageObjects::Pages::Topic.new }

  fab!(:category)
  fab!(:category_2, :category)
  fab!(:video, :tag)
  fab!(:music, :tag)
  fab!(:cloud, :tag)
  fab!(:feedback, :tag)
  fab!(:review, :tag)
  fab!(:topic) { Fabricate(:topic, category: category, tags: [video, music]) }
  fab!(:post) do
    Fabricate(
      :post,
      topic: topic,
      raw:
        "I like to eat pie. It is a very good dessert. Some people are wasteful by throwing pie at others but I do not do that. I always eat the pie.",
    )
  end

  def trigger_composer_helper(content)
    visit("/latest")
    page.find("#create-topic").click
    composer.fill_content(content)
    composer.click_toolbar_button("ai-helper-trigger")
  end

  context "when triggering composer AI helper" do
    it "shows a toast error when clicking the AI button without content" do
      trigger_composer_helper("")
      expect(ai_helper_menu).to have_no_context_menu
      expect(toasts).to have_error(I18n.t("js.discourse_ai.ai_helper.no_content_error"))
    end

    context "when using custom prompt" do
      let(:custom_prompt_input) { "Translate to French" }
      let(:custom_prompt_response) { "La pluie en Espagne reste principalement dans l'avion." }

      it "offers prompt options and lets the author submit a custom prompt" do
        trigger_composer_helper(input)
        expect(ai_helper_menu).to have_context_menu
        expect(ai_helper_menu).to be_showing_options
        expect(ai_helper_menu).to have_custom_prompt
        expect(ai_helper_menu).to have_custom_prompt_button_disabled
        ai_helper_menu.fill_custom_prompt(custom_prompt_input)
        expect(ai_helper_menu).to have_custom_prompt_button_enabled

        DiscourseAi::Completions::Llm.with_prepared_responses([custom_prompt_response]) do
          ai_helper_menu.click_custom_prompt_button
          diff_modal.confirm_changes
          expect(composer).to have_value(custom_prompt_response)
        end
      end
    end

    context "when not a member of custom prompt group" do
      let(:mode) { DiscourseAi::AiHelper::Assistant::CUSTOM_PROMPT }

      before { custom_prompts_agent.update!(allowed_group_ids: [non_member_group.id]) }

      it "does not show custom prompt option" do
        trigger_composer_helper(input)
        expect(ai_helper_menu).to have_context_menu
        expect(ai_helper_menu).to have_no_custom_prompt
      end
    end

    context "when using translation mode" do
      let(:mode) { DiscourseAi::AiHelper::Assistant::TRANSLATE }

      let(:spanish_input) { "La lluvia en España se queda principalmente en el avión." }

      it "previews the translation, applies it on confirmation, and supports keyboard undo" do
        trigger_composer_helper(spanish_input)

        DiscourseAi::Completions::Llm.with_prepared_responses([input]) do
          ai_helper_menu.select_helper_model(mode)

          expect(diff_modal).to be_visible
          expect(diff_modal.old_value).to eq(spanish_input.gsub(/[[:space:]]+/, " ").strip)
          expect(diff_modal.new_value).to eq(
            input.gsub(/[[:space:]]+/, " ").gsub(/[‘’]/, "'").gsub(/[“”]/, '"').strip,
          )
          diff_modal.confirm_changes
          expect(ai_helper_menu).to have_no_context_menu
          expect(composer).to have_value(input)

          ai_helper_menu.press_undo_keys
          expect(composer).to have_value(spanish_input)
        end
      end

      it "does not apply the changes when discard button is pressed in the modal" do
        trigger_composer_helper(spanish_input)
        DiscourseAi::Completions::Llm.with_prepared_responses([input]) do
          ai_helper_menu.select_helper_model(mode)
          expect(diff_modal).to be_visible
          diff_modal.discard_changes
          expect(ai_helper_menu).to have_no_context_menu
          expect(composer).to have_value(spanish_input)
        end
      end
    end

    context "when using the proofreading mode" do
      let(:mode) { DiscourseAi::AiHelper::Assistant::PROOFREAD }

      let(:proofread_text) { "The rain in Spain, stays mainly in the Plane." }

      it "replaces the composed message with AI generated content" do
        trigger_composer_helper(input)

        DiscourseAi::Completions::Llm.with_prepared_responses([proofread_text]) do
          ai_helper_menu.select_helper_model(mode)
          diff_modal.confirm_changes
          expect(composer).to have_value(proofread_text)
        end
      end

      it "replaces selected formatted content from rich editor as markdown" do
        visit("/latest")
        page.find("#create-topic").click

        composer.toggle_rich_editor
        expect(composer).to have_rich_editor_active

        composer.focus
        composer.type_content("This is **bld text** and *itlic text* with `cde`.")

        composer.select_all

        composer.click_toolbar_button("ai-helper-trigger")
        expect(ai_helper_menu).to have_context_menu

        proofread_text = "This is **bold text** and *italic text* with `code`."

        DiscourseAi::Completions::Llm.with_prepared_responses([proofread_text]) do
          ai_helper_menu.select_helper_model(mode)
          diff_modal.confirm_changes

          composer.toggle_rich_editor
          expect(composer).to have_no_rich_editor_active

          expect(composer).to have_value(proofread_text)
        end
      end

      it "applies confirmed changes directly in the rich text editor" do
        visit("/latest")
        page.find("#create-topic").click

        composer.toggle_rich_editor
        expect(composer).to have_rich_editor_active

        composer.focus
        composer.type_content(input)

        composer.click_toolbar_button("ai-helper-trigger")
        expect(ai_helper_menu).to have_context_menu

        DiscourseAi::Completions::Llm.with_prepared_responses([proofread_text]) do
          ai_helper_menu.select_helper_model(mode)
          expect(diff_modal).to have_diff("spain", "Spain,")
          diff_modal.confirm_changes
          expect(composer.rich_editor).to have_css("p", text: proofread_text)
          expect(composer.rich_editor).to have_no_text(input)
        end
      end
    end
  end

  context "when suggesting titles from the AI helper menu" do
    let(:mode) { DiscourseAi::AiHelper::Assistant::GENERATE_TITLES }

    let(:titles) do
      {
        output: [
          "Rainy Spain",
          "Plane-Bound Delights",
          "Mysterious Spain",
          "Plane-Rain Chronicles",
          "Unveiling Spain",
        ],
      }
    end

    it "offers titles only for enough text and lets the author dismiss or apply suggestions" do
      trigger_composer_helper("abc")
      expect(ai_helper_menu).to have_context_menu
      expect(ai_helper_menu).to have_no_option(mode)

      ai_helper_menu.press_escape_key
      composer.fill_content(input)
      composer.click_toolbar_button("ai-helper-trigger")
      expect(ai_helper_menu).to have_option(mode)

      DiscourseAi::Completions::Llm.with_prepared_responses([titles, titles]) do
        ai_helper_menu.select_helper_model(mode)
        expect(ai_suggestion_dropdown).to have_dropdown
        find(".d-editor-preview").click
        expect(ai_suggestion_dropdown).to have_no_dropdown

        composer.click_toolbar_button("ai-helper-trigger")
        ai_helper_menu.select_helper_model(mode)
        expect(ai_suggestion_dropdown).to have_dropdown
        ai_suggestion_dropdown.select_suggestion_by_value(1)

        expect(page).to have_field("reply-title", with: "Plane-Bound Delights")
      end
    end
  end

  context "when suggesting categories and tags inline when editing a topic" do
    let(:edit_category_chooser) do
      PageObjects::Components::SelectKit.new(".edit-category__wrapper .category-chooser")
    end

    let(:edit_tag_chooser) do
      PageObjects::Components::SelectKit.new(".edit-tags__wrapper .mini-tag-chooser")
    end

    before do
      SiteSetting.ai_embeddings_selected_model = embedding_definition.id
      SiteSetting.ai_embeddings_enabled = true
      stub_request(:post, embedding_definition.url).to_return(
        status: 200,
        body: JSON.dump([[0.0038493] * embedding_definition.dimensions]),
      )
    end

    it "applies the best suggestion and closes the dropdown" do
      response = [
        {
          id: category_2.id,
          name: category_2.name,
          slug: category_2.slug,
          color: category_2.color,
          topicCount: 1,
          score: 1.0,
        },
      ]
      DiscourseAi::AiHelper::SemanticCategorizer.any_instance.stubs(:categories).returns(response)

      topic_page.visit_topic(topic)
      page.find(".edit-topic", visible: false).click

      edit_category_chooser.expand
      edit_category_chooser.select_row_by_value("ai-category-suggest")

      expect(edit_category_chooser).to have_selected_name(category_2.name)
      expect(page).to have_no_css(".edit-category__wrapper .category-chooser.is-expanded")
    end

    it "offers only new tags and stops offering a tag once added" do
      response =
        [cloud, feedback, review, video, music].map do |tag|
          { id: tag.id, name: tag.name, count: 1 }
        end
      DiscourseAi::AiHelper::SemanticCategorizer.any_instance.stubs(:tags).returns(response)

      topic_page.visit_topic(topic)
      page.find(".edit-topic", visible: false).click

      edit_tag_chooser.expand
      edit_tag_chooser.select_row_by_value("ai-tag-suggest")
      expect(edit_tag_chooser).to have_option_name(cloud.name)
      expect(edit_tag_chooser).to have_no_option_name(video.name)
      expect(edit_tag_chooser).to have_no_option_name(music.name)

      edit_tag_chooser.select_row_by_name(cloud.name)

      expect(edit_tag_chooser).to have_selected_choice_name(cloud.name)
      expect(edit_tag_chooser).to have_no_option_name(cloud.name)
      expect(edit_tag_chooser).to have_option_name(feedback.name)
    end

    it "offers neither category nor tag suggestions when embeddings are disabled" do
      SiteSetting.ai_embeddings_enabled = false

      topic_page.visit_topic(topic)
      page.find(".edit-topic", visible: false).click

      edit_category_chooser.expand
      expect(edit_category_chooser).to be_expanded
      expect(edit_category_chooser).to have_no_option_value("ai-category-suggest")
      edit_category_chooser.collapse

      edit_tag_chooser.expand
      expect(edit_tag_chooser).to be_expanded
      expect(edit_tag_chooser).to have_no_option_value("ai-tag-suggest")
    end
  end

  context "when suggesting categories and tags inline in the composer" do
    let(:tag_chooser) { PageObjects::Components::SelectKit.new(".mini-tag-chooser") }

    before do
      SiteSetting.ai_embeddings_selected_model = embedding_definition.id
      SiteSetting.ai_embeddings_enabled = true
    end

    it "applies the best category when the composer has enough content" do
      response = [
        {
          id: category.id,
          name: category.name,
          slug: category.slug,
          color: category.color,
          topicCount: 1,
          score: 1.0,
        },
        {
          id: category_2.id,
          name: category_2.name,
          slug: category_2.slug,
          color: category_2.color,
          topicCount: 1,
          score: 0.5,
        },
      ]
      DiscourseAi::AiHelper::SemanticCategorizer.any_instance.stubs(:categories).returns(response)

      visit("/latest")
      page.find("#create-topic").click
      composer.fill_content("Too short")
      composer.category_chooser.expand
      expect(composer.category_chooser).to be_expanded
      expect(composer.category_chooser).to have_no_option_value("ai-category-suggest")
      composer.category_chooser.collapse

      composer.fill_content(input)
      composer.category_chooser.expand
      composer.category_chooser.select_row_by_value("ai-category-suggest")

      expect(composer.category_chooser).to have_selected_name(category.name)
      expect(page).to have_no_css(".category-chooser.is-expanded")
    end

    it "lets the author apply a suggested tag without choosing a category first" do
      response = [{ id: cloud.id, name: cloud.name, count: 1 }]
      DiscourseAi::AiHelper::SemanticCategorizer.any_instance.stubs(:tags).returns(response)

      visit("/latest")
      page.find("#create-topic").click
      composer.fill_content(input)

      tag_chooser.expand
      tag_chooser.select_row_by_value("ai-tag-suggest")
      expect(page).to have_css(".mini-tag-chooser .select-kit-row[data-value='ai-tag-exit']")
      tag_chooser.select_row_by_name(cloud.name)

      expect(page).to have_css(".mini-tag-chooser .formatted-selection", text: cloud.name)
    end

    it "shows a separate error for empty category and tag suggestions" do
      DiscourseAi::AiHelper::SemanticCategorizer.any_instance.stubs(:categories).returns([])
      DiscourseAi::AiHelper::SemanticCategorizer.any_instance.stubs(:tags).returns([])

      visit("/latest")
      page.find("#create-topic").click
      composer.fill_content(input)

      composer.category_chooser.expand
      composer.category_chooser.select_row_by_value("ai-category-suggest")

      expect(toasts).to have_error(
        I18n.t("js.discourse_ai.ai_helper.suggest_errors.no_suggestions"),
      )
      toasts.close_button.click
      expect(toasts).to have_no_message

      tag_chooser.expand
      tag_chooser.select_row_by_value("ai-tag-suggest")

      expect(toasts).to have_error(
        I18n.t("js.discourse_ai.ai_helper.suggest_errors.no_suggestions"),
      )
    end
  end

  context "when suggesting tags with the new select controls" do
    with_select_controls(true)

    let(:edit_tag_chooser) do
      PageObjects::Components::UiKit::DSelect.at(".edit-tags__wrapper .mini-tag-chooser")
    end
    let(:composer_tag_chooser) do
      PageObjects::Components::UiKit::DSelect.at(".tags-input .mini-tag-chooser")
    end

    before do
      SiteSetting.ai_embeddings_selected_model = embedding_definition.id
      SiteSetting.ai_embeddings_enabled = true
      stub_request(:post, embedding_definition.url).to_return(
        status: 200,
        body: JSON.dump([[0.0038493] * embedding_definition.dimensions]),
      )
    end

    it "suggests tags in topic edit without the ones already on the topic" do
      response =
        [cloud, feedback, review, video, music].map { |t| { id: t.id, name: t.name, count: 1 } }
      DiscourseAi::AiHelper::SemanticCategorizer.any_instance.stubs(:tags).returns(response)

      topic_page.visit_topic(topic)
      page.find(".edit-topic", visible: false).click

      edit_tag_chooser.open
      edit_tag_chooser.select_value("ai-tag-suggest")

      expect(edit_tag_chooser).to have_option_value("ai-tag-exit")
      expect(edit_tag_chooser).to have_option_name(cloud.name)
      expect(edit_tag_chooser).to have_no_option_name(video.name)
      expect(edit_tag_chooser).to have_no_option_name(music.name)
    end

    it "applies a suggested tag in topic edit and stops offering it" do
      response = [cloud, feedback].map { |t| { id: t.id, name: t.name, count: 1 } }
      DiscourseAi::AiHelper::SemanticCategorizer.any_instance.stubs(:tags).returns(response)

      topic_page.visit_topic(topic)
      page.find(".edit-topic", visible: false).click

      edit_tag_chooser.open
      edit_tag_chooser.select_value("ai-tag-suggest")
      edit_tag_chooser.select_name(cloud.name)

      expect(page).to have_css(
        ".edit-tags__wrapper .mini-tag-chooser .d-select__chip",
        text: cloud.name,
      )
      expect(edit_tag_chooser).to have_no_option_name(cloud.name)
      expect(edit_tag_chooser).to have_option_name(feedback.name)
    end

    it "offers no suggestion when embeddings are disabled" do
      SiteSetting.ai_embeddings_enabled = false

      topic_page.visit_topic(topic)
      page.find(".edit-topic", visible: false).click
      edit_tag_chooser.open

      expect(edit_tag_chooser).to have_no_option_value("ai-tag-suggest")
    end

    it "suggests tags in the composer and applies the selected one" do
      response = [{ id: cloud.id, name: cloud.name, count: 1 }]
      DiscourseAi::AiHelper::SemanticCategorizer.any_instance.stubs(:tags).returns(response)

      visit("/latest")
      page.find("#create-topic").click
      composer.fill_content(input)

      composer_tag_chooser.open
      composer_tag_chooser.select_value("ai-tag-suggest")
      expect(composer_tag_chooser).to have_option_value("ai-tag-exit")
      composer_tag_chooser.select_name(cloud.name)

      expect(composer_tag_chooser).to have_selected_name(cloud.name)
    end

    it "shows a toast when the composer gets no tag suggestions" do
      DiscourseAi::AiHelper::SemanticCategorizer.any_instance.stubs(:tags).returns([])

      visit("/latest")
      page.find("#create-topic").click
      composer.fill_content(input)

      composer_tag_chooser.open
      composer_tag_chooser.select_value("ai-tag-suggest")

      expect(toasts).to have_error(
        I18n.t("js.discourse_ai.ai_helper.suggest_errors.no_suggestions"),
      )
    end
  end

  context "when AI helper is disabled" do
    before { SiteSetting.ai_helper_enabled = false }

    it "does not show the AI helper button in the composer toolbar" do
      visit("/latest")
      page.find("#create-topic").click
      composer.fill_content(input)
      expect(composer).to have_visible_toolbar
      expect(page).to have_no_css(".d-editor-button-bar button.ai-helper-trigger")
    end
  end

  context "when user is not a member of AI helper allowed group" do
    before { SiteSetting.composer_ai_helper_allowed_groups = non_member_group.id.to_s }

    it "does not show the AI helper button in the composer toolbar" do
      visit("/latest")
      page.find("#create-topic").click
      composer.fill_content(input)
      expect(composer).to have_visible_toolbar
      expect(page).to have_no_css(".d-editor-button-bar button.ai-helper-trigger")
    end
  end

  context "when the suggestions feature is disabled" do
    let(:mode) { DiscourseAi::AiHelper::Assistant::GENERATE_TITLES }

    before { SiteSetting.ai_helper_enabled_features = "context_menu" }

    it "does not offer title suggestions in the AI helper menu" do
      trigger_composer_helper(input)
      expect(ai_helper_menu).to have_context_menu
      expect(ai_helper_menu).to have_no_option(mode)
    end
  end

  context "when composer helper feature is disabled" do
    before { SiteSetting.ai_helper_enabled_features = "suggestions" }

    it "does not show button in the composer toolbar" do
      visit("/latest")
      page.find("#create-topic").click
      composer.fill_content(input)
      expect(composer).to have_visible_toolbar
      expect(page).to have_no_css(".d-editor-button-bar button.ai-helper-trigger")
    end
  end

  context "when triggering composer AI helper", mobile: true do
    it "closes the composer helper before showing the diff modal" do
      visit("/latest")
      page.find("#create-topic").click
      composer.fill_content(input)
      composer.click_toolbar_button("ai-helper-trigger")

      DiscourseAi::Completions::Llm.with_prepared_responses([input]) do
        ai_helper_menu.select_helper_model(DiscourseAi::AiHelper::Assistant::TRANSLATE)
        expect(ai_helper_menu).to have_no_context_menu
        expect(diff_modal).to be_visible
      end
    end
  end

  context "when suggesting a category with the new select controls" do
    with_select_controls(true)

    let(:edit_category_chooser) do
      PageObjects::Components::UiKit::DSelect.at(".edit-category__wrapper .category-chooser")
    end
    let(:composer_category_chooser) do
      PageObjects::Components::UiKit::DSelect.at("#reply-control .category-input .category-chooser")
    end

    before do
      SiteSetting.ai_embeddings_selected_model = embedding_definition.id
      SiteSetting.ai_embeddings_enabled = true
      stub_request(:post, embedding_definition.url).to_return(
        status: 200,
        body: JSON.dump([[0.0038493] * embedding_definition.dimensions]),
      )
    end

    def suggested(*categories)
      categories.map do |c|
        { id: c.id, name: c.name, slug: c.slug, color: c.color, topicCount: 1, score: 1.0 }
      end
    end

    it "applies the best suggestion in topic edit and closes the list" do
      DiscourseAi::AiHelper::SemanticCategorizer
        .any_instance
        .stubs(:categories)
        .returns(suggested(category_2))

      topic_page.visit_topic(topic)
      page.find(".edit-topic", visible: false).click

      edit_category_chooser.open
      edit_category_chooser.select_value("ai-category-suggest")

      expect(edit_category_chooser).to have_selected_name(category_2.name)
      expect(edit_category_chooser).not_to be_expanded
    end

    it "applies the best suggestion in the composer and closes the list" do
      DiscourseAi::AiHelper::SemanticCategorizer
        .any_instance
        .stubs(:categories)
        .returns(suggested(category, category_2))

      visit("/latest")
      page.find("#create-topic").click
      composer.fill_content(input)

      composer_category_chooser.open
      composer_category_chooser.select_value("ai-category-suggest")

      expect(composer_category_chooser).to have_selected_name(category.name)
      expect(composer_category_chooser).not_to be_expanded
    end

    it "shows a toast when the composer gets no category suggestions" do
      DiscourseAi::AiHelper::SemanticCategorizer.any_instance.stubs(:categories).returns([])

      visit("/latest")
      page.find("#create-topic").click
      composer.fill_content(input)

      composer_category_chooser.open
      composer_category_chooser.select_value("ai-category-suggest")

      expect(toasts).to have_error(
        I18n.t("js.discourse_ai.ai_helper.suggest_errors.no_suggestions"),
      )
    end

    it "does not offer a suggestion when embeddings are disabled" do
      SiteSetting.ai_embeddings_enabled = false

      topic_page.visit_topic(topic)
      page.find(".edit-topic", visible: false).click
      edit_category_chooser.open

      expect(edit_category_chooser).to have_no_option_value("ai-category-suggest")
    end
  end
end
