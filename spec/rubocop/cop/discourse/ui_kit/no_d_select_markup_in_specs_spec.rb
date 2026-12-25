# frozen_string_literal: true

require "rubocop"
require "rubocop/rspec/cop_helper"
require "rubocop/rspec/expect_offense"
require_relative "no_d_select_markup_in_specs"

RSpec.describe RuboCop::Cop::Discourse::UiKit::NoDSelectMarkupInSpecs do
  include CopHelper
  include RuboCop::RSpec::ExpectOffense

  let(:config) do
    RuboCop::Config.new("Discourse/UiKit/NoDSelectMarkupInSpecs" => { "Enabled" => true })
  end
  let(:cop) { described_class.new(config) }

  it "flags a select part's class in a string" do
    expect_offense(<<~RUBY)
      page.has_css?(".d-select__chip[data-value='1']")
                    ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Reach DSelect parts through PageObjects::Components::UiKit::DSelect instead of their classes.
    RUBY
  end

  it "flags a part's class around an interpolation and inside a heredoc" do
    offenses = inspect_source(<<~RUBY)
      find("\#{container} .d-select__clear")
      page.evaluate_script(<<~JS)
        document.querySelector(".d-select__chip").getBoundingClientRect().bottom
      JS
    RUBY

    expect(offenses.size).to eq(2)
  end

  it "reads strings that hold invalid bytes" do
    expect_offense(<<~'RUBY')
      post "/latest.json", params: { "foo" => "\255bar" }
      find("\255.d-select__chip")
           ^^^^^^^^^^^^^^^^^^^^^ Reach DSelect parts through PageObjects::Components::UiKit::DSelect instead of their classes.
    RUBY
  end

  it "allows the select's own class and other components' classes" do
    expect_no_offenses(<<~RUBY)
      find(".d-select-tag-filter .d-select.--list")
      find(".select-kit-header")
    RUBY
  end

  it "flags a lookup by the option role where the page object is in use" do
    expect_offense(<<~RUBY)
      select = PageObjects::Components::UiKit::DSelect.at(".picker")
      find("[role='option'][data-value='1']").click
           ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Reach DSelect rows through PageObjects::Components::UiKit::DSelect instead of their role.
      all('[role="option"]')
          ^^^^^^^^^^^^^^^^^ Reach DSelect rows through PageObjects::Components::UiKit::DSelect instead of their role.
      all("[role=option]")
          ^^^^^^^^^^^^^^^ Reach DSelect rows through PageObjects::Components::UiKit::DSelect instead of their role.
    RUBY
  end

  it "allows a lookup by the option role in files that don't use the page object" do
    expect_no_offenses(<<~RUBY)
      find("[role='option']", text: "Draft").click
    RUBY
  end
end
