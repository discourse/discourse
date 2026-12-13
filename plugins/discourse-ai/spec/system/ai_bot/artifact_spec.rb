# frozen_string_literal: true

RSpec.describe "AI Artifact with Data Attributes" do
  fab!(:admin)
  fab!(:user)
  fab!(:author, :user)
  fab!(:category) { Fabricate(:category, user: admin, read_restricted: false) }
  fab!(:topic) { Fabricate(:topic, category: category, user: author) }
  fab!(:post) { Fabricate(:post, topic: topic, user: author) }

  before { enable_current_plugin }

  it "correctly passes data attributes and user info to a public AI artifact embedded in a post" do
    artifact_js = <<~JS
      window.discourseArtifactReady.then(data => {
        const displayElement = document.getElementById('data-display');
        if (displayElement) {
          displayElement.innerText = JSON.stringify(data);
        }
      }).catch(err => {
        const displayElement = document.getElementById('data-display');
        if (displayElement) {
          displayElement.innerText = 'Error: ' + err.message;
        }
        console.error("Artifact JS Error:", err);
      });
    JS

    ai_artifact =
      Fabricate(
        :ai_artifact,
        user: author,
        name: "Data Passing Test Artifact",
        html: "<div id='data-display'>Waiting for data...</div>",
        js: artifact_js.strip,
        metadata: {
          public: true,
        },
      )

    raw_post_content =
      "<div class='ai-artifact' data-ai-artifact-id='#{ai_artifact.id}' data-custom-message='hello-from-post' data-post-author-id='#{author.id}'></div>"
    _post = Fabricate(:post, topic: topic, user: author, raw: raw_post_content)

    sign_in(user)
    visit "/t/#{topic.slug}/#{topic.id}"

    find(".ai-artifact__click-to-run button").click

    artifact_element_selector = ".ai-artifact[data-ai-artifact-id='#{ai_artifact.id}']"
    artifact_element = find(artifact_element_selector)

    expect(artifact_element).to have_css("iframe[data-custom-message='hello-from-post']")
    expect(artifact_element).to have_css("iframe[data-post-author-id='#{author.id}']")

    # note: artifacts are within nested iframes for security reasons
    iframe_element = artifact_element.find("iframe")
    within_frame(iframe_element) do
      inner_iframe = find("iframe")
      within_frame(inner_iframe) do
        data_selector = "#data-display"
        expect(page).to have_selector(data_selector, text: /.+/)
        expect(page).to have_no_selector(data_selector, text: "Waiting for data...")
        expect(page).to have_no_selector(data_selector, text: "Error:")

        artifact_data_json = find(data_selector).text
        artifact_data = JSON.parse(artifact_data_json)

        expect(artifact_data["customMessage"]).to eq("hello-from-post")
        expect(artifact_data["postAuthorId"]).to eq(author.id.to_s)
        expect(artifact_data["username"]).to eq(user.username)
      end
    end
  end

  describe "closing the expanded view with Escape" do
    let(:topic_path) { "/t/#{topic.slug}/#{topic.id}" }

    def open_expanded_artifact(js: nil)
      ai_artifact =
        Fabricate(
          :ai_artifact,
          user: author,
          html: "<button id='inside-artifact'>Inside</button>",
          js: js,
          metadata: {
            public: true,
          },
        )
      Fabricate(
        :post,
        topic: topic,
        user: author,
        raw: "<div class='ai-artifact' data-ai-artifact-id='#{ai_artifact.id}'></div>",
      )

      sign_in(user)
      visit "/latest"
      visit topic_path

      find(".ai-artifact__click-to-run button").click
      find(".ai-artifact__expand-button").click
      expect(page).to have_css(".ai-artifact__expanded")
    end

    def within_artifact(&block)
      within_frame(find(".ai-artifact iframe")) { within_frame(find("iframe"), &block) }
    end

    def expect_collapsed_on_topic
      expect(page).to have_no_css(".ai-artifact__expanded")
      expect(page).to have_current_path(topic_path)
      expect(page).to have_css(".ai-artifact iframe")
    end

    it "works after clicking inside the artifact" do
      open_expanded_artifact

      within_artifact do
        find("#inside-artifact").click
        find("#inside-artifact").send_keys(:escape)
      end

      expect_collapsed_on_topic
    end

    it "goes back only once when the message arrives several times" do
      open_expanded_artifact(js: <<~JS)
        document.getElementById('inside-artifact').addEventListener('click', () => {
          for (let i = 0; i < 3; i++) {
            window.parent.postMessage({ type: 'discourse-artifact-escape' }, '*');
          }
        });
      JS

      within_artifact { find("#inside-artifact").click }

      expect_collapsed_on_topic
    end

    it "works with focus on the artifact's host page" do
      open_expanded_artifact

      within_frame(find(".ai-artifact iframe")) do
        page.execute_script("document.body.tabIndex = -1; document.body.focus();")
        find("body").send_keys(:escape)
      end

      expect_collapsed_on_topic
    end

    it "leaves Escape to an artifact that handles it" do
      open_expanded_artifact(js: <<~JS)
        window.addEventListener('keydown', (event) => {
          if (event.key === 'Escape') {
            event.preventDefault();
            setTimeout(() => (document.body.dataset.escapeHandled = 'true'), 250);
          }
        });
      JS

      within_artifact do
        find("#inside-artifact").click
        find("#inside-artifact").send_keys(:escape)
        expect(page).to have_css("body[data-escape-handled='true']")
      end

      expect(page).to have_css(".ai-artifact__expanded")
      expect(page).to have_current_path(/#artifact-fullscreen/, url: true)
    end
  end
end
