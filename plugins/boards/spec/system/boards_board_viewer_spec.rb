# frozen_string_literal: true

describe "Boards Board Viewer" do
  with_select_controls(false)

  fab!(:user)
  fab!(:admin)
  fab!(:manager, :user)
  fab!(:manage_group, :group)
  fab!(:write_group, :group)
  fab!(:category)
  fab!(:manager_membership, :group_user) do
    Fabricate(:group_user, group: manage_group, user: manager)
  end
  fab!(:user_membership, :group_user) { Fabricate(:group_user, group: write_group, user: user) }
  fab!(:admin_membership, :group_user) { Fabricate(:group_user, group: write_group, user: admin) }
  fab!(:tag1, :tag) { Fabricate(:tag, name: "priority") }
  fab!(:tag2, :tag) { Fabricate(:tag, name: "frontend") }

  let(:board_viewer) { PageObjects::Pages::BoardsBoardViewer.new }
  let(:cdp) { PageObjects::CDP.new }
  let(:dialog) { PageObjects::Components::Dialog.new }
  let(:toasts) { PageObjects::Components::Toasts.new }

  before do
    enable_current_plugin
    SiteSetting.boards_manage_board_allowed_groups = manage_group.id.to_s
  end

  class CreateBoardResult
    attr_reader :board, :columns

    def initialize(board, columns = {})
      @board = board
      @columns = columns
    end

    def column(title)
      columns[title]
    end
  end

  def create_board(
    attrs = {},
    with_columns: [],
    read_groups: [write_group, manage_group],
    write_groups: []
  )
    board =
      Fabricate(
        :boards_board,
        {
          name: "Sprint Board",
          slug: "sprint-board",
          created_by_id: admin.id,
          require_confirmation: true,
          show_tags: true,
          category_ids: [category.id],
          additional_manage_groups: [manage_group],
        }.merge(attrs),
      )

    # Make the board readable by the signed-in actors (a write_group
    # member and a manage_group member). Move tests override write access.
    if read_groups.present?
      Fabricate(
        :access_control_list_with_groups,
        target: board,
        permission: "view",
        groups: read_groups,
      )
    end
    if write_groups.present?
      Fabricate(
        :access_control_list_with_groups,
        target: board,
        permission: "edit",
        groups: write_groups,
      )
    end

    columns =
      with_columns.each_with_object({}) do |column_attrs, hash|
        title = column_attrs[:title] || column_attrs["title"]
        hash[title] = board.columns.create!(column_attrs)
      end

    CreateBoardResult.new(board, columns)
  end

  def add_topic_card(board, column, topic)
    card = board.cards.find_by(topic_id: topic.id)
    if card
      card.update!(column_id: column.id) if card.column_id != column.id
      return card
    end
    board.cards.create!(
      topic_id: topic.id,
      column_id: column.id,
      card_type: :topic,
      position: column.cards.count,
      created_by_id: admin.id,
    )
  end

  context "when viewing a board" do
    it "uses the full available page width" do
      result = create_board(with_columns: [{ title: "To Do", position: 0 }])
      RemoteTheme.import_theme_from_directory(Rails.root.join("themes/horizon")).set_default!

      sign_in(user)
      page.current_window.resize_to(1800, 1000)
      board_viewer.visit_board(result.board)

      expect(board_viewer).to have_board_title("Sprint Board")

      layout = page.evaluate_script(<<~JS)
          (() => {
            const viewer = document.querySelector(".discourse-boards-board-viewer");
            const rect = viewer.getBoundingClientRect();

            return {
              bodyHasBoardClass: document.body.classList.contains("discourse-boards-board"),
              viewerRight: Math.round(rect.right),
              viewportWidth: window.innerWidth,
            };
          })()
        JS

      expect(layout["bodyHasBoardClass"]).to eq(true)
      expect(layout["viewerRight"]).to eq(layout["viewportWidth"])
    end

    it "displays columns, filtered tags, read-only cards, fullscreen mode, and topic card details" do
      SiteSetting.assign_enabled = true
      done_tag = Fabricate(:tag, name: "shipped")
      result =
        create_board(
          { show_tags: true, tag_ids: [tag2.id, done_tag.id] },
          with_columns: [
            { title: "To Do", position: 0, icon: "list", tag_id: tag1.id },
            { title: "Done", position: 1, icon: "check", tag_id: done_tag.id },
          ],
        )
      board = result.board

      topic_1 =
        Fabricate(:topic, title: "Implement search feature", category: category, tags: [tag1, tag2])
      Fabricate(:post, topic: topic_1, raw: "Here is the **plan** for implementing search.")
      Fabricate(:post, topic: topic_1, raw: "Looks great, let's do it!")

      topic_2 =
        Fabricate(:topic, title: "Review unread replies", category: category, tags: [tag1, tag2])
      4.times { Fabricate(:post, topic: topic_2) }
      TopicUser.change(user.id, topic_2.id, last_read_post_number: 2)

      topic_3 = Fabricate(:topic, title: "Deploy to staging", category: category, tags: [done_tag])

      card_1 = add_topic_card(board, result.column("To Do"), topic_1)
      add_topic_card(board, result.column("To Do"), topic_2)
      add_topic_card(board, result.column("Done"), topic_3)
      board.cards.create!(
        card_type: :floater,
        title: "Read only card",
        notes: "Some **bold** notes",
        assigned_to: admin,
        column_id: result.column("Done").id,
        position: 1,
        created_by_id: admin.id,
      )

      sign_in(user)
      board_viewer.visit_board(board)

      expect(board_viewer).to have_board_title("Sprint Board")
      expect(board_viewer).to have_column("To Do")
      expect(board_viewer).to have_column("Done")
      expect(board_viewer).to have_card_in_column("To Do", "Implement search feature")
      expect(board_viewer).to have_card_in_column("To Do", "Review unread replies")
      expect(board_viewer).to have_card_in_column("Done", "Deploy to staging")
      expect(board_viewer.card_count_in_column("To Do")).to eq(2)
      expect(board_viewer.card_count_in_column("Done")).to eq(2)
      expect(board_viewer).to have_no_draggable_card("Implement search feature")
      expect(board_viewer).to have_no_add_card_button_in_column("To Do")
      expect(board_viewer).to have_no_controls_menu
      expect(board_viewer).to have_tag_on_card("Implement search feature", "frontend")
      expect(board_viewer).to have_no_tag_on_card("Implement search feature", "priority")

      expect(board_viewer).to have_no_fullscreen
      board_viewer.click_fullscreen
      expect(board_viewer).to have_fullscreen
      board_viewer.click_exit_fullscreen
      expect(board_viewer).to have_no_fullscreen

      board_viewer.click_floater_card("Read only card")
      expect(board_viewer).to have_card_detail_header_title("Read only card")
      expect(board_viewer).to have_card_detail_notes("strong", text: "bold")
      expect(board_viewer).to have_card_detail_assignee(admin.username)
      expect(board_viewer).to have_no_card_detail_form
      find(".modal-close").click
      expect(board_viewer).to have_no_card_detail_modal

      board_viewer.click_topic_card("Implement search feature")
      expect(board_viewer).to have_topic_card_detail_modal
      expect(board_viewer).to have_topic_card_detail_cooked
      expect(board_viewer).to have_topic_card_detail_category
      expect(board_viewer).to have_topic_card_detail_tags
      expect(board_viewer).to have_topic_card_detail_reply_count
      expect(page).to have_current_path("/boards/sprint-board/#{board.id}/cards/#{card_1.id}")

      find(".modal-close").click
      expect(board_viewer).to have_no_topic_card_detail_modal
      expect(page).to have_current_path("/boards/sprint-board/#{board.id}")

      board_viewer.visit_card(board, card_1)
      expect(board_viewer).to have_board_title("Sprint Board")
      expect(board_viewer).to have_topic_card_detail_modal
      expect(board_viewer).to have_topic_card_detail_cooked
      find(".modal-close").click

      board_viewer.click_topic_card("Review unread replies")
      board_viewer.click_topic_card_view_topic
      expect(page).to have_current_path("/t/#{topic_2.slug}/#{topic_2.id}/3")
    end
  end

  context "when visiting a board with the wrong slug" do
    it "redirects to the correct slug without losing the linked card" do
      result =
        create_board(with_columns: [{ title: "To Do", position: 0, default_sort: "recency" }])
      column = result.column("To Do")
      linked_topic = Fabricate(:topic, title: "Keep linked card", category:)
      stale_topic = Fabricate(:topic, title: "Hidden by recency", category:)
      linked_card = add_topic_card(result.board, column, linked_topic)
      stale_card = add_topic_card(result.board, column, stale_topic)

      # Age both cards out of the recency column's window, so the linked card
      # only stays rendered because the URL points at it.
      [linked_topic, stale_topic].each { |t| t.update_columns(bumped_at: 3.weeks.ago) }
      [linked_card, stale_card].each { |c| c.update_columns(column_changed_at: 3.weeks.ago) }

      sign_in(user)
      page.visit "/boards/wrong-slug/#{result.board.id}?card=#{linked_card.id}"

      expect(board_viewer).to have_board_title("Sprint Board")
      expect(page).to have_current_path(
        "/boards/sprint-board/#{result.board.id}?card=#{linked_card.id}",
      )
      expect(board_viewer).to have_card_in_column("To Do", "Keep linked card")
      expect(board_viewer).to have_no_card_in_column("To Do", "Hidden by recency")
    end
  end

  context "when dragging cards" do
    it "moves cards with and without confirmation" do
      confirm_result =
        create_board(
          { slug: "confirm-board" },
          write_groups: [write_group],
          with_columns: [{ title: "To Do", position: 0 }, { title: "Done", position: 1 }],
        )
      immediate_result =
        create_board(
          { slug: "immediate-board", require_confirmation: false },
          write_groups: [write_group],
          with_columns: [{ title: "To Do", position: 0 }, { title: "Done", position: 1 }],
        )

      topic_1 = Fabricate(:topic, title: "Fix critical checkout regression", category: category)
      add_topic_card(confirm_result.board, confirm_result.column("To Do"), topic_1)
      topic_2 = Fabricate(:topic, title: "Polish release checklist", category: category)
      add_topic_card(immediate_result.board, immediate_result.column("To Do"), topic_2)

      sign_in(user)
      board_viewer.visit_board(confirm_result.board)

      expect(board_viewer).to have_card_in_column("To Do", "Fix critical checkout regression")

      board_viewer.drag_card_to_column("Fix critical checkout regression", "Done")
      dialog.click_yes

      expect(board_viewer).to have_card_in_column("Done", "Fix critical checkout regression")
      expect(board_viewer).to have_no_card_in_column("To Do", "Fix critical checkout regression")

      board_viewer.visit_board(immediate_result.board)

      board_viewer.drag_card_to_column("Polish release checklist", "Done")

      expect(board_viewer).to have_card_in_column("Done", "Polish release checklist")
      expect(board_viewer).to have_no_card_in_column("To Do", "Polish release checklist")
    end
  end

  context "with floater cards" do
    it "creates, renames, tags, creates tags, and checks tab order in the card detail modal" do
      SiteSetting.tagging_enabled = true
      SiteSetting.create_tag_allowed_groups = Group::AUTO_GROUPS[:logged_in_users]
      Tag.find_or_create_by!(name: "urgent")

      result =
        create_board(
          {},
          write_groups: [write_group],
          with_columns: [{ title: "To Do", position: 0 }],
        )
      board = result.board
      board.cards.create!(
        card_type: :floater,
        title: "Old task name",
        column_id: result.column("To Do").id,
        position: 0,
        created_by_id: admin.id,
      )
      board.cards.create!(
        card_type: :floater,
        title: "Needs new tag",
        column_id: result.column("To Do").id,
        position: 1,
        created_by_id: admin.id,
      )

      sign_in(admin)
      board_viewer.visit_board(board)

      expect(board_viewer).to have_add_card_button_in_column("To Do")
      board_viewer.click_add_card("To Do")
      expect(board_viewer).to have_card_detail_modal

      # The toolbar can render before the lazy-loaded notes editor is a tab stop.
      notes_editor =
        ".discourse-boards-card-detail-modal .form-kit__field[data-name='notes'] .ProseMirror.d-editor-input"
      expect(page).to have_css(notes_editor)

      find(".discourse-boards-card-detail-modal .discourse-boards-editable-title__input").send_keys(
        :tab,
      )
      expect(page.active_element).to eq(
        first(
          ".discourse-boards-card-detail-modal .form-kit__field[data-name='notes'] .d-editor-button-bar button[tabindex='0']",
          minimum: 1,
        ),
      )

      page.active_element.send_keys(:tab)
      expect(page.active_element).to eq(first(notes_editor, minimum: 1))

      find(".discourse-boards-card-detail-modal .d-modal-cancel").send_keys(:tab)

      expect(page.active_element).to eq(
        find(".discourse-boards-card-detail-modal .discourse-boards-card-detail-modal__close"),
      )

      board_viewer.fill_card_title("My new task")
      board_viewer.submit_card

      expect(board_viewer).to have_floater_card_in_column("To Do", "My new task")
      expect(Boards::Card.find_by(title: "My new task")).to be_present

      board_viewer.click_add_card("To Do")
      board_viewer.fill_card_title("Tagged task")
      board_viewer.select_card_detail_tag(tag1.name)
      board_viewer.submit_card

      expect(board_viewer).to have_floater_card_in_column("To Do", "Tagged task")
      expect(board_viewer).to have_card_tag("Tagged task", tag1.name)
      expect(Boards::Card.find_by!(title: "Tagged task").tag_ids).to eq([tag1.id])

      expect(board_viewer).to have_floater_card_in_column("To Do", "Old task name")

      board_viewer.open_card_actions("Old task name")
      expect(board_viewer).to have_edit_card_action
      board_viewer.click_edit_card
      expect(board_viewer).to have_card_detail_modal
      board_viewer.cancel_card_detail
      expect(board_viewer).to have_no_card_detail_modal

      board_viewer.click_floater_card("Old task name")
      expect(board_viewer).to have_card_detail_modal
      board_viewer.fill_card_detail_title("Updated task name")
      board_viewer.save_card_detail

      expect(board_viewer).to have_floater_card_in_column("To Do", "Updated task name")
      expect(Boards::Card.find_by(title: "Updated task name")).to be_present

      board_viewer.click_floater_card("Updated task name")
      expect(board_viewer).to have_card_detail_modal
      board_viewer.select_card_detail_tag("urgent")
      expect(board_viewer).to have_card_detail_tag("urgent")
      board_viewer.save_card_detail

      expect(board_viewer).to have_card_tag("Updated task name", "urgent")

      board_viewer.click_floater_card("Needs new tag")
      expect(board_viewer).to have_card_detail_modal
      board_viewer.create_card_detail_tag("brand-new-tag")
      expect(board_viewer).to have_card_detail_tag("brand-new-tag")
      board_viewer.save_card_detail

      expect(board_viewer).to have_card_tag("Needs new tag", "brand-new-tag")
      card = Boards::Card.find_by!(title: "Needs new tag")
      tag = Tag.find_by(name: "brand-new-tag")
      expect(tag).to be_present
      expect(card.tag_ids).to include(tag.id)
    end

    it "keeps a pasted image and a dropped document after reopening a floater" do
      SiteSetting.authorized_extensions = "png|txt|heic"
      result =
        create_board(
          {},
          write_groups: [write_group],
          with_columns: [{ title: "To Do", position: 0 }],
        )

      sign_in(user)
      board_viewer.visit_board(result.board)
      board_viewer.click_add_card("To Do")
      board_viewer.fill_card_title("Task with attachments")
      cdp.allow_clipboard
      cdp.copy_test_image
      cdp.paste(
        css_selector: ".discourse-boards-card-detail__notes-editor [contenteditable='true']",
      )
      expect(board_viewer).to have_card_attachment("image.png", image: true)
      expect(board_viewer).to have_no_card_upload_overlay

      file = Rails.root.join("spec/fixtures/encodings/utf-8.txt")
      backdrop = ".discourse-boards-card-detail-modal + .d-modal__backdrop"
      drag_and_drop_from_filesystem(files: file, target: backdrop, drop: false) do
        expect(board_viewer).to have_card_upload_overlay
      end
      expect(board_viewer).to have_no_card_upload_overlay
      drag_and_drop_from_filesystem(files: file, target: backdrop)
      expect(board_viewer).to have_card_attachment("utf-8.txt")
      expect(board_viewer).to have_no_card_upload_overlay
      attach_file(Rails.root.join("spec/fixtures/images/should_be_jpeg.heic")) do
        click_button(I18n.t("js.boards.board.attachments.browse"))
      end
      expect(board_viewer).to have_card_attachment("should_be_jpeg.heic", image: false)
      board_viewer.submit_card
      expect(board_viewer).to have_no_card_detail_modal

      page.refresh
      board_viewer.click_floater_card("Task with attachments")
      expect(board_viewer).to have_card_attachment("image.png", image: true)
      expect(board_viewer).to have_card_attachment("utf-8.txt")
      expect(board_viewer).to have_card_attachment("should_be_jpeg.heic", image: false)
    end

    it "lets the user preview card attachments before publishing the topic" do
      SiteSetting.authorized_extensions = "png|pdf"
      result = create_board(with_columns: [{ title: "To Do", position: 0 }])
      card =
        Fabricate(
          :boards_card,
          board: result.board,
          column: result.column("To Do"),
          title: "Notes and files for the release",
          notes: "Review these release materials before publishing.",
        )
      image = UploadCreator.new(file_from_fixtures("logo.png"), "logo.png").create_for(admin.id)
      document =
        UploadCreator.new(file_from_fixtures("small.pdf", "pdf"), "small.pdf").create_for(admin.id)
      Fabricate(:upload_reference, target: card, upload: image)
      Fabricate(:upload_reference, target: card, upload: document)
      composer = PageObjects::Components::Composer.new
      topic_page = PageObjects::Pages::Topic.new

      sign_in(admin)
      board_viewer.visit_board(result.board)
      board_viewer.open_card_actions(card.title).click_new_topic_card_action

      expect(composer.preview).to have_text(card.notes)
      expect(composer.preview).to have_css("img", count: 1)
      expect(composer.preview).to have_link(document.original_filename, count: 1)

      composer.submit

      expect(topic_page).to have_topic_title(card.title)
      expect(topic_page.post_by_number(1)).to have_css("img[alt='logo.png']", count: 1)
      expect(topic_page.post_by_number(1)).to have_link(document.original_filename, count: 1)

      board_viewer.visit_board(result.board)
      expect(board_viewer).to have_no_floater_card_in_column("To Do", card.title)
      expect(board_viewer).to have_card_in_column("To Do", card.title)
    end

    it "formats notes, edits links, and renders stored titles safely for read-only users" do
      payload =
        'Read this <img src="data:image/png;base64,invalid" onerror="document.body.dataset.boardsXss=\'executed\'">'
      result =
        create_board(
          {},
          write_groups: [write_group],
          with_columns: [{ title: "To Do", position: 0 }],
        )
      board = result.board
      upsert_hyperlink_modal =
        PageObjects::Modals::UpsertHyperlink.new(
          modal_selector: ".upsert-hyperlink-modal",
          body_selector: ".upsert-hyperlink-modal",
        )

      sign_in(user)
      board_viewer.visit_board(board)

      board_viewer.click_add_card("To Do")
      board_viewer.fill_card_title("Card with a link")

      find(".discourse-boards-card-detail-modal .d-editor-button-bar button.link").click
      expect(upsert_hyperlink_modal).to be_open
      expect(board_viewer).to have_card_detail_modal

      upsert_hyperlink_modal.fill_in_link_text("Example")
      upsert_hyperlink_modal.fill_in_link_url("https://example.com")
      upsert_hyperlink_modal.click_primary_button

      expect(upsert_hyperlink_modal).to be_closed
      expect(page).to have_css(
        ".discourse-boards-card-detail-modal .ProseMirror a[href='https://example.com']",
        text: "Example",
      )

      find(".discourse-boards-card-detail-modal .ProseMirror a", text: "Example").click
      find("button.composer-link-toolbar__edit").click
      expect(upsert_hyperlink_modal).to be_open
      upsert_hyperlink_modal.close

      expect(upsert_hyperlink_modal).to be_closed
      expect(board_viewer).to have_card_detail_modal

      board_viewer.submit_card

      expect(board_viewer).to have_floater_card_in_column("To Do", "Card with a link")
      expect(Boards::Card.find_by(title: "Card with a link").notes).to eq(
        "[Example](https://example.com)",
      )

      board_viewer.click_add_card("To Do")
      board_viewer.fill_card_title("Formatted card")

      editor = find(".discourse-boards-card-detail-modal .ProseMirror")
      editor.click
      editor.send_keys("hello")

      heading_menu =
        PageObjects::Components::DMenu.new(
          find(".discourse-boards-card-detail-modal .d-editor-button-bar button.heading"),
        )
      heading_menu.expand
      heading_menu.option("[data-name='heading-2']").click

      expect(page).to have_css(".discourse-boards-card-detail-modal .ProseMirror h2", text: "hello")

      list_menu =
        PageObjects::Components::DMenu.new(
          find(".discourse-boards-card-detail-modal .d-editor-button-bar button.list"),
        )
      list_menu.expand
      list_menu.option("[data-name='list-bullet']").click

      expect(page).to have_css(
        ".discourse-boards-card-detail-modal .ProseMirror ul li",
        text: "hello",
      )
      board_viewer.cancel_card_detail
      expect(board_viewer).to have_no_card_detail_modal

      board_viewer.click_add_card("To Do")
      board_viewer.fill_card_title(payload)
      board_viewer.submit_card

      expect(Boards::Card.find_by!(title: payload)).to be_present

      sign_in(manager)
      board_viewer.visit_board(board)
      board_viewer.click_floater_card(payload)

      expect(board_viewer).to have_card_detail_modal
      expect(board_viewer).to have_read_only_card_title(payload)
      expect(board_viewer).to have_no_image_with_error_handler_in_card_detail
      expect(page).to have_no_css("body[data-boards-xss='executed']")
    end
  end

  context "when adding a topic as card via URL" do
    it "adds local topic URLs and rejects external topic URLs" do
      result =
        create_board(
          { require_confirmation: false },
          write_groups: [write_group],
          with_columns: [{ title: "To Do", position: 0 }],
        )
      board = result.board

      topic = Fabricate(:topic, title: "Add dark mode toggle", category: category)
      Fabricate(:post, topic: topic)
      another_topic = Fabricate(:topic, title: "Ship onboarding tour", category: category)
      Fabricate(:post, topic: another_topic)
      external_topic = Fabricate(:topic, title: "Legit local topic", category: category)
      Fabricate(:post, topic: external_topic)

      sign_in(user)
      board_viewer.visit_board(board)

      board_viewer.click_add_topic_as_card("To Do")
      board_viewer.fill_topic_search("/t/#{topic.slug}/#{topic.id}")
      board_viewer.submit_topic_search

      expect(board_viewer).to have_no_add_topic_as_card_modal
      expect(board_viewer).to have_card_in_column("To Do", "Add dark mode toggle")
      expect(board.cards.where(topic_id: topic.id)).to exist

      board_viewer.click_add_topic_as_card("To Do")
      board_viewer.fill_topic_search("/t/#{another_topic.slug}/#{another_topic.id}")
      board_viewer.submit_topic_search_with_enter

      expect(board_viewer).to have_no_add_topic_as_card_modal
      expect(board_viewer).to have_card_in_column("To Do", another_topic.title)
      expect(board.cards.where(topic_id: another_topic.id)).to exist

      board_viewer.click_add_topic_as_card("To Do")
      board_viewer.fill_topic_search(
        "https://other-discourse.example/t/imposter-slug/#{external_topic.id}",
      )
      board_viewer.submit_topic_search

      expect(page).to have_css(".discourse-boards-add-topic-as-card-modal")
      expect(board_viewer).to have_no_card_in_column("To Do", "Legit local topic")
      expect(board.cards.where(topic_id: external_topic.id)).not_to exist

      board_viewer.fill_topic_search(
        "see https://other-discourse.example/t/imposter-slug/#{external_topic.id}",
      )
      board_viewer.submit_topic_search

      expect(page).to have_css(".discourse-boards-add-topic-as-card-modal")
      expect(board_viewer).to have_no_card_in_column("To Do", "Legit local topic")
      expect(board.cards.where(topic_id: external_topic.id)).not_to exist
    end
  end

  context "when archiving a board" do
    it "shows board settings, archives through the menu, and restores editing after unarchiving" do
      board =
        Fabricate(
          :boards_board,
          slug: "archive-roundtrip",
          additional_manage_groups: [manage_group],
        )
      column = Fabricate(:boards_column, board:, title: "To Do")
      card = Fabricate(:boards_card, board:, column:)
      sign_in(manager)
      board_viewer.visit_board(board)

      board_viewer.open_controls_menu
      expect(board_viewer).to have_board_settings_option
      find("[data-content] [data-identifier='archive-board'] button").click
      within(".discourse-boards-archive-modal") do
        expect(page).to have_link("the boards list", href: "/boards")
        find("button[type='submit']").click
      end

      expect(page).to have_no_css(".discourse-boards-archive-modal")
      expect(page).to have_current_path(
        "/boards/archive-roundtrip-archived-#{Time.zone.today.strftime("%Y%m%d")}/#{board.id}",
      )
      expect(board_viewer).to have_no_add_card_button_in_column("To Do")
      expect(page).to have_css("[data-card-id='#{card.id}']:not([data-drag-source])")
      expect(toasts).to have_success(I18n.t("js.boards.board.archived_successfully"))
      toasts.close_button.click
      expect(toasts).to have_no_message

      board_viewer.open_controls_menu
      expect(board_viewer).to have_no_board_settings_option
      find("[data-content] [data-identifier='archive-board'] button").click
      within(".discourse-boards-archive-modal") do
        expect(page).to have_no_css("input[name='slug']")
        find("button[type='submit']").click
      end

      expect(page).to have_no_css(".discourse-boards-archive-modal")
      expect(page).to have_current_path("/boards/archive-roundtrip/#{board.id}")
      expect(board_viewer).to have_add_card_button_in_column("To Do")
      expect(page).to have_css("[data-card-id='#{card.id}'][data-drag-source]")
    end
  end

  context "when board tag filter excludes topics that match column tag" do
    fab!(:tag_car, :tag) { Fabricate(:tag, name: "car") }
    fab!(:tag_animal, :tag) { Fabricate(:tag, name: "animal") }
    fab!(:tag_fast, :tag) { Fabricate(:tag, name: "fast") }

    it "does not show topics missing the board tag even if they have the column tag" do
      result =
        create_board(
          { tag_ids: [tag_car.id], category_ids: [], slug: "car-board", name: "Car Board" },
          with_columns: [{ title: "Fast", position: 0, tag_id: tag_fast.id }],
        )

      Fabricate(
        :topic,
        title: "My fast car topic for testing",
        category: category,
        tags: [tag_car, tag_fast],
      )
      Fabricate(
        :topic,
        title: "My fast animal topic for testing",
        category: category,
        tags: [tag_animal, tag_fast],
      )

      sign_in(user)
      board_viewer.visit_board(result.board)

      expect(board_viewer).to have_card_in_column("Fast", "My fast car topic for testing")
      expect(board_viewer).to have_no_card_in_column("Fast", "My fast animal topic for testing")
    end
  end

  context "with the new select controls" do
    with_select_controls(true)

    before { SiteSetting.tagging_enabled = true }

    def create_floater_board(card_title: nil)
      result =
        create_board(
          {},
          write_groups: [write_group],
          with_columns: [{ title: "To Do", position: 0 }],
        )
      if card_title
        result.board.cards.create!(
          card_type: :floater,
          title: card_title,
          column_id: result.column("To Do").id,
          position: 0,
          created_by_id: admin.id,
        )
      end
      result.board
    end

    it "persists picked, added and newly created tags on floater cards with the new select controls" do
      Tag.find_or_create_by!(name: "urgent")
      SiteSetting.create_tag_allowed_groups = Group::AUTO_GROUPS[:logged_in_users]
      board = create_floater_board(card_title: "Tag me")
      board.cards.create!(
        card_type: :floater,
        title: "Needs new tag",
        column_id: board.columns.find_by!(title: "To Do").id,
        position: 1,
        created_by_id: admin.id,
      )

      sign_in(admin)
      board_viewer.visit_board(board)

      board_viewer.click_add_card("To Do")
      board_viewer.fill_card_title("Tagged task")
      board_viewer.select_card_detail_tag(tag1.name)
      board_viewer.submit_card

      expect(board_viewer).to have_floater_card_in_column("To Do", "Tagged task")
      expect(board_viewer).to have_card_tag("Tagged task", tag1.name)
      expect(Boards::Card.find_by!(title: "Tagged task").tag_ids).to eq([tag1.id])

      board_viewer.click_floater_card("Tag me")
      expect(board_viewer).to have_card_detail_modal

      board_viewer.select_card_detail_tag("urgent")
      expect(board_viewer).to have_card_detail_tag("urgent")

      board_viewer.save_card_detail
      expect(board_viewer).to have_card_tag("Tag me", "urgent")

      board_viewer.click_floater_card("Needs new tag")
      expect(board_viewer).to have_card_detail_modal

      board_viewer.create_card_detail_tag("brand-new-tag")
      expect(board_viewer).to have_card_detail_tag("brand-new-tag")

      board_viewer.save_card_detail

      expect(board_viewer).to have_card_tag("Needs new tag", "brand-new-tag")
      tag = Tag.find_by(name: "brand-new-tag")
      expect(tag).to be_present
      expect(Boards::Card.find_by!(title: "Needs new tag").tag_ids).to include(tag.id)
    end
  end
end
