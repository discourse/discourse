# frozen_string_literal: true

describe "Uploading files in the composer" do
  fab!(:current_user) { Fabricate(:user, refresh_auto_groups: true) }

  let(:modal) { PageObjects::Modals::Base.new }
  let(:composer) { PageObjects::Components::Composer.new }
  let(:topic) { PageObjects::Pages::Topic.new }
  let(:cdp) { PageObjects::CDP.new }

  before { sign_in(current_user) }

  it "uploads multiple files at once" do
    visit "/new-topic"
    expect(composer).to be_opened

    file_path_1 = file_from_fixtures("logo.png", "images").path
    file_path_2 = file_from_fixtures("logo.jpg", "images").path
    attach_file("file-uploader", [file_path_1, file_path_2], make_visible: true)

    expect(composer).to have_no_in_progress_uploads
    expect(composer.preview).to have_css(".image-wrapper", count: 2)
  end

  it "allows uploading again after cancelling an upload", browser_features: :network_interception do
    visit "/new-topic"
    expect(composer).to be_opened

    huge_image = file_from_fixtures("huge.jpg", "images").path
    cdp.with_pending_requests(%r{/uploads\.json(?:\?|$)}) do
      attach_file("file-uploader", huge_image, make_visible: true)
      expect(composer).to have_in_progress_uploads
      find("#cancel-file-upload").click

      expect(composer).to have_no_in_progress_uploads
      expect(composer.preview).to have_no_css(".image-wrapper")
    end

    attach_file("file-uploader", file_from_fixtures("logo.png", "images").path, make_visible: true)

    expect(composer).to have_no_in_progress_uploads
    expect(composer.preview).to have_css(".image-wrapper", count: 1)
  end

  context "when video thumbnails are enabled" do
    before do
      SiteSetting.video_thumbnails_enabled = true
      SiteSetting.authorized_extensions += "|webm|mp4"
    end

    it "gets a video thumbnail in the composer, post, and topic preview" do
      visit "/new-topic"
      expect(composer).to be_opened
      topic.fill_in_composer_title("Video upload test")

      file_path_1 = file_from_fixtures("small.webm", "media").path
      attach_file("file-uploader", file_path_1, make_visible: true)

      expect(composer).to have_no_in_progress_uploads
      expect(composer.preview).to have_css(".onebox-placeholder-container")

      expect(page).to have_css(
        '.onebox-placeholder-container[style*="background-image"]',
        wait: Capybara.default_max_wait_time,
      )

      composer.submit

      expect(find("#topic-title")).to have_content("Video upload test")
      expect(Topic.last.image_upload_id).to eq(Upload.last.id)

      selector = topic.post_by_number_selector(1)

      expect(page).to have_css(selector)
      within(selector) do
        expect(page).to have_css(".video-placeholder-container[data-thumbnail-src]")
      end
    end

    it "handles a video where dimensions can't be read gracefully" do
      visit "/new-topic"
      expect(composer).to be_opened
      topic.fill_in_composer_title("Zero Width Video Test")

      # Inject JavaScript to mock video dimensions
      page.execute_script <<-JS
        HTMLVideoElement.prototype.__defineGetter__('videoWidth', function() { return 0; });
        HTMLVideoElement.prototype.__defineGetter__('videoHeight', function() { return 0; });
      JS

      file_path_1 = file_from_fixtures("small.webm", "media").path
      attach_file("file-uploader", file_path_1, make_visible: true)

      expect(composer).to have_no_in_progress_uploads
      expect(composer.preview).to have_css(".onebox-placeholder-container")

      composer.submit

      expect(find("#topic-title")).to have_content("Zero Width Video Test")

      selector = topic.post_by_number_selector(1)

      expect(page).to have_css(selector)
      within(selector) do
        expect(page).to have_no_css(".video-placeholder-container[data-thumbnail-src]")
      end
    end

    it "handles a video load error gracefully" do
      visit "/new-topic"
      expect(composer).to be_opened
      topic.fill_in_composer_title("Video Load Error Test")

      # Inject JavaScript to simulate an invalid video file that triggers onerror
      page.execute_script <<-JS
        const originalCreateObjectURL = URL.createObjectURL;
        URL.createObjectURL = function(blob) {
          // Simulate an invalid video source by returning a fake object URL
          return 'invalid_video_source.mp4';
        };
      JS

      file_path_1 = file_from_fixtures("small.webm", "media").path
      attach_file("file-uploader", file_path_1, make_visible: true)

      expect(composer).to have_no_in_progress_uploads
      expect(composer.preview).to have_css(".onebox-placeholder-container")
    end

    it "handles multiple video uploads" do
      visit "/new-topic"
      expect(composer).to be_opened
      topic.fill_in_composer_title("Video upload test")

      file_path_1 = file_from_fixtures("small.webm", "media").path
      file_path_2 = file_from_fixtures("small.mp4", "media").path
      attach_file("file-uploader", [file_path_1, file_path_2], make_visible: true)

      expect(composer).to have_no_in_progress_uploads
      expect(composer.preview).to have_css(".onebox-placeholder-container", count: 2)
    end

    it "handles thumbnail upload errors gracefully without blocking video upload" do
      visit "/new-topic"
      expect(composer).to be_opened
      topic.fill_in_composer_title("Thumbnail Error Test")

      # Mock canvas.toBlob to fail, simulating a thumbnail generation error
      page.execute_script <<-JS
        HTMLCanvasElement.prototype.toBlob = function(callback, type, quality) {
          // Simulate a failure in blob creation
          setTimeout(() => callback(null), 0);
        };
      JS

      file_path_1 = file_from_fixtures("small.webm", "media").path
      attach_file("file-uploader", file_path_1, make_visible: true)

      # Video upload should complete successfully even if thumbnail generation fails
      expect(composer).to have_no_in_progress_uploads
      expect(composer.preview).to have_css(".onebox-placeholder-container")

      # Video should still be uploadable/submittable
      composer.submit
      expect(find("#topic-title")).to have_content("Thumbnail Error Test")
    end
  end

  context "when multiple images are uploaded" do
    before { SiteSetting.enable_auto_grid_images = true }

    shared_examples "grouping multiple image uploads in a grid" do
      it "wraps three uploaded images in grid tags" do
        visit "/new-topic"
        expect(composer).to be_opened

        file_path_1 = file_from_fixtures("logo.png", "images").path
        file_path_2 = file_from_fixtures("logo.jpg", "images").path
        file_path_3 = file_from_fixtures("downsized.png", "images").path
        attach_file("file-uploader", [file_path_1, file_path_2, file_path_3], make_visible: true)

        expect(composer).to have_no_in_progress_uploads
        expect(composer.composer_input.value).to match(
          %r{\[grid\].*!\[.*?\]\(upload://.*?\).*!\[.*?\]\(upload://.*?\).*!\[.*?\]\(upload://.*?\).*?\[/grid\]}m,
        )
      end
    end

    context "when the locale is en" do
      before { SiteSetting.default_locale = "en" }

      include_examples "grouping multiple image uploads in a grid"
    end

    context "when the locale is fr" do
      before { SiteSetting.default_locale = "fr" }

      include_examples "grouping multiple image uploads in a grid"
    end

    context "when the locale is de" do
      before { SiteSetting.default_locale = "de" }

      include_examples "grouping multiple image uploads in a grid"
    end

    it "wraps three images, but not two, and can wrap new uploads after clearing the editor" do
      visit "/new-topic"
      expect(composer).to be_opened

      first_images =
        %w[logo.png logo.jpg downsized.png].map do |filename|
          file_from_fixtures(filename, "images").path
        end
      next_images =
        %w[logo-dev.png large_icon_correct.png large_icon_incorrect.png].map do |filename|
          file_from_fixtures(filename, "images").path
        end
      image_markup = %r{!\[.*?\]\(upload://.*?\)}
      three_image_grid =
        %r{\A\s*\[grid\]\s*#{image_markup}\s*#{image_markup}\s*#{image_markup}\s*\[/grid\]\s*\z}

      attach_file("file-uploader", first_images.first(2), make_visible: true)

      expect(composer).to have_no_in_progress_uploads
      expect(composer.composer_input.value).to match(/\A\s*#{image_markup}\s*#{image_markup}\s*\z/)

      composer.clear_content
      expect(composer).to have_value("")
      attach_file("file-uploader", first_images, make_visible: true)

      expect(composer).to have_no_in_progress_uploads
      expect(composer.composer_input.value).to match(three_image_grid)

      composer.clear_content
      expect(composer).to have_value("")
      attach_file("file-uploader", next_images, make_visible: true)

      expect(composer).to have_no_in_progress_uploads
      expect(composer.composer_input.value).to match(three_image_grid)
    end

    it "does not automatically wrap images in [grid] tags when setting is disabled" do
      SiteSetting.enable_auto_grid_images = false

      visit "/new-topic"
      expect(composer).to be_opened

      file_path_1 = file_from_fixtures("logo.png", "images").path
      file_path_2 = file_from_fixtures("logo.jpg", "images").path
      file_path_3 = file_from_fixtures("downsized.png", "images").path
      attach_file("file-uploader", [file_path_1, file_path_2, file_path_3], make_visible: true)

      expect(composer).to have_no_in_progress_uploads
      expect(composer.composer_input.value).to match(
        %r{!\[.*?\]\(upload://.*?\).*!\[.*?\]\(upload://.*?\).*!\[.*?\]\(upload://.*?\)}m,
      )
    end

    it "does not automatically wrap images in [grid] tags when uploading inside an existing [grid]" do
      visit "/new-topic"
      expect(composer).to be_opened

      composer.fill_content("[grid]\n\n[/grid]")
      composer.move_cursor_after("[grid]\n")

      file_path_1 = file_from_fixtures("logo.png", "images").path
      file_path_2 = file_from_fixtures("logo.jpg", "images").path
      file_path_3 = file_from_fixtures("downsized.png", "images").path
      attach_file("file-uploader", [file_path_1, file_path_2, file_path_3], make_visible: true)
      expect(composer).to have_no_in_progress_uploads
      expect(composer.composer_input.value).to match(
        %r{\[grid\].*!\[.*?\]\(upload://.*?\).*!\[.*?\]\(upload://.*?\).*!\[.*?\]\(upload://.*?\).*?\[/grid\]}m,
      )
    end

    it "automatically wraps images in [grid] when site language is different" do
      SiteSetting.default_locale = "es"

      visit "/new-topic"
      expect(composer).to be_opened

      file_path_1 = file_from_fixtures("logo.png", "images").path
      file_path_2 = file_from_fixtures("logo.jpg", "images").path
      file_path_3 = file_from_fixtures("downsized.png", "images").path
      attach_file("file-uploader", [file_path_1, file_path_2, file_path_3], make_visible: true)

      expect(composer).to have_no_in_progress_uploads
      expect(composer.composer_input.value).to match(
        %r{\[grid\].*!\[.*?\]\(upload://.*?\).*!\[.*?\]\(upload://.*?\).*!\[.*?\]\(upload://.*?\).*?\[/grid\]}m,
      )
    end
  end
end
