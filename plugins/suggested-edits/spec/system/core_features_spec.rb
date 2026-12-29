# frozen_string_literal: true

RSpec.describe "Core features" do
  before { enable_current_plugin }

  # This plugin changes the composer and topics, but none of the skipped features.
  it_behaves_like "having working core features", skip_examples: %i[login likes profile search]
end
